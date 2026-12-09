output "vpc_id" {
  description = "ID of the VPC."
  value       = aws_vpc.this.id
}

output "vpc_arn" {
  description = "ARN of the VPC."
  value       = aws_vpc.this.arn
}

output "vpc_cidr_block" {
  description = "IPv4 CIDR block of the VPC."
  value       = aws_vpc.this.cidr_block
}

output "internet_gateway_id" {
  description = "ID of the Internet Gateway."
  value       = aws_internet_gateway.this.id
}

output "default_security_group_id" {
  description = "ID of the VPC's default security group (locked down: no rules)."
  value       = aws_default_security_group.this.id
}

output "subnet_ids" {
  description = "Map of subnet key => subnet ID."
  value       = { for k, s in aws_subnet.public : k => s.id }
}

output "subnet_arns" {
  description = "Map of subnet key => subnet ARN."
  value       = { for k, s in aws_subnet.public : k => s.arn }
}

output "subnet_cidr_blocks" {
  description = "Map of subnet key => subnet CIDR block."
  value       = { for k, s in aws_subnet.public : k => s.cidr_block }
}

output "subnet_availability_zones" {
  description = "Map of subnet key => availability zone."
  value       = { for k, s in aws_subnet.public : k => s.availability_zone }
}

output "route_table_ids" {
  description = "Map of subnet key => route table ID."
  value       = { for k, rt in aws_route_table.public : k => rt.id }
}

output "flow_log_id" {
  description = "ID of the VPC Flow Log, or null when enable_flow_log = false."
  value       = try(aws_flow_log.this[0].id, null)
}
