terraform {
  required_version = ">= 1.9"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

# Route 53 is global; the provider region only matters for the API endpoint.
provider "aws" {
  region  = "us-east-1"
  profile = var.aws_profile
  default_tags {
    tags = { Project = "feature-flag-multiregion", Role = "dns" }
  }
}
