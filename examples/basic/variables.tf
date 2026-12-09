variable "region" {
  description = "AWS region to deploy the example into."
  type        = string
  default     = "us-east-1"
}

variable "flow_log_cloudwatch_log_group_arn" {
  description = "Optional CloudWatch Log Group ARN. Leave null to skip flow logs."
  type        = string
  default     = null
}

variable "flow_log_iam_role_arn" {
  description = "Optional IAM role ARN for flow log delivery. Required if the log group ARN is set."
  type        = string
  default     = null
}
