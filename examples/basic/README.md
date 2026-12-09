# Example: basic public VPC

This example creates a VPC with three public subnets across two AZs. Flow logs are optional.

```bash
cd examples/basic
terraform init
terraform plan
terraform apply

# With flow logs (log group and IAM role must already exist):
terraform apply \
  -var 'flow_log_cloudwatch_log_group_arn=arn:aws:logs:us-east-1:111122223333:log-group:/vpc/example' \
  -var 'flow_log_iam_role_arn=arn:aws:iam::111122223333:role/vpc-flow-logs'

terraform destroy
```

> **Cost note:** the example sets `map_public_ip_on_launch = true` on two subnets. AWS bills for every public IPv4 address in use.
