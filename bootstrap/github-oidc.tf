# --- GitHub Actions -> AWS login, without stored keys ----------------------
#
# How it works:
#   1. A workflow job asks GitHub for a signed token. The token's "sub"
#      (subject) says which repo, and which event or environment, it is for.
#   2. The job sends that token to AWS STS and asks to assume a role.
#   3. AWS checks the signature (the provider below), then the role's trust
#      policy. If both pass, STS returns credentials that expire.
#
# These live in bootstrap, not the main layer, so the pipeline never manages
# or destroys the roles it logs in with.

# GitHub's permanent ID numbers for the owner and repo. They are public, not
# secret. If someone else later registers the same names, their IDs differ,
# so their tokens won't match.
variable "github_owner" {
  description = "GitHub account that owns the repo, in name@id form"
  type        = string
  default     = "Harkanni@67793955"
}

variable "github_repo" {
  description = "GitHub repo allowed to log in to AWS, in name@id form"
  type        = string
  default     = "bedrock-platform@1512513330"
}

locals {
  github_oidc_host = "token.actions.githubusercontent.com"
  github_subject   = "repo:${var.github_owner}/${var.github_repo}"
}

# Tells AWS to accept tokens signed by GitHub. This grants no access by
# itself: each role's trust policy decides which tokens may use that role.
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://${local.github_oidc_host}"
  client_id_list = ["sts.amazonaws.com"]
}

# --- Plan role: pull requests, read-only -----------------------------------

resource "aws_iam_role" "github_plan" {
  name        = "bedrock-github-plan"
  description = "Read-only role for terraform plan on pull requests"

  # Trust policy: WHO may use this role.
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = aws_iam_openid_connect_provider.github.arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        # StringEquals, not StringLike with "*": only this exact subject.
        StringEquals = {
          "${local.github_oidc_host}:aud" = "sts.amazonaws.com"
          "${local.github_oidc_host}:sub" = "${local.github_subject}:pull_request"
        }
      }
    }]
  })
}

# Permission policies: WHAT the role may do once assumed.
# ReadOnlyAccess can read S3 objects, including Terraform state. That is why
# passwords must stay out of state.
resource "aws_iam_role_policy_attachment" "github_plan_read_only" {
  role       = aws_iam_role.github_plan.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

# terraform plan takes the state lock, which means creating and deleting a
# .tflock file. This allows that, but not writing the state file itself.
resource "aws_iam_role_policy" "github_plan_state_lock" {
  name = "terraform-state-lock"
  role = aws_iam_role.github_plan.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["s3:PutObject", "s3:DeleteObject"]
      Resource = "${aws_s3_bucket.tf_state.arn}/*.tflock"
    }]
  })
}

# --- Apply role: the "production" environment only -------------------------

resource "aws_iam_role" "github_apply" {
  name        = "bedrock-github-apply"
  description = "Admin role for terraform apply, production environment only"

  # This subject has no branch in it. The "main only" rule and the manual
  # approval are settings on the GitHub environment, so both must be set there.
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = aws_iam_openid_connect_provider.github.arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "${local.github_oidc_host}:aud" = "sts.amazonaws.com"
          "${local.github_oidc_host}:sub" = "${local.github_subject}:environment:production"
        }
      }
    }]
  })
}

# Trade-off: later stages create VPCs, IAM roles, EKS and RDS, so this starts
# broad and relies on the strict trust policy above. Narrow it once we know
# which permissions the project really uses.
resource "aws_iam_role_policy_attachment" "github_apply_admin" {
  role       = aws_iam_role.github_apply.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}

# --- Copy these into GitHub as repository variables ------------------------

output "github_plan_role_arn" {
  description = "Value for the AWS_PLAN_ROLE_ARN repository variable"
  value       = aws_iam_role.github_plan.arn
}

output "github_apply_role_arn" {
  description = "Value for the AWS_APPLY_ROLE_ARN repository variable"
  value       = aws_iam_role.github_apply.arn
}
