output "bucket_id" {
  description = "Name (ID) of the bucket, including the random suffix."
  value       = aws_s3_bucket.this.id
}

output "bucket_arn" {
  description = "ARN of the bucket."
  value       = aws_s3_bucket.this.arn
}

output "bucket_regional_domain_name" {
  description = "Regional REST domain name of the bucket. Pass this to the CloudFront module as s3_bucket_domain_name."
  value       = aws_s3_bucket.this.bucket_regional_domain_name
}

output "bucket_domain_name" {
  description = "Global domain name of the bucket (<bucket>.s3.amazonaws.com)."
  value       = aws_s3_bucket.this.bucket_domain_name
}

output "bucket_region" {
  description = "Region the bucket was created in."
  value       = aws_s3_bucket.this.region
}

output "encryption_algorithm" {
  description = "Server-side encryption in use: AES256 (SSE-S3) or aws:kms (SSE-KMS)."
  value       = local.use_kms ? "aws:kms" : "AES256"
}
