################################################################################
# General
################################################################################

variable "name" {
  description = "Bucket name prefix. The module creates the bucket as \"<name>-<random suffix>\" so the name is globally unique. 3-36 characters: lowercase letters, digits and hyphens, starting with a letter or digit."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{2,35}$", var.name))
    error_message = "name must be 3-36 characters of lowercase letters, digits and hyphens, starting with a letter or digit."
  }

  validation {
    condition     = !can(regex("^xn--", var.name)) && !can(regex("^sthree-", var.name)) && !can(regex("--", var.name))
    error_message = "name must not start with \"xn--\" or \"sthree-\" and must not contain \"--\" (S3 naming rules)."
  }
}

variable "region" {
  description = "AWS region the bucket is expected to be in, e.g. us-east-1. The bucket is created in the caller's provider region; the plan fails if that region does not match this value."
  type        = string

  validation {
    condition     = can(regex("^[a-z]{2}(-gov)?-[a-z]+-[0-9]$", var.region))
    error_message = "region must be a valid AWS region name, e.g. us-east-1."
  }
}

################################################################################
# Encryption
################################################################################

variable "kms_key_arn" {
  description = "Optional KMS key ARN. If set, objects are encrypted with SSE-KMS (with an S3 Bucket Key). If null, SSE-S3 (AES256) is used."
  type        = string
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-zA-Z-]*:kms:[a-z0-9-]+:[0-9]{12}:(key|alias)/.+$", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key or alias ARN."
  }
}

################################################################################
# Bucket policy (optional)
################################################################################

variable "attach_policy" {
  description = "Attach var.policy as the bucket policy. A separate flag (instead of checking policy != null) keeps count known at plan time even when the policy JSON is only known after apply."
  type        = bool
  default     = false
}

variable "policy" {
  description = "Bucket policy JSON, built by the caller (e.g. with aws_iam_policy_document). Required when attach_policy = true."
  type        = string
  default     = null

  validation {
    condition     = var.policy == null || can(jsondecode(var.policy))
    error_message = "policy must be valid JSON."
  }
}

################################################################################
# Tagging
################################################################################

variable "tags" {
  description = <<-EOT
    Tags applied to the bucket. Must include:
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
