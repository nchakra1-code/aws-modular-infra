output "vpc_id" {
  value = module.vpc.vpc_id
}

output "subnet_ids" {
  value = module.vpc.subnet_ids
}

output "internet_gateway_id" {
  value = module.vpc.internet_gateway_id
}

output "route_table_ids" {
  value = module.vpc.route_table_ids
}

output "ui_bucket_id" {
  value = module.ui_bucket.bucket_id
}

output "cloudfront_distribution_id" {
  value = module.cloudfront.distribution_id
}

output "website_url" {
  value = "https://${module.cloudfront.distribution_domain_name}"
}

output "name_servers" {
  description = "Route 53 name servers for neelc.xyz. Enter these at GoDaddy (Nameservers -> use my own)."
  value       = module.route53.name_servers
}

output "hosted_zone_id" {
  value = module.route53.zone_id
}

output "certificate_arn" {
  value = module.acm.certificate_arn
}

output "certificate_status" {
  value = module.acm.certificate_status
}

output "app_urls" {
  value = [for d in module.acm.certificate_domains : "https://${d}"]
}

output "api_url" {
  description = "Example API endpoint served by the neelc-api Lambda through CloudFront."
  value       = "https://api.${local.domain_name}${trimsuffix(local.api_path_pattern, "*")}hello"
}

output "lambda_function_name" {
  value = module.lambda.function_name
}

output "lambda_log_group_name" {
  value = module.lambda.log_group_name
}

output "lambda_alarm_sns_topic_arn" {
  description = "SNS topic for the ERROR alarm (no subscribers). Subscribe an email in the console or add sns_email_subscriptions."
  value       = try(module.lambda_logs[0].sns_topic_arn, null)
}

output "lambda_dashboard_name" {
  value = try(module.lambda_logs[0].dashboard_name, null)
}
