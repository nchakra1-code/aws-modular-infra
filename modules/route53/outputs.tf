output "zone_id" {
  description = "Hosted zone ID (created or existing)."
  value       = local.zone_id
}

output "zone_arn" {
  description = "Hosted zone ARN (created or existing)."
  value       = local.zone_arn
}

output "zone_created" {
  description = "true if this module created and manages the zone."
  value       = var.create_zone
}

output "name_servers" {
  description = "Name servers of the zone. For a public zone, set these at your domain registrar."
  value       = local.name_servers
}

output "record_fqdns" {
  description = "Map of \"<fqdn>_<type>\" => fully qualified record name."
  value       = { for k, r in aws_route53_record.this : k => r.fqdn }
}
