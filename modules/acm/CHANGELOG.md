# Changelog — `modules/acm`

All notable changes to this module are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the module uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- Public, AWS-managed ACM certificate with DNS validation for `domain_name` + `subject_alternative_names` (max 9), with `create_before_destroy`.
- Validation CNAMEs in an existing public hosted zone (`hosted_zone_id`), one per domain (`for_each` keyed by domain name; apex and wildcard share one record), with `allow_overwrite` (default true) and `validation_record_ttl` (default 60).
- Waits for issuance (`aws_acm_certificate_validation`) with a configurable `validation_timeout` (default 75m).
- Outputs: `certificate_arn` (validated), `certificate_domain_name`, `subject_alternative_names`, `certificate_domains`, `certificate_status`, `certificate_not_after` and `validation_record_fqdns`.
- `tags` must include `Owner` and `Environment` (dev/stage/prod).
- The module configures no provider; callers pass one (`aws.us_east_1` for CloudFront).
