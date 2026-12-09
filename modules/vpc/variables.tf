################################################################################
# VPC
################################################################################

variable "name" {
  description = "Name of the VPC. Used as the Name tag and as a prefix for all child resources."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9][a-zA-Z0-9-]{0,62}$", var.name))
    error_message = "name must be 1-63 characters, start with an alphanumeric character, and contain only letters, digits and hyphens."
  }
}

variable "cidr_block" {
  description = "IPv4 CIDR block for the VPC (e.g. 10.0.0.0/16). AWS allows prefix lengths between /16 and /28."
  type        = string

  validation {
    condition     = can(cidrhost(var.cidr_block, 0))
    error_message = "cidr_block must be a valid IPv4 CIDR block, e.g. 10.0.0.0/16."
  }

  validation {
    condition     = try(tonumber(split("/", var.cidr_block)[1]) >= 16 && tonumber(split("/", var.cidr_block)[1]) <= 28, false)
    error_message = "cidr_block prefix length must be between /16 and /28 (AWS limit)."
  }
}

variable "enable_dns_support" {
  description = "Enable DNS resolution in the VPC. Defaults to the AWS default (true)."
  type        = bool
  default     = true
}

variable "enable_dns_hostnames" {
  description = "Enable DNS hostnames in the VPC. Defaults to the AWS default (false)."
  type        = bool
  default     = false
}

################################################################################
# Subnets (all public)
################################################################################

variable "subnets" {
  description = <<-EOT
    Map of public subnets to create, keyed by a short subnet name (the key is used in resource
    names and keeps Terraform addresses stable). Every subnet gets its own route table with a
    default route (0.0.0.0/0) to the Internet Gateway.

    Attributes:
      cidr_block              - (Required) IPv4 CIDR of the subnet. Must sit inside the VPC CIDR.
      availability_zone       - (Required) AZ name, e.g. "us-east-1a".
      map_public_ip_on_launch - (Optional) Auto-assign a public IPv4 to instances. Default: false.
      tags                    - (Optional) Extra tags for this subnet only.
  EOT
  type = map(object({
    cidr_block              = string
    availability_zone       = string
    map_public_ip_on_launch = optional(bool, false)
    tags                    = optional(map(string), {})
  }))

  validation {
    condition     = length(var.subnets) > 0
    error_message = "At least one subnet must be defined."
  }

  validation {
    condition     = alltrue([for k, s in var.subnets : can(cidrhost(s.cidr_block, 0))])
    error_message = "Every subnet cidr_block must be a valid IPv4 CIDR block."
  }

  validation {
    condition     = alltrue([for k, s in var.subnets : can(regex("^[a-zA-Z0-9][a-zA-Z0-9-]*$", k))])
    error_message = "Subnet keys must contain only letters, digits and hyphens, and start with an alphanumeric character."
  }

  validation {
    condition     = length(distinct([for s in var.subnets : s.cidr_block])) == length(var.subnets)
    error_message = "Subnet cidr_block values must be unique."
  }
}

################################################################################
# Flow logs (CloudWatch Logs only, optional)
################################################################################

variable "enable_flow_log" {
  description = "Create a VPC Flow Log that ships to CloudWatch Logs. When true, flow_log_cloudwatch_log_group_arn and flow_log_iam_role_arn are required."
  type        = bool
  default     = false
}

variable "flow_log_cloudwatch_log_group_arn" {
  description = "ARN of an existing CloudWatch Log Group to deliver flow logs to. Required when enable_flow_log = true."
  type        = string
  default     = null

  validation {
    condition     = var.flow_log_cloudwatch_log_group_arn == null || can(regex("^arn:aws[a-zA-Z-]*:logs:[a-z0-9-]+:[0-9]{12}:log-group:.+", var.flow_log_cloudwatch_log_group_arn))
    error_message = "flow_log_cloudwatch_log_group_arn must be a CloudWatch Logs log group ARN (arn:aws:logs:<region>:<account>:log-group:<name>)."
  }
}

variable "flow_log_iam_role_arn" {
  description = "ARN of an existing IAM role that VPC Flow Logs assumes to write to the log group. Required when enable_flow_log = true. The module does not create IAM resources."
  type        = string
  default     = null

  validation {
    condition     = var.flow_log_iam_role_arn == null || can(regex("^arn:aws[a-zA-Z-]*:iam::[0-9]{12}:role/.+", var.flow_log_iam_role_arn))
    error_message = "flow_log_iam_role_arn must be an IAM role ARN (arn:aws:iam::<account>:role/<name>)."
  }
}

variable "flow_log_traffic_type" {
  description = "Traffic to capture: ACCEPT, REJECT or ALL."
  type        = string
  default     = "ALL"

  validation {
    condition     = contains(["ACCEPT", "REJECT", "ALL"], var.flow_log_traffic_type)
    error_message = "flow_log_traffic_type must be one of ACCEPT, REJECT, ALL."
  }
}

variable "flow_log_max_aggregation_interval" {
  description = "Maximum interval, in seconds, during which a flow is captured and aggregated: 60 or 600."
  type        = number
  default     = 600

  validation {
    condition     = contains([60, 600], var.flow_log_max_aggregation_interval)
    error_message = "flow_log_max_aggregation_interval must be 60 or 600."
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
