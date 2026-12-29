# --- Log groups for everything running in the cluster ----------------------
#
# The CloudWatch add-on (cluster/logging.tf) sends logs here. The groups live
# in data/ so that they are kept when the cluster is stopped: logs matter most
# when the thing that wrote them is gone.
#
# The add-on would create missing groups by itself, but would keep the logs
# forever, and Terraform wouldn't know about them.

locals {
  # The add-on chooses these names, so they must match exactly.
  cluster_log_groups = toset([
    "application", # what our pods print: look here first
    "dataplane",   # Kubernetes' own parts on each node, such as kubelet
    "host",        # the nodes' operating system
    "performance", # CPU, memory and restart numbers, used for metrics
  ])
}

resource "aws_cloudwatch_log_group" "cluster" {
  for_each = local.cluster_log_groups

  name              = "/aws/containerinsights/project-bedrock-cluster/${each.key}"
  retention_in_days = 7
}
