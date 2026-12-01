terraform {
  required_version = ">= 1.14.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.80"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }
}

provider "aws" {
  region            = var.aws_region
  s3_use_path_style = true

  default_tags {
    tags = {
      Project     = var.project_name
      ManagedBy   = "terraform-bootstrap"
      Environment = "shared"
    }
  }
}
