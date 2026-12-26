terraform {
  backend "s3" {
    bucket       = "project-bedrock-tfstate-alt-soe-tin-026-0324"
    key          = "bootstrap/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
