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
| Hosted zone `neelc.xyz` | `route53` | Public zone; its name servers are set at GoDaddy. Also holds the ACM validation CNAMEs |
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
Route 53 zone neelc.xyz ─► ACM certificate ─► validation CNAMEs ─► wait for ISSUED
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

```bash
# 1. One time only: create the state bucket (us-east-1)
aws s3api create-bucket --bucket neelc-tfstate --region us-east-1
aws s3api put-bucket-versioning --bucket neelc-tfstate \
  --versioning-configuration Status=Enabled
aws s3api put-public-access-block --bucket neelc-tfstate \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

# 2. Deploy the dev environment
cd environment/dev
terraform init

#    2a. First time only: create just the hosted zone and get its name servers
terraform apply -target=module.route53.aws_route53_zone.this
terraform output name_servers
#    At GoDaddy: neelc.xyz → DNS → Nameservers → "I'll use my own nameservers",
#    enter the 4 name servers above, save. Check:  dig NS neelc.xyz +short

#    2b. Everything else. ACM waits (up to 75 min) until it can see the
#        validation records through the GoDaddy delegation, then CloudFront is built.
terraform plan
terraform apply

# 3. Upload UI content and clear the CloudFront cache
aws s3 sync ./dist "s3://$(terraform output -raw ui_bucket_id)/"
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

Deleting the hosted zone stops `neelc.xyz` from resolving. A new zone gets new name servers, which must be set at GoDaddy again.
