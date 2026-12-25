terraform {
  required_version = ">= 1.10"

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

  backend "s3" {}
}

provider "aws" {
  region = "ap-northeast-1"

  default_tags {
    tags = {
      Project = "DemoCounter"
      Env     = "dev"
    }
  }
}

module "backend" {
  source = "../../modules/backend"

  env                  = "dev"
  log_lock_mode        = "GOVERNANCE"
  log_retention_days   = 1
  throttle_rate_limit  = 50
  throttle_burst_limit = 100

  # ドメインを取得してホストゾーンを作ったら有効にする
  # api_domain_name = "api.dev.democounter.jp"
}

output "api_endpoint" {
  value = module.backend.api_endpoint
}
