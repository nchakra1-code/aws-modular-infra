output "log_group_name" {
  description = "Name of the log group (created or existing)."
  value       = local.log_group_name
}

output "log_group_arn" {
  description = "ARN of the log group (created or existing)."
  value       = local.log_group_arn
}

output "log_group_created" {
  description = "true if this module created and manages the log group."
  value       = var.create_log_group
}

output "metric_namespace" {
  description = "CloudWatch namespace used for the log-pattern metrics."
  value       = local.namespace
}

output "metric_filter_names" {
  description = "Map of alarm key => metric filter name."
  value       = { for k, f in aws_cloudwatch_log_metric_filter.this : k => f.name }
}

output "alarm_arns" {
  description = "Map of alarm key => alarm ARN."
  value       = { for k, a in aws_cloudwatch_metric_alarm.this : k => a.arn }
}

output "sns_topic_arn" {
  description = "ARN of the module-created SNS topic, or null if alarm_actions were supplied or alarms are off."
  value       = try(aws_sns_topic.alarms[0].arn, null)
}

output "dashboard_name" {
  description = "Name of the dashboard, or null when enable_dashboard = false."
  value       = try(aws_cloudwatch_dashboard.this[0].dashboard_name, null)
}

output "dashboard_arn" {
  description = "ARN of the dashboard, or null when enable_dashboard = false."
  value       = try(aws_cloudwatch_dashboard.this[0].dashboard_arn, null)
}
