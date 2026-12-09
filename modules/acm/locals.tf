locals {
  domain_name = trimsuffix(lower(var.domain_name), ".")

  # SANs without the primary name (ACM always covers it) and without duplicates.
  subject_alternative_names = [
    for n in distinct([for s in var.subject_alternative_names : trimsuffix(lower(s), ".")]) : n
    if n != local.domain_name
  ]

  # One validation record per domain. ACM gives "example.com" and "*.example.com"
  # the same CNAME, so the "*." prefix is stripped and grouped (the "..." below)
  # to avoid creating the same record twice. Keys are domain names, which are
  # known at plan time, so for_each works on the first apply.
  validation_records = {
    for key, dvos in {
      for dvo in aws_acm_certificate.this.domain_validation_options :
      trimprefix(dvo.domain_name, "*.") => {
        name   = dvo.resource_record_name
        type   = dvo.resource_record_type
        record = dvo.resource_record_value
      }...
    } : key => dvos[0]
  }
}
