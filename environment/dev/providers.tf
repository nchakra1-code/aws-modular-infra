provider "aws" {
  region = local.region
}

# CloudFront only accepts ACM certificates from us-east-1. Passed to module.acm
# explicitly so the certificate stays in us-east-1 even if local.region changes.
provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"
}
