data "terraform_remote_state" "network" {
  backend = "s3"

  config = {
    bucket = "project-bedrock-tfstate-alt-soe-tin-026-0324"
    key    = "network/terraform.tfstate"
    region = "us-east-1"
  }
}

variable "aws_region" {
  description = "AWS region for the cluster resources"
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
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.0"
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

# Database subnet group for the RDS instance. 

resource "aws_db_subnet_group" "project_bedrock" {
  name       = "project-bedrock-db-subnet-group"
  subnet_ids = data.terraform_remote_state.network.outputs.database_subnet_ids

  tags = {
    Name = "project-bedrock-db-subnet-group"
  }
}

# Two security groups, one per database, with no rules.

resource "aws_security_group" "project_bedrock_db1_catalog" {
  name        = "project-bedrock-db1-catalog-sg"
  description = "Security group for project-bedrock-db1-catalog"
  vpc_id      = data.terraform_remote_state.network.outputs.vpc_id
}

resource "aws_security_group" "project_bedrock_db2_orders" {
  name        = "project-bedrock-db2-orders-sg"
  description = "Security group for project-bedrock-db2-orders"
  vpc_id      = data.terraform_remote_state.network.outputs.vpc_id
}

# MySQL for the catalog, version 8.4, with database name catalog.

resource "aws_db_instance" "project_bedrock_db1" {
  identifier                  = "project-bedrock-db1-catalog"
  allocated_storage           = 20
  engine                      = "mysql"
  engine_version              = "8.4"
  instance_class              = "db.t4g.micro"
  storage_encrypted           = true
  manage_master_user_password = true
  publicly_accessible         = false
  multi_az                    = false
  backup_retention_period     = 1
  storage_type                = "gp3"
  db_name                     = "catalog"
  username                    = "catalog_admin"
  db_subnet_group_name        = aws_db_subnet_group.project_bedrock.name
  vpc_security_group_ids      = [aws_security_group.project_bedrock_db1_catalog.id]
  skip_final_snapshot         = true
}

# PostgreSQL for orders, version 16, with database name orders.

resource "aws_db_instance" "project_bedrock_db2" {
  identifier                  = "project-bedrock-db2-orders"
  allocated_storage           = 20
  engine                      = "postgres"
  engine_version              = "16"
  instance_class              = "db.t4g.micro"
  storage_encrypted           = true
  manage_master_user_password = true
  publicly_accessible         = false
  multi_az                    = false
  backup_retention_period     = 1
  storage_type                = "gp3"
  db_name                     = "orders"
  username                    = "orders_admin"
  db_subnet_group_name        = aws_db_subnet_group.project_bedrock.name
  vpc_security_group_ids      = [aws_security_group.project_bedrock_db2_orders.id]
  skip_final_snapshot         = true
}

# A DynamoDB table named project-bedrock-carts, billed per request.

resource "aws_dynamodb_table" "project_bedrock_carts" {
  name         = "project-bedrock-carts"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "id"

  attribute {
    name = "id"
    type = "S"
  }

  attribute {
    name = "customerId"
    type = "S"
  }

  global_secondary_index {
    name            = "idx_global_customerId"
    projection_type = "ALL"

    key_schema {
      attribute_name = "customerId"
      key_type       = "HASH"
    }
  }

  tags = {
    Name = "project-bedrock-carts"
  }
}

# Outputs: each database's address, its secret ARN and security group ID, plus the table name and ARN.

output "project_bedrock_db1_catalog_address" {
  value = aws_db_instance.project_bedrock_db1.address
}

output "project_bedrock_db1_catalog_secret_arn" {
  value = aws_db_instance.project_bedrock_db1.master_user_secret[0].secret_arn
}

output "project_bedrock_db1_catalog_security_group_id" {
  value = aws_security_group.project_bedrock_db1_catalog.id
}

output "project_bedrock_db2_orders_address" {
  value = aws_db_instance.project_bedrock_db2.address
}

output "project_bedrock_db2_orders_secret_arn" {
  value = aws_db_instance.project_bedrock_db2.master_user_secret[0].secret_arn
}

output "project_bedrock_db2_orders_security_group_id" {
  value = aws_security_group.project_bedrock_db2_orders.id
}

output "project_bedrock_carts_table_name" {
  value = aws_dynamodb_table.project_bedrock_carts.name
}

output "project_bedrock_carts_table_arn" {
  value = aws_dynamodb_table.project_bedrock_carts.arn
}
