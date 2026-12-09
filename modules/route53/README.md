# AWS Route 53 Module

A reusable Terraform module that creates (or reuses) a **Route 53 hosted zone** and the **DNS records** in it. It outputs the zone's **name servers**, so after `apply` you can copy them to your domain registrar.

## What it creates

| Resource | When |
|---|---|
| `aws_route53_zone` | `create_zone = true` (default). Public, or private and associated with `vpc_ids` |
| `data.aws_route53_zone` | `create_zone = false`: looks up the existing zone by `domain_name` + `zone_type` and never changes it |
| `aws_route53_record` | One per entry in `records` (simple or alias) |

## Inputs at a glance

| Input | Meaning |
|---|---|
| `domain_name` | Zone name, e.g. `example.com` |
| `zone_type` | `public` (default) or `private` |
| `create_zone` | `true` = create the zone; `false` = use the existing one |
| `records` | List of `{ name, type, ttl, values }` or `{ name, type, alias }` |

### Record fields

| Field | Meaning |
|---|---|
| `name` | Relative to `domain_name`: `"www"` becomes `www.example.com`; `""` or `"@"` is the apex. A full name ending in the domain is also accepted |
| `type` | `A`, `AAAA`, `CNAME`, `MX`, `TXT`, `NS`, `SRV`, `CAA`, `PTR`, `SPF`, `NAPTR` or `DS` |
| `ttl` | DNS cache duration in seconds (default `300`). Not used by alias records |
| `values` | Record values, e.g. `["203.0.113.10"]` |
| `alias` | `{ name, zone_id, evaluate_target_health? }`. Points an `A`/`AAAA` record at an AWS resource (CloudFront, ALB, S3 website) instead of `values` |

## Name servers

The `name_servers` output appears after every `terraform apply`, and `terraform output name_servers` shows it at any time.

- **Public zone the module creates:** Route 53 assigns four new name servers. The domain won't resolve through this zone until your registrar uses them. If the domain is registered in Route 53, set them under *Registered domains → Name servers*.
- **Recreated zone:** a new zone gets **different** name servers, so update the registrar again. The zone has no deletion protection.
- **Private zone:** the name servers are output but unused; private zones resolve only inside the associated VPCs.

The caller's root module must re-export the output to see it in the root's apply output:

```hcl
output "name_servers" {
  value = module.dns.name_servers
}
```

## Existing zones (`create_zone = false`)

The module looks the zone up by `domain_name` and `zone_type` and adds records to it. It never changes or deletes the zone. The plan fails if no zone matches, or if more than one zone has the same name and type (for example two private zones for different VPCs).

## Requirements

| Name | Version |
|---|---|
| terraform | >= 1.5.0 |
| aws provider | >= 5.0 |

The module does **not** configure a provider. Route 53 is global; private-zone VPCs are taken from the provider region.

## Usage

### New public zone with records

```hcl
module "dns" {
  source = "git::<org-git-host>/<repo>.git//modules/route53?ref=<version-tag>"

  domain_name = "example.com"
  zone_type   = "public"
  create_zone = true

  records = [
    { name = "", type = "A", ttl = 300, values = ["203.0.113.10"] },
    { name = "www", type = "CNAME", ttl = 300, values = ["example.com"] },
    { name = "", type = "MX", ttl = 3600, values = ["10 mail.example.com"] },
    { name = "", type = "TXT", values = ["v=spf1 include:_spf.example.com ~all"] },
  ]

  tags = { Owner = "web-team", Environment = "prod" }
}

output "name_servers" {
  value = module.dns.name_servers
}
```

### Existing zone, alias record for CloudFront

```hcl
module "dns" {
  source = "git::<org-git-host>/<repo>.git//modules/route53?ref=<version-tag>"

  domain_name = "example.com"
  create_zone = false

  records = [
    {
      name = "app"
      type = "A"
      alias = {
        name    = module.cloudfront.distribution_domain_name
        zone_id = module.cloudfront.distribution_hosted_zone_id
      }
    },
  ]

  tags = { Owner = "web-team", Environment = "prod" }
}
```

### Private zone for a VPC

```hcl
module "internal_dns" {
  source = "git::<org-git-host>/<repo>.git//modules/route53?ref=<version-tag>"

  domain_name = "internal.example.com"
  zone_type   = "private"
  vpc_ids     = [module.vpc.vpc_id]

  records = [
    { name = "db", type = "CNAME", ttl = 60, values = ["mydb.abc123.us-east-1.rds.amazonaws.com"] },
  ]

  tags = { Owner = "platform-team", Environment = "dev" }
}
```

## Guidance for consuming teams

- **Record identity.** Records are keyed by full name + type, so reordering the list changes nothing. Changing a record's name or type deletes the old record and creates a new one. The same name + type twice is an error. Put several values in one entry's `values` list instead.
- **Existing records.** The module won't overwrite a record that already exists in the zone but isn't in Terraform state; apply fails instead. Import it first with an [`import` block](https://developer.hashicorp.com/terraform/language/import) for `module.<name>.aws_route53_record.this["<fqdn>_<TYPE>"]`.
- **Deleting a zone.** AWS refuses to delete a zone that still has records other than NS/SOA. Records managed by this module are deleted first; records added outside Terraform block the delete.
- **CNAME at the apex.** DNS doesn't allow it. Use an alias `A` record instead.
- **TXT values** longer than 255 characters must be split: `"part1\" \"part2"`.
- **Alias zone IDs.** Use the target's hosted zone ID (e.g. `module.cloudfront.distribution_hosted_zone_id`), not this zone's ID.
- **Tags** apply to a module-created zone only (records can't be tagged) and must include `Owner` and `Environment` (`dev`, `stage` or `prod`).

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|---|---|---|---|:-:|
| `domain_name` | Zone domain name. | `string` | n/a | yes |
| `tags` | Tags; must include `Owner` and `Environment` (dev/stage/prod). | `map(string)` | n/a | yes |
| `zone_type` | `public` or `private`. | `string` | `"public"` | no |
| `create_zone` | `true` = create the zone; `false` = look up the existing one. | `bool` | `true` | no |
| `vpc_ids` | VPCs for a private zone (required when creating one). | `list(string)` | `[]` | no |
| `comment` | Comment on a created zone. | `string` | `"Managed by Terraform"` | no |
| `records` | List of `{ name, type, ttl?, values?, alias? }`. | `list(object)` | `[]` | no |

## Outputs

| Name | Description |
|---|---|
| `zone_id` | Hosted zone ID (created or existing). |
| `zone_arn` | Hosted zone ARN. |
| `zone_created` | `true` if the module manages the zone. |
| `name_servers` | Name servers of the zone (set them at the registrar for a public zone). |
| `record_fqdns` | Map of `"<fqdn>_<TYPE>"` => record FQDN. |
<!-- END_TF_DOCS -->

## Changelog

See [CHANGELOG.md](CHANGELOG.md).
