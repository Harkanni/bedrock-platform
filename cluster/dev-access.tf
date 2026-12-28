
# Developer IAM role
resource "aws_iam_role" "bedrock_dev_view" {
  name = "bedrock-dev-view"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"

    Statement = [{
      Effect = "Allow"

      Principal = {
        AWS = var.admin_principal_arn
      }

      Action = "sts:AssumeRole"
    }]
  })
}

# Attach AWS ReadOnlyAccess
resource "aws_iam_role_policy_attachment" "bedrock_dev_view_readonly" {
  role       = aws_iam_role.bedrock_dev_view.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

# Explicitly deny reading objects in the Terraform state bucket
resource "aws_iam_policy" "bedrock_dev_view_deny_s3_get" {
  name        = "bedrock-dev-view-deny-s3-get"
  description = "Deny reading objects in the Bedrock Terraform state bucket"

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [{
      Effect = "Deny"

      Action = [
        "s3:GetObject",
        "s3:GetObjectVersion",
      ]

      Resource = [
        "arn:aws:s3:::project-bedrock-tfstate-alt-soe-tin-026-0324/*"
      ]
    }]
  })
}

# Attach explicit deny policy
resource "aws_iam_role_policy_attachment" "bedrock_dev_view_deny_s3_get" {
  role       = aws_iam_role.bedrock_dev_view.name
  policy_arn = aws_iam_policy.bedrock_dev_view_deny_s3_get.arn
}

# Register developer role with EKS
resource "aws_eks_access_entry" "dev_view" {
  cluster_name  = aws_eks_cluster.project_bedrock.name
  principal_arn = aws_iam_role.bedrock_dev_view.arn
  type          = "STANDARD"
}

# Restrict Kubernetes viewing permissions to retail-app namespace
resource "aws_eks_access_policy_association" "dev_view" {
  cluster_name  = aws_eks_cluster.project_bedrock.name
  principal_arn = aws_eks_access_entry.dev_view.principal_arn

  policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy"

  access_scope {
    type       = "namespace"
    namespaces = ["retail-app"]
  }
}
