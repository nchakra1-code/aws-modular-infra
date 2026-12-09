################################################################################
# Naming
################################################################################

variable "name_prefix" {
  description = "Prefix for every resource name the module creates (alarms, metric filters, SNS topic, default dashboard name)."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9][a-zA-Z0-9-]{0,62}$", var.name_prefix))
    error_message = "name_prefix must be 1-63 characters, start with an alphanumeric character, and contain only letters, digits and hyphens."
  }
}

variable "environment" {
  description = "Environment: dev, stage or prod. Used in resource names and applied as the Environment tag."
  type        = string

  validation {
    condition     = contains(["dev", "stage", "prod"], var.environment)
    error_message = "environment must be one of: dev, stage, prod."
  }
}

################################################################################
# Log group
################################################################################

variable "log_group_name" {
  description = "Name of the CloudWatch log group, e.g. /app/payments/dev."
  type        = string

  validation {
    condition     = can(regex("^[\\.\\-_/#A-Za-z0-9]{1,512}$", var.log_group_name))
    error_message = "log_group_name must be 1-512 characters of letters, digits, and . - _ / #."
  }
}

variable "create_log_group" {
  description = "true = the module creates and manages the log group. false = the log group already exists; the module only reads it and never creates, changes or deletes it."
  type        = bool
  default     = true
}

variable "retention_in_days" {
  description = "Log retention in days for a module-created log group (0 = never expire). Ignored when create_log_group = false."
  type        = number
  default     = 7

  validation {
    condition     = contains([0, 1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.retention_in_days)
    error_message = "retention_in_days must be a value CloudWatch allows: 0, 1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288 or 3653."
  }
}

################################################################################
# Log-pattern metric alarms
################################################################################

variable "enable_metric_alarms" {
  description = "Create a metric filter and an alarm for each entry in log_metric_alarms."
  type        = bool
  default     = false
}

variable "log_metric_alarms" {
  description = <<-EOT
    Map of log-pattern alarms, keyed by a short name (e.g. "errors"). For each entry the module
    creates a metric filter on the log group (count of matching log events) and an alarm on it.

    Attributes:
      pattern             - (Required) CloudWatch Logs filter pattern, e.g. "ERROR" or "?ERROR ?Exception".
      threshold           - (Optional) Alarm threshold on the summed count. Default: 1.
      period              - (Optional) Evaluation period in seconds. Default: 300.
      evaluation_periods  - (Optional) Number of periods to evaluate. Default: 1.
      comparison_operator - (Optional) Default: GreaterThanOrEqualToThreshold.
      treat_missing_data  - (Optional) missing, ignore, breaching or notBreaching. Default: notBreaching.
      description         - (Optional) Alarm description.
  EOT
  type = map(object({
    pattern             = string
    threshold           = optional(number, 1)
    period              = optional(number, 300)
    evaluation_periods  = optional(number, 1)
    comparison_operator = optional(string, "GreaterThanOrEqualToThreshold")
    treat_missing_data  = optional(string, "notBreaching")
    description         = optional(string)
  }))
  default = {}

  validation {
    condition     = alltrue([for k, _ in var.log_metric_alarms : can(regex("^[a-zA-Z0-9][a-zA-Z0-9-_]{0,62}$", k))])
    error_message = "log_metric_alarms keys must be 1-63 characters of letters, digits, hyphens and underscores."
  }

  validation {
    condition = alltrue([for a in var.log_metric_alarms : contains([
      "GreaterThanOrEqualToThreshold", "GreaterThanThreshold", "LessThanThreshold", "LessThanOrEqualToThreshold"
    ], a.comparison_operator)])
    error_message = "comparison_operator must be GreaterThanOrEqualToThreshold, GreaterThanThreshold, LessThanThreshold or LessThanOrEqualToThreshold."
  }

  validation {
    condition     = alltrue([for a in var.log_metric_alarms : contains(["missing", "ignore", "breaching", "notBreaching"], a.treat_missing_data)])
    error_message = "treat_missing_data must be missing, ignore, breaching or notBreaching."
  }

  validation {
    condition     = alltrue([for a in var.log_metric_alarms : a.period >= 60 && a.period % 60 == 0])
    error_message = "period must be a multiple of 60 seconds (minimum 60)."
  }

  validation {
    condition     = alltrue([for a in var.log_metric_alarms : a.evaluation_periods >= 1])
    error_message = "evaluation_periods must be at least 1."
  }
}

variable "metric_namespace" {
  description = "CloudWatch namespace for the log-pattern metrics. Default: \"<name_prefix>/<environment>\"."
  type        = string
  default     = null
}

################################################################################
# Notifications
################################################################################

variable "alarm_actions" {
  description = "SNS topic ARNs notified when an alarm fires. If empty and enable_metric_alarms = true, the module creates an SNS topic and uses it."
  type        = list(string)
  default     = []
}

variable "ok_actions" {
  description = "SNS topic ARNs notified when an alarm returns to OK. If null, the same targets as the alarm notifications are used."
  type        = list(string)
  default     = null
}

variable "sns_email_subscriptions" {
  description = "Email addresses subscribed to the module-created SNS topic. Each recipient must confirm by email. Ignored when alarm_actions is set."
  type        = list(string)
  default     = []
}

################################################################################
# Dashboard
################################################################################

variable "enable_dashboard" {
  description = "Create a CloudWatch dashboard with one graph per log-pattern alarm and a recent-log-events widget."
  type        = bool
  default     = false
}

variable "dashboard_name" {
  description = "Dashboard name. Default: \"<name_prefix>-<environment>\"."
  type        = string
  default     = null

  validation {
    condition     = var.dashboard_name == null || can(regex("^[A-Za-z0-9_-]{1,255}$", var.dashboard_name))
    error_message = "dashboard_name must be 1-255 characters of letters, digits, hyphens and underscores."
  }
}

################################################################################
# Tagging
################################################################################

variable "tags" {
  description = <<-EOT
    Tags applied to every taggable resource. Must include a non-empty "Owner".
    The Environment tag is set from var.environment automatically.
  EOT
  type        = map(string)

  validation {
    condition     = try(length(trimspace(var.tags["Owner"])) > 0, false)
    error_message = "tags must include a non-empty \"Owner\" tag."
  }
}
