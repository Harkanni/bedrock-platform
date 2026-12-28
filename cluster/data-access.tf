# --- Connecting the cluster to the data layer ------------------------------
#
# Anything that uses a database needs two separate things:
#   1. A network path: a security group rule (part 1 below).
#   2. Permission: a password, or an IAM role (parts 2 and 3).
#
# DynamoDB is reached through the gateway endpoint in the network layer, so
# it needs no security group rule here, only permission.

data "terraform_remote_state" "data" {
  backend = "s3"

  config = {
    bucket = "project-bedrock-tfstate-alt-soe-tin-026-0324"
    key    = "data/terraform.tfstate"
    region = "us-east-1"
  }
}

locals {
  data_layer = data.terraform_remote_state.data.outputs

  # EKS creates this group and attaches it to every node in our node group.
  # Pods share their node's group, so this means "anything in the cluster".
  cluster_security_group_id = aws_eks_cluster.project_bedrock.vpc_config[0].cluster_security_group_id
}

# --- 1. Network path: cluster -> databases ---------------------------------
#
# These rules live here, not in data/. AWS won't delete a security group that
# another group's rule still refers to, so if data/ owned them, stopping the
# cluster would get stuck. Here they are destroyed before the cluster is.
#
# They name the cluster's security group instead of an IP range, so they stay
# correct as nodes and pods come and go.

resource "aws_vpc_security_group_ingress_rule" "catalog_mysql" {
  security_group_id            = local.data_layer.project_bedrock_db1_catalog_security_group_id
  description                  = "MySQL from the EKS cluster"
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
  referenced_security_group_id = local.cluster_security_group_id
}

resource "aws_vpc_security_group_ingress_rule" "orders_postgres" {
  security_group_id            = local.data_layer.project_bedrock_db2_orders_security_group_id
  description                  = "PostgreSQL from the EKS cluster"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  referenced_security_group_id = local.cluster_security_group_id
}

# --- Trust policy shared by both pod roles ---------------------------------
#
# WHO may use these roles: the EKS Pod Identity service, on behalf of a pod.
# Which pod gets which role is decided by the associations below, not here.
# TagSession lets EKS label each session with the cluster, namespace and pod.

locals {
  pod_identity_trust_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "pods.eks.amazonaws.com" }
      Action    = ["sts:AssumeRole", "sts:TagSession"]
    }]
  })
}

# --- 2. Carts pod -> DynamoDB ----------------------------------------------
#
# No password: DynamoDB checks IAM on every request, so the role is enough.

resource "aws_iam_role" "carts" {
  name               = "bedrock-carts"
  description        = "Lets the carts pod use its DynamoDB table"
  assume_role_policy = local.pod_identity_trust_policy
}

resource "aws_iam_role_policy" "carts_dynamodb" {
  name = "carts-table"
  role = aws_iam_role.carts.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "dynamodb:GetItem",
        "dynamodb:PutItem",
        "dynamodb:UpdateItem",
        "dynamodb:DeleteItem",
        "dynamodb:Query",
      ]
      # An index has its own ARN. Without the second line, finding a cart by
      # customer fails with AccessDenied even though the table is allowed.
      Resource = [
        local.data_layer.project_bedrock_carts_table_arn,
        "${local.data_layer.project_bedrock_carts_table_arn}/index/*",
      ]
    }]
  })
}

# The link: pods using this service account in this namespace get this role.
# The names must match the ones the app is deployed with in Stage 5. They
# don't have to exist yet.
resource "aws_eks_pod_identity_association" "carts" {
  cluster_name    = aws_eks_cluster.project_bedrock.name
  namespace       = "retail-app"
  service_account = "carts"
  role_arn        = aws_iam_role.carts.arn
}

# --- 3. External Secrets -> the two database passwords ---------------------
#
# External Secrets copies the passwords from Secrets Manager into Kubernetes
# Secrets, and copies them again after RDS rotates them. The catalog and
# orders pods read those, so they need no AWS permissions of their own.
#
# Trade-off: one role can read both passwords, so this tool must be trusted
# with both. It can't read any other secret in the account.

resource "aws_iam_role" "external_secrets" {
  name               = "bedrock-external-secrets"
  description        = "Lets External Secrets read the two database passwords"
  assume_role_policy = local.pod_identity_trust_policy
}

resource "aws_iam_role_policy" "external_secrets_read" {
  name = "read-database-secrets"
  role = aws_iam_role.external_secrets.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "secretsmanager:GetSecretValue",
        "secretsmanager:DescribeSecret",
      ]
      Resource = [
        local.data_layer.project_bedrock_db1_catalog_secret_arn,
        local.data_layer.project_bedrock_db2_orders_secret_arn,
      ]
    }]
  })
}

resource "aws_eks_pod_identity_association" "external_secrets" {
  cluster_name    = aws_eks_cluster.project_bedrock.name
  namespace       = "external-secrets"
  service_account = "external-secrets"
  role_arn        = aws_iam_role.external_secrets.arn
}
