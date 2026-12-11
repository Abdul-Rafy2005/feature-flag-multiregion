terraform {
  required_version = ">= 1.9"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
  # Local state: one person, short-lived stacks. Never commit *.tfstate.
}

provider "aws" {
  region  = var.region
  profile = var.aws_profile
  default_tags {
    tags = {
      Project = "feature-flag-multiregion"
      Role    = "secondary"
    }
  }
}
