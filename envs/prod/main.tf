terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.4"
    }
  }

  backend "s3" {}
}

provider "aws" {
  region = "us-east-1"

  default_tags {
    tags = {
      Project     = "aws-serverless-pipeline"
      Environment = "prod"
    }
  }
}

module "pipeline" {
  source       = "../../modules/pipeline"
  environment  = "prod"
  alert_emails = var.alert_emails
}

variable "alert_emails" {
  type    = list(string)
  default = []
}

output "pipeline" {
  value = module.pipeline
}
