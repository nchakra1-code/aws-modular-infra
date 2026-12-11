# Environment: dev

The root module for the **dev** environment in **us-east-1**. It calls the shared modules in `../../modules`.

## What gets deployed

| Component | Module | Details |
|---|---|---|
| VPC `neelc-vpc` | `vpc` | `10.0.0.0/16`, Internet Gateway, no NAT, no private subnets |
| `subnet1` | `vpc` | `10.0.1.0/24`, us-east-1a, public, auto-assigned public IPv4 |
| `subnet2` | `vpc` | `10.0.2.0/24`, us-east-1b, public, auto-assigned public IPv4 |
| `subnet3` | `vpc` | `10.0.3.0/24`, us-east-1c, public, auto-assigned public IPv4 |
| Route tables | `vpc` | One per subnet, `0.0.0.0/0` → Internet Gateway |
| UI bucket `neelc-ui-bucket-<suffix>` | `s3` | Private, SSE-S3, no versioning, bucket policy allowing only `neelc-cloudfront` to read |
| ACM certificate | `acm` | `www.neelc.xyz` + `api.neelc.xyz`, DNS-validated, in us-east-1 (`aws.us_east_1` provider) |
| Hosted zone `neelc.xyz` | `route53` (lookup only, `create_zone = false`) | Permanent public zone created once with the AWS CLI, outside Terraform; its name servers are set at GoDaddy. Terraform adds the ACM validation CNAMEs and the www/api alias records |
| `www` / `api` records | `route53` | `A` alias records → CloudFront |
| CloudFront `neelc-cloudfront` | `cloudfront` | OAC to the UI bucket, HTTPS redirect, aliases `www.neelc.xyz` + `api.neelc.xyz` with the ACM certificate (SNI, TLSv1.2_2021), PriceClass_100. `/api/*` (GET/HEAD, not cached) → `neelc-api` through a second OAC `neelc-cloudfront-lambda` |
| Lambda `neelc-api` | `lambda` | Python 3.13, code in `lambda/neelc-api/handler.py`, execution role `neelc-api-exec`, function URL with `AWS_IAM` auth (callable only by `neelc-cloudfront`) |
| Log group `/aws/lambda/neelc-api` | `cloudwatch` | 7-day retention; `neelc-api` logs here (`lambda_use_cloudwatch = true` in `main.tf`) |
| Alarm `neelc-api-dev-errors` | `cloudwatch` | Fires on 1+ log line matching `ERROR` in 5 minutes → SNS topic `neelc-api-dev-alarms` (no subscribers) |
| Dashboard `neelc-api-dev` | `cloudwatch` | ERROR count graph + recent log events |

All resources are tagged `Owner = neelc` and `Environment = dev`. VPC flow logs are off.

The UI bucket policy is built in `main.tf` (`data.aws_iam_policy_document.ui_bucket`) from `module.cloudfront.distribution_arn`. It is attached by the S3 module (`attach_policy = true`) and allows only `neelc-cloudfront` to call `s3:GetObject`. On the first apply, Terraform creates the bucket, then the distribution (this can take several minutes), and then the policy.

### Order of creation

```
Route 53 zone neelc.xyz (existing, looked up) ─► ACM certificate ─► validation CNAMEs ─► wait for ISSUED
      ─► CloudFront (aliases + certificate) ─► www/api alias records

CloudWatch log group ─► Lambda neelc-api ─► function URL ─► CloudFront (/api/* origin)
      ─► Lambda permissions for CloudFront
```

No `depends_on` is used. Adding one to `module.route53`, `module.acm`, `module.cloudfront` or `module.lambda` would create a cycle.

### API

| URL | Result |
|---|---|
| `https://api.neelc.xyz/api/hello` (any path under `/api/`) | JSON `{"message": "Hello from Lambda, Niladri!", ...}` |
| `https://api.neelc.xyz/api/error` | HTTP 500 and an `ERROR` log line, to test the alarm |
| `https://api.neelc.xyz/` | The S3 website (both host names share the distribution) |

The function URL itself returns 403 when called directly. Only CloudFront can sign requests to it.

## State

| Setting | Value |
|---|---|
| Backend | S3 |
| Bucket | `neelc-tfstate` (created once with the AWS CLI, see Deploy step 1) |
| Key | `environment/dev/terraform.tfstate` |
| Locking | Native S3 lockfile (`use_lockfile = true`) |
| Terraform | >= 1.10 |

The state bucket is not managed by Terraform. Step 1 creates it with versioning on (to recover an older state), Block Public Access, and the S3 defaults of SSE-S3 encryption and ACLs disabled.

## Deploy

### One-time setup (already done for this account)

```bash
# State bucket (us-east-1)
aws s3api create-bucket --bucket neelc-tfstate --region us-east-1
aws s3api put-bucket-versioning --bucket neelc-tfstate \
  --versioning-configuration Status=Enabled
aws s3api put-public-access-block --bucket neelc-tfstate \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

# Permanent hosted zone. Terraform only looks it up, so destroys never change its name servers.
aws route53 create-hosted-zone --name neelc.xyz --caller-reference "neelc-xyz-$(date +%s)"
aws route53 list-hosted-zones-by-name --dns-name neelc.xyz   # note the zone ID
aws route53 get-hosted-zone --id <zone-id> --query DelegationSet.NameServers
# At GoDaddy: neelc.xyz → DNS → Nameservers → "I'll use my own nameservers",
# enter the 4 name servers, save. Check:  dig NS neelc.xyz +short
```

The GitHub Actions setup (OIDC provider, `github-terraform-plan` / `github-terraform-apply` roles, the `dev` environment) is described in the [root README](../../README.md#cicd-github-actions).

### With GitHub Actions (normal way)

1. Merge your change into `main` through a pull request. CI checks it and shows a `terraform plan`.
2. **Actions → Deploy dev → Run workflow** (branch `main`).
3. Read the resource list in the **plan** job's summary, then approve the **apply** job.
4. The apply job applies that saved plan, uploads `site/` to the bucket, invalidates CloudFront and checks that the site and `/api/hello` return HTTP 200.

On a first deploy, ACM waits until it can see the validation records through the GoDaddy delegation, so the name servers must already be set.

### From your Mac

```bash
cd environment/dev
terraform init
terraform plan
terraform apply

# Upload the site and clear the CloudFront cache
aws s3 sync site/ "s3://$(terraform output -raw ui_bucket_id)/"
aws cloudfront create-invalidation \
  --distribution-id "$(terraform output -raw cloudfront_distribution_id)" --paths "/*"
```

## Tear down

The CloudWatch module protects the log group and the SNS topic with `prevent_destroy`, so `terraform destroy` fails while they are in state. Remove them from state first, destroy, then delete them with the AWS CLI:

```bash
cd environment/dev
aws s3 rm "s3://$(terraform output -raw ui_bucket_id)" --recursive

TOPIC_ARN=$(terraform output -raw lambda_alarm_sns_topic_arn)
terraform state rm 'module.lambda_logs[0].aws_cloudwatch_log_group.this[0]' \
                   'module.lambda_logs[0].aws_sns_topic.alarms[0]'

terraform destroy

aws logs delete-log-group --log-group-name /aws/lambda/neelc-api
aws sns delete-topic --topic-arn "$TOPIC_ARN"
# The neelc-tfstate state bucket is kept; delete it separately if no longer needed.
```

`terraform destroy` removes the www/api and ACM validation records but keeps the hosted zone, because Terraform doesn't manage it. Delete the zone only if the domain is no longer used: `neelc.xyz` then stops resolving, and a new zone gets new name servers that must be set at GoDaddy again. There is no destroy workflow in CI on purpose.
