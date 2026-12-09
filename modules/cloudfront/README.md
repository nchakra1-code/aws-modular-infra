# AWS CloudFront Module (S3 origin, optional Lambda origin)

A reusable Terraform module that puts a CloudFront distribution in front of a **private** S3 bucket, so teams can serve a static website over HTTPS.

## How it works

```
 Viewer ──HTTPS──► CloudFront ──SigV4 (OAC)──► S3 bucket (private, REST endpoint)
                      │
                      └── optional: ACM cert (us-east-1) + custom domain aliases
```

| Resource | Notes |
|---|---|
| `aws_cloudfront_origin_access_control` | S3 origin type, always signs requests with SigV4 |
| `aws_cloudfront_distribution` | One S3 origin and one default behaviour (GET/HEAD) |

> **Bucket policy is not managed by this module.** CloudFront can read the bucket only once a bucket policy grants `s3:GetObject` to the `cloudfront.amazonaws.com` service principal, with an `AWS:SourceArn` condition set to `distribution_arn`. Until that policy exists, the distribution returns **403 AccessDenied**. Build the policy in your root module and attach it through the S3 module's `attach_policy` and `policy` inputs (see [the S3 module README](../s3/README.md#granting-cloudfront-read-access)).

The bucket stays private and S3 Block Public Access can remain fully on. **S3 static website hosting is not used**: OAC only works with the bucket's REST endpoint, and CloudFront serves `index.html` through `default_root_object`.

## Optional Lambda origin (`lambda_origin`)

Set `lambda_origin` to send one path (default `/api/*`) to a **Lambda function URL**. Everything else still goes to S3.

```
 Viewer ─► CloudFront ─┬─ /api/*  ──SigV4 (OAC, type lambda)──► Lambda function URL (AWS_IAM)
                       └─ default ──SigV4 (OAC, type s3)──────► S3 bucket
```

| Setting | Value |
|---|---|
| Origin access control | Separate OAC `<name>-lambda`, type `lambda`, always signs |
| Origin | `function_url_domain`, HTTPS only, TLSv1.2 |
| Cache policy | Managed **CachingDisabled**: API responses are never cached |
| Origin request policy | Managed **AllViewerExceptHostHeader**: headers, cookies and query strings go to the function, except `Host` (a function URL only accepts its own host name) |
| Methods | `GET`, `HEAD` by default |

The function URL must use `AWS_IAM` auth and allow this distribution to invoke it. The [lambda module](../lambda/README.md#function-url-behind-cloudfront-create_function_url) does that with `create_function_url = true` and `cloudfront_distribution_arn = module.<cdn>.distribution_arn`.

- **Request bodies.** With OAC, `POST`/`PUT`/`PATCH` bodies only work if the client sends `x-amz-content-sha256` with the body's SHA-256 hash. Read-only APIs (`GET`/`HEAD`) aren't affected.
- **Path.** The full path is passed on: `/api/hello` reaches the function as `rawPath = "/api/hello"`.

## Requirements

| Name | Version |
|---|---|
| terraform | >= 1.5.0 |
| aws provider | >= 5.50 (OAC type `lambda`) |

The module does **not** configure a provider. CloudFront is a global service, so the caller's provider region decides only where the API calls go; the ACM certificate itself must still be in **us-east-1**.

## Usage

### Default CloudFront domain

```hcl
module "cdn" {
  source = "git::<org-git-host>/<repo>.git//modules/cloudfront?ref=<version-tag>"

  name                  = "marketing-site-dev"
  s3_bucket_id          = aws_s3_bucket.site.id
  s3_bucket_domain_name = aws_s3_bucket.site.bucket_regional_domain_name

  tags = {
    Owner       = "web-team"
    Environment = "dev"
  }
}
```

### Custom domain with ACM and access logs

```hcl
module "cdn" {
  source = "git::<org-git-host>/<repo>.git//modules/cloudfront?ref=<version-tag>"

  name                  = "marketing-site-prod"
  s3_bucket_id          = aws_s3_bucket.site.id
  s3_bucket_domain_name = aws_s3_bucket.site.bucket_regional_domain_name

  acm_certificate_arn = "arn:aws:acm:us-east-1:111122223333:certificate/abcd-1234"
  aliases             = ["www.example.com"]

  access_log_bucket_domain_name = "my-cf-logs.s3.amazonaws.com"
  access_log_prefix             = "marketing-site/"

  tags = {
    Owner       = "web-team"
    Environment = "prod"
  }
}

# Point DNS at the distribution
resource "aws_route53_record" "www" {
  zone_id = "<hosted-zone-id>"
  name    = "www.example.com"
  type    = "A"

  alias {
    name                   = module.cdn.distribution_domain_name
    zone_id                = module.cdn.distribution_hosted_zone_id
    evaluate_target_health = false
  }
}
```

## Guidance for consuming teams

- **Pass `bucket_regional_domain_name`**, not `website_endpoint` and not `bucket_domain_name`. The module rejects `s3-website` endpoints.
- **Bucket policy:** neither this module nor the S3 module creates one. See the note at the top.
- **SSE-KMS buckets** also need the KMS key policy to allow `kms:Decrypt` for the `cloudfront.amazonaws.com` service principal, with the same `AWS:SourceArn` condition. SSE-S3 (AES256) buckets need nothing extra.
- **The ACM certificate must be in us-east-1** and cover every entry in `aliases`. `aliases` without a certificate fails at plan time.
- **Access logs** use CloudFront standard (legacy) logging. The log bucket must have ACLs enabled (Object Ownership set to `BucketOwnerPreferred` or `ObjectWriter`).
- **Deploying new content:** after uploading, run `aws cloudfront create-invalidation --distribution-id <distribution_id> --paths "/*"`, or use versioned file names.
- **Single-page apps:** the module doesn't map 403/404 errors to `/index.html`, so deep links on client-side routes return 403.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|---|---|---|---|:-:|
| `name` | Distribution name (OAC name, comment, Name tag). 1–63 chars. | `string` | n/a | yes |
| `s3_bucket_id` | ID (name) of the origin bucket; used for the origin ID and OAC description. | `string` | n/a | yes |
| `s3_bucket_domain_name` | Regional REST domain of the bucket (`bucket_regional_domain_name`). | `string` | n/a | yes |
| `tags` | Tags for all resources. Must include `Owner` and `Environment` (`dev`/`stage`/`prod`). | `map(string)` | n/a | yes |
| `lambda_origin` | Optional `{ function_url_domain, path_pattern = "/api/*", allowed_methods = ["GET","HEAD"] }`; Lambda function URL origin with its own OAC. | `object` | `null` | no |
| `acm_certificate_arn` | Optional us-east-1 ACM certificate ARN for a custom domain. | `string` | `null` | no |
| `aliases` | Custom domain names. Requires `acm_certificate_arn`. | `list(string)` | `[]` | no |
| `default_root_object` | Object returned for `/`. | `string` | `"index.html"` | no |
| `viewer_protocol_policy` | `allow-all`, `https-only` or `redirect-to-https`. | `string` | `"redirect-to-https"` | no |
| `price_class` | `PriceClass_100`, `PriceClass_200` or `PriceClass_All`. | `string` | `"PriceClass_100"` | no |
| `cache_policy_id` | Cache policy ID. `null` = managed `CachingOptimized`. | `string` | `null` | no |
| `access_log_bucket_domain_name` | S3 bucket domain for access logs. `null` = logging off. | `string` | `null` | no |
| `access_log_prefix` | Key prefix for access logs. | `string` | `null` | no |

## Outputs

| Name | Description |
|---|---|
| `distribution_id` | Distribution ID (for invalidations). |
| `distribution_arn` | Distribution ARN. |
| `distribution_domain_name` | `*.cloudfront.net` domain name. |
| `distribution_hosted_zone_id` | Route 53 zone ID for alias records. |
| `lambda_origin_access_control_id` | OAC ID for the Lambda origin, or `null`. |
| `origin_access_control_id` | OAC ID. |
<!-- END_TF_DOCS -->

## Changelog

See [CHANGELOG.md](CHANGELOG.md).
