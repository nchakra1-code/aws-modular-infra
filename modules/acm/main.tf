################################################################################
# Certificate request (public, AWS-managed, DNS validation)
################################################################################

resource "aws_acm_certificate" "this" {
  domain_name               = local.domain_name
  subject_alternative_names = local.subject_alternative_names
  validation_method         = "DNS"

  tags = merge(var.tags, { Name = local.domain_name })

  # Changing the domain names forces a new certificate. Create the new one
  # (and let the caller switch to its ARN) before deleting the old one, so a
  # CloudFront distribution never points at a deleted certificate.
  lifecycle {
    create_before_destroy = true
  }
}

################################################################################
# DNS validation records in the existing public hosted zone
################################################################################

resource "aws_route53_record" "validation" {
  for_each = local.validation_records

  zone_id         = var.hosted_zone_id
  name            = each.value.name
  type            = each.value.type
  records         = [each.value.record]
  ttl             = var.validation_record_ttl
  allow_overwrite = var.allow_overwrite
}

################################################################################
# Wait until ACM has validated the domains and issued the certificate
################################################################################

resource "aws_acm_certificate_validation" "this" {
  certificate_arn         = aws_acm_certificate.this.arn
  validation_record_fqdns = [for r in aws_route53_record.validation : r.fqdn]

  timeouts {
    create = var.validation_timeout
  }
}
