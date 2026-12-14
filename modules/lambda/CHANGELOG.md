# Changelog — `modules/lambda`

All notable changes to this module are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the module uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- Optional function URL for CloudFront (`create_function_url`, `cloudfront_distribution_arn`): `AWS_IAM` auth, plus `lambda:InvokeFunctionUrl` and `lambda:InvokeFunction` (`invoked_via_function_url`) permissions for `cloudfront.amazonaws.com`, limited to that one distribution.
- Outputs `function_url` and `function_url_domain`.
- Python Lambda function (default runtime `python3.13`, `x86_64`, 128 MB, 3 s), packaged by zipping `source_dir` with the `hashicorp/archive` provider.
- Execution IAM role `<function_name>-exec` that trusts `lambda.amazonaws.com`.
- `use_cloudwatch` switch. When `true`, the function logs to `log_group_arn` (from the cloudwatch module) through `logging_config`, and the role may write only to that group. When `false` (default), the role has no permissions and the function writes no logs.
- Optional `environment_variables` and `description`.
- `tags` must include `Owner` and `Environment` (dev/stage/prod).

### Changed
- The zip is built with `output_file_mode = "0666"`, so `source_code_hash` is the same on every OS (local Mac and CI runners no longer show a spurious code update).
- **Requires AWS provider >= 6.28** (was >= 5.0), for `invoked_via_function_url`.
