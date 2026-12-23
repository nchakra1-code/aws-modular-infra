output "cluster_name" {
  description = "Name of the EKS cluster."
  value       = aws_eks_cluster.this.name
}

output "cluster_arn" {
  description = "ARN of the EKS cluster."
  value       = aws_eks_cluster.this.arn
}

output "cluster_version" {
  description = "Kubernetes version of the control plane."
  value       = aws_eks_cluster.this.version
}

output "cluster_endpoint" {
  description = "Kubernetes API endpoint."
  value       = aws_eks_cluster.this.endpoint
}

output "cluster_certificate_authority_data" {
  description = "Base64-encoded certificate authority data, for kubeconfig and the kubernetes/helm providers."
  value       = aws_eks_cluster.this.certificate_authority[0].data
}

output "cluster_security_group_id" {
  description = "Security group EKS created for the control plane and nodes."
  value       = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
}

output "cluster_oidc_issuer_url" {
  description = "OIDC issuer URL of the cluster."
  value       = local.oidc_issuer_url
}

output "oidc_provider_arn" {
  description = "ARN of the IAM OIDC provider for IRSA (null when enable_irsa = false)."
  value       = try(aws_iam_openid_connect_provider.this[0].arn, null)
}

output "cluster_iam_role_arn" {
  description = "ARN of the cluster IAM role (created or passed in)."
  value       = local.cluster_role_arn
}

output "node_iam_role_arn" {
  description = "ARN of the node IAM role (created or passed in)."
  value       = local.node_role_arn
}

output "node_groups" {
  description = "Node groups by name: arn, status, launch template ID and the Auto Scaling group names."
  value = {
    for k, ng in aws_eks_node_group.this : k => {
      arn                     = ng.arn
      status                  = ng.status
      launch_template_id      = aws_launch_template.node[k].id
      autoscaling_group_names = flatten([for r in ng.resources : [for a in r.autoscaling_groups : a.name]])
    }
  }
}

output "addons" {
  description = "Installed managed add-ons and their versions."
  value       = { for k, a in merge(aws_eks_addon.before_compute, aws_eks_addon.this) : k => a.addon_version }
}

output "vpc_cni_iam_role_arn" {
  description = "IAM role used by the vpc-cni add-on (null when enable_vpc_cni = false)."
  value       = local.vpc_cni_role_arn
}

output "ebs_csi_iam_role_arn" {
  description = "IAM role used by the EBS CSI driver (null when enable_ebs_csi_driver = false)."
  value       = local.ebs_csi_role_arn
}

output "kms_key_arn" {
  description = "KMS key used for secrets encryption (null when enable_secrets_encryption = false)."
  value       = var.enable_secrets_encryption ? local.kms_key_arn : null
}

output "cloudwatch_log_group_name" {
  description = "Control plane log group (null when cluster_enabled_log_types is empty)."
  value       = try(aws_cloudwatch_log_group.this[0].name, null)
}
