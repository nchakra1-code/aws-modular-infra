# The neelc-tfstate bucket is created once with the AWS CLI (see README.md > Deploy, step 1).
terraform {
  backend "s3" {
    bucket       = "neelc-tfstate"
    key          = "environment/dev/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true # native S3 locking, Terraform >= 1.10
  }
}
