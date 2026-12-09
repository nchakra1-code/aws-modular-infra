# Changelog — `modules/cloudwatch`

All notable changes to this module are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the module uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- `lifecycle { prevent_destroy = true }` (hard-coded, not configurable) on the module-created log group and SNS topic. Any plan that would delete or replace them fails.
- CloudWatch log group, either created by the module (`create_log_group = true`, default) or an existing group read through a data source (`create_log_group = false`) and never modified.
- `retention_in_days` (default 7), validated against the values CloudWatch allows.
- Optional log-pattern alarms (`enable_metric_alarms` + `log_metric_alarms`): a metric filter and an alarm for each pattern, with defaults (threshold 1, period 300s, 1 evaluation period, `>=`, missing data = notBreaching).
- Notifications to caller-supplied SNS ARNs (`alarm_actions` and `ok_actions`), or to a module-created SNS topic with optional email subscriptions.
- Optional auto-built dashboard (`enable_dashboard`): one graph per alarm metric with a threshold line, plus a recent-log-events table.
- `environment` (dev/stage/prod) is used in names and set as the `Environment` tag. `tags` must include a non-empty `Owner`.
