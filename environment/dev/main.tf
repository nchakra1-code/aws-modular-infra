locals {
  region = "us-east-1"

  # Domain registered at GoDaddy; DNS is delegated to the Route 53 zone below.
  domain_name = "neelc.xyz"
  app_domains = ["www.${local.domain_name}", "api.${local.domain_name}"]

  # API Lambda, served by CloudFront under /api/* (e.g. https://api.neelc.xyz/api/hello).
  api_function_name = "neelc-api"
  api_path_pattern  = "/api/*"

  # true = the Lambda logs to the log group from module.lambda_logs.
  # Switching to false later fails while the log group exists (prevent_destroy).
  lambda_use_cloudwatch = true

  tags = {
    Owner       = "neelc"
    Environment = "dev"
  }
}

################################################################################
# Network: VPC with 3 public subnets, each routed to the Internet Gateway
################################################################################

module "vpc" {
  source = "../../modules/vpc"

  name       = "neelc-vpc"
  cidr_block = "10.0.0.0/16"

  subnets = {
    subnet1 = {
      cidr_block              = "10.0.1.0/24"
      availability_zone       = "us-east-1a"
      map_public_ip_on_launch = true
    }
    subnet2 = {
      cidr_block              = "10.0.2.0/24"
      availability_zone       = "us-east-1b"
      map_public_ip_on_launch = true
    }
    subnet3 = {
      cidr_block              = "10.0.3.0/24"
      availability_zone       = "us-east-1c"
      map_public_ip_on_launch = true
    }
  }

  tags = local.tags
}

################################################################################
# ACM certificate for www + api, validated through the Route 53 zone below.
# CloudFront only accepts certificates from us-east-1, hence aws.us_east_1.
################################################################################

module "acm" {
  source = "../../modules/acm"

  providers = {
    aws = aws.us_east_1
  }

  domain_name               = local.app_domains[0]
  subject_alternative_names = slice(local.app_domains, 1, length(local.app_domains))
  hosted_zone_id            = module.route53.zone_id

  tags = local.tags
}

################################################################################
# Route 53: public hosted zone for neelc.xyz (its name servers go into GoDaddy),
# plus www/api alias records pointing at CloudFront.
# No cycle: the zone doesn't depend on CloudFront, only the alias records do.
# Do NOT add depends_on to this module, module.acm or module.cloudfront.
################################################################################

module "route53" {
  source = "../../modules/route53"

  domain_name = local.domain_name
  zone_type   = "public"
  # The neelc.xyz zone is permanent and created outside Terraform (see README),
  # so destroys never change the name servers set at GoDaddy. Only look it up.
  create_zone = false

  records = [
    for d in local.app_domains : {
      name = d
      type = "A"
      alias = {
        name    = module.cloudfront.distribution_domain_name
        zone_id = module.cloudfront.distribution_hosted_zone_id
      }
    }
  ]

  tags = local.tags
}

################################################################################
# UI storage bucket (private; served through CloudFront)
################################################################################

module "ui_bucket" {
  source = "../../modules/s3"

  # The module appends a random suffix: neelc-ui-bucket-<suffix>
  name   = "neelc-ui-bucket"
  region = local.region

  # Policy JSON is built below from the CloudFront distribution ARN.
  # Do NOT add depends_on to this module or module.cloudfront: that would create a cycle.
  attach_policy = true
  policy        = data.aws_iam_policy_document.ui_bucket.json

  tags = local.tags
}

# Only neelc-cloudfront (via OAC) may read objects from the UI bucket.
data "aws_iam_policy_document" "ui_bucket" {
  statement {
    sid       = "AllowCloudFrontOACRead"
    effect    = "Allow"
    actions   = ["s3:GetObject"]
    resources = ["${module.ui_bucket.bucket_arn}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [module.cloudfront.distribution_arn]
    }
  }
}

################################################################################
# CloudFront in front of the UI bucket
################################################################################

module "cloudfront" {
  source = "../../modules/cloudfront"

  name                  = "neelc-cloudfront"
  s3_bucket_id          = module.ui_bucket.bucket_id
  s3_bucket_domain_name = module.ui_bucket.bucket_regional_domain_name

  # Validated certificate from module.acm (CloudFront waits until it is issued).
  acm_certificate_arn = module.acm.certificate_arn
  aliases             = module.acm.certificate_domains

  # /api/* -> neelc-api function URL, signed by a Lambda OAC. Everything else -> S3.
  lambda_origin = {
    function_url_domain = module.lambda.function_url_domain
    path_pattern        = local.api_path_pattern
    allowed_methods     = ["GET", "HEAD"]
  }

  tags = local.tags
}

################################################################################
# CloudWatch for the API Lambda: log group, ERROR alarm (+ SNS topic), dashboard
# Log group and SNS topic have prevent_destroy: see README "Tear down".
################################################################################

module "lambda_logs" {
  source = "../../modules/cloudwatch"
  count  = local.lambda_use_cloudwatch ? 1 : 0

  name_prefix       = local.api_function_name
  environment       = local.tags.Environment
  log_group_name    = "/aws/lambda/${local.api_function_name}"
  retention_in_days = 7

  enable_metric_alarms = true
  log_metric_alarms = {
    errors = {
      pattern     = "ERROR"
      description = "neelc-api logged at least one ERROR in 5 minutes"
    }
  }

  enable_dashboard = true

  tags = local.tags
}

################################################################################
# API Lambda (Python): logs to the log group above, reachable only via CloudFront
################################################################################

module "lambda" {
  source = "../../modules/lambda"

  function_name = local.api_function_name
  description   = "neelc API behind https://api.neelc.xyz${trimsuffix(local.api_path_pattern, "*")}"
  source_dir    = "${path.module}/lambda/${local.api_function_name}"
  handler       = "handler.lambda_handler"

  use_cloudwatch = local.lambda_use_cloudwatch
  log_group_arn  = local.lambda_use_cloudwatch ? module.lambda_logs[0].log_group_arn : null

  # Function URL (AWS_IAM) that only this distribution may call, through OAC.
  create_function_url         = true
  cloudfront_distribution_arn = module.cloudfront.distribution_arn

  tags = local.tags
}
