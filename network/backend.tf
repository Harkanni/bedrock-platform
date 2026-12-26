terraform {
  backend "s3" {
    bucket       = "project-bedrock-tfstate-alt-soe-tin-026-0324"
    key          = "network/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
