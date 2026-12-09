output "certificate_arn" {
  description = "ARN of the validated, issued certificate. Taken from the validation resource, so anything that uses it (e.g. CloudFront) waits until the certificate is issued."
  value       = aws_acm_certificate_validation.this.certificate_arn
}

output "certificate_domain_name" {
  description = "Primary domain name of the certificate."
  value       = aws_acm_certificate.this.domain_name
}

output "subject_alternative_names" {
  description = "Additional names covered by the certificate (excluding the primary domain_name)."
  value       = local.subject_alternative_names
}

output "certificate_domains" {
  description = "Every name the certificate covers (primary first). Use it as the CloudFront aliases list."
  value       = concat([local.domain_name], local.subject_alternative_names)
}

output "certificate_status" {
  description = "Certificate status as of the last refresh (ISSUED, PENDING_VALIDATION, ...). Right after the first apply it can still show PENDING_VALIDATION; the next plan or refresh shows ISSUED."
  value       = aws_acm_certificate.this.status
}

output "certificate_not_after" {
  description = "Expiry time of the current certificate (RFC 3339). ACM renews it automatically while the validation records stay in place."
  value       = aws_acm_certificate.this.not_after
}

output "validation_record_fqdns" {
  description = "FQDNs of the DNS validation CNAME records. Keep them: ACM uses them for automatic renewal."
  value       = [for r in aws_route53_record.validation : r.fqdn]
}
