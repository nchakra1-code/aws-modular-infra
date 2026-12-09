################################################################################
# General
################################################################################

variable "name" {
  description = "Name of the distribution. Used for the Origin Access Control name, the distribution comment and the Name tag."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9][a-zA-Z0-9-]{0,62}$", var.name))
    error_message = "name must be 1-63 characters, start with an alphanumeric character, and contain only letters, digits and hyphens."
  }
}

################################################################################
# S3 origin
################################################################################

variable "s3_bucket_id" {
  description = "ID (name) of the S3 bucket that holds the website content. Used for the origin ID and the OAC description."
  type        = string
}

variable "s3_bucket_domain_name" {
  description = "Regional REST domain name of the bucket (aws_s3_bucket.bucket_regional_domain_name, e.g. my-bucket.s3.us-east-1.amazonaws.com). Do NOT pass the S3 website endpoint; this module uses Origin Access Control, which only works with the REST endpoint."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9.-]*\\.s3\\.([a-z0-9-]+\\.)?amazonaws\\.com(\\.cn)?$", var.s3_bucket_domain_name))
    error_message = "s3_bucket_domain_name must be the bucket's REST domain (e.g. my-bucket.s3.us-east-1.amazonaws.com), not an s3-website endpoint."
  }
}

################################################################################
# Custom domain / TLS
################################################################################

variable "acm_certificate_arn" {
  description = "Optional ACM certificate ARN for a custom domain. The certificate MUST be in us-east-1. If null, the default *.cloudfront.net certificate is used."
  type        = string
  default     = null

  validation {
    condition     = var.acm_certificate_arn == null || can(regex("^arn:aws[a-zA-Z-]*:acm:us-east-1:[0-9]{12}:certificate/.+$", var.acm_certificate_arn))
    error_message = "acm_certificate_arn must be an ACM certificate ARN in us-east-1 (CloudFront requirement)."
  }
}

variable "aliases" {
  description = "Custom domain names (CNAMEs) for the distribution, e.g. [\"www.example.com\"]. Requires acm_certificate_arn covering these names."
  type        = list(string)
  default     = []
}

################################################################################
# Behaviour
################################################################################

variable "default_root_object" {
  description = "Object CloudFront returns for requests to the root URL."
  type        = string
  default     = "index.html"
}

variable "viewer_protocol_policy" {
  description = "Viewer protocol policy for the default behaviour: allow-all, https-only or redirect-to-https."
  type        = string
  default     = "redirect-to-https"

  validation {
    condition     = contains(["allow-all", "https-only", "redirect-to-https"], var.viewer_protocol_policy)
    error_message = "viewer_protocol_policy must be one of allow-all, https-only, redirect-to-https."
  }
}

variable "price_class" {
  description = "CloudFront price class: PriceClass_100, PriceClass_200 or PriceClass_All."
  type        = string
  default     = "PriceClass_100"

  validation {
    condition     = contains(["PriceClass_100", "PriceClass_200", "PriceClass_All"], var.price_class)
    error_message = "price_class must be one of PriceClass_100, PriceClass_200, PriceClass_All."
  }
}

variable "cache_policy_id" {
  description = "Cache policy ID for the default behaviour. If null, the AWS managed \"CachingOptimized\" policy is used."
  type        = string
  default     = null
}

################################################################################
# Lambda function URL origin (optional)
################################################################################

variable "lambda_origin" {
  description = <<-EOT
    Optional Lambda function URL served under a path of this distribution, signed with
    Origin Access Control (origin type "lambda"). null = S3 only.
      function_url_domain - (Required) Function URL host name, e.g. module.<lambda>.function_url_domain
                            (abc123.lambda-url.us-east-1.on.aws). The URL must use AWS_IAM auth and allow
                            this distribution to invoke it (the lambda module's create_function_url does both).
      path_pattern        - (Optional) Paths sent to the Lambda. Default: "/api/*". The full path is passed on.
      allowed_methods     - (Optional) ["GET","HEAD"] (default), ["GET","HEAD","OPTIONS"], or all seven methods.
                            With OAC, request bodies (POST/PUT/PATCH) only work if the client sends the
                            x-amz-content-sha256 header with the body's SHA-256 hash.
    The Lambda behaviour is never cached and forwards all viewer headers, cookies and
    query strings except Host.
  EOT
  type = object({
    function_url_domain = string
    path_pattern        = optional(string, "/api/*")
    allowed_methods     = optional(list(string), ["GET", "HEAD"])
  })
  default = null

  validation {
    condition = var.lambda_origin == null || contains([
      "GET,HEAD", "GET,HEAD,OPTIONS", "DELETE,GET,HEAD,OPTIONS,PATCH,POST,PUT"
    ], join(",", sort(try(var.lambda_origin.allowed_methods, ["GET", "HEAD"]))))
    error_message = "lambda_origin.allowed_methods must be [GET, HEAD], [GET, HEAD, OPTIONS] or all of DELETE, GET, HEAD, OPTIONS, PATCH, POST, PUT."
  }

  validation {
    condition     = var.lambda_origin == null || try(var.lambda_origin.path_pattern != "*" && var.lambda_origin.path_pattern != "/*", true)
    error_message = "lambda_origin.path_pattern can't be * or /* (that is the S3 default behaviour); use a path such as /api/*."
  }
}

################################################################################
# Access logging (optional)
################################################################################

variable "access_log_bucket_domain_name" {
  description = "Optional domain name of an S3 bucket for CloudFront standard access logs (e.g. my-logs.s3.amazonaws.com). The bucket must have ACLs enabled. If null, logging is off."
  type        = string
  default     = null
}

variable "access_log_prefix" {
  description = "Optional key prefix for access log files."
  type        = string
  default     = null
}

################################################################################
# Tagging
################################################################################

variable "tags" {
  description = <<-EOT
    Tags applied to every taggable resource the module creates. Must include:
      Owner       - non-empty owner (person or team handle)
      Environment - one of: dev, stage, prod
  EOT
  type        = map(string)

  validation {
    condition     = try(length(trimspace(var.tags["Owner"])) > 0, false)
    error_message = "tags must include a non-empty \"Owner\" tag."
  }

  validation {
    condition     = try(contains(["dev", "stage", "prod"], var.tags["Environment"]), false)
    error_message = "tags must include an \"Environment\" tag with one of: dev, stage, prod."
  }
}
