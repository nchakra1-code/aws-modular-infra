################################################################################
# Function
################################################################################

variable "function_name" {
  description = "Lambda function name. The execution role is named \"<function_name>-exec\"."
  type        = string

  validation {
    # 59 chars so that "<function_name>-exec" fits the 64-char IAM role name limit.
    condition     = can(regex("^[a-zA-Z0-9_-]{1,59}$", var.function_name))
    error_message = "function_name must be 1-59 characters of letters, digits, hyphens and underscores."
  }
}

variable "description" {
  description = "Description of the function."
  type        = string
  default     = null
}

variable "source_dir" {
  description = "Path to the directory holding the Python code, e.g. \"$${path.root}/src/my-fn\". The module zips it."
  type        = string
}

variable "handler" {
  description = "Entry point as <file>.<function>, e.g. handler.lambda_handler for def lambda_handler in handler.py."
  type        = string
  default     = "lambda_function.lambda_handler"

  validation {
    condition     = can(regex("^[A-Za-z0-9_./-]+\\.[A-Za-z_][A-Za-z0-9_]*$", var.handler))
    error_message = "handler must look like <module>.<function>, e.g. handler.lambda_handler."
  }
}

variable "runtime" {
  description = "Python runtime."
  type        = string
  default     = "python3.13"

  validation {
    condition     = can(regex("^python3\\.[0-9]+$", var.runtime))
    error_message = "runtime must be a Python runtime, e.g. python3.13."
  }
}

variable "architecture" {
  description = "Instruction set: x86_64 or arm64."
  type        = string
  default     = "x86_64"

  validation {
    condition     = contains(["x86_64", "arm64"], var.architecture)
    error_message = "architecture must be x86_64 or arm64."
  }
}

variable "memory_size" {
  description = "Memory in MB (128-10240)."
  type        = number
  default     = 128

  validation {
    condition     = var.memory_size >= 128 && var.memory_size <= 10240
    error_message = "memory_size must be between 128 and 10240 MB."
  }
}

variable "timeout" {
  description = "Timeout in seconds (1-900)."
  type        = number
  default     = 3

  validation {
    condition     = var.timeout >= 1 && var.timeout <= 900
    error_message = "timeout must be between 1 and 900 seconds."
  }
}

variable "environment_variables" {
  description = "Environment variables for the function. Don't put secrets here; they are visible in the console and in Terraform state."
  type        = map(string)
  default     = {}
}

################################################################################
# Logging (CloudWatch module)
################################################################################

variable "use_cloudwatch" {
  description = <<-EOT
    true  = send logs to the log group from the cloudwatch module (log_group_arn required);
            the role may write only to that group.
    false = no logging: the role has no CloudWatch Logs permissions.
  EOT
  type        = bool
  default     = false
}

variable "log_group_arn" {
  description = "ARN of the log group to write to, normally module.<cloudwatch>.log_group_arn. Required when use_cloudwatch = true."
  type        = string
  default     = null

  validation {
    condition     = var.log_group_arn == null || can(regex("^arn:aws[a-zA-Z-]*:logs:[a-z0-9-]+:[0-9]{12}:log-group:[^:*]+$", var.log_group_arn))
    error_message = "log_group_arn must be a log group ARN without a trailing :*, e.g. arn:aws:logs:us-east-1:111122223333:log-group:/aws/lambda/my-fn."
  }
}

################################################################################
# Function URL behind CloudFront (optional)
################################################################################

variable "create_function_url" {
  description = <<-EOT
    true = create a function URL with AWS_IAM auth and allow only the CloudFront
    distribution in cloudfront_distribution_arn to call it (CloudFront Origin Access
    Control). The URL can't be called directly. Pass function_url_domain to the
    cloudfront module's lambda_origin.
  EOT
  type        = bool
  default     = false
}

variable "cloudfront_distribution_arn" {
  description = "ARN of the CloudFront distribution allowed to call the function URL (module.<cloudfront>.distribution_arn). Required when create_function_url = true."
  type        = string
  default     = null

  validation {
    condition     = var.cloudfront_distribution_arn == null || can(regex("^arn:aws[a-zA-Z-]*:cloudfront::[0-9]{12}:distribution/[A-Z0-9]+$", var.cloudfront_distribution_arn))
    error_message = "cloudfront_distribution_arn must be a CloudFront distribution ARN, e.g. arn:aws:cloudfront::111122223333:distribution/E1ABCDEF2GHIJK."
  }
}

################################################################################
# Tagging
################################################################################

variable "tags" {
  description = <<-EOT
    Tags applied to every resource the module creates. Must include:
      Owner       - non-empty owner (person or team handle)
      Environment - one of: dev, stage, prod
  EOT
  type        = map(string)

  validation {
    condition     = try(length(trimspace(var.tags["Owner"])) > 0, false)
    error_message = "tags must include a non-empty \"Owner\" tag."
  }

  validation {
    condition     = try(contains(["dev", "stage", "prod"], var.tags["Environment"]), false)
    error_message = "tags must include an \"Environment\" tag with one of: dev, stage, prod."
  }
}
