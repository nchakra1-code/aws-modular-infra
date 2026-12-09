output "function_name" {
  description = "Lambda function name."
  value       = aws_lambda_function.this.function_name
}

output "function_arn" {
  description = "Lambda function ARN."
  value       = aws_lambda_function.this.arn
}

output "invoke_arn" {
  description = "ARN used to invoke the function from API Gateway."
  value       = aws_lambda_function.this.invoke_arn
}

output "role_name" {
  description = "Execution role name."
  value       = aws_iam_role.this.name
}

output "role_arn" {
  description = "Execution role ARN."
  value       = aws_iam_role.this.arn
}

output "function_url" {
  description = "Function URL (https://<id>.lambda-url.<region>.on.aws/), or null when create_function_url = false. Rejects unsigned requests; call it through CloudFront."
  value       = try(aws_lambda_function_url.this[0].function_url, null)
}

output "function_url_domain" {
  description = "Host name of the function URL, for the cloudfront module's lambda_origin, or null."
  value       = try(trimsuffix(trimprefix(aws_lambda_function_url.this[0].function_url, "https://"), "/"), null)
}

output "log_group_name" {
  description = "Log group the function writes to, or null when use_cloudwatch = false."
  value       = local.log_group_name
}
