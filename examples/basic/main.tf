terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

provider "aws" {
  region = var.region
}

module "vpc" {
  source = "../../modules/vpc"

  name       = "example-vpc"
  cidr_block = "10.10.0.0/16"

  subnets = {
    web-a = {
      cidr_block              = "10.10.1.0/24"
      availability_zone       = "${var.region}a"
      map_public_ip_on_launch = true
    }
    web-b = {
      cidr_block              = "10.10.2.0/24"
      availability_zone       = "${var.region}b"
      map_public_ip_on_launch = true
    }
    lb-a = {
      cidr_block        = "10.10.10.0/24"
      availability_zone = "${var.region}a"
      tags              = { Purpose = "load-balancer" }
    }
  }

  # Flow logs are optional. Set enable_flow_log = true and supply both ARNs to turn them on.
  enable_flow_log                   = var.flow_log_cloudwatch_log_group_arn != null
  flow_log_cloudwatch_log_group_arn = var.flow_log_cloudwatch_log_group_arn
  flow_log_iam_role_arn             = var.flow_log_iam_role_arn

  tags = {
    Owner       = "platform-team"
    Environment = "dev"
  }
}
