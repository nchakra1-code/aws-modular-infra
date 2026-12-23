################################################################################
# Cluster
################################################################################

variable "cluster_name" {
  description = "EKS cluster name. Also the prefix of the IAM roles, launch templates and log group the module creates."
  type        = string

  validation {
    # 56 chars so that "<cluster_name>-vpc-cni" etc. fit the 64-char IAM role name limit.
    condition     = can(regex("^[a-zA-Z0-9][a-zA-Z0-9_-]{0,55}$", var.cluster_name))
    error_message = "cluster_name must be 1-56 characters of letters, digits, hyphens and underscores, starting with a letter or digit."
  }
}

variable "cluster_version" {
  description = "Kubernetes version of the control plane, e.g. \"1.35\". No default on purpose: upgrades are always an explicit change."
  type        = string

  validation {
    condition     = can(regex("^1\\.[0-9]+$", var.cluster_version))
    error_message = "cluster_version must look like \"1.35\"."
  }
}

variable "environment" {
  description = "Environment: dev, stage or prod. Added to every resource as the Environment tag."
  type        = string

  validation {
    condition     = contains(["dev", "stage", "prod"], var.environment)
    error_message = "environment must be one of: dev, stage, prod."
  }
}

variable "region" {
  description = "AWS region for every regional resource (cluster, node groups, add-ons, KMS, logs), whatever region the provider is configured with. IAM is global."
  type        = string

  validation {
    condition     = can(regex("^[a-z]{2}(-gov)?-[a-z]+-[0-9]$", var.region))
    error_message = "region must be an AWS region code, e.g. us-east-1."
  }
}

################################################################################
# Network
################################################################################

variable "vpc_id" {
  description = "ID of the VPC the cluster runs in. Every subnet in subnet_ids (and in node group subnet_ids) must belong to it; plan fails otherwise."
  type        = string

  validation {
    condition     = can(regex("^vpc-[0-9a-f]{8,17}$", var.vpc_id))
    error_message = "vpc_id must be a VPC ID, e.g. vpc-0123456789abcdef0."
  }
}

variable "subnet_ids" {
  description = "Subnets for the control plane network interfaces, and the default subnets for node groups. At least two, in different Availability Zones."
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "subnet_ids must contain at least two subnets (EKS needs two Availability Zones)."
  }

  validation {
    condition     = alltrue([for s in var.subnet_ids : can(regex("^subnet-[0-9a-f]{8,17}$", s))])
    error_message = "subnet_ids must contain subnet IDs, e.g. subnet-0123456789abcdef0."
  }
}

variable "cluster_additional_security_group_ids" {
  description = "Extra security groups for the control plane network interfaces. The security group EKS creates for the cluster is always attached."
  type        = list(string)
  default     = []
}

################################################################################
# API endpoint
################################################################################

variable "cluster_endpoint_public_access" {
  description = "true = the Kubernetes API endpoint is reachable from the internet (limited to cluster_endpoint_public_access_cidrs)."
  type        = bool
  default     = false
}

variable "cluster_endpoint_private_access" {
  description = "true = the Kubernetes API endpoint is reachable from inside the VPC. Nodes then talk to the API privately."
  type        = bool
  default     = true
}

variable "cluster_endpoint_public_access_cidrs" {
  description = "CIDR blocks allowed to reach the public endpoint. Required (non-empty) when cluster_endpoint_public_access = true, so 0.0.0.0/0 is never opened by accident."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for c in var.cluster_endpoint_public_access_cidrs : can(cidrhost(c, 0))])
    error_message = "cluster_endpoint_public_access_cidrs must contain valid IPv4 CIDR blocks, e.g. 203.0.113.10/32."
  }
}

################################################################################
# Cluster access (access entries, authentication_mode = API)
################################################################################

variable "enable_cluster_creator_admin_permissions" {
  description = "true = the IAM identity that creates the cluster gets cluster-admin through an access entry. Changing it later replaces the cluster."
  type        = bool
  default     = true
}

variable "access_entries" {
  description = <<-EOT
    IAM principals that get access to the Kubernetes API, keyed by a name of your choice:
      principal_arn       - IAM role or user ARN
      kubernetes_groups   - optional Kubernetes groups (for your own RBAC bindings)
      policy_associations - optional map of EKS access policies:
          policy_arn  - e.g. arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy
          scope_type  - "cluster" (default) or "namespace"
          namespaces  - required when scope_type = "namespace"
  EOT
  type = map(object({
    principal_arn     = string
    kubernetes_groups = optional(list(string), [])
    policy_associations = optional(map(object({
      policy_arn = string
      scope_type = optional(string, "cluster")
      namespaces = optional(list(string), [])
    })), {})
  }))
  default = {}

  validation {
    condition = alltrue(flatten([
      for e in values(var.access_entries) : [
        for p in values(e.policy_associations) :
        contains(["cluster", "namespace"], p.scope_type) && (p.scope_type == "cluster" || length(p.namespaces) > 0)
      ]
    ]))
    error_message = "Each policy association needs scope_type \"cluster\" or \"namespace\", and namespaces when scope_type = \"namespace\"."
  }
}

################################################################################
# IAM roles
################################################################################

variable "create_cluster_iam_role" {
  description = "true = create the cluster role \"<cluster_name>-cluster\" with AmazonEKSClusterPolicy. false = use cluster_iam_role_arn."
  type        = bool
  default     = true
}

variable "cluster_iam_role_arn" {
  description = "Existing cluster role ARN. Required when create_cluster_iam_role = false."
  type        = string
  default     = null
}

variable "create_node_iam_role" {
  description = "true = create the node role \"<cluster_name>-node\" with AmazonEKSWorkerNodePolicy and AmazonEC2ContainerRegistryReadOnly. false = use node_iam_role_arn."
  type        = bool
  default     = true
}

variable "node_iam_role_arn" {
  description = "Existing node role ARN. Required when create_node_iam_role = false and node_groups is not empty."
  type        = string
  default     = null
}

variable "enable_irsa" {
  description = "true = create an IAM OIDC provider for the cluster so service accounts can assume IAM roles (IRSA)."
  type        = bool
  default     = true
}

################################################################################
# Node groups
################################################################################

variable "node_groups" {
  description = <<-EOT
    EKS managed node groups, keyed by node group name. Every field is optional:
      instance_types     - default ["t3.medium"]
      capacity_type      - ON_DEMAND (default) or SPOT
      ami_type           - default AL2023_x86_64_STANDARD
      min_size / desired_size / max_size - default 1 / 2 / 3
      disk_size          - root volume in GiB, encrypted gp3, default 20
      max_unavailable    - nodes replaced at once during updates, default 1
      subnet_ids         - default: the cluster's subnet_ids
      security_group_ids - extra security groups; the cluster security group is always kept
      labels             - Kubernetes labels
      taints             - list of { key, value, effect = NO_SCHEDULE | NO_EXECUTE | PREFER_NO_SCHEDULE }
      tags               - extra tags for this group and its instances
    desired_size is only used at creation; later changes (e.g. by the cluster autoscaler) are ignored.
  EOT
  type = map(object({
    instance_types     = optional(list(string), ["t3.medium"])
    capacity_type      = optional(string, "ON_DEMAND")
    ami_type           = optional(string, "AL2023_x86_64_STANDARD")
    min_size           = optional(number, 1)
    desired_size       = optional(number, 2)
    max_size           = optional(number, 3)
    disk_size          = optional(number, 20)
    max_unavailable    = optional(number, 1)
    subnet_ids         = optional(list(string))
    security_group_ids = optional(list(string), [])
    labels             = optional(map(string), {})
    taints = optional(list(object({
      key    = string
      value  = optional(string)
      effect = string
    })), [])
    tags = optional(map(string), {})
  }))
  default = {}

  validation {
    condition     = alltrue([for k in keys(var.node_groups) : can(regex("^[a-zA-Z0-9][a-zA-Z0-9_-]{0,62}$", k))])
    error_message = "node_groups keys are node group names: 1-63 letters, digits, hyphens and underscores."
  }

  validation {
    condition     = alltrue([for g in values(var.node_groups) : contains(["ON_DEMAND", "SPOT"], g.capacity_type)])
    error_message = "capacity_type must be ON_DEMAND or SPOT."
  }

  validation {
    condition     = alltrue([for g in values(var.node_groups) : g.min_size >= 0 && g.min_size <= g.desired_size && g.desired_size <= g.max_size && g.max_size >= 1])
    error_message = "Each node group needs 0 <= min_size <= desired_size <= max_size, and max_size >= 1."
  }

  validation {
    condition     = alltrue([for g in values(var.node_groups) : g.disk_size >= 1 && g.max_unavailable >= 1])
    error_message = "disk_size and max_unavailable must be at least 1."
  }

  validation {
    condition = alltrue(flatten([
      for g in values(var.node_groups) : [for t in g.taints : contains(["NO_SCHEDULE", "NO_EXECUTE", "PREFER_NO_SCHEDULE"], t.effect)]
    ]))
    error_message = "taint effect must be NO_SCHEDULE, NO_EXECUTE or PREFER_NO_SCHEDULE."
  }
}

################################################################################
# Add-ons
################################################################################

variable "enable_vpc_cni" {
  description = "true = install the vpc-cni managed add-on (pod networking). Its IAM role is vpc_cni_iam_role_arn, or one the module creates."
  type        = bool
  default     = true
}

variable "vpc_cni_iam_role_arn" {
  description = <<-EOT
    Existing IAM role for the vpc-cni add-on (service account kube-system/aws-node). null = the module
    creates "<cluster_name>-vpc-cni" with AmazonEKS_CNI_Policy. The role must trust pods.eks.amazonaws.com
    when enable_pod_identity_agent = true, or the cluster's OIDC provider otherwise.
  EOT
  type        = string
  default     = null
}

variable "enable_coredns" {
  description = "true = install the coredns managed add-on (cluster DNS). Needs at least one node group to become healthy."
  type        = bool
  default     = true
}

variable "enable_kube_proxy" {
  description = "true = install the kube-proxy managed add-on."
  type        = bool
  default     = true
}

variable "enable_ebs_csi_driver" {
  description = "true = install the aws-ebs-csi-driver managed add-on, with an IAM role \"<cluster_name>-ebs-csi\" the module creates."
  type        = bool
  default     = false
}

variable "enable_pod_identity_agent" {
  description = "true = install the eks-pod-identity-agent add-on; the vpc-cni and EBS CSI roles then use EKS Pod Identity instead of IRSA."
  type        = bool
  default     = false
}

variable "addon_versions" {
  description = "Pin add-on versions by add-on name, e.g. { \"vpc-cni\" = \"v1.23.3-eksbuild.3\" }. Add-ons not listed use the version AWS marks as default for cluster_version."
  type        = map(string)
  default     = {}

  validation {
    condition     = alltrue([for k in keys(var.addon_versions) : contains(["vpc-cni", "coredns", "kube-proxy", "aws-ebs-csi-driver", "eks-pod-identity-agent"], k)])
    error_message = "addon_versions keys must be: vpc-cni, coredns, kube-proxy, aws-ebs-csi-driver, eks-pod-identity-agent."
  }
}

################################################################################
# Secrets encryption and control plane logs (both off by default)
################################################################################

variable "enable_secrets_encryption" {
  description = "true = encrypt Kubernetes Secrets with KMS (kms_key_arn, or a key the module creates). Can't be turned off again once on."
  type        = bool
  default     = false
}

variable "kms_key_arn" {
  description = "Existing KMS key ARN for secrets encryption. null = the module creates one with rotation on. The cluster role must be allowed to use it."
  type        = string
  default     = null
}

variable "cluster_enabled_log_types" {
  description = "Control plane log types sent to CloudWatch (/aws/eks/<cluster_name>/cluster). Empty = no logging. Allowed: api, audit, authenticator, controllerManager, scheduler."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for t in var.cluster_enabled_log_types : contains(["api", "audit", "authenticator", "controllerManager", "scheduler"], t)])
    error_message = "cluster_enabled_log_types may contain only: api, audit, authenticator, controllerManager, scheduler."
  }
}

variable "cluster_log_retention_days" {
  description = "Retention of the control plane log group, in days."
  type        = number
  default     = 30

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.cluster_log_retention_days)
    error_message = "cluster_log_retention_days must be a CloudWatch retention value, e.g. 7, 14, 30, 90, 365."
  }
}

################################################################################
# Tagging
################################################################################

variable "tags" {
  description = <<-EOT
    Tags applied to every resource the module creates. Must include a non-empty Owner.
    Environment is added from var.environment; if tags also sets it, the two must match.
  EOT
  type        = map(string)

  validation {
    condition     = try(length(trimspace(var.tags["Owner"])) > 0, false)
    error_message = "tags must include a non-empty \"Owner\" tag."
  }
}
