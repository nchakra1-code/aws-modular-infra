variable "region" {
  description = "AWS region for the S3 bucket."
  type        = string
  default     = "us-east-1"
}

variable "acm_certificate_arn" {
  description = "Optional us-east-1 ACM certificate ARN for a custom domain."
  type        = string
  default     = null
}

variable "aliases" {
  description = "Optional custom domain names. Requires acm_certificate_arn."
  type        = list(string)
  default     = []
}
