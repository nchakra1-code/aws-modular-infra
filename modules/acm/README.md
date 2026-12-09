# AWS ACM Certificate Module

A reusable Terraform module that requests a **public, AWS-managed ACM certificate**, validates it through **DNS** by creating the validation CNAMEs in an **existing Route 53 public hosted zone**, and **waits until the certificate is issued**. Its `certificate_arn` output is ready to use in CloudFront.

## What ACM does

AWS Certificate Manager (ACM) issues TLS certificates for your domains and **renews them automatically**. Public ACM certificates are free and can be used by AWS services such as CloudFront, Application Load Balancers and API Gateway. You never see the private key; AWS installs the certificate on the service for you.

## What the module creates

| Resource | Purpose |
|---|---|
| `aws_acm_certificate` | The certificate request: `domain_name` + `subject_alternative_names`, `validation_method = "DNS"`, `create_before_destroy` |
| `aws_route53_record.validation` | One validation CNAME per domain, in `hosted_zone_id` |
| `aws_acm_certificate_validation` | Waits until ACM has validated every name and issued the certificate |

It does **not** create a hosted zone, application `A`/`AAAA` records, a CloudFront distribution, or anything at the registrar. It also doesn't configure a provider: the caller decides the region (us-east-1 for CloudFront).

## How DNS validation works

1. The module requests the certificate. For each name, ACM returns a CNAME it wants to see, for example `_a79865eb4cd1a6ab990a45779b4e0b96.www.mydomain.com → _424c7224e9b0146f9a8808af955727d0.acm-validations.aws.`.
2. The module creates those CNAMEs in your hosted zone (`for_each` keyed by domain name, e.g. `aws_route53_record.validation["www.mydomain.com"]`).
3. ACM looks the CNAMEs up through **public DNS**. When it finds all of them, it issues the certificate. This usually takes a few minutes.
4. `aws_acm_certificate_validation` blocks `apply` until the certificate is `ISSUED` or `validation_timeout` (default `75m`) runs out.

ACM gives `example.com` and `*.example.com` the same CNAME. The module strips the `*.` and creates that record only once.

## Why the certificate must be in us-east-1 for CloudFront

CloudFront is a global service whose configuration lives in **us-east-1 (N. Virginia)**. It can use only ACM certificates from that region, whatever region the rest of your stack is in. The root module therefore configures an aliased provider in us-east-1 and passes it in:

```hcl
provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"
}

module "acm" {
  source    = "..."
  providers = { aws = aws.us_east_1 }
  # ...
}
```

The validation records go to Route 53, which is global, so they work through the same provider. For a regional service such as an ALB, pass that region's provider instead.

## Domain at a third-party registrar (e.g. GoDaddy)

ACM validates through **public DNS**, so the domain must already be delegated to the Route 53 zone. Until the registrar uses the zone's name servers, ACM can't see the validation CNAMEs and `apply` waits until `validation_timeout`.

For a new zone, apply in two steps the first time:

```bash
# 1. Create only the hosted zone and print its name servers
terraform apply -target=module.route53.aws_route53_zone.this
terraform output name_servers

# 2. At GoDaddy: Domain → DNS → Nameservers → "I'll use my own nameservers",
#    enter the four Route 53 name servers, and save.
#    Check delegation:  dig NS mydomain.com +short

# 3. Create everything else (ACM waits for validation, then CloudFront, then the alias records)
terraform apply
```

Delegation often takes effect within minutes but can take up to 48 hours. If it's slow, raise `validation_timeout` (e.g. `"2h"`). If `apply` times out, run it again: the certificate and records already exist, so it just waits again.

## How CloudFront consumes the certificate ARN

`certificate_arn` comes from `aws_acm_certificate_validation`, not from the certificate request. So:

- CloudFront is created only **after** the certificate is issued. Terraform follows the reference; no `depends_on` is needed.
- The ARN is in us-east-1, as the CloudFront module's validation requires.

The [`cloudfront` module](../cloudfront/README.md) already supports this. Passing `acm_certificate_arn` makes it use `sni-only` and `TLSv1.2_2021`. `aliases` must only contain names the certificate covers, which is why the example passes `module.acm.certificate_domains`.

## Dependency graph

```
module.route53: aws_route53_zone            (zone_id, name_servers)
        │ zone_id
        ▼
module.acm: aws_acm_certificate             (www + api)
        │ domain_validation_options
        ▼
module.acm: aws_route53_record.validation   (CNAMEs in the zone)
        │ fqdns
        ▼
module.acm: aws_acm_certificate_validation  (waits for ISSUED) ──► certificate_arn
        │
        ▼
module.cloudfront: aws_cloudfront_distribution   (aliases www + api)
        │ domain_name, hosted_zone_id
        ▼
module.route53: aws_route53_record.this     (www/api A alias → CloudFront)
```

There's no cycle even though `module.route53` is at both ends. Terraform orders individual resources and outputs, not whole modules, and the zone resource and `zone_id` output don't depend on CloudFront. **Don't add `depends_on` to these module blocks.** That turns the module into one node and creates a real cycle.

## Renewal and replacement

- **Automatic renewal.** ACM starts renewing about 60 days before expiry. It renews automatically as long as the validation CNAMEs stay in DNS and the certificate is in use. The ARN doesn't change, so CloudFront needs no update and Terraform shows no diff. **Never delete the validation records.**
- **Replacement** (adding or removing a name). A changed `domain_name` or `subject_alternative_names` forces a new certificate. With `create_before_destroy`:
  1. the new certificate is requested and validated;
  2. CloudFront is updated to the new ARN;
  3. the old certificate is deleted. It's no longer in use, so the delete succeeds.

  Validation records for names that didn't change keep the same key, so they're updated in place and never deleted while in use. `allow_overwrite = true` (default) also lets the new certificate take over a CNAME that already exists in the zone.
- **`certificate_status`** shows the status from the last refresh. Right after the first apply it may still say `PENDING_VALIDATION`; the next `plan`/`refresh` shows `ISSUED`.

## Requirements

| Name | Version |
|---|---|
| terraform | >= 1.5.0 |
| aws provider | >= 5.0 |

## Usage

### Certificate only

```hcl
module "acm" {
  source = "git::<org-git-host>/<repo>.git//modules/acm?ref=<version-tag>"

  providers = {
    aws = aws.us_east_1
  }

  domain_name               = "www.mydomain.com"
  subject_alternative_names = ["api.mydomain.com"]
  hosted_zone_id            = "Z0123456789ABCDEFGHIJ"

  tags = { Owner = "web-team", Environment = "prod" }
}
```

### Complete root module: Route 53 → ACM → CloudFront → alias records

Replace `mydomain.com` with your domain. This is a full, working root module: `terraform validate` and `terraform plan` succeed on it (15 resources).

```hcl
terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

locals {
  region      = "us-east-1"
  domain_name = "mydomain.com"
  app_domains = ["www.${local.domain_name}", "api.${local.domain_name}"]

  tags = {
    Owner       = "web-team"
    Environment = "dev"
  }
}

# Default provider: the workload region (S3 bucket, etc.).
provider "aws" {
  region = local.region
}

# ACM certificates used by CloudFront must be in us-east-1.
provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"
}

################################################################################
# 1 + 6. Route 53: public hosted zone, plus www/api alias records -> CloudFront
################################################################################

module "route53" {
  source = "git::<org-git-host>/<repo>.git//modules/route53?ref=<version-tag>"

  domain_name = local.domain_name
  zone_type   = "public"
  create_zone = true

  # These records depend on CloudFront; the zone itself does not, so there is no cycle.
  records = [
    for d in local.app_domains : {
      name = d
      type = "A"
      alias = {
        name    = module.cloudfront.distribution_domain_name
        zone_id = module.cloudfront.distribution_hosted_zone_id
      }
    }
  ]

  tags = local.tags
}

################################################################################
# 2-4. ACM: certificate for www + api, validated through the zone above
################################################################################

module "acm" {
  source = "git::<org-git-host>/<repo>.git//modules/acm?ref=<version-tag>"

  providers = {
    aws = aws.us_east_1
  }

  domain_name               = local.app_domains[0]
  subject_alternative_names = slice(local.app_domains, 1, length(local.app_domains))
  hosted_zone_id            = module.route53.zone_id

  tags = local.tags
}

################################################################################
# 5. CloudFront with the custom domains and the validated certificate
################################################################################

module "site_bucket" {
  source = "git::<org-git-host>/<repo>.git//modules/s3?ref=<version-tag>"

  name          = "web-site"
  region        = local.region
  attach_policy = true
  policy        = data.aws_iam_policy_document.site_bucket.json

  tags = local.tags
}

data "aws_iam_policy_document" "site_bucket" {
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
      values   = [module.cloudfront.distribution_arn]
    }
  }
}

module "cloudfront" {
  source = "git::<org-git-host>/<repo>.git//modules/cloudfront?ref=<version-tag>"

  name                  = "web-site"
  s3_bucket_id          = module.site_bucket.bucket_id
  s3_bucket_domain_name = module.site_bucket.bucket_regional_domain_name

  acm_certificate_arn = module.acm.certificate_arn
  aliases             = module.acm.certificate_domains

  tags = local.tags
}

################################################################################
# Outputs
################################################################################

output "name_servers" {
  description = "Set these four name servers at GoDaddy."
  value       = module.route53.name_servers
}

output "certificate_arn" {
  value = module.acm.certificate_arn
}

output "certificate_status" {
  value = module.acm.certificate_status
}

output "urls" {
  value = [for d in local.app_domains : "https://${d}"]
}
```

After the first `apply` (see the two-step process above), `https://www.mydomain.com` and `https://api.mydomain.com` serve the site with the ACM certificate.

## Guidance for consuming teams

- **Every name must be in the zone.** All of `domain_name` and `subject_alternative_names` must be served by `hosted_zone_id`. Names in different zones need separate certificates or a module change.
- **Wildcards** (`*.example.com`) are supported, but list exact names when you can. A wildcard covers names you didn't intend.
- **Name limit.** At most 10 names per certificate (ACM default quota): `domain_name` + 9 SANs.
- **Order.** Names are lower-cased and duplicates are dropped. The primary name is ignored if it's repeated in `subject_alternative_names`. Changing which name is `domain_name` replaces the certificate.
- **Region.** Pass `providers = { aws = aws.us_east_1 }` for CloudFront. For an ALB or API Gateway (regional), pass that region's provider.
- **CAA records.** If your zone has CAA records, they must allow `amazon.com`, or ACM can't issue the certificate.
- **Tags** apply to the certificate (DNS records can't be tagged) and must include `Owner` and `Environment` (`dev`, `stage` or `prod`).

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|---|---|---|---|:-:|
| `domain_name` | Primary certificate name, e.g. `www.example.com`. | `string` | n/a | yes |
| `hosted_zone_id` | Existing public hosted zone for the validation CNAMEs (e.g. `module.route53.zone_id`). | `string` | n/a | yes |
| `tags` | Tags; must include `Owner` and `Environment` (dev/stage/prod). | `map(string)` | n/a | yes |
| `subject_alternative_names` | Extra names, e.g. `["api.example.com"]` (max 9). | `list(string)` | `[]` | no |
| `allow_overwrite` | Validation CNAMEs may overwrite an existing record with the same name. | `bool` | `true` | no |
| `validation_record_ttl` | TTL of the validation CNAMEs (seconds). | `number` | `60` | no |
| `validation_timeout` | How long apply waits for issuance (`45m`, `2h`, …). | `string` | `"75m"` | no |

## Outputs

| Name | Description |
|---|---|
| `certificate_arn` | ARN of the **validated, issued** certificate (use in CloudFront). |
| `certificate_domain_name` | Primary domain name. |
| `subject_alternative_names` | Extra names (excluding the primary). |
| `certificate_domains` | All names, primary first (use as CloudFront `aliases`). |
| `certificate_status` | Status at last refresh (`ISSUED`, `PENDING_VALIDATION`, …). |
| `certificate_not_after` | Expiry time of the current certificate. |
| `validation_record_fqdns` | FQDNs of the validation CNAMEs (keep them for renewal). |
<!-- END_TF_DOCS -->

## Changelog

See [CHANGELOG.md](CHANGELOG.md).
