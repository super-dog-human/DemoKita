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

variable "apple_team_id" {
  type = string
}

variable "devicecheck_key_id" {
  type = string
}

module "backend" {
  source = "../../modules/backend"

  env                  = "dev"
  log_lock_mode        = "GOVERNANCE"
  log_retention_days   = 1
  throttle_rate_limit  = 50
  throttle_burst_limit = 100
  apple_team_id        = var.apple_team_id
  apple_environment    = "development"
  devicecheck_key_id   = var.devicecheck_key_id

  # ドメインを取得してホストゾーンを作ったら有効にする
  # api_domain_name = "api.dev.democounter.jp"
}

output "api_endpoint" {
  value = module.backend.api_endpoint
}
