output "distribution_id" {
  description = "ID of the CloudFront distribution (use it for cache invalidations)."
  value       = aws_cloudfront_distribution.this.id
}

output "distribution_arn" {
  description = "ARN of the CloudFront distribution."
  value       = aws_cloudfront_distribution.this.arn
}

output "distribution_domain_name" {
  description = "CloudFront domain name, e.g. d111111abcdef8.cloudfront.net."
  value       = aws_cloudfront_distribution.this.domain_name
}

output "distribution_hosted_zone_id" {
  description = "Route 53 hosted zone ID of CloudFront, for alias records."
  value       = aws_cloudfront_distribution.this.hosted_zone_id
}

output "origin_access_control_id" {
  description = "ID of the Origin Access Control for the S3 origin."
  value       = aws_cloudfront_origin_access_control.this.id
}

output "lambda_origin_access_control_id" {
  description = "ID of the Origin Access Control for the Lambda origin, or null when lambda_origin is null."
  value       = try(aws_cloudfront_origin_access_control.lambda[0].id, null)
}
