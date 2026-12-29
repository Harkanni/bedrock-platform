# --- Sending logs and metrics to CloudWatch --------------------------------
#
#   pods print --> log files on the node --Fluent Bit--> CloudWatch Logs
#
# The add-on runs two things on every node (each is a DaemonSet):
#   - Fluent Bit sends the logs.
#   - The CloudWatch agent sends CPU, memory and restart numbers.
#
# The log groups they write to are in data/logs.tf.

resource "aws_iam_role" "cloudwatch_agent" {
  name               = "bedrock-cloudwatch-agent"
  description        = "Lets the CloudWatch add-on send logs and metrics"
  assume_role_policy = local.pod_identity_trust_policy
}

# AWS's ready-made policy for this agent.
resource "aws_iam_role_policy_attachment" "cloudwatch_agent" {
  role       = aws_iam_role.cloudwatch_agent.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
}

resource "aws_eks_addon" "cloudwatch" {
  cluster_name = aws_eks_cluster.project_bedrock.name
  addon_name   = "amazon-cloudwatch-observability"

  # The add-on creates its own Pod Identity link. Fluent Bit and the agent
  # both use this service account.
  pod_identity_association {
    role_arn        = aws_iam_role.cloudwatch_agent.arn
    service_account = "cloudwatch-agent"
  }

  # By default the add-on also adds tracing code to our Java and Node.js pods
  # (Application Signals). That changes the store and costs extra, and we only
  # want logs and metrics.
  configuration_values = jsonencode({
    manager = {
      applicationSignals = {
        autoMonitor = {
          monitorAllServices = false
        }
      }
    }
  })

  # Pods only get a Pod Identity role if everything is ready before they start:
  # nodes to run on, the agent that hands out credentials, and the policy.
  depends_on = [
    aws_eks_node_group.project_bedrock,
    aws_eks_addon.pod_identity_agent,
    aws_iam_role_policy_attachment.cloudwatch_agent,
  ]
}
