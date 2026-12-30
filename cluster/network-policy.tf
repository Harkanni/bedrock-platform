# --- Make network policies work --------------------------------------------
#
# A NetworkPolicy is only a request: something has to enforce it. On EKS that
# is the VPC CNI, the add-on that gives pods their IP addresses, and it ignores
# policies unless told otherwise. Without this file, the rules in
# apps/retail-store/network-policies.yaml would be accepted and do nothing.
#
# The node group depends on this add-on, so nodes start with it switched on. It
# also means that on Stop the nodes go first: they need it to remove their pods.
resource "aws_eks_addon" "vpc_cni" {
  cluster_name = aws_eks_cluster.project_bedrock.name
  addon_name   = "vpc-cni"

  # Every new cluster already has a basic copy. This takes it over.
  resolve_conflicts_on_create = "OVERWRITE"

  configuration_values = jsonencode({
    enableNetworkPolicy = "true" # the add-on expects text, not true/false
  })
}
