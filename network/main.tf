variable "aws_region" {
  description = "AWS region for all Project Bedrock resources"
  type        = string
  default     = "us-east-1"
}

variable "network_state_bucket_name" {
  description = "Globally-unique name for the Terraform remote state bucket"
  type        = string
  default     = "project-bedrock-tfstate-alt-soe-tin-026-0324"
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

resource "aws_s3_bucket" "tf_state" {
  bucket = var.network_state_bucket_name

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "tf_state" {
  bucket = aws_s3_bucket.tf_state.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "tf_state" {
  bucket = aws_s3_bucket.tf_state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "tf_state" {
  bucket = aws_s3_bucket.tf_state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_ssm_parameter" "network_state_bucket_name" {
  name        = "/bedrock/pipeline-test"
  description = "The S3 bucket used for Terraform remote state"
  type        = "String"
  value       = aws_s3_bucket.tf_state.bucket
}

output "network_state_bucket_name" {
  value       = aws_s3_bucket.tf_state.bucket
  description = "The S3 bucket used for Terraform remote state"
}

output "network_state_bucket_arn" {
  value       = aws_s3_bucket.tf_state.arn
  description = "The ARN of the S3 bucket used for Terraform remote state"
}

output "network_state_bucket_region" {
  value       = aws_s3_bucket.tf_state.region
  description = "The AWS region of the S3 bucket used for Terraform remote state"
}
