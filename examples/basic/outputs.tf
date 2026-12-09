output "vpc_id" {
  value = module.vpc.vpc_id
}

output "subnet_ids" {
  value = module.vpc.subnet_ids
}

output "route_table_ids" {
  value = module.vpc.route_table_ids
}

output "flow_log_id" {
  value = module.vpc.flow_log_id
}
