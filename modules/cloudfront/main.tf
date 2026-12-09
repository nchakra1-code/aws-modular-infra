locals {
  # AWS managed cache policy "Managed-CachingOptimized" (ID is fixed and global).
  managed_caching_optimized_policy_id = "658327ea-f89d-4fab-a63d-7e88639e58f6"

  # AWS managed policies for the Lambda behaviour (IDs are fixed and global).
  managed_caching_disabled_policy_id              = "4135ea2d-6df8-44a3-9df3-4b5a84be39ad"
  managed_all_viewer_except_host_header_policy_id = "b689b0a8-53d0-40ab-baf2-68738e2966ac"

  origin_id          = "s3-${var.s3_bucket_id}"
  lambda_origin_id   = "lambda-url"
  use_lambda_origin  = var.lambda_origin != null
  use_custom_cert    = var.acm_certificate_arn != null
  enable_access_logs = var.access_log_bucket_domain_name != null
}

################################################################################
# Origin Access Control for the optional Lambda function URL origin
################################################################################

resource "aws_cloudfront_origin_access_control" "lambda" {
  count = local.use_lambda_origin ? 1 : 0

  name                              = "${var.name}-lambda"
  description                       = "OAC for ${var.name} -> Lambda function URL"
  origin_access_control_origin_type = "lambda"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

################################################################################
# Origin Access Control - lets CloudFront sign requests to the private bucket
################################################################################

resource "aws_cloudfront_origin_access_control" "this" {
  name                              = var.name
  description                       = "OAC for ${var.name} -> s3://${var.s3_bucket_id}"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

################################################################################
# Distribution
################################################################################

resource "aws_cloudfront_distribution" "this" {
  enabled             = true
  comment             = var.name
  default_root_object = var.default_root_object
  price_class         = var.price_class
  aliases             = var.aliases

  origin {
    origin_id                = local.origin_id
    domain_name              = var.s3_bucket_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.this.id
  }

  # Optional second origin: a Lambda function URL (AWS_IAM auth), signed through OAC.
  dynamic "origin" {
    for_each = local.use_lambda_origin ? [var.lambda_origin] : []

    content {
      origin_id                = local.lambda_origin_id
      domain_name              = origin.value.function_url_domain
      origin_access_control_id = aws_cloudfront_origin_access_control.lambda[0].id

      custom_origin_config {
        http_port              = 80
        https_port             = 443
        origin_protocol_policy = "https-only"
        origin_ssl_protocols   = ["TLSv1.2"]
      }
    }
  }

  # Requests matching path_pattern (e.g. /api/*) go to the Lambda, uncached.
  # The Host header is not forwarded: a function URL only answers to its own host name.
  dynamic "ordered_cache_behavior" {
    for_each = local.use_lambda_origin ? [var.lambda_origin] : []

    content {
      path_pattern             = ordered_cache_behavior.value.path_pattern
      target_origin_id         = local.lambda_origin_id
      viewer_protocol_policy   = var.viewer_protocol_policy
      allowed_methods          = ordered_cache_behavior.value.allowed_methods
      cached_methods           = ["GET", "HEAD"]
      compress                 = true
      cache_policy_id          = local.managed_caching_disabled_policy_id
      origin_request_policy_id = local.managed_all_viewer_except_host_header_policy_id
    }
  }

  default_cache_behavior {
    target_origin_id       = local.origin_id
    viewer_protocol_policy = var.viewer_protocol_policy
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true
    cache_policy_id        = coalesce(var.cache_policy_id, local.managed_caching_optimized_policy_id)
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = local.use_custom_cert ? null : true
    acm_certificate_arn            = local.use_custom_cert ? var.acm_certificate_arn : null
    ssl_support_method             = local.use_custom_cert ? "sni-only" : null
    minimum_protocol_version       = local.use_custom_cert ? "TLSv1.2_2021" : null
  }

  dynamic "logging_config" {
    for_each = local.enable_access_logs ? [1] : []

    content {
      bucket          = var.access_log_bucket_domain_name
      prefix          = var.access_log_prefix
      include_cookies = false
    }
  }

  tags = merge(var.tags, { Name = var.name })

  lifecycle {
    precondition {
      condition     = length(var.aliases) == 0 || local.use_custom_cert
      error_message = "aliases require acm_certificate_arn (a us-east-1 certificate that covers every alias)."
    }
  }
}
