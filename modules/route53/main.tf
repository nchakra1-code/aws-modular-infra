locals {
  domain_name  = trimsuffix(lower(var.domain_name), ".")
  private_zone = var.zone_type == "private"

  # Zone: either the one we create, or the existing one we look up.
  zone_id      = var.create_zone ? aws_route53_zone.this[0].zone_id : data.aws_route53_zone.existing[0].zone_id
  zone_arn     = var.create_zone ? aws_route53_zone.this[0].arn : data.aws_route53_zone.existing[0].arn
  name_servers = var.create_zone ? aws_route53_zone.this[0].name_servers : data.aws_route53_zone.existing[0].name_servers

  # Normalise each record: upper-case type, fully qualified name.
  normalized_records = [
    for r in var.records : merge(r, {
      type = upper(r.type)
      fqdn = (
        r.name == "" || r.name == "@" ? local.domain_name :
        endswith(trimsuffix(lower(r.name), "."), local.domain_name) ? trimsuffix(lower(r.name), ".") :
        "${lower(r.name)}.${local.domain_name}"
      )
    })
  ]

  # Keyed by "<fqdn>_<type>" so list order never matters. The same name + type
  # twice (e.g. "www" and "www.example.com") fails with a "duplicate key" error.
  records = { for r in local.normalized_records : "${r.fqdn}_${r.type}" => r }
}

################################################################################
# Hosted zone (created, or existing and read-only)
################################################################################

resource "aws_route53_zone" "this" {
  count = var.create_zone ? 1 : 0

  name    = local.domain_name
  comment = coalesce(var.comment, "Managed by Terraform")

  # A private zone must be associated with at least one VPC.
  dynamic "vpc" {
    for_each = local.private_zone ? toset(var.vpc_ids) : toset([])
    content {
      vpc_id = vpc.value
    }
  }

  tags = merge(var.tags, { Name = local.domain_name })

  lifecycle {
    precondition {
      condition     = !local.private_zone || length(var.vpc_ids) > 0
      error_message = "vpc_ids must contain at least one VPC ID when zone_type = \"private\" and create_zone = true."
    }
    precondition {
      condition     = local.private_zone || length(var.vpc_ids) == 0
      error_message = "vpc_ids is only for private zones; leave it empty when zone_type = \"public\"."
    }
  }
}

data "aws_route53_zone" "existing" {
  count = var.create_zone ? 0 : 1

  name         = local.domain_name
  private_zone = local.private_zone
}

################################################################################
# DNS records
################################################################################

resource "aws_route53_record" "this" {
  for_each = local.records

  zone_id = local.zone_id
  name    = each.value.fqdn
  type    = each.value.type

  # Simple record: ttl + values. Alias record: no ttl, no values.
  ttl     = each.value.alias == null ? each.value.ttl : null
  records = each.value.alias == null ? each.value.values : null

  dynamic "alias" {
    for_each = each.value.alias == null ? [] : [each.value.alias]
    content {
      name                   = alias.value.name
      zone_id                = alias.value.zone_id
      evaluate_target_health = alias.value.evaluate_target_health
    }
  }
}
