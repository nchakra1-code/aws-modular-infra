# Changelog — `modules/eks`

All notable changes to this module are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the module uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- EKS cluster with a required `cluster_version`, `authentication_mode = API`, configurable public/private endpoint access (private only by default; public access requires `cluster_endpoint_public_access_cidrs`).
- `environment` (dev/stage/prod) added as the `Environment` tag; `tags` must include `Owner`.
- `region` pins every regional resource through the AWS provider 6 per-resource `region` argument. **Requires AWS provider >= 6.0.**
- Optional cluster and node IAM roles (`create_cluster_iam_role`, `create_node_iam_role`) or caller-supplied role ARNs.
- Access entries with EKS access policy associations (`access_entries`), and `enable_cluster_creator_admin_permissions`.
- IRSA OIDC provider (`enable_irsa`).
- Managed node groups (`node_groups`) with defaults, each with its own launch template: IMDSv2 required, encrypted gp3 root volume, tagged instances, volumes and network interfaces. `desired_size` changes after creation are ignored.
- Managed add-ons vpc-cni, coredns, kube-proxy, aws-ebs-csi-driver and eks-pod-identity-agent, each with an `enable_*` switch, at the AWS default version unless pinned in `addon_versions`.
- Module-created IAM roles for vpc-cni (`AmazonEKS_CNI_Policy`, unless `vpc_cni_iam_role_arn` is given) and the EBS CSI driver (`AmazonEBSCSIDriverPolicyV2`), using EKS Pod Identity when the agent is on, otherwise IRSA.
- Optional KMS secrets encryption (`enable_secrets_encryption`, `kms_key_arn`) and control plane logs (`cluster_enabled_log_types`, `cluster_log_retention_days`), both off by default.
- Plan-time checks: subnets belong to `vpc_id`, Environment tag matches, role ARNs present when roles aren't created, public endpoint has CIDRs, add-on roles have a way to be assumed.
