# Changelog — `modules/route53`

All notable changes to this module are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the module uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- Hosted zone, either created by the module (`create_zone = true`, default) or an existing zone looked up by `domain_name` + `zone_type` (`create_zone = false`) and never modified.
- `zone_type` `public` or `private`. A private zone the module creates is associated with `vpc_ids`.
- `records`: a list of simple records (`name`, `type`, `ttl` default 300, `values`) or alias records (`alias = { name, zone_id, evaluate_target_health }`). Records are keyed by full name + type, so list order doesn't matter.
- `name_servers` output, plus `zone_id`, `zone_arn`, `zone_created` and `record_fqdns`.
- `tags` must include `Owner` and `Environment` (dev/stage/prod).
