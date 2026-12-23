# Amazon EKS Module

A reusable Terraform module for an **Amazon EKS cluster** with **managed node groups**, the core **managed add-ons** (vpc-cni, coredns, kube-proxy, optionally the EBS CSI driver and the Pod Identity agent), **access entries** for kubectl access, optional **IRSA**, optional **KMS secrets encryption** and optional **control plane logs**. It's built from plain `aws_*` resources, with no external modules.

The cluster goes into an existing VPC (for example from the [`vpc` module](../vpc/README.md)). Every regional resource is created in `var.region`, whatever region the caller's provider uses.

## What it creates

```
 IAM role <cluster>-cluster ──► EKS cluster <cluster_name>  (authentication_mode = API)
                                  ├── EKS cluster security group (created by EKS)
                                  ├── access entries + access policy associations
                                  ├── IAM OIDC provider (enable_irsa)
                                  ├── add-ons before nodes: vpc-cni, kube-proxy, eks-pod-identity-agent
                                  ├── managed node groups ◄── launch template per group
                                  │     (IAM role <cluster>-node)   (IMDSv2, encrypted gp3, tags)
                                  └── add-ons after nodes: coredns, aws-ebs-csi-driver
 optional: KMS key alias/eks/<cluster> (secrets), log group /aws/eks/<cluster>/cluster
```

| Resource | When |
|---|---|
| `aws_eks_cluster` | Always |
| `aws_iam_role` `<cluster_name>-cluster` + `AmazonEKSClusterPolicy` | `create_cluster_iam_role = true` (default) |
| `aws_iam_role` `<cluster_name>-node` + `AmazonEKSWorkerNodePolicy`, `AmazonEC2ContainerRegistryReadOnly` | `create_node_iam_role = true` (default) |
| `aws_iam_openid_connect_provider` | `enable_irsa = true` (default) |
| `aws_eks_access_entry` / `aws_eks_access_policy_association` | One per entry in `access_entries` |
| `aws_launch_template` + `aws_eks_node_group` | One per entry in `node_groups` |
| `aws_eks_addon` `vpc-cni` / `coredns` / `kube-proxy` | `enable_vpc_cni` / `enable_coredns` / `enable_kube_proxy` (all default `true`) |
| `aws_eks_addon` `aws-ebs-csi-driver` + role `<cluster_name>-ebs-csi` (`AmazonEBSCSIDriverPolicyV2`) | `enable_ebs_csi_driver = true` |
| `aws_eks_addon` `eks-pod-identity-agent` | `enable_pod_identity_agent = true` |
| `aws_iam_role` `<cluster_name>-vpc-cni` (`AmazonEKS_CNI_Policy`) | `enable_vpc_cni = true` and no `vpc_cni_iam_role_arn` |
| `aws_kms_key` + `aws_kms_alias` `alias/eks/<cluster_name>` | `enable_secrets_encryption = true` and no `kms_key_arn` |
| `aws_cloudwatch_log_group` `/aws/eks/<cluster_name>/cluster` | `cluster_enabled_log_types` not empty |

## Requirements

| Name | Version |
|---|---|
| terraform | >= 1.5.0 |
| aws provider | >= 6.0 (for the per-resource `region` argument) |

The module does **not** configure providers.

## Usage

```hcl
module "vpc" {
  source = "../../modules/vpc"
  # ... at least two subnets in different Availability Zones
}

module "eks" {
  source = "../../modules/eks"

  cluster_name    = "platform-dev"
  cluster_version = "1.35"
  environment     = "dev"
  region          = "us-east-1"
  tags            = { Owner = "platform-team" }

  vpc_id     = module.vpc.vpc_id
  subnet_ids = values(module.vpc.subnet_ids) # the vpc module outputs a map

  # kubectl from the office IP only; nodes use the private endpoint
  cluster_endpoint_public_access       = true
  cluster_endpoint_public_access_cidrs = ["203.0.113.10/32"]
  cluster_endpoint_private_access      = true

  enable_pod_identity_agent = true
  enable_ebs_csi_driver     = true

  node_groups = {
    general = {} # t3.medium, ON_DEMAND, 1/2/3 nodes, 20 GiB gp3
    spot = {
      capacity_type  = "SPOT"
      instance_types = ["t3.large", "t3a.large"]
      max_size       = 5
      labels         = { lifecycle = "spot" }
      taints         = [{ key = "spot", value = "true", effect = "NO_SCHEDULE" }]
    }
  }

  access_entries = {
    readonly = {
      principal_arn = "arn:aws:iam::111122223333:role/developers"
      policy_associations = {
        view = { policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy" }
      }
    }
  }
}
```

Then connect with:

```bash
aws eks update-kubeconfig --region us-east-1 --name platform-dev
kubectl get nodes
```

## How the add-on IAM roles work

The vpc-cni and EBS CSI driver get their own IAM roles, so ordinary pods on a node can't use those permissions.

| `enable_pod_identity_agent` | `enable_irsa` | Add-on roles trust | Attached with |
|---|---|---|---|
| `true` | any | `pods.eks.amazonaws.com` (EKS Pod Identity) | `pod_identity_association` on the add-on |
| `false` | `true` | The cluster's OIDC provider, limited to the add-on's service account | `service_account_role_arn` on the add-on |
| `false` | `false` | Not possible: plan fails if the module has to create an add-on role | |

`vpc_cni_iam_role_arn` replaces the module's vpc-cni role. It must trust the same principal as the table above. With `enable_vpc_cni = false`, `AmazonEKS_CNI_Policy` goes on the node role instead, because the self-managed `aws-node` pods then use the node's credentials.

## Guidance for consuming teams

- **Endpoint access.** By default the API is private only (`cluster_endpoint_private_access = true`, `cluster_endpoint_public_access = false`), so kubectl works only from inside the VPC. To use kubectl from a laptop, turn on public access and list your IPs in `cluster_endpoint_public_access_cidrs`. Plan fails if public access is on with no CIDRs, so `0.0.0.0/0` is never opened by accident.
- **Subnets and internet access.** Nodes need to reach ECR, EKS and STS. In public subnets (like the `vpc` module creates), instances get public IPs only if the subnet auto-assigns them. In private subnets you need a NAT gateway or VPC endpoints. All subnets must be in `vpc_id`; plan checks this.
- **Who can use kubectl.** The identity that runs `terraform apply` becomes cluster-admin (`enable_cluster_creator_admin_permissions`). Add everyone else in `access_entries`. Changing `enable_cluster_creator_admin_permissions` after creation replaces the cluster.
- **Upgrades.** Change `cluster_version` by one minor version at a time. The node groups follow the control plane version automatically. Add-ons move to the AWS default version for the new Kubernetes version unless pinned in `addon_versions`. A new AWS default can also show up as an add-on update in a later plan.
- **Add-on ordering.** vpc-cni, kube-proxy and the Pod Identity agent are installed before the node groups; coredns and the EBS CSI driver after, because they need running nodes. With `node_groups = {}`, coredns and the EBS CSI driver stay degraded until nodes exist (for example Karpenter or Fargate you add yourself).
- **Node group sizes.** `desired_size` is only used at creation; later changes are ignored so a cluster autoscaler can manage it. Change `min_size`/`max_size` to resize.
- **Launch template.** Every node group uses its own launch template: IMDSv2 required (hop limit 2), encrypted gp3 root volume of `disk_size` GiB on `/dev/xvda` (the AL2023 and AL2 root device), and tags on instances, volumes and network interfaces. Changing it rolls the nodes.
- **Security groups.** Control plane and nodes share the security group EKS creates (`cluster_security_group_id` output). Extra groups go in `cluster_additional_security_group_ids` and per node group in `security_group_ids`.
- **Secrets encryption.** `enable_secrets_encryption` can't be turned off once it's on. A module-created key has rotation on and a 30-day deletion window. With your own `kms_key_arn` and your own cluster role, give that role permission to use the key.
- **Control plane logs.** Off by default. Each log type costs CloudWatch ingestion; `api`, `audit` and `authenticator` are the useful ones for security.
- **Cost.** An EKS cluster costs about $0.10 per hour on its own, plus EC2 nodes, EBS volumes and data transfer. Destroy test clusters when done.
- **Tags.** `tags` must include a non-empty `Owner`. `Environment` is added from `environment`; if you also put it in `tags`, it must match.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|---|---|---|---|:-:|
| `cluster_name` | Cluster name (1–56 chars); prefix of the IAM roles and launch templates. | `string` | n/a | yes |
| `cluster_version` | Kubernetes version, e.g. `"1.35"`. | `string` | n/a | yes |
| `environment` | `dev`, `stage` or `prod`; added as the `Environment` tag. | `string` | n/a | yes |
| `region` | Region for every regional resource. | `string` | n/a | yes |
| `vpc_id` | VPC of the cluster; all subnets must belong to it. | `string` | n/a | yes |
| `subnet_ids` | Control plane subnets and default node subnets (2+ AZs). | `list(string)` | n/a | yes |
| `tags` | Tags; must include `Owner`. | `map(string)` | n/a | yes |
| `cluster_additional_security_group_ids` | Extra security groups for the control plane. | `list(string)` | `[]` | no |
| `cluster_endpoint_public_access` | Public API endpoint. | `bool` | `false` | no |
| `cluster_endpoint_private_access` | Private API endpoint inside the VPC. | `bool` | `true` | no |
| `cluster_endpoint_public_access_cidrs` | CIDRs allowed to reach the public endpoint. Required when it's on. | `list(string)` | `[]` | no |
| `enable_cluster_creator_admin_permissions` | Make the creating identity cluster-admin. | `bool` | `true` | no |
| `access_entries` | IAM principals with Kubernetes API access and their EKS access policies. | `map(object)` | `{}` | no |
| `create_cluster_iam_role` | Create the cluster role. | `bool` | `true` | no |
| `cluster_iam_role_arn` | Existing cluster role. Required when `create_cluster_iam_role = false`. | `string` | `null` | no |
| `create_node_iam_role` | Create the node role. | `bool` | `true` | no |
| `node_iam_role_arn` | Existing node role. Required when `create_node_iam_role = false` and there are node groups. | `string` | `null` | no |
| `enable_irsa` | Create the IAM OIDC provider for IRSA. | `bool` | `true` | no |
| `node_groups` | Managed node groups by name (see the variable description for fields and defaults). | `map(object)` | `{}` | no |
| `enable_vpc_cni` | Install the vpc-cni add-on. | `bool` | `true` | no |
| `vpc_cni_iam_role_arn` | Existing role for vpc-cni; `null` = the module creates one. | `string` | `null` | no |
| `enable_coredns` | Install the coredns add-on. | `bool` | `true` | no |
| `enable_kube_proxy` | Install the kube-proxy add-on. | `bool` | `true` | no |
| `enable_ebs_csi_driver` | Install the EBS CSI driver add-on with its own role. | `bool` | `false` | no |
| `enable_pod_identity_agent` | Install the Pod Identity agent; add-on roles then use Pod Identity. | `bool` | `false` | no |
| `addon_versions` | Pinned add-on versions by add-on name. | `map(string)` | `{}` | no |
| `enable_secrets_encryption` | Encrypt Kubernetes Secrets with KMS. | `bool` | `false` | no |
| `kms_key_arn` | Existing KMS key; `null` = the module creates one. | `string` | `null` | no |
| `cluster_enabled_log_types` | Control plane log types sent to CloudWatch. | `list(string)` | `[]` | no |
| `cluster_log_retention_days` | Control plane log retention in days. | `number` | `30` | no |

## Outputs

| Name | Description |
|---|---|
| `cluster_name` | Cluster name. |
| `cluster_arn` | Cluster ARN. |
| `cluster_version` | Kubernetes version. |
| `cluster_endpoint` | Kubernetes API endpoint. |
| `cluster_certificate_authority_data` | Base64 CA data for kubeconfig and the kubernetes/helm providers. |
| `cluster_security_group_id` | Security group EKS created for the cluster. |
| `cluster_oidc_issuer_url` | OIDC issuer URL. |
| `oidc_provider_arn` | IAM OIDC provider ARN, or `null`. |
| `cluster_iam_role_arn` | Cluster role ARN. |
| `node_iam_role_arn` | Node role ARN. |
| `node_groups` | Per node group: ARN, status, launch template ID, Auto Scaling group names. |
| `addons` | Installed add-ons and their versions. |
| `vpc_cni_iam_role_arn` | vpc-cni role ARN, or `null`. |
| `ebs_csi_iam_role_arn` | EBS CSI driver role ARN, or `null`. |
| `kms_key_arn` | Secrets encryption key ARN, or `null`. |
| `cloudwatch_log_group_name` | Control plane log group, or `null`. |
<!-- END_TF_DOCS -->

## Changelog

See [CHANGELOG.md](CHANGELOG.md).
