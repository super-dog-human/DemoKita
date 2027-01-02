# 事前に services/api で npm run build を実行しておく
data "archive_file" "source" {
  type        = "zip"
  source_dir  = "${path.module}/../../../../services/api/dist"
  output_path = "${path.root}/.build/api.zip"
}

resource "google_storage_bucket_object" "source" {
  bucket = google_storage_bucket.source.name
  name   = "api-${data.archive_file.source.output_md5}.zip"
  source = data.archive_file.source.output_path
}

locals {
  common_environment = {
    APP_ENV        = var.env
    LOG_BUCKET     = google_storage_bucket.logs.name
    HEATMAP_BUCKET = google_storage_bucket.heatmap.name
  }

  functions = {
    api = {
      # 掲載の依頼は、AI がページを読むのを待つ
      timeout       = 60
      max_instances = var.max_instances
      concurrency   = 80
      secrets       = local.secrets
      environment = merge(local.common_environment, {
        APPLE_TEAM_ID      = var.apple_team_id
        APPLE_BUNDLE_ID    = var.apple_bundle_id
        DEVICECHECK_KEY_ID = var.devicecheck_key_id
        REPORT_URL         = var.report_url
        AUTO_PUBLISH       = tostring(var.auto_publish)
      })
    }
    aggregator = {
      timeout       = 120
      max_instances = 1
      concurrency   = 1
      secrets       = {}
      environment   = local.common_environment
    }
  }
}

resource "google_cloudfunctions2_function" "this" {
  for_each = local.functions

  project  = var.project_id
  name     = "${local.name}-${each.key}"
  location = var.region

  build_config {
    runtime         = "nodejs24"
    entry_point     = each.key
    service_account = google_service_account.this["build"].id

    source {
      storage_source {
        bucket = google_storage_bucket.source.name
        object = google_storage_bucket_object.source.name
      }
    }
  }

  service_config {
    service_account_email            = google_service_account.this[each.key].email
    available_memory                 = "256Mi"
    available_cpu                    = each.value.concurrency > 1 ? "1" : "0.167"
    timeout_seconds                  = each.value.timeout
    max_instance_count               = each.value.max_instances
    max_instance_request_concurrency = each.value.concurrency
    environment_variables            = each.value.environment

    dynamic "secret_environment_variables" {
      for_each = each.value.secrets

      content {
        project_id = var.project_id
        key        = secret_environment_variables.key
        secret     = secret_environment_variables.value
        version    = "latest"
      }
    }
  }

  depends_on = [
    google_project_iam_member.build,
    google_secret_manager_secret_iam_member.api,
    google_firestore_database.app,
  ]
}

# アプリはログインなしで呼ぶので公開する。本人の確認はアプリ側の認証で行う
resource "google_cloud_run_v2_service_iam_member" "api" {
  project  = var.project_id
  location = var.region
  name     = google_cloudfunctions2_function.this["api"].name
  role     = "roles/run.invoker"
  member   = "allUsers"
}

resource "google_cloud_run_v2_service_iam_member" "aggregator" {
  project  = var.project_id
  location = var.region
  name     = google_cloudfunctions2_function.this["aggregator"].name
  role     = "roles/run.invoker"
  member   = google_service_account.this["scheduler"].member
}

resource "google_cloud_scheduler_job" "aggregator" {
  project   = var.project_id
  region    = var.region
  name      = "${local.name}-aggregator"
  schedule  = "*/5 * * * *"
  time_zone = "Asia/Tokyo"

  http_target {
    http_method = "POST"
    uri         = google_cloudfunctions2_function.this["aggregator"].service_config[0].uri

    oidc_token {
      service_account_email = google_service_account.this["scheduler"].email
    }
  }

  depends_on = [google_project_service.this]
}
