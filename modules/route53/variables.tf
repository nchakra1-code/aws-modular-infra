################################################################################
# Hosted zone
################################################################################

variable "domain_name" {
  description = "Domain name of the hosted zone, e.g. example.com. A trailing dot is ignored."
  type        = string

  validation {
    condition     = can(regex("^([a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\\.)+[a-zA-Z]{2,63}\\.?$", var.domain_name))
    error_message = "domain_name must be a valid domain name, e.g. example.com."
  }
}

variable "zone_type" {
  description = "public (resolvable on the internet) or private (resolvable only inside the VPCs in vpc_ids)."
  type        = string
  default     = "public"

  validation {
    condition     = contains(["public", "private"], var.zone_type)
    error_message = "zone_type must be public or private."
  }
}

variable "create_zone" {
  description = "true = create the hosted zone. false = the zone already exists; the module looks it up by domain_name and zone_type, adds records to it, and never changes or deletes the zone itself."
  type        = bool
  default     = true
}

variable "vpc_ids" {
  description = "VPCs (in the provider region) to associate with a private zone. Required for a private zone the module creates; must be empty for a public zone."
  type        = list(string)
  default     = []
}

variable "comment" {
  description = "Comment on a module-created zone. Default: \"Managed by Terraform\"."
  type        = string
  default     = null
}

################################################################################
# DNS records
################################################################################

variable "records" {
  description = <<-EOT
    DNS records to create in the zone. Each entry:
      name   - (Required) Record name relative to domain_name ("www" -> www.example.com).
               "" or "@" = the domain itself (apex). A full name ending in domain_name is also accepted.
      type   - (Required) Record type: A, AAAA, CNAME, MX, TXT, NS, SRV, CAA, PTR, SPF, NAPTR, DS.
      ttl    - (Optional) Cache duration in seconds. Default: 300. Ignored for alias records.
      values - (Optional) Record values. Required unless alias is set.
      alias  - (Optional) Alias target instead of values, for A/AAAA records pointing at an AWS resource:
                 name                   - target DNS name (e.g. module.cloudfront.distribution_domain_name)
                 zone_id                - target hosted zone ID (e.g. module.cloudfront.distribution_hosted_zone_id)
                 evaluate_target_health - (Optional) Default: false.
    name + type must be unique.
  EOT
  type = list(object({
    name   = string
    type   = string
    ttl    = optional(number, 300)
    values = optional(list(string))
    alias = optional(object({
      name                   = string
      zone_id                = string
      evaluate_target_health = optional(bool, false)
    }))
  }))
  default = []

  validation {
    condition = alltrue([for r in var.records : contains(
      ["A", "AAAA", "CNAME", "MX", "TXT", "NS", "SRV", "CAA", "PTR", "SPF", "NAPTR", "DS"], upper(r.type)
    )])
    error_message = "record type must be one of: A, AAAA, CNAME, MX, TXT, NS, SRV, CAA, PTR, SPF, NAPTR, DS."
  }

  validation {
    condition     = alltrue([for r in var.records : (r.alias == null) != (try(length(r.values), 0) == 0)])
    error_message = "each record needs either a non-empty values list or an alias, not both."
  }

  validation {
    condition     = alltrue([for r in var.records : r.alias == null || contains(["A", "AAAA"], upper(r.type))])
    error_message = "alias records must be type A or AAAA."
  }

  validation {
    condition     = alltrue([for r in var.records : r.ttl >= 0 && r.ttl <= 2147483647])
    error_message = "ttl must be between 0 and 2147483647 seconds."
  }
}

################################################################################
# Tagging
################################################################################

variable "tags" {
  description = <<-EOT
    Tags applied to a module-created zone (records can't be tagged). Must include:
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
