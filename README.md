# Modular AWS Infrastructure

Reusable Terraform modules for AWS, shared by every team in the organization.

## Repository layout

```
.
├── modules/
│   ├── acm/                 # ACM certificate + DNS validation in an existing Route 53 zone
│   │   └── (same file set, plus locals.tf)
│   ├── vpc/                 # Public-only VPC module (see modules/vpc/README.md)
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   ├── outputs.tf
│   │   ├── versions.tf
│   │   ├── README.md
│   │   └── CHANGELOG.md
│   ├── cloudfront/          # CloudFront in front of a private S3 bucket (OAC)
│   │   └── (same file set)
│   ├── cloudwatch/          # Log group, log-pattern alarms, SNS, dashboard
│   │   └── (same file set)
│   ├── eks/                 # EKS cluster, managed node groups, add-ons, access entries
│   │   └── (same file set)
│   ├── lambda/              # Python Lambda + execution role, optional CloudWatch logging
│   │   └── (same file set)
│   ├── route53/             # Hosted zone (new or existing) + DNS records, name servers output
│   │   └── (same file set)
│   └── s3/                  # Private, encrypted S3 bucket
│       └── (same file set)
├── environment/
│   └── dev/                 # Root module for dev (neelc-vpc, UI bucket, CloudFront)
├── examples/
│   ├── basic/               # Runnable example of the VPC module
│   └── s3-cloudfront-website/  # S3 + CloudFront static website
├── .github/workflows/
│   ├── ci.yml               # Pull request checks: fmt, validate, tflint, trivy, ruff, plan
│   └── deploy.yml           # Manual dev deploy: plan → approval → apply → site upload
├── .pre-commit-config.yaml  # fmt / validate / tflint / terraform-docs hooks
└── .tflint.hcl              # TFLint config (terraform + aws rulesets)
```

## Modules

| Module | Description | Docs |
|---|---|---|
| `acm` | Public ACM certificate (domain + SANs) validated through DNS records in an existing Route 53 zone; waits for issuance and outputs a CloudFront-ready ARN | [modules/acm/README.md](modules/acm/README.md) |
| `vpc` | VPC with public subnets only, an Internet Gateway, one route table per subnet, optional CloudWatch flow logs and a locked default SG | [modules/vpc/README.md](modules/vpc/README.md) |
| `cloudfront` | CloudFront distribution for a private S3 bucket using Origin Access Control, an optional ACM certificate with custom domains, optional access logs, and an optional Lambda function URL origin on a path such as `/api/*` with its own OAC (no bucket policy) | [modules/cloudfront/README.md](modules/cloudfront/README.md) |
| `cloudwatch` | Log group (created, or an existing one read-only), optional log-pattern alarms with SNS notifications, and an optional auto-built dashboard | [modules/cloudwatch/README.md](modules/cloudwatch/README.md) |
| `eks` | EKS cluster (API authentication mode, access entries) with managed node groups on per-group launch templates (IMDSv2, encrypted gp3), managed add-ons (vpc-cni, coredns, kube-proxy, optional EBS CSI driver and Pod Identity agent) with scoped IAM roles via Pod Identity or IRSA, optional KMS secrets encryption and control plane logs; every regional resource pinned to `region` | [modules/eks/README.md](modules/eks/README.md) |
| `lambda` | Python Lambda function zipped from a source directory, with its own execution IAM role; `use_cloudwatch` sends logs to a log group from the `cloudwatch` module (or turns logging off); optional `AWS_IAM` function URL that only a given CloudFront distribution can call | [modules/lambda/README.md](modules/lambda/README.md) |
| `route53` | Hosted zone (created, or an existing one looked up read-only), public or private, with simple and alias DNS records; outputs the name servers | [modules/route53/README.md](modules/route53/README.md) |
| `s3` | Private bucket with a random name suffix, always-on encryption (SSE-S3 or SSE-KMS), enforced Block Public Access, ACLs disabled, and an optional caller-supplied bucket policy | [modules/s3/README.md](modules/s3/README.md) |

## Consuming a module

Always pin a released version:

```hcl
module "vpc" {
  source = "git::<org-git-host>/<repo>.git//modules/vpc?ref=<version-tag>"
  # ...
}
```

Do not point at a branch such as `main`. A branch reference can change underneath you.

## Versioning

Modules follow [Semantic Versioning](https://semver.org/):

| Change | Bump | Examples |
|---|---|---|
| Breaking | **MAJOR** | Removing or renaming an input or output, changing a default in a way that changes behavior, renaming resource addresses (this forces recreation) |
| Backwards-compatible feature | **MINOR** | New optional input, new output, new optional resource |
| Fix | **PATCH** | Bug fixes and documentation that don't change the interface |

To release a version:

1. Move the `[Unreleased]` entries in the module's `CHANGELOG.md` under a new version heading with the date.
2. Merge to the default branch.
3. Create an annotated git tag for that commit and push it.

> **Open decision:** the git tag format (for example `vpc/v1.0.0` per module, or `v1.0.0` for the whole repo) and the first version number have not been chosen yet. Until they are, `<version-tag>` above is a placeholder.

## CI/CD (GitHub Actions)

AWS access uses GitHub OIDC. No AWS keys are stored in GitHub.

| Workflow | Runs on | AWS role | What it does |
|---|---|---|---|
| `ci.yml` | Every pull request into `main` | `github-terraform-plan` (read-only) | `terraform fmt -check`, `validate` for each module, example and `environment/dev`, `tflint`, trivy config scan (report only), `ruff` on the Lambda code, and `terraform plan` for dev. The plan job is skipped for pull requests from forks |
| `deploy.yml` | Manual only: Actions → **Deploy dev** → Run workflow on `main` | Plan job: `github-terraform-plan`. Apply job: `github-terraform-apply` | Saves a plan and lists the changes, waits for approval in the `dev` environment, applies exactly that plan, uploads `environment/dev/site/` to the bucket, invalidates CloudFront and smoke-tests the URLs |

There is no destroy workflow; tear-down is manual (see `environment/dev/README.md`).

**Setup in AWS (one time)**

- IAM OIDC provider `token.actions.githubusercontent.com`, audience `sts.amazonaws.com`.
- `github-terraform-plan`: `ReadOnlyAccess` plus read access to the state file and read/write access to its `.tflock` file. Trust `sub`:
  - `repo:nchakra1-code@74561639/aws-modular-infra@1490317333:pull_request` (CI plan)
  - `repo:nchakra1-code@74561639/aws-modular-infra@1490317333:ref:refs/heads/main` (deploy plan)
- `github-terraform-apply`: trust `sub` `repo:nchakra1-code@74561639/aws-modular-infra@1490317333:environment:dev`, so only jobs in the approved `dev` environment can use it.

GitHub puts the numeric owner ID (`@74561639`) and repository ID (`@1490317333`) into the OIDC `sub` claim. The trust policies must use this exact form; `repo:nchakra1-code/aws-modular-infra:...` without the IDs is rejected with `Not authorized to perform sts:AssumeRoleWithWebIdentity`. A deleted and re-created repository gets a new ID and needs the policies updated. CloudTrail (`AssumeRoleWithWebIdentity` events) shows the `sub` GitHub actually sent.

**Setup in GitHub (one time)**

- Environment `dev`: required reviewer, deployment branches limited to `main`.
- Actions variables: `AWS_ROLE_TO_ASSUME_PLAN`, `AWS_ROLE_TO_ASSUME_APPLY`, `AWS_REGION` (`us-east-1`).

The repository is public, so the workflows print only the list of resources and totals from `terraform plan`, not the full attribute diff. The saved plan artifact is kept for 1 day.

## Contributing

1. Install the tools: `terraform` (>= 1.5), [`tflint`](https://github.com/terraform-linters/tflint), [`terraform-docs`](https://terraform-docs.io/) and [`pre-commit`](https://pre-commit.com/).
2. Run `pre-commit install`, then `tflint --init`.
3. Make your change and add an entry under `[Unreleased]` in the module's `CHANGELOG.md`.
4. Run `pre-commit run --all-files` before opening a merge request.
5. Run `terraform init && terraform plan` in `examples/basic` against a sandbox account to check the change.
