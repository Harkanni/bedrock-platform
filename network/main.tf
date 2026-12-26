variable "aws_region" {
  description = "AWS region for all Project Bedrock resources"
  type        = string
  default     = "us-east-1"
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

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = "bedrock-platform"
      ManagedBy = "Terraform"
    }
  }
}

# The state bucket is not declared here: bootstrap owns it. This layer only
# uses it, through backend.tf. Each resource should have exactly one owner.

# Free placeholder that proves the pipeline works. Replaced by the VPC next.
resource "aws_ssm_parameter" "pipeline_test" {
  name        = "/bedrock/pipeline-test"
  description = "Placeholder used to test the Terraform pipeline"
  type        = "String"
  value       = "v1"
}
