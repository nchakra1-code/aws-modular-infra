# AWS CloudWatch Module

A reusable Terraform module that gives any workload a **log group**, optional **log-pattern alarms** with notifications, and an optional **dashboard**. Any module or team can plug it in: pass it a log group name, and wire `log_group_name` / `log_group_arn` into your service (Lambda, ECS, EC2 agent, VPC flow logs, …).

## What it creates

```
                ┌──────────────── log group ────────────────┐
 your service ─►│ created by the module (create_log_group)  │
                │   or an existing one (read-only)          │
                └───────┬───────────────────────────────────┘
                        │ metric filter per pattern ("ERROR", …)
                        ▼
                CloudWatch metric (<name_prefix>/<environment>)
                        │
                        ▼
                alarm per pattern ──► SNS (your ARNs, or a module-created topic + emails)
                        │
                        ▼
                dashboard: one graph per alarm metric + recent log events
```

| Resource | When |
|---|---|
| `aws_cloudwatch_log_group` | `create_log_group = true` (default) |
| `data.aws_cloudwatch_log_group` | `create_log_group = false`: reads the existing group, never changes it |
| `aws_cloudwatch_log_metric_filter` + `aws_cloudwatch_metric_alarm` | One each per `log_metric_alarms` entry, when `enable_metric_alarms = true` |
| `aws_sns_topic` (+ `aws_sns_topic_subscription` per email) | Alarms are on **and** `alarm_actions` is empty |
| `aws_cloudwatch_dashboard` | `enable_dashboard = true` |

## Existing log groups: why there's a flag

Terraform can't safely "create the group only if it doesn't exist". If the module looked the name up and created the group only when it was missing, the **next** apply would find the group the module itself had created, stop managing it, and **delete it along with its logs**. So you say which case applies:

| Situation | Setting | What the module does |
|---|---|---|
| New log group | `create_log_group = true` (default) | Creates it with `retention_in_days` and tags; deletes it on `destroy` |
| Group already exists (made by a service, another stack, or the console) | `create_log_group = false` | Reads it only. Retention, tags and lifecycle stay with whoever owns it. Fails at plan time if the group doesn't exist |
| Existing group you want Terraform to take over | `create_log_group = true` + a one-time [`import` block](https://developer.hashicorp.com/terraform/language/import) for `module.<name>.aws_cloudwatch_log_group.this[0]` | Manages it from then on |

## Deletion protection (always on)

The module-created **log group** and **SNS topic** have `lifecycle { prevent_destroy = true }`. This is hard-coded on purpose: Terraform doesn't allow a variable in `prevent_destroy`.

Any plan that would **delete or replace** either resource fails with `Instance cannot be destroyed`. That includes:

| Action | Affects |
|---|---|
| `terraform destroy` on a stack that uses the module | Log group, SNS topic |
| Removing the module block | Log group, SNS topic |
| Changing `log_group_name` (forces replacement) | Log group |
| Switching `create_log_group` from `true` to `false` | Log group |
| Changing `name_prefix` or `environment` (renames the topic) | SNS topic |
| Setting `alarm_actions`, or turning `enable_metric_alarms` off, while the module-created topic exists | SNS topic |

Alarms, metric filters, email subscriptions and the dashboard are **not** protected; they can be recreated from code.

**If you really need to delete a protected resource**, Terraform has no switch for it. Choose one:
1. Remove it from state so Terraform stops managing it, then delete it in AWS yourself:
   ```bash
   terraform state rm 'module.<name>.aws_cloudwatch_log_group.this[0]'
   terraform state rm 'module.<name>.aws_sns_topic.alarms[0]'
   aws logs delete-log-group --log-group-name <name>      # optional
   aws sns delete-topic --topic-arn <arn>                 # optional
   ```
2. Or temporarily point the module `source` at a copy with `prevent_destroy = false`.

Existing log groups used with `create_log_group = false` are never deleted by this module, so the protection doesn't apply to them.

## Requirements

| Name | Version |
|---|---|
| terraform | >= 1.5.0 |
| aws provider | >= 5.0 |

The module does **not** configure a provider; resources go in the caller's provider region.

## Usage

### Log group only

```hcl
module "app_logs" {
  source = "git::<org-git-host>/<repo>.git//modules/cloudwatch?ref=<version-tag>"

  name_prefix    = "payments"
  environment    = "dev"
  log_group_name = "/app/payments/dev"
  # retention_in_days = 7   # default

  tags = { Owner = "payments-team" }
}
```

### Alarms emailed through a module-created SNS topic, plus a dashboard

```hcl
module "app_monitoring" {
  source = "git::<org-git-host>/<repo>.git//modules/cloudwatch?ref=<version-tag>"

  name_prefix       = "payments"
  environment       = "prod"
  log_group_name    = "/app/payments/prod"
  retention_in_days = 30

  enable_metric_alarms = true
  log_metric_alarms = {
    errors = {
      pattern = "ERROR"                       # 1+ match in 5 minutes -> alarm
    }
    timeouts = {
      pattern            = "?Timeout ?timed"
      threshold          = 10
      period             = 60
      evaluation_periods = 3
      description        = "10+ timeouts per minute for 3 minutes"
    }
  }
  sns_email_subscriptions = ["payments-oncall@example.com"]

  enable_dashboard = true                      # name defaults to payments-prod

  tags = { Owner = "payments-team" }
}
```

### Existing log group, with alarms sent to an existing SNS topic

```hcl
module "lambda_monitoring" {
  source = "git::<org-git-host>/<repo>.git//modules/cloudwatch?ref=<version-tag>"

  name_prefix      = "orders-fn"
  environment      = "stage"
  log_group_name   = "/aws/lambda/orders-fn"  # created by Lambda
  create_log_group = false

  enable_metric_alarms = true
  log_metric_alarms    = { errors = { pattern = "ERROR" } }
  alarm_actions        = ["arn:aws:sns:us-east-1:111122223333:ops-alerts"]

  tags = { Owner = "orders-team" }
}
```

### Plugging into another module

Pass the log group to whatever writes logs:

```hcl
resource "aws_lambda_function" "fn" {
  # ...
  logging_config {
    log_format = "Text"
    log_group  = module.app_logs.log_group_name
  }
}
```

## Guidance for consuming teams

- **Names.** Alarms, metric filters and the SNS topic are named `<name_prefix>-<environment>-<key>` (the topic is `<name_prefix>-<environment>-alarms`). Map keys are part of the Terraform resource address, so renaming a key recreates that alarm.
- **Metrics.** Each pattern publishes a count (value `1` per matching log event) to the namespace `<name_prefix>/<environment>`, with the metric named after the map key. Override the namespace with `metric_namespace`.
- **Filter pattern syntax.** `"ERROR"` matches a term, `"?ERROR ?WARN"` matches either term, and `"{ $.level = \"error\" }"` matches JSON logs. See the [CloudWatch Logs pattern syntax](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/FilterAndPatternSyntax.html).
- **Notifications.**
  - With `alarm_actions` set, the module uses your SNS ARNs and creates no topic.
  - With `alarm_actions` empty, the module creates a topic. Every address in `sns_email_subscriptions` gets a confirmation email and receives nothing until it's confirmed.
  - OK (recovery) notifications go to the same targets unless you set `ok_actions` (use `[]` to turn them off).
- **Retention** applies only to module-created groups. `0` means logs never expire, which grows cost without limit.
- **`environment`** must be `dev`, `stage` or `prod` and becomes the `Environment` tag automatically. `tags` must include `Owner`. Dashboards and metric filters don't support tags in AWS.
- **SNS encryption.** The module-created topic is not KMS-encrypted. CloudWatch alarms can't publish to a topic encrypted with the AWS-managed `aws/sns` key, so encryption would need a customer-managed key, which this module doesn't take.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|---|---|---|---|:-:|
| `name_prefix` | Prefix for resource names. 1–63 chars. | `string` | n/a | yes |
| `environment` | `dev`, `stage` or `prod`. Used in names and as the `Environment` tag. | `string` | n/a | yes |
| `log_group_name` | Log group name. | `string` | n/a | yes |
| `tags` | Tags; must include non-empty `Owner`. | `map(string)` | n/a | yes |
| `create_log_group` | `true` = create and manage the group; `false` = read an existing group. | `bool` | `true` | no |
| `retention_in_days` | Retention for a created group (CloudWatch-allowed values; `0` = never expire). | `number` | `7` | no |
| `enable_metric_alarms` | Create a metric filter and alarm per `log_metric_alarms` entry. | `bool` | `false` | no |
| `log_metric_alarms` | Map of `{ pattern, threshold?, period?, evaluation_periods?, comparison_operator?, treat_missing_data?, description? }`. | `map(object)` | `{}` | no |
| `metric_namespace` | Namespace for pattern metrics. | `string` | `"<name_prefix>/<environment>"` | no |
| `alarm_actions` | SNS ARNs for alarms. Empty = module creates a topic. | `list(string)` | `[]` | no |
| `ok_actions` | SNS ARNs for OK state. `null` = same as alarm targets. | `list(string)` | `null` | no |
| `sns_email_subscriptions` | Emails subscribed to the module-created topic. | `list(string)` | `[]` | no |
| `enable_dashboard` | Create the auto-built dashboard. | `bool` | `false` | no |
| `dashboard_name` | Dashboard name. | `string` | `"<name_prefix>-<environment>"` | no |

## Outputs

| Name | Description |
|---|---|
| `log_group_name` | Log group name (created or existing). |
| `log_group_arn` | Log group ARN (created or existing). |
| `log_group_created` | `true` if the module manages the group. |
| `metric_namespace` | Namespace of the pattern metrics. |
| `metric_filter_names` | Map of key => metric filter name. |
| `alarm_arns` | Map of key => alarm ARN. |
| `sns_topic_arn` | Module-created topic ARN, or `null`. |
| `dashboard_name` | Dashboard name, or `null`. |
| `dashboard_arn` | Dashboard ARN, or `null`. |
<!-- END_TF_DOCS -->

## Changelog

See [CHANGELOG.md](CHANGELOG.md).
