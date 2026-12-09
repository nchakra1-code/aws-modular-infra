# Changelog — `modules/cloudfront`

All notable changes to this module are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the module uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- Optional `lambda_origin = { function_url_domain, path_pattern = "/api/*", allowed_methods = ["GET","HEAD"] }`: a second origin for a Lambda function URL, signed by its own Origin Access Control (type `lambda`), with an ordered behaviour that uses the managed CachingDisabled and AllViewerExceptHostHeader policies.
- Output `lambda_origin_access_control_id`.

### Changed
- **Requires AWS provider >= 5.50** (was >= 5.0), for OAC origin type `lambda`.

### Removed
- The `s3_bucket_arn` input. Nothing used it after the bucket policy was removed. **Breaking:** delete `s3_bucket_arn = ...` from your module calls.
- `aws_s3_bucket_policy` and the `bucket_policy_json` output. The module no longer manages the origin bucket's policy, which removes the overlap with the S3 module. Build the read-access policy in the root module from `distribution_arn` and pass it to the S3 module (`attach_policy` and `policy`).

### Added
- CloudFront distribution in front of a private S3 bucket, using Origin Access Control (SigV4) on the bucket's REST endpoint.
- Optional custom domain: `acm_certificate_arn` (must be in us-east-1) plus `aliases`, with SNI and `TLSv1.2_2021`.
- Defaults: `redirect-to-https`, `default_root_object = "index.html"`, `PriceClass_100`, the managed `CachingOptimized` cache policy, compression on.
- Optional standard access logging to an S3 bucket.
- Mandatory `Owner` and `Environment` (`dev`/`stage`/`prod`) tags, enforced by validation.
