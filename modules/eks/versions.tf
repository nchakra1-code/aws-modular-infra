terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source = "hashicorp/aws"
      # 6.0 adds the per-resource `region` argument, used to pin every
      # regional resource to var.region.
      version = ">= 6.0"
    }
  }
}
