data "terraform_remote_state" "network" {
  backend = "s3"

  config = {
    bucket = "project-bedrock-tfstate-alt-soe-tin-026-0324"
    key    = "network/terraform.tfstate"
    region = "us-east-1"
  }
}

variable "admin_principal_arn" {
  description = "Permanent ARN of the IAM user or role that gets kubectl admin access"
  type        = string
  sensitive   = true # keeps your IAM name out of public pull request comments

  validation {
    condition = can(regex(
      "^arn:aws:iam::[0-9]{12}:(user|role)/",
      var.admin_principal_arn
    ))

    error_message = "Use a permanent IAM user or role ARN, not a temporary sts session ARN."
  }
}

terraform {
  required_version = "~> 1.11"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

variable "aws_region" {
  description = "AWS region for the cluster resources"
  type        = string
  default     = "us-east-1"
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = "bedrock-platform"
      ManagedBy = "Terraform"
    }
  }
}

resource "aws_iam_role" "eks_cluster_role" {
  name = "project-bedrock-eks-cluster-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "eks.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role" "eks_node_group_role" {
  name = "project-bedrock-eks-node-group-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "eks_cluster_policy_attachment" {
  role       = aws_iam_role.eks_cluster_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
}

resource "aws_iam_role_policy_attachment" "eks_worker_node_policy_attachment" {
  role       = aws_iam_role.eks_node_group_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
}

resource "aws_iam_role_policy_attachment" "eks_cni_policy_attachment" {
  role       = aws_iam_role.eks_node_group_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
}

resource "aws_iam_role_policy_attachment" "eks_registry_policy_attachment" {
  role       = aws_iam_role.eks_node_group_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}

resource "aws_cloudwatch_log_group" "eks_cluster" {
  name              = "/aws/eks/project-bedrock-cluster/cluster"
  retention_in_days = 14
}

data "aws_iam_role" "github_apply" {
  name = "bedrock-github-apply"
}

resource "aws_eks_cluster" "project_bedrock" {
  name     = "project-bedrock-cluster"
  version  = "1.35"
  role_arn = aws_iam_role.eks_cluster_role.arn

  enabled_cluster_log_types = [
    "api",
    "audit",
    "authenticator",
    "controllerManager",
    "scheduler"
  ]

  vpc_config {
    subnet_ids              = data.terraform_remote_state.network.outputs.private_subnet_ids # Verify exact output key name
    endpoint_private_access = true
    endpoint_public_access  = true
  }

  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = false
  }

  depends_on = [
    aws_cloudwatch_log_group.eks_cluster,
    aws_iam_role_policy_attachment.eks_cluster_policy_attachment,
  ]
}

# Admin Access Entry for your current IAM user/role
resource "aws_eks_access_entry" "admin_self" {
  cluster_name  = aws_eks_cluster.project_bedrock.name
  principal_arn = var.admin_principal_arn
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "admin_self" {
  cluster_name  = aws_eks_cluster.project_bedrock.name
  principal_arn = aws_eks_access_entry.admin_self.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }
}

# Admin Access Entry for bedrock-github-apply
resource "aws_eks_access_entry" "github_apply" {
  cluster_name  = aws_eks_cluster.project_bedrock.name
  principal_arn = data.aws_iam_role.github_apply.arn
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "github_apply" {
  cluster_name  = aws_eks_cluster.project_bedrock.name
  principal_arn = aws_eks_access_entry.github_apply.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }
}

# 1. Variable for Node Group Instance Type
variable "node_instance_type" {
  description = "EC2 instance type for the EKS managed node group"
  type        = string
  default     = "t3.medium"
}

# 2. Managed Node Group in Private Subnets (2 desired, min 2, max 4)
resource "aws_eks_node_group" "project_bedrock" {
  cluster_name    = aws_eks_cluster.project_bedrock.name
  node_group_name = "project-bedrock-node-group"
  node_role_arn   = aws_iam_role.eks_node_group_role.arn
  subnet_ids      = data.terraform_remote_state.network.outputs.private_subnet_ids # Match your network state output key

  instance_types = [var.node_instance_type]

  scaling_config {
    desired_size = 2
    min_size     = 2
    max_size     = 4
  }

  update_config {
    max_unavailable = 1
  }

  # The Cluster Autoscaler changes this number while the cluster runs. Without
  # this, the next merge would set it back to 2 in the middle of a busy period.
  lifecycle {
    ignore_changes = [scaling_config[0].desired_size]
  }

  depends_on = [
    aws_iam_role_policy_attachment.eks_worker_node_policy_attachment,
    aws_iam_role_policy_attachment.eks_cni_policy_attachment,
    aws_iam_role_policy_attachment.eks_registry_policy_attachment,
    aws_eks_addon.vpc_cni # see network-policy.tf
  ]
}

# 3. EKS Pod Identity Agent Add-on
resource "aws_eks_addon" "pod_identity_agent" {
  cluster_name = aws_eks_cluster.project_bedrock.name
  addon_name   = "eks-pod-identity-agent"

  depends_on = [
    aws_eks_node_group.project_bedrock
  ]
}

# 4. Outputs
output "cluster_name" {
  description = "Name of the EKS cluster"
  value       = aws_eks_cluster.project_bedrock.name
}

output "cluster_endpoint" {
  description = "Endpoint URL for the EKS Kubernetes API server"
  value       = aws_eks_cluster.project_bedrock.endpoint
}


