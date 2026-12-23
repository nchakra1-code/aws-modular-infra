data "aws_partition" "current" {}

locals {
  partition = data.aws_partition.current.partition
  tags      = merge(var.tags, { Environment = var.environment })

  cluster_role_arn = var.create_cluster_iam_role ? aws_iam_role.cluster[0].arn : var.cluster_iam_role_arn
  node_role_arn    = var.create_node_iam_role ? aws_iam_role.node[0].arn : var.node_iam_role_arn

  create_kms_key = var.enable_secrets_encryption && var.kms_key_arn == null
  kms_key_arn    = local.create_kms_key ? aws_kms_key.this[0].arn : var.kms_key_arn

  oidc_issuer_url  = aws_eks_cluster.this.identity[0].oidc[0].issuer
  oidc_issuer_host = replace(local.oidc_issuer_url, "https://", "")

  # Every subnet the module uses, to check they all belong to var.vpc_id.
  node_group_subnet_ids = flatten([for g in values(var.node_groups) : g.subnet_ids != null ? g.subnet_ids : []])
  all_subnet_ids        = toset(concat(var.subnet_ids, local.node_group_subnet_ids))

  # IAM roles the module creates for add-ons. They trust EKS Pod Identity when
  # the agent is on, otherwise the cluster's OIDC provider (IRSA).
  addon_roles = {
    for k, v in {
      "vpc-cni" = {
        create          = var.enable_vpc_cni && var.vpc_cni_iam_role_arn == null
        name_suffix     = "vpc-cni"
        service_account = "aws-node"
        policy          = "AmazonEKS_CNI_Policy"
      }
      "aws-ebs-csi-driver" = {
        create          = var.enable_ebs_csi_driver
        name_suffix     = "ebs-csi"
        service_account = "ebs-csi-controller-sa"
        policy          = "AmazonEBSCSIDriverPolicyV2"
      }
    } : k => v if v.create
  }

  vpc_cni_role_arn = !var.enable_vpc_cni ? null : (
    var.vpc_cni_iam_role_arn != null ? var.vpc_cni_iam_role_arn : aws_iam_role.addon["vpc-cni"].arn
  )
  ebs_csi_role_arn = var.enable_ebs_csi_driver ? aws_iam_role.addon["aws-ebs-csi-driver"].arn : null

  # before_compute add-ons are installed before the node groups, so nodes have
  # pod networking (and the Pod Identity agent) as soon as they join. The rest
  # need running nodes to become healthy, so they are installed after.
  addons = {
    for k, v in {
      "vpc-cni"                = { enabled = var.enable_vpc_cni, before_compute = true, has_role = true, service_account = "aws-node", role_arn = local.vpc_cni_role_arn }
      "kube-proxy"             = { enabled = var.enable_kube_proxy, before_compute = true, has_role = false, service_account = null, role_arn = null }
      "eks-pod-identity-agent" = { enabled = var.enable_pod_identity_agent, before_compute = true, has_role = false, service_account = null, role_arn = null }
      "coredns"                = { enabled = var.enable_coredns, before_compute = false, has_role = false, service_account = null, role_arn = null }
      "aws-ebs-csi-driver"     = { enabled = var.enable_ebs_csi_driver, before_compute = false, has_role = true, service_account = "ebs-csi-controller-sa", role_arn = local.ebs_csi_role_arn }
    } : k => v if v.enabled
  }

  access_policy_associations = merge([
    for entry_key, entry in var.access_entries : {
      for assoc_key, assoc in entry.policy_associations : "${entry_key}/${assoc_key}" => {
        entry_key     = entry_key
        principal_arn = entry.principal_arn
        policy_arn    = assoc.policy_arn
        scope_type    = assoc.scope_type
        namespaces    = assoc.namespaces
      }
    }
  ]...)
}

data "aws_subnet" "this" {
  for_each = local.all_subnet_ids

  region = var.region
  id     = each.value
}

################################################################################
# Cluster IAM role
################################################################################

data "aws_iam_policy_document" "cluster_assume" {
  statement {
    sid     = "EKSAssumeRole"
    actions = ["sts:AssumeRole", "sts:TagSession"]

    principals {
      type        = "Service"
      identifiers = ["eks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "cluster" {
  count = var.create_cluster_iam_role ? 1 : 0

  name               = "${var.cluster_name}-cluster"
  description        = "EKS cluster role for ${var.cluster_name}"
  assume_role_policy = data.aws_iam_policy_document.cluster_assume.json

  tags = merge(local.tags, { Name = "${var.cluster_name}-cluster" })
}

resource "aws_iam_role_policy_attachment" "cluster" {
  count = var.create_cluster_iam_role ? 1 : 0

  role       = aws_iam_role.cluster[0].name
  policy_arn = "arn:${local.partition}:iam::aws:policy/AmazonEKSClusterPolicy"
}

# Lets the cluster role use the secrets encryption key. Only added to a role the
# module creates; a caller-supplied role must already have these permissions.
data "aws_iam_policy_document" "cluster_kms" {
  count = var.create_cluster_iam_role && var.enable_secrets_encryption ? 1 : 0

  statement {
    sid       = "UseSecretsEncryptionKey"
    actions   = ["kms:Encrypt", "kms:Decrypt", "kms:ListGrants", "kms:DescribeKey"]
    resources = [local.kms_key_arn]
  }

  statement {
    sid       = "CreateGrantForEKS"
    actions   = ["kms:CreateGrant"]
    resources = [local.kms_key_arn]

    condition {
      test     = "Bool"
      variable = "kms:GrantIsForAWSResource"
      values   = ["true"]
    }
  }
}

resource "aws_iam_role_policy" "cluster_kms" {
  count = var.create_cluster_iam_role && var.enable_secrets_encryption ? 1 : 0

  name   = "secrets-encryption-kms"
  role   = aws_iam_role.cluster[0].id
  policy = data.aws_iam_policy_document.cluster_kms[0].json
}

################################################################################
# Secrets encryption key and control plane log group (optional)
################################################################################

resource "aws_kms_key" "this" {
  count = local.create_kms_key ? 1 : 0

  region                  = var.region
  description             = "EKS secrets encryption for ${var.cluster_name}"
  enable_key_rotation     = true
  deletion_window_in_days = 30

  tags = merge(local.tags, { Name = "${var.cluster_name}-eks-secrets" })
}

resource "aws_kms_alias" "this" {
  count = local.create_kms_key ? 1 : 0

  region        = var.region
  name          = "alias/eks/${var.cluster_name}"
  target_key_id = aws_kms_key.this[0].key_id
}

# Created before the cluster, so EKS doesn't create it with no retention.
resource "aws_cloudwatch_log_group" "this" {
  count = length(var.cluster_enabled_log_types) > 0 ? 1 : 0

  region            = var.region
  name              = "/aws/eks/${var.cluster_name}/cluster"
  retention_in_days = var.cluster_log_retention_days

  tags = merge(local.tags, { Name = "/aws/eks/${var.cluster_name}/cluster" })
}

################################################################################
# Cluster
################################################################################

resource "aws_eks_cluster" "this" {
  region   = var.region
  name     = var.cluster_name
  version  = var.cluster_version
  role_arn = local.cluster_role_arn

  # EKS installs its default vpc-cni, coredns and kube-proxy; the managed
  # add-ons below take them over (resolve_conflicts = OVERWRITE).
  bootstrap_self_managed_addons = true
  enabled_cluster_log_types     = var.cluster_enabled_log_types

  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = var.enable_cluster_creator_admin_permissions
  }

  vpc_config {
    subnet_ids              = var.subnet_ids
    security_group_ids      = var.cluster_additional_security_group_ids
    endpoint_private_access = var.cluster_endpoint_private_access
    endpoint_public_access  = var.cluster_endpoint_public_access
    public_access_cidrs     = var.cluster_endpoint_public_access ? var.cluster_endpoint_public_access_cidrs : null
  }

  dynamic "encryption_config" {
    for_each = var.enable_secrets_encryption ? [1] : []

    content {
      resources = ["secrets"]

      provider {
        key_arn = local.kms_key_arn
      }
    }
  }

  tags = merge(local.tags, { Name = var.cluster_name })

  depends_on = [
    aws_iam_role_policy_attachment.cluster,
    aws_iam_role_policy.cluster_kms,
    aws_cloudwatch_log_group.this,
  ]

  lifecycle {
    precondition {
      condition     = lookup(var.tags, "Environment", var.environment) == var.environment
      error_message = "tags[\"Environment\"] must match var.environment (or be left out; the module adds it)."
    }

    precondition {
      condition     = var.create_cluster_iam_role || var.cluster_iam_role_arn != null
      error_message = "cluster_iam_role_arn is required when create_cluster_iam_role = false."
    }

    precondition {
      condition     = var.cluster_endpoint_public_access || var.cluster_endpoint_private_access
      error_message = "At least one of cluster_endpoint_public_access and cluster_endpoint_private_access must be true."
    }

    precondition {
      condition     = !var.cluster_endpoint_public_access || length(var.cluster_endpoint_public_access_cidrs) > 0
      error_message = "cluster_endpoint_public_access_cidrs must list at least one CIDR when cluster_endpoint_public_access = true."
    }

    precondition {
      condition     = alltrue([for s in data.aws_subnet.this : s.vpc_id == var.vpc_id])
      error_message = "Every subnet in subnet_ids and in node_groups[*].subnet_ids must belong to vpc_id."
    }
  }
}

################################################################################
# IRSA: IAM OIDC provider for the cluster
################################################################################

resource "aws_iam_openid_connect_provider" "this" {
  count = var.enable_irsa ? 1 : 0

  url            = local.oidc_issuer_url
  client_id_list = ["sts.amazonaws.com"]

  tags = merge(local.tags, { Name = "${var.cluster_name}-irsa" })
}

################################################################################
# Access entries
################################################################################

resource "aws_eks_access_entry" "this" {
  for_each = var.access_entries

  region            = var.region
  cluster_name      = aws_eks_cluster.this.name
  principal_arn     = each.value.principal_arn
  kubernetes_groups = each.value.kubernetes_groups
  type              = "STANDARD"

  tags = local.tags
}

resource "aws_eks_access_policy_association" "this" {
  for_each = local.access_policy_associations

  region        = var.region
  cluster_name  = aws_eks_cluster.this.name
  principal_arn = each.value.principal_arn
  policy_arn    = each.value.policy_arn

  access_scope {
    type       = each.value.scope_type
    namespaces = each.value.scope_type == "namespace" ? each.value.namespaces : null
  }

  depends_on = [aws_eks_access_entry.this]
}

################################################################################
# Node IAM role
################################################################################

data "aws_iam_policy_document" "node_assume" {
  statement {
    sid     = "EC2AssumeRole"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "node" {
  count = var.create_node_iam_role ? 1 : 0

  name               = "${var.cluster_name}-node"
  description        = "EKS node role for ${var.cluster_name}"
  assume_role_policy = data.aws_iam_policy_document.node_assume.json

  tags = merge(local.tags, { Name = "${var.cluster_name}-node" })
}

# AmazonEKS_CNI_Policy goes on the node role only when the vpc-cni managed
# add-on is off: the self-managed aws-node pods then use the node's credentials.
resource "aws_iam_role_policy_attachment" "node" {
  for_each = var.create_node_iam_role ? toset(concat(
    ["AmazonEKSWorkerNodePolicy", "AmazonEC2ContainerRegistryReadOnly"],
    var.enable_vpc_cni ? [] : ["AmazonEKS_CNI_Policy"],
  )) : toset([])

  role       = aws_iam_role.node[0].name
  policy_arn = "arn:${local.partition}:iam::aws:policy/${each.value}"
}

################################################################################
# Add-on IAM roles (vpc-cni, EBS CSI driver)
################################################################################

data "aws_iam_policy_document" "addon_assume" {
  for_each = local.addon_roles

  dynamic "statement" {
    for_each = var.enable_pod_identity_agent ? [1] : []

    content {
      sid     = "EKSPodIdentity"
      actions = ["sts:AssumeRole", "sts:TagSession"]

      principals {
        type        = "Service"
        identifiers = ["pods.eks.amazonaws.com"]
      }
    }
  }

  dynamic "statement" {
    for_each = !var.enable_pod_identity_agent && var.enable_irsa ? [1] : []

    content {
      sid     = "IRSA"
      actions = ["sts:AssumeRoleWithWebIdentity"]

      principals {
        type        = "Federated"
        identifiers = [aws_iam_openid_connect_provider.this[0].arn]
      }

      condition {
        test     = "StringEquals"
        variable = "${local.oidc_issuer_host}:sub"
        values   = ["system:serviceaccount:kube-system:${each.value.service_account}"]
      }

      condition {
        test     = "StringEquals"
        variable = "${local.oidc_issuer_host}:aud"
        values   = ["sts.amazonaws.com"]
      }
    }
  }
}

resource "aws_iam_role" "addon" {
  for_each = local.addon_roles

  name               = "${var.cluster_name}-${each.value.name_suffix}"
  description        = "${each.key} add-on role for EKS cluster ${var.cluster_name}"
  assume_role_policy = data.aws_iam_policy_document.addon_assume[each.key].json

  tags = merge(local.tags, { Name = "${var.cluster_name}-${each.value.name_suffix}" })

  lifecycle {
    precondition {
      condition     = var.enable_pod_identity_agent || var.enable_irsa
      error_message = "The ${each.key} role needs enable_pod_identity_agent = true or enable_irsa = true (or pass your own role for vpc-cni)."
    }
  }
}

resource "aws_iam_role_policy_attachment" "addon" {
  for_each = local.addon_roles

  role       = aws_iam_role.addon[each.key].name
  policy_arn = "arn:${local.partition}:iam::aws:policy/${each.value.policy}"
}

################################################################################
# Add-ons
################################################################################

# Version AWS marks as default for this Kubernetes version, unless pinned in addon_versions.
data "aws_eks_addon_version" "this" {
  for_each = { for k, v in local.addons : k => v if !contains(keys(var.addon_versions), k) }

  region             = var.region
  addon_name         = each.key
  kubernetes_version = var.cluster_version
  most_recent        = false
}

resource "aws_eks_addon" "before_compute" {
  for_each = { for k, v in local.addons : k => v if v.before_compute }

  region        = var.region
  cluster_name  = aws_eks_cluster.this.name
  addon_name    = each.key
  addon_version = try(var.addon_versions[each.key], data.aws_eks_addon_version.this[each.key].version)

  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  service_account_role_arn = each.value.has_role && !var.enable_pod_identity_agent ? each.value.role_arn : null

  dynamic "pod_identity_association" {
    for_each = each.value.has_role && var.enable_pod_identity_agent ? [1] : []

    content {
      role_arn        = each.value.role_arn
      service_account = each.value.service_account
    }
  }

  tags = local.tags

  depends_on = [aws_iam_role_policy_attachment.addon]
}

resource "aws_eks_addon" "this" {
  for_each = { for k, v in local.addons : k => v if !v.before_compute }

  region        = var.region
  cluster_name  = aws_eks_cluster.this.name
  addon_name    = each.key
  addon_version = try(var.addon_versions[each.key], data.aws_eks_addon_version.this[each.key].version)

  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  service_account_role_arn = each.value.has_role && !var.enable_pod_identity_agent ? each.value.role_arn : null

  dynamic "pod_identity_association" {
    for_each = each.value.has_role && var.enable_pod_identity_agent ? [1] : []

    content {
      role_arn        = each.value.role_arn
      service_account = each.value.service_account
    }
  }

  tags = local.tags

  depends_on = [
    aws_iam_role_policy_attachment.addon,
    aws_eks_node_group.this,
  ]
}

################################################################################
# Managed node groups
################################################################################

# One launch template per node group: IMDSv2 only, encrypted gp3 root volume,
# and tags on the instances and volumes.
resource "aws_launch_template" "node" {
  for_each = var.node_groups

  region                 = var.region
  name                   = "${var.cluster_name}-${each.key}"
  description            = "EKS node group ${each.key} of ${var.cluster_name}"
  update_default_version = true

  # Left unset when there are no extra groups, so EKS attaches the cluster
  # security group itself. Otherwise the cluster group must be listed too.
  vpc_security_group_ids = length(each.value.security_group_ids) > 0 ? concat(
    [aws_eks_cluster.this.vpc_config[0].cluster_security_group_id],
    each.value.security_group_ids,
  ) : null

  block_device_mappings {
    device_name = "/dev/xvda"

    ebs {
      volume_size           = each.value.disk_size
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  dynamic "tag_specifications" {
    for_each = toset(["instance", "volume", "network-interface"])

    content {
      resource_type = tag_specifications.value
      tags          = merge(local.tags, each.value.tags, { Name = "${var.cluster_name}-${each.key}" })
    }
  }

  tags = merge(local.tags, each.value.tags, { Name = "${var.cluster_name}-${each.key}" })
}

resource "aws_eks_node_group" "this" {
  for_each = var.node_groups

  region          = var.region
  cluster_name    = aws_eks_cluster.this.name
  node_group_name = each.key
  node_role_arn   = local.node_role_arn
  subnet_ids      = each.value.subnet_ids != null ? each.value.subnet_ids : var.subnet_ids
  version         = aws_eks_cluster.this.version

  ami_type       = each.value.ami_type
  capacity_type  = each.value.capacity_type
  instance_types = each.value.instance_types
  labels         = each.value.labels

  scaling_config {
    min_size     = each.value.min_size
    desired_size = each.value.desired_size
    max_size     = each.value.max_size
  }

  update_config {
    max_unavailable = each.value.max_unavailable
  }

  launch_template {
    id      = aws_launch_template.node[each.key].id
    version = aws_launch_template.node[each.key].latest_version
  }

  dynamic "taint" {
    for_each = each.value.taints

    content {
      key    = taint.value.key
      value  = taint.value.value
      effect = taint.value.effect
    }
  }

  tags = merge(local.tags, each.value.tags, { Name = "${var.cluster_name}-${each.key}" })

  depends_on = [
    aws_iam_role_policy_attachment.node,
    aws_eks_addon.before_compute,
  ]

  lifecycle {
    ignore_changes = [scaling_config[0].desired_size]

    precondition {
      condition     = local.node_role_arn != null
      error_message = "node_iam_role_arn is required when create_node_iam_role = false and node_groups is not empty."
    }
  }
}
