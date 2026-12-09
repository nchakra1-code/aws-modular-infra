# Changelog — `modules/s3`

All notable changes to this module are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the module uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed
- The bucket policy is now caller-supplied only: the `attach_policy` (bool) and `policy` (JSON) inputs. The S3 module is the single owner of the bucket policy, and the CloudFront module no longer writes one.

### Removed
- The `attach_deny_insecure_transport_policy` input and the built-in deny-non-TLS statement. Callers include it in `policy` if they want it.

### Added
- Private S3 bucket named `<name>-<random suffix>` for global uniqueness.
- `region` input, checked against the provider region at plan time.
- Server-side encryption always on: SSE-S3 (AES256) by default, SSE-KMS with an S3 Bucket Key when `kms_key_arn` is set.
- Always-enforced security baseline: all four Block Public Access settings, and Object Ownership `BucketOwnerEnforced` (ACLs disabled).
- Fixed lifecycle rule: abort incomplete multipart uploads after 7 days.
- Outputs ready for the CloudFront module (`bucket_id`, `bucket_arn`, `bucket_regional_domain_name`).
- Mandatory `Owner` and `Environment` (`dev`/`stage`/`prod`) tags, enforced by validation.

### Notes
- Versioning is intentionally never enabled.
- S3 static website hosting is intentionally not configured. Websites are served through the CloudFront module (OAC).
