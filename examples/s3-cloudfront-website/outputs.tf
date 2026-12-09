output "bucket_id" {
  value = module.site_bucket.bucket_id
}

output "distribution_id" {
  value = module.site_cdn.distribution_id
}

output "website_url" {
  value = "https://${module.site_cdn.distribution_domain_name}"
}
