# --- AWS permissions for the Load Balancer Controller ----------------------
#
# The controller is a pod that watches Kubernetes for Ingresses and creates an
# AWS load balancer for each one. It is the same pattern as data-access.tf:
# a role, a policy, and an association that links them to a service account.
#
# scripts/deploy-apps.sh installs the controller itself, with Helm.

resource "aws_iam_role" "load_balancer_controller" {
  name               = "bedrock-load-balancer-controller"
  description        = "Lets the Load Balancer Controller manage load balancers"
  assume_role_policy = local.pod_identity_trust_policy
}

# The policy is the controller's official one, copied unchanged from v3.8.0:
# github.com/kubernetes-sigs/aws-load-balancer-controller docs/install/iam_policy.json
# Get the matching file again whenever the controller is upgraded.
#
# It is broad, but most changes are limited to resources that carry the
# controller's own tag, so it can't edit load balancers it didn't create.
resource "aws_iam_role_policy" "load_balancer_controller" {
  name   = "load-balancer-controller"
  role   = aws_iam_role.load_balancer_controller.id
  policy = file("${path.module}/policies/load-balancer-controller.json")
}

resource "aws_eks_pod_identity_association" "load_balancer_controller" {
  cluster_name    = aws_eks_cluster.project_bedrock.name
  namespace       = "kube-system"
  service_account = "aws-load-balancer-controller"
  role_arn        = aws_iam_role.load_balancer_controller.arn
}
