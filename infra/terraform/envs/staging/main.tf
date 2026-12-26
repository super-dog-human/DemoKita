terraform {
  required_version = ">= 1.10"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 7.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.0"
    }
  }

  backend "gcs" {}
}

provider "google" {
  project = var.project_id
  region  = "asia-northeast1"

  default_labels = {
    project = "demolog"
    env     = "staging"
  }
}

variable "project_id" {
  type = string
}

variable "report_email" {
  type    = string
  default = ""
}

variable "apple_team_id" {
  type    = string
  default = ""
}

variable "devicecheck_key_id" {
  type    = string
  default = ""
}

variable "maps_web_key" {
  type    = string
  default = ""
}

module "backend" {
  source = "../../modules/backend"

  env                = "staging"
  project_id         = var.project_id
  report_email       = var.report_email
  log_retention_days = 1
  max_instances      = 3
  apple_team_id      = var.apple_team_id
  apple_bundle_id    = "jp.demolog.app.staging"
  maps_web_key       = var.maps_web_key
  devicecheck_key_id = var.devicecheck_key_id
}

output "api_url" {
  value = module.backend.api_url
}
