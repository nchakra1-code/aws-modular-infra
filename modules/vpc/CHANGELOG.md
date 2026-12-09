# Changelog — `modules/vpc`

All notable changes to this module are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the module uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- VPC with configurable IPv4 CIDR, DNS support and DNS hostnames.
- Public subnets created from an explicit map keyed by subnet name, with per-subnet `map_public_ip_on_launch` (default `false`) and per-subnet tags.
- Internet Gateway.
- One route table per subnet, each with a `0.0.0.0/0` route to the Internet Gateway.
- Optional VPC Flow Log to an existing CloudWatch Log Group, using a caller-supplied IAM role (defaults: `ALL` traffic, 600s aggregation).
- Default security group locked down (all rules removed).
- Mandatory `Owner` and `Environment` (`dev`/`stage`/`prod`) tags, enforced by validation.
