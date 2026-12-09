################################################################################
# Certificate
################################################################################

variable "domain_name" {
  description = "Primary domain name of the certificate, e.g. www.example.com. Wildcards (*.example.com) are allowed but not required."
  type        = string

  validation {
    condition     = can(regex("^(\\*\\.)?([a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\\.)+[a-zA-Z]{2,63}\\.?$", var.domain_name))
    error_message = "domain_name must be a valid domain name, e.g. www.example.com."
  }
}

variable "subject_alternative_names" {
  description = "Additional names the certificate covers, e.g. [\"api.example.com\"]. The primary domain_name is added by ACM automatically and is ignored here if repeated. Must all be in hosted_zone_id."
  type        = list(string)
  default     = []

  validation {
    condition = alltrue([for n in var.subject_alternative_names :
      can(regex("^(\\*\\.)?([a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\\.)+[a-zA-Z]{2,63}\\.?$", n))
    ])
    error_message = "subject_alternative_names must contain valid domain names."
  }

  validation {
    # ACM default quota: 10 names per certificate (primary + 9 SANs).
    condition     = length(var.subject_alternative_names) <= 9
    error_message = "subject_alternative_names can hold at most 9 names (ACM default limit is 10 names including domain_name)."
  }
}

################################################################################
# DNS validation
################################################################################

variable "hosted_zone_id" {
  description = "ID of the existing public Route 53 hosted zone that serves every certificate name (e.g. module.route53.zone_id). Validation CNAMEs are created here."
  type        = string

  validation {
    condition     = can(regex("^Z[A-Z0-9]{1,31}$", var.hosted_zone_id))
    error_message = "hosted_zone_id must be a Route 53 hosted zone ID, e.g. Z0123456789ABCDEFGHIJ."
  }
}

variable "allow_overwrite" {
  description = "Let the validation CNAMEs overwrite an existing record with the same name (e.g. one left behind by an earlier certificate for the same domain). The value ACM asks for is the same, so overwriting is safe."
  type        = bool
  default     = true
}

variable "validation_record_ttl" {
  description = "TTL in seconds of the validation CNAME records."
  type        = number
  default     = 60

  validation {
    condition     = var.validation_record_ttl >= 0
    error_message = "validation_record_ttl must be 0 or more."
  }
}

variable "validation_timeout" {
  description = "How long apply waits for ACM to issue the certificate, e.g. \"75m\" or \"2h\". For a newly delegated domain this includes the time for the registrar's name-server change to take effect."
  type        = string
  default     = "75m"

  validation {
    condition     = can(regex("^[0-9]+(s|m|h)$", var.validation_timeout))
    error_message = "validation_timeout must be a duration like 45m or 2h."
  }
}

################################################################################
# Tagging
################################################################################

variable "tags" {
  description = <<-EOT
    Tags applied to the certificate (DNS records can't be tagged). Must include:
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
