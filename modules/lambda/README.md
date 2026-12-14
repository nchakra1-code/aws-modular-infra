# AWS Lambda Module (Python)

A reusable Terraform module for a **Python Lambda function** with its own **execution IAM role**. The module zips a source directory you point it at. Logging is switched on by the root module with `use_cloudwatch`: when it's `true`, the function writes to a log group created by the [`cloudwatch` module](../cloudwatch/README.md); when it's `false`, the function writes no logs.

## What it creates

```
 root module
 ├── module "<name>_logs"  (modules/cloudwatch)  ── only when use_cloudwatch = true
 │       └── log group ◄──────────────────────────┐ log_group_arn
 └── module "<name>"       (modules/lambda)       │
         ├── zip of source_dir  (archive provider) │
         ├── IAM role <function_name>-exec          │
         │     └── inline policy: CreateLogStream + PutLogEvents on that group only
         └── Lambda function ── logging_config ────┘
```

| Resource | When |
|---|---|
| `data.archive_file` (zip of `source_dir`) | Always |
| `aws_iam_role` `<function_name>-exec` (trusts `lambda.amazonaws.com`) | Always |
| `aws_iam_role_policy` `cloudwatch-logs` | `use_cloudwatch = true` |
| `aws_lambda_function` | Always |

## Logging: the `use_cloudwatch` switch

| `use_cloudwatch` | Log group | Role permissions | Result |
|---|---|---|---|
| `true` | The one passed in `log_group_arn` (from the cloudwatch module), set through `logging_config` | `logs:CreateLogStream` and `logs:PutLogEvents` on that group only | Logs go to your managed group with your retention, alarms and dashboard |
| `false` (default) | None | **None**: the role has no permissions at all | The function writes **no logs**. Lambda can't even create its default `/aws/lambda/<name>` group |

The root module decides and wires both modules. The Lambda module never calls the cloudwatch module itself.

> **Turning logging off later.** The cloudwatch module protects its log group with `prevent_destroy`. If the root module creates that group with `count = var.use_cloudwatch ? 1 : 0`, switching `true` → `false` makes the plan fail with `Instance cannot be destroyed`. See [Deletion protection](../cloudwatch/README.md#deletion-protection-always-on) for how to handle it.

## Function URL behind CloudFront (`create_function_url`)

With `create_function_url = true` the module also creates:

| Resource | Purpose |
|---|---|
| `aws_lambda_function_url` | `authorization_type = "AWS_IAM"`: unsigned requests are rejected, so the URL can't be called directly |
| `aws_lambda_permission` `AllowCloudFrontInvokeFunctionUrl` | `lambda:InvokeFunctionUrl` for `cloudfront.amazonaws.com`, only from `cloudfront_distribution_arn` |
| `aws_lambda_permission` `AllowCloudFrontInvokeFunctionViaUrl` | `lambda:InvokeFunction` with `invoked_via_function_url = true`, same distribution. AWS requires both permissions |

Pass `function_url_domain` to the [cloudfront module](../cloudfront/README.md)'s `lambda_origin`. CloudFront signs every request with its Origin Access Control:

```hcl
module "api_fn" {
  source = "git::<org-git-host>/<repo>.git//modules/lambda?ref=<version-tag>"
  # ...
  create_function_url         = true
  cloudfront_distribution_arn = module.cdn.distribution_arn
}

module "cdn" {
  source = "git::<org-git-host>/<repo>.git//modules/cloudfront?ref=<version-tag>"
  # ...
  lambda_origin = { function_url_domain = module.api_fn.function_url_domain }   # /api/* by default
}
```

There's no cycle: the function URL doesn't depend on CloudFront; only the two permissions do. Don't add `depends_on` between these modules.

## Requirements

| Name | Version |
|---|---|
| terraform | >= 1.5.0 |
| aws provider | >= 6.28 (for `invoked_via_function_url`) |
| archive provider | >= 2.4 |

The module does **not** configure providers; the function goes in the caller's provider region. The `archive` provider needs no configuration; `terraform init` downloads it.

## Usage

### From a root module, with a switch for CloudWatch

```hcl
variable "use_cloudwatch" {
  type    = bool
  default = true
}

module "orders_logs" {
  source = "git::<org-git-host>/<repo>.git//modules/cloudwatch?ref=<version-tag>"
  count  = var.use_cloudwatch ? 1 : 0

  name_prefix       = "orders-fn"
  environment       = "dev"
  log_group_name    = "/aws/lambda/orders-fn"
  retention_in_days = 7

  tags = { Owner = "orders-team" }
}

module "orders_fn" {
  source = "git::<org-git-host>/<repo>.git//modules/lambda?ref=<version-tag>"

  function_name = "orders-fn"
  source_dir    = "${path.root}/src/orders-fn"   # contains handler.py
  handler       = "handler.lambda_handler"
  # runtime = "python3.13", architecture = "x86_64", memory_size = 128, timeout = 3   (defaults)

  environment_variables = { LOG_LEVEL = "INFO" }

  use_cloudwatch = var.use_cloudwatch
  log_group_arn  = var.use_cloudwatch ? module.orders_logs[0].log_group_arn : null

  tags = { Owner = "orders-team", Environment = "dev" }
}
```

`src/orders-fn/handler.py`:

```python
import json
import logging

logger = logging.getLogger()
logger.setLevel("INFO")


def lambda_handler(event, context):
    logger.info("event: %s", json.dumps(event))
    return {"statusCode": 200, "body": "ok"}
```

### Without logging

```hcl
module "batch_fn" {
  source = "git::<org-git-host>/<repo>.git//modules/lambda?ref=<version-tag>"

  function_name = "batch-fn"
  source_dir    = "${path.root}/src/batch-fn"

  tags = { Owner = "data-team", Environment = "stage" }
}
```

## Guidance for consuming teams

- **Packaging.** The module zips everything in `source_dir` into `<root>/.build/<function_name>.zip` at plan time. Code changes change the hash, which redeploys the function. File permissions are fixed (`0666`) so the hash is the same on every machine. Keep `.build/` out of version control. With a saved plan (`plan -out` in one CI job, `apply` in another), copy `.build/` along with the plan file: `apply` reads the zip from disk.
- **Dependencies.** Only the files in `source_dir` are deployed. Install third-party packages into that directory first (for example `pip install -r requirements.txt -t src/my-fn`). `boto3` is already in the Lambda runtime. Packages with compiled code must match `architecture`.
- **Handler.** `handler` is `<file without .py>.<function>`. The default `lambda_function.lambda_handler` matches the AWS console template.
- **Permissions.** The role can do nothing except write logs (when `use_cloudwatch = true`). The module has no input for extra permissions, so a function that calls other AWS services (S3, DynamoDB, …) needs a module change first.
- **HTTP access.** Only through CloudFront (`create_function_url`); there's no public, unauthenticated URL.
- **No VPC.** Functions run outside your VPC and reach the internet and AWS APIs directly.
- **Log group name.** Any name works because the function uses `logging_config`. `/aws/lambda/<function_name>` keeps it easy to find in the console.
- **Secrets.** `environment_variables` are stored in plain text in Terraform state and visible in the console. Use Secrets Manager or SSM Parameter Store for secrets (this also needs extra permissions; see above).
- **Tags.** `tags` must include `Owner` and `Environment` (`dev`, `stage` or `prod`).

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|---|---|---|---|:-:|
| `function_name` | Function name (1–59 chars; the role is `<function_name>-exec`). | `string` | n/a | yes |
| `source_dir` | Directory with the Python code; the module zips it. | `string` | n/a | yes |
| `tags` | Tags; must include `Owner` and `Environment` (dev/stage/prod). | `map(string)` | n/a | yes |
| `description` | Function description. | `string` | `null` | no |
| `handler` | Entry point `<file>.<function>`. | `string` | `"lambda_function.lambda_handler"` | no |
| `runtime` | Python runtime. | `string` | `"python3.13"` | no |
| `architecture` | `x86_64` or `arm64`. | `string` | `"x86_64"` | no |
| `memory_size` | Memory in MB (128–10240). | `number` | `128` | no |
| `timeout` | Timeout in seconds (1–900). | `number` | `3` | no |
| `environment_variables` | Environment variables (not for secrets). | `map(string)` | `{}` | no |
| `use_cloudwatch` | `true` = log to `log_group_arn`; `false` = no logging. | `bool` | `false` | no |
| `log_group_arn` | Log group ARN from the cloudwatch module. Required when `use_cloudwatch = true`. | `string` | `null` | no |
| `create_function_url` | Create an `AWS_IAM` function URL callable only by `cloudfront_distribution_arn`. | `bool` | `false` | no |
| `cloudfront_distribution_arn` | Distribution allowed to call the URL. Required when `create_function_url = true`. | `string` | `null` | no |

## Outputs

| Name | Description |
|---|---|
| `function_name` | Function name. |
| `function_arn` | Function ARN. |
| `invoke_arn` | ARN used by API Gateway to invoke the function. |
| `role_name` | Execution role name. |
| `role_arn` | Execution role ARN. |
| `function_url` | Function URL, or `null`. |
| `function_url_domain` | Function URL host name (for `lambda_origin`), or `null`. |
| `log_group_name` | Log group the function writes to, or `null`. |
<!-- END_TF_DOCS -->

## Changelog

See [CHANGELOG.md](CHANGELOG.md).
