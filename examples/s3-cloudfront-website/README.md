# Example: static website on S3 + CloudFront

This example wires the `s3` and `cloudfront` modules together. The bucket stays private, and CloudFront serves its content over HTTPS through Origin Access Control.

The bucket policy is built in `main.tf` (`data.aws_iam_policy_document.site_bucket`) from `module.site_cdn.distribution_arn`, and the S3 module attaches it (`attach_policy = true`). Only this distribution can read objects. On the first apply, Terraform creates the bucket, then the distribution (this can take several minutes), and then the policy. Don't add `depends_on` to either module block, because that creates a dependency loop.

```bash
cd examples/s3-cloudfront-website
terraform init
terraform apply

# Upload content and clear the cache
echo '<h1>Hello</h1>' > index.html
aws s3 cp index.html "s3://$(terraform output -raw bucket_id)/index.html"
aws cloudfront create-invalidation \
  --distribution-id "$(terraform output -raw distribution_id)" --paths "/*"

# Open the site (a new distribution can take a few minutes to deploy)
terraform output website_url

# Clean up: empty the bucket first, then destroy
aws s3 rm "s3://$(terraform output -raw bucket_id)" --recursive
terraform destroy
```

With a custom domain:

```bash
terraform apply \
  -var 'acm_certificate_arn=arn:aws:acm:us-east-1:111122223333:certificate/abcd-1234' \
  -var 'aliases=["www.example.com"]'
```

Then create a Route 53 alias (or CNAME) record that points the domain at the distribution.
