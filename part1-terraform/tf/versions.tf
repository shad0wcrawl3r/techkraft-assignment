# versions.tf — Terraform settings: version pins + remote state backend

terraform {
  required_version = ">= 1.7.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.60" # pinned: prevents breaking changes / supply-chain drift
    }
  }

  # Remote state: encrypted, locked, team-safe (fixes: local plaintext state)
  backend "s3" {
    bucket         = "techkraft-tfstate-prod"
    key            = "core/terraform.tfstate"
    region         = "ap-south-1"
    dynamodb_table = "techkraft-tf-locks"
    encrypt        = true
  }
}
