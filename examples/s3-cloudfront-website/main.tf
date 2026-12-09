terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

provider "aws" {
  region = var.region
}

locals {
  tags = {
    Owner       = "platform-team"
    Environment = "dev"
  }
}

# Private, encrypted bucket that holds the site content.
module "site_bucket" {
  source = "../../modules/s3"

  name   = "example-site"
  region = var.region

  # Policy JSON is built below from the CloudFront distribution ARN.
  # Do NOT add depends_on to this module or module.site_cdn: that would create a cycle.
  attach_policy = true
  policy        = data.aws_iam_policy_document.site_bucket.json

  tags = local.tags
}

# Only this distribution (via OAC) may read objects from the bucket.
data "aws_iam_policy_document" "site_bucket" {
  statement {
    sid       = "AllowCloudFrontOACRead"
    effect    = "Allow"
    actions   = ["s3:GetObject"]
    resources = ["${module.site_bucket.bucket_arn}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [module.site_cdn.distribution_arn]
    }
  }
}

# CloudFront in front of the bucket, using Origin Access Control.
module "site_cdn" {
  source = "../../modules/cloudfront"

  name                  = "example-site"
  s3_bucket_id          = module.site_bucket.bucket_id
  s3_bucket_domain_name = module.site_bucket.bucket_regional_domain_name

  # Optional custom domain (certificate must be in us-east-1):
  acm_certificate_arn = var.acm_certificate_arn
  aliases             = var.aliases

  tags = local.tags
}
