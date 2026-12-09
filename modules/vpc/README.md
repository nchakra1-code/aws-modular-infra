# AWS VPC Module (public subnets only)

A reusable Terraform module that creates an AWS VPC in which **every subnet is public**. Any team in the organization can use it.

## What it creates

```
                    ┌──────────────── VPC (var.cidr_block) ────────────────┐
                    │                                                      │
 Internet ◄──► IGW ◄┤  subnet "web-a" ── route table "web-a-rt" (0/0→IGW)  │
                    │  subnet "web-b" ── route table "web-b-rt" (0/0→IGW)  │
                    │  subnet  ...    ── route table  ...                  │
                    │                                                      │
                    │  default SG: locked (no rules)                       │
                    │  flow log → CloudWatch Logs (optional)               │
                    └──────────────────────────────────────────────────────┘
```

| Resource | Count | Notes |
|---|---|---|
| `aws_vpc` | 1 | DNS settings are configurable |
| `aws_default_security_group` | 1 | All ingress and egress rules removed |
| `aws_internet_gateway` | 1 | |
| `aws_subnet` | one per `subnets` entry | All public |
| `aws_route_table` + `aws_route` + `aws_route_table_association` | one per subnet | `0.0.0.0/0` → IGW |
| `aws_flow_log` | 0 or 1 | CloudWatch Logs only, when `enable_flow_log = true` |

**Out of scope by design:** private subnets, NAT gateways, IAM resources, CloudWatch log groups, IPv6.

## Requirements

| Name | Version |
|---|---|
| terraform | >= 1.5.0 |
| aws provider | >= 5.0 |

The module does **not** configure a provider. The caller passes the region, credentials and any `default_tags` through its own `provider "aws"` block.

## Usage

### Minimal

```hcl
module "vpc" {
  source = "git::<org-git-host>/<repo>.git//modules/vpc?ref=<version-tag>"

  name       = "payments-dev"
  cidr_block = "10.20.0.0/16"

  subnets = {
    app-a = { cidr_block = "10.20.1.0/24", availability_zone = "us-east-1a" }
    app-b = { cidr_block = "10.20.2.0/24", availability_zone = "us-east-1b" }
  }

  tags = {
    Owner       = "payments-team"
    Environment = "dev"
  }
}
```

### With flow logs and public IPs

```hcl
module "vpc" {
  source = "git::<org-git-host>/<repo>.git//modules/vpc?ref=<version-tag>"

  name                 = "web-prod"
  cidr_block           = "10.30.0.0/16"
  enable_dns_hostnames = true

  subnets = {
    web-a = {
      cidr_block              = "10.30.1.0/24"
      availability_zone       = "eu-west-1a"
      map_public_ip_on_launch = true
    }
    web-b = {
      cidr_block              = "10.30.2.0/24"
      availability_zone       = "eu-west-1b"
      map_public_ip_on_launch = true
      tags                    = { Purpose = "frontend" }
    }
  }

  enable_flow_log                   = true
  flow_log_cloudwatch_log_group_arn = "arn:aws:logs:eu-west-1:111122223333:log-group:/vpc/web-prod"
  flow_log_iam_role_arn             = "arn:aws:iam::111122223333:role/vpc-flow-logs"
  # flow_log_traffic_type             = "ALL"   # default
  # flow_log_max_aggregation_interval = 600     # default

  tags = {
    Owner       = "web-team"
    Environment = "prod"
  }
}
```

There is a runnable example in [`../../examples/basic`](../../examples/basic).

## Guidance for consuming teams

- **Subnet keys are identities.** The map key (e.g. `web-a`) is part of the Terraform resource address. Renaming a key destroys that subnet and creates a new one. You can add or remove other entries without affecting the rest.
- **CIDRs must fit inside the VPC CIDR and must not overlap.** The module checks that every CIDR is valid and unique. AWS rejects a subnet outside the VPC range, or one that overlaps another, at apply time.
- **Public IPs are off by default.** Set `map_public_ip_on_launch = true` on each subnet that needs it. AWS bills for every public IPv4 address.
- **The default security group is locked.** It has no rules, so attach your own explicit security groups to workloads.
- **Flow logs need existing resources.** The CloudWatch Log Group and the IAM role must already exist. The role's trust policy must allow `vpc-flow-logs.amazonaws.com`, and the role needs `logs:CreateLogStream`, `logs:PutLogEvents`, `logs:DescribeLogGroups` and `logs:DescribeLogStreams` on the log group.
- **Mandatory tags.** `Owner` (non-empty) and `Environment` (`dev`, `stage` or `prod`) are required. All `tags` are applied to every resource. The module sets the `Name` tag on each resource, and subnets also get `Tier = "public"`.

### Resource naming

| Resource | `Name` tag |
|---|---|
| VPC | `<name>` |
| Internet Gateway | `<name>-igw` |
| Subnet | `<name>-<subnet key>` |
| Route table | `<name>-<subnet key>-rt` |
| Default SG | `<name>-default-sg-locked` |
| Flow log | `<name>-flow-log` |

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|---|---|---|---|:-:|
| `name` | Name of the VPC; prefix for child resources. 1–63 chars, alphanumeric and hyphens. | `string` | n/a | yes |
| `cidr_block` | IPv4 CIDR for the VPC (/16–/28). | `string` | n/a | yes |
| `subnets` | Map of public subnets keyed by name. Each entry has `cidr_block`, `availability_zone`, optional `map_public_ip_on_launch` (default `false`) and optional `tags`. | `map(object)` | n/a | yes |
| `tags` | Tags for all resources. Must include `Owner` and `Environment` (`dev`/`stage`/`prod`). | `map(string)` | n/a | yes |
| `enable_dns_support` | Enable DNS resolution in the VPC. | `bool` | `true` | no |
| `enable_dns_hostnames` | Enable DNS hostnames in the VPC. | `bool` | `false` | no |
| `enable_flow_log` | Create a VPC Flow Log to CloudWatch Logs. | `bool` | `false` | no |
| `flow_log_cloudwatch_log_group_arn` | Existing CloudWatch Log Group ARN. Required if flow logs are enabled. | `string` | `null` | no |
| `flow_log_iam_role_arn` | Existing IAM role ARN for flow log delivery. Required if flow logs are enabled. | `string` | `null` | no |
| `flow_log_traffic_type` | `ACCEPT`, `REJECT` or `ALL`. | `string` | `"ALL"` | no |
| `flow_log_max_aggregation_interval` | Aggregation interval in seconds: `60` or `600`. | `number` | `600` | no |

## Outputs

| Name | Description |
|---|---|
| `vpc_id` | ID of the VPC. |
| `vpc_arn` | ARN of the VPC. |
| `vpc_cidr_block` | IPv4 CIDR block of the VPC. |
| `internet_gateway_id` | ID of the Internet Gateway. |
| `default_security_group_id` | ID of the locked-down default security group. |
| `subnet_ids` | Map of subnet key => subnet ID. |
| `subnet_arns` | Map of subnet key => subnet ARN. |
| `subnet_cidr_blocks` | Map of subnet key => CIDR block. |
| `subnet_availability_zones` | Map of subnet key => AZ. |
| `route_table_ids` | Map of subnet key => route table ID. |
| `flow_log_id` | Flow log ID, or `null` when disabled. |
<!-- END_TF_DOCS -->

## Changelog

See [CHANGELOG.md](CHANGELOG.md).
