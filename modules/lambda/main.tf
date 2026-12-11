locals {
  role_name = "${var.function_name}-exec"

  # Log group name taken from its ARN (arn:<partition>:logs:<region>:<account>:log-group:<name>).
  log_group_name = var.use_cloudwatch && var.log_group_arn != null ? split(":log-group:", var.log_group_arn)[1] : null
}

################################################################################
# Package: zip the caller's source directory
################################################################################

data "archive_file" "this" {
  type        = "zip"
  source_dir  = var.source_dir
  output_path = "${path.root}/.build/${var.function_name}.zip"

  # Fixed file mode so the zip (and source_code_hash) is identical on macOS,
  # Linux CI runners and Windows. Otherwise each machine shows a code update.
  output_file_mode = "0666"
}

################################################################################
# Execution role
################################################################################

data "aws_iam_policy_document" "assume" {
  statement {
    sid     = "LambdaAssumeRole"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "this" {
  name               = local.role_name
  description        = "Execution role for Lambda function ${var.function_name}"
  assume_role_policy = data.aws_iam_policy_document.assume.json

  tags = merge(var.tags, { Name = local.role_name })
}

# Log permissions exist only when use_cloudwatch = true, and only for the one
# log group passed in. With use_cloudwatch = false the role has no permissions
# at all, so the function writes no logs.
data "aws_iam_policy_document" "logs" {
  count = var.use_cloudwatch ? 1 : 0

  statement {
    sid       = "WriteToLogGroup"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${var.log_group_arn}:log-stream:*"]
  }
}

resource "aws_iam_role_policy" "logs" {
  count = var.use_cloudwatch ? 1 : 0

  name   = "cloudwatch-logs"
  role   = aws_iam_role.this.id
  policy = data.aws_iam_policy_document.logs[0].json
}

################################################################################
# Function
################################################################################

resource "aws_lambda_function" "this" {
  function_name = var.function_name
  description   = var.description
  role          = aws_iam_role.this.arn

  runtime       = var.runtime
  handler       = var.handler
  architectures = [var.architecture]
  memory_size   = var.memory_size
  timeout       = var.timeout

  filename         = data.archive_file.this.output_path
  source_code_hash = data.archive_file.this.output_base64sha256

  dynamic "environment" {
    for_each = length(var.environment_variables) > 0 ? [1] : []
    content {
      variables = var.environment_variables
    }
  }

  # Send logs to the caller's log group (from the cloudwatch module) instead of
  # the default /aws/lambda/<function_name>.
  dynamic "logging_config" {
    for_each = var.use_cloudwatch ? [1] : []
    content {
      log_format = "Text"
      log_group  = local.log_group_name
    }
  }

  tags = merge(var.tags, { Name = var.function_name })

  # The log policy must exist before the first invocation, or early logs are lost.
  depends_on = [aws_iam_role_policy.logs]

  lifecycle {
    precondition {
      condition     = !var.use_cloudwatch || var.log_group_arn != null
      error_message = "log_group_arn is required when use_cloudwatch = true (pass module.<cloudwatch>.log_group_arn)."
    }
  }
}

################################################################################
# Function URL, reachable only through CloudFront (OAC signs every request)
################################################################################

resource "aws_lambda_function_url" "this" {
  count = var.create_function_url ? 1 : 0

  function_name = aws_lambda_function.this.function_name

  # AWS_IAM: unsigned requests are rejected, so the URL can't be called directly.
  # CloudFront's Origin Access Control signs requests with SigV4.
  authorization_type = "AWS_IAM"
}

# CloudFront needs both permissions to call a function URL with OAC, each
# limited to the one distribution in cloudfront_distribution_arn.
resource "aws_lambda_permission" "cloudfront_url" {
  count = var.create_function_url ? 1 : 0

  statement_id           = "AllowCloudFrontInvokeFunctionUrl"
  action                 = "lambda:InvokeFunctionUrl"
  function_name          = aws_lambda_function.this.function_name
  principal              = "cloudfront.amazonaws.com"
  source_arn             = var.cloudfront_distribution_arn
  function_url_auth_type = "AWS_IAM"

  lifecycle {
    precondition {
      condition     = var.cloudfront_distribution_arn != null
      error_message = "cloudfront_distribution_arn is required when create_function_url = true (pass module.<cloudfront>.distribution_arn)."
    }
  }
}

resource "aws_lambda_permission" "cloudfront_invoke" {
  count = var.create_function_url ? 1 : 0

  statement_id             = "AllowCloudFrontInvokeFunctionViaUrl"
  action                   = "lambda:InvokeFunction"
  function_name            = aws_lambda_function.this.function_name
  principal                = "cloudfront.amazonaws.com"
  source_arn               = var.cloudfront_distribution_arn
  invoked_via_function_url = true
}
