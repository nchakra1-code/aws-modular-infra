data "aws_region" "current" {}

locals {
  use_kms = var.kms_key_arn != null
}

################################################################################
# Bucket
################################################################################

resource "aws_s3_bucket" "this" {
  # AWS appends a unique suffix to the prefix.
  bucket_prefix = "${var.name}-"

  tags = merge(var.tags, { Name = var.name })

  lifecycle {
    precondition {
      condition     = data.aws_region.current.name == var.region
      error_message = "var.region does not match the AWS provider region. Configure the provider for var.region, or pass the provider's region."
    }
  }
}

################################################################################
# Security baseline (always enforced)
################################################################################

resource "aws_s3_bucket_public_access_block" "this" {
  bucket = aws_s3_bucket.this.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

################################################################################
# Encryption (always on: SSE-S3 by default, SSE-KMS if a key is given)
################################################################################

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = local.use_kms ? "aws:kms" : "AES256"
      kms_master_key_id = local.use_kms ? var.kms_key_arn : null
    }
    bucket_key_enabled = local.use_kms ? true : null
  }
}

################################################################################
# Lifecycle (fixed defaults, no inputs)
################################################################################

resource "aws_s3_bucket_lifecycle_configuration" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    id     = "abort-incomplete-multipart-uploads"
    status = "Enabled"

    filter {}

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

################################################################################
# Bucket policy (optional; JSON supplied by the caller)
################################################################################

resource "aws_s3_bucket_policy" "this" {
  count = var.attach_policy ? 1 : 0

  bucket = aws_s3_bucket.this.id
  policy = var.policy

  # Apply after Block Public Access so a public policy is rejected cleanly.
  depends_on = [aws_s3_bucket_public_access_block.this]

  lifecycle {
    precondition {
      condition     = var.policy != null
      error_message = "policy must be set when attach_policy = true."
    }
  }
}
