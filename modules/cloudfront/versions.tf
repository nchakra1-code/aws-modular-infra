terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source = "hashicorp/aws"
      # 5.50 accepts origin_access_control_origin_type = "lambda".
      version = ">= 5.50"
    }
  }
}
