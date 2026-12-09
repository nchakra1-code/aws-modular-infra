locals {
  name      = "${var.name_prefix}-${var.environment}"
  namespace = coalesce(var.metric_namespace, "${var.name_prefix}/${var.environment}")
  tags      = merge(var.tags, { Environment = var.environment })

  # Log group: either the one we create, or the existing one we read.
  log_group_name = var.create_log_group ? aws_cloudwatch_log_group.this[0].name : data.aws_cloudwatch_log_group.existing[0].name
  log_group_arn  = var.create_log_group ? aws_cloudwatch_log_group.this[0].arn : data.aws_cloudwatch_log_group.existing[0].arn

  # Region taken from the log group ARN (arn:aws:logs:<region>:<account>:log-group:<name>).
  region = split(":", local.log_group_arn)[3]

  alarms        = var.enable_metric_alarms ? var.log_metric_alarms : {}
  create_topic  = var.enable_metric_alarms && length(var.alarm_actions) == 0
  alarm_targets = local.create_topic ? [aws_sns_topic.alarms[0].arn] : var.alarm_actions
  ok_targets    = var.ok_actions != null ? var.ok_actions : local.alarm_targets
}

################################################################################
# Log group (created, or existing and read-only)
################################################################################

resource "aws_cloudwatch_log_group" "this" {
  count = var.create_log_group ? 1 : 0

  name              = var.log_group_name
  retention_in_days = var.retention_in_days

  tags = merge(local.tags, { Name = var.log_group_name })

  # Always on (Terraform does not allow a variable here). Any plan that would
  # delete or replace the log group, and with it the logs, fails instead.
  lifecycle {
    prevent_destroy = true
  }
}

data "aws_cloudwatch_log_group" "existing" {
  count = var.create_log_group ? 0 : 1

  name = var.log_group_name
}

################################################################################
# Log-pattern metric filters + alarms
################################################################################

resource "aws_cloudwatch_log_metric_filter" "this" {
  for_each = local.alarms

  name           = "${local.name}-${each.key}"
  log_group_name = local.log_group_name
  pattern        = each.value.pattern

  metric_transformation {
    name      = each.key
    namespace = local.namespace
    value     = "1"
  }
}

resource "aws_cloudwatch_metric_alarm" "this" {
  for_each = local.alarms

  alarm_name          = "${local.name}-${each.key}"
  alarm_description   = coalesce(each.value.description, "Log events matching \"${each.value.pattern}\" in ${var.log_group_name}")
  namespace           = local.namespace
  metric_name         = aws_cloudwatch_log_metric_filter.this[each.key].metric_transformation[0].name
  statistic           = "Sum"
  period              = each.value.period
  evaluation_periods  = each.value.evaluation_periods
  threshold           = each.value.threshold
  comparison_operator = each.value.comparison_operator
  treat_missing_data  = each.value.treat_missing_data

  alarm_actions = local.alarm_targets
  ok_actions    = local.ok_targets

  tags = merge(local.tags, { Name = "${local.name}-${each.key}" })
}

################################################################################
# SNS topic (only when enable_metric_alarms = true and no alarm_actions given)
################################################################################

resource "aws_sns_topic" "alarms" {
  count = local.create_topic ? 1 : 0

  name = "${local.name}-alarms"

  tags = merge(local.tags, { Name = "${local.name}-alarms" })

  # Always on. Recreating the topic would change its ARN and force every email
  # subscriber to confirm again.
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_sns_topic_subscription" "email" {
  for_each = local.create_topic ? toset(var.sns_email_subscriptions) : toset([])

  topic_arn = aws_sns_topic.alarms[0].arn
  protocol  = "email"
  endpoint  = each.value
}

################################################################################
# Dashboard (auto-built)
################################################################################

locals {
  alarm_keys = sort(keys(local.alarms))

  metric_widgets = [
    for i, k in local.alarm_keys : {
      type   = "metric"
      x      = (i % 2) * 12
      y      = floor(i / 2) * 6
      width  = 12
      height = 6
      properties = {
        title   = "${k}: \"${local.alarms[k].pattern}\""
        region  = local.region
        view    = "timeSeries"
        stat    = "Sum"
        period  = local.alarms[k].period
        metrics = [[local.namespace, k]]
        annotations = {
          horizontal = [{ label = "Alarm threshold", value = local.alarms[k].threshold }]
        }
      }
    }
  ]

  logs_widget = {
    type   = "log"
    x      = 0
    y      = ceil(length(local.alarm_keys) / 2) * 6
    width  = 24
    height = 8
    properties = {
      title  = "Recent log events: ${var.log_group_name}"
      region = local.region
      view   = "table"
      query  = "SOURCE '${var.log_group_name}' | fields @timestamp, @message | sort @timestamp desc | limit 50"
    }
  }
}

resource "aws_cloudwatch_dashboard" "this" {
  count = var.enable_dashboard ? 1 : 0

  dashboard_name = coalesce(var.dashboard_name, local.name)
  dashboard_body = jsonencode({ widgets = concat(local.metric_widgets, [local.logs_widget]) })
}
