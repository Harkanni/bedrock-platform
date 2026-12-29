# --- Autoscaling -----------------------------------------------------------
#
# Two separate systems work together:
#
#   more traffic --> pods get busy --> HPA adds pods
#                                        |  no room left? pods stay Pending
#                                        v
#                       Cluster Autoscaler adds a node (up to max_size, 4)
#
# The HPA settings are in apps/retail-store/values.yaml.

# Tells Kubernetes how much CPU each pod is using. The HPA needs these numbers.
resource "aws_eks_addon" "metrics_server" {
  cluster_name = aws_eks_cluster.project_bedrock.name
  addon_name   = "metrics-server"

  depends_on = [aws_eks_node_group.project_bedrock]
}

# --- AWS permissions for the Cluster Autoscaler ----------------------------
#
# The same pattern as the other pods: a role, a policy and an association.
# scripts/deploy-apps.sh installs the autoscaler itself, with Helm.

resource "aws_iam_role" "cluster_autoscaler" {
  name               = "bedrock-cluster-autoscaler"
  description        = "Lets the Cluster Autoscaler add and remove nodes"
  assume_role_policy = local.pod_identity_trust_policy
}

resource "aws_iam_role_policy" "cluster_autoscaler" {
  name = "scale-nodes"
  role = aws_iam_role.cluster_autoscaler.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # Looking is allowed everywhere: AWS can't limit most of these actions
        # to one group.
        Sid    = "Look"
        Effect = "Allow"
        Action = [
          "autoscaling:DescribeAutoScalingGroups",
          "autoscaling:DescribeAutoScalingInstances",
          "autoscaling:DescribeLaunchConfigurations",
          "autoscaling:DescribeScalingActivities",
          "ec2:DescribeImages",
          "ec2:DescribeInstanceTypes",
          "ec2:DescribeLaunchTemplateVersions",
          "ec2:GetInstanceTypesFromInstanceRequirements",
          "eks:DescribeNodegroup",
        ]
        Resource = "*"
      },
      {
        # Changing is only allowed on our own nodes. EKS puts this tag on the
        # node group's Auto Scaling group.
        Sid    = "ChangeOurNodesOnly"
        Effect = "Allow"
        Action = [
          "autoscaling:SetDesiredCapacity",
          "autoscaling:TerminateInstanceInAutoScalingGroup",
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:ResourceTag/k8s.io/cluster-autoscaler/${aws_eks_cluster.project_bedrock.name}" = "owned"
          }
        }
      },
    ]
  })
}

resource "aws_eks_pod_identity_association" "cluster_autoscaler" {
  cluster_name    = aws_eks_cluster.project_bedrock.name
  namespace       = "kube-system"
  service_account = "cluster-autoscaler"
  role_arn        = aws_iam_role.cluster_autoscaler.arn
}
