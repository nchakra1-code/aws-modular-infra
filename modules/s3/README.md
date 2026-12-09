# AWS S3 Module

A reusable Terraform module for a **private, encrypted** S3 bucket. It works for general storage, and it is ready to be the origin of the [CloudFront module](../cloudfront/README.md) for website hosting.

## What it creates

| Resource | Notes |
|---|---|
| `aws_s3_bucket` | Name = `<name>-<random suffix>` |
| `aws_s3_bucket_public_access_block` | All four settings on, **always** |
| `aws_s3_bucket_ownership_controls` | `BucketOwnerEnforced` (ACLs disabled), **always** |
| `aws_s3_bucket_server_side_encryption_configuration` | SSE-S3 by default, or SSE-KMS with a Bucket Key when `kms_key_arn` is set |
| `aws_s3_bucket_lifecycle_configuration` | Fixed rule: abort incomplete multipart uploads after 7 days |
| `aws_s3_bucket_policy` | **Optional**: only when `attach_policy = true`. The caller supplies the JSON |

**Not included by design:** built-in policy statements (the caller builds the JSON), versioning (never enabled), S3 static website hosting (use CloudFront), public access, ACLs, configurable lifecycle rules.

## Website hosting with CloudFront

S3's own website endpoint is HTTP-only and requires a public bucket. This module instead keeps the bucket private and hands its outputs to the CloudFront module, which reads it through Origin Access Control:

```
 Viewer ──HTTPS──► CloudFront module ──OAC──► S3 module bucket (private)
```

```hcl
module "site_bucket" {
  source = "git::<org-git-host>/<repo>.git//modules/s3?ref=<version-tag>"

  name   = "marketing-site"
  region = "us-east-1"

  tags = { Owner = "web-team", Environment = "prod" }
}

module "site_cdn" {
  source = "git::<org-git-host>/<repo>.git//modules/cloudfront?ref=<version-tag>"

  name                  = "marketing-site"
  s3_bucket_id          = module.site_bucket.bucket_id
  s3_bucket_domain_name = module.site_bucket.bucket_regional_domain_name

  tags = { Owner = "web-team", Environment = "prod" }
}
```

### Granting CloudFront read access

The S3 module is the **only** module that writes a bucket policy; the CloudFront module never does. Build the policy in the root module from the distribution ARN, then pass it in:

```hcl
data "aws_iam_policy_document" "site" {
  statement {
    sid       = "AllowCloudFrontOACRead"
    actions   = ["s3:GetObject"]
    resources = ["${module.site_bucket.bucket_arn}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [module.site_cdn.distribution_arn]
    }
  }
}

module "site_bucket" {
  # ...inputs as above...
  attach_policy = true
  policy        = data.aws_iam_policy_document.site.json
}
```

This doesn't create a dependency loop: Terraform orders the bucket, then the distribution, then the bucket policy. **Don't** add `depends_on` to either module block, because that *does* create a loop.

`attach_policy` is a separate flag on purpose. The policy JSON isn't known until the distribution exists, so `count` can't be based on `policy != null`.

## Other uses

### General storage with KMS encryption

```hcl
module "data_bucket" {
  source = "git::<org-git-host>/<repo>.git//modules/s3?ref=<version-tag>"

  name        = "analytics-exports"
  region      = "eu-west-1"
  kms_key_arn = "arn:aws:kms:eu-west-1:111122223333:key/1234abcd-12ab-34cd-56ef-1234567890ab"

  tags = { Owner = "data-team", Environment = "stage" }
}
```

## Requirements

| Name | Version |
|---|---|
| terraform | >= 1.5.0 |
| aws provider | >= 5.0 |

The module does **not** configure a provider. The bucket is created in the caller's provider region, and `region` is a safety check: the plan fails if the two don't match.

## Guidance for consuming teams

- **Bucket names are generated.** `name = "marketing-site"` produces something like `marketing-site-20261124123456789000000001`. Use the `bucket_id` output; don't hard-code the name.
- **Behind CloudFront with SSE-KMS:** the KMS key policy must allow `kms:Decrypt` for the `cloudfront.amazonaws.com` service principal, with an `AWS:SourceArn` condition on the distribution ARN. SSE-S3 needs nothing extra.
- **No versioning:** deleted or overwritten objects cannot be recovered. Use a different solution if you need recovery.
- **No ACLs:** because ACLs are disabled, this bucket **cannot** be the target of CloudFront standard access logs, which need ACLs. Use a separate log bucket.
- **Destroying:** buckets that still contain objects can't be destroyed, so empty the bucket first.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|---|---|---|---|:-:|
| `name` | Bucket name prefix (3–36 chars, lowercase, digits, hyphens). A random suffix is appended. | `string` | n/a | yes |
| `region` | Expected AWS region; must match the provider region. | `string` | n/a | yes |
| `tags` | Tags for the bucket. Must include `Owner` and `Environment` (`dev`/`stage`/`prod`). | `map(string)` | n/a | yes |
| `kms_key_arn` | KMS key ARN for SSE-KMS. `null` = SSE-S3 (AES256). | `string` | `null` | no |
| `attach_policy` | Create `aws_s3_bucket_policy` from `policy`. | `bool` | `false` | no |
| `policy` | Bucket policy JSON. Required when `attach_policy = true`. | `string` | `null` | no |

## Outputs

| Name | Description |
|---|---|
| `bucket_id` | Bucket name, including the suffix. |
| `bucket_arn` | Bucket ARN. |
| `bucket_regional_domain_name` | Regional REST domain (pass to CloudFront). |
| `bucket_domain_name` | Global bucket domain name. |
| `bucket_region` | Region of the bucket. |
| `encryption_algorithm` | `AES256` or `aws:kms`. |
<!-- END_TF_DOCS -->

## Changelog

See [CHANGELOG.md](CHANGELOG.md).
