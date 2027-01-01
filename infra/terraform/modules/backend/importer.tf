# democalendar.jp の当日のデモを、1 時間ごとに取り込む。calendar_import が false の間は、何も作らない
locals {
  importer = var.calendar_import ? 1 : 0
}

resource "google_service_account" "importer" {
  count = local.importer

  project    = var.project_id
  account_id = "${local.name}-importer"

  depends_on = [google_project_service.this]
}

resource "google_project_iam_member" "importer_firestore" {
  count = local.importer

  project = var.project_id
  role    = "roles/datastore.user"
  member  = google_service_account.importer[0].member
}

resource "google_cloudfunctions2_function" "importer" {
  count = local.importer

  project  = var.project_id
  name     = "${local.name}-importer"
  location = var.region

  build_config {
    runtime         = "nodejs24"
    entry_point     = "importer"
    service_account = google_service_account.this["build"].id

    source {
      storage_source {
        bucket = google_storage_bucket.source.name
        object = google_storage_bucket_object.source.name
      }
    }
  }

  service_config {
    service_account_email            = google_service_account.importer[0].email
    available_memory                 = "256Mi"
    available_cpu                    = "0.167"
    timeout_seconds                  = 120
    max_instance_count               = 1
    max_instance_request_concurrency = 1
  }

  depends_on = [google_project_iam_member.build, google_firestore_database.app]
}

resource "google_cloud_run_v2_service_iam_member" "importer" {
  count = local.importer

  project  = var.project_id
  location = var.region
  name     = google_cloudfunctions2_function.importer[0].name
  role     = "roles/run.invoker"
  member   = google_service_account.this["scheduler"].member
}

resource "google_cloud_scheduler_job" "importer" {
  count = local.importer

  project   = var.project_id
  region    = var.region
  name      = "${local.name}-importer"
  schedule  = "15 * * * *" # 日付が変わった直後は、掲載側の切り替えと重なりうるので避ける
  time_zone = "Asia/Tokyo"

  http_target {
    http_method = "POST"
    uri         = google_cloudfunctions2_function.importer[0].service_config[0].uri

    oidc_token {
      service_account_email = google_service_account.this["scheduler"].email
    }
  }

  depends_on = [google_project_service.this]
}

# 失敗は report_email に知らせる。関数が動かなかった場合も分かるように、定期実行の失敗も拾う。
# 毎時の失敗で何通も届かないように、間隔を空ける
resource "google_monitoring_alert_policy" "importer" {
  count = var.calendar_import && var.report_email != "" ? 1 : 0

  project      = var.project_id
  display_name = "${local.name} デモの取り込みの失敗（${var.env}）"
  combiner     = "OR"

  conditions {
    display_name = "取り込みの失敗"
    condition_matched_log {
      filter = "severity>=ERROR AND ((resource.type=\"cloud_run_revision\" AND resource.labels.service_name=\"${local.name}-importer\") OR (resource.type=\"cloud_scheduler_job\" AND resource.labels.job_id=\"${local.name}-importer\"))"
      label_extractors = {
        reason = "EXTRACT(jsonPayload.message)"
      }
    }
  }

  alert_strategy {
    notification_rate_limit {
      period = "21600s"
    }
  }

  documentation {
    content = "理由: $${log.extracted_label.reason}\n対応は services/api/README.md の「デモの取り込み」を参照"
  }

  notification_channels = [google_monitoring_notification_channel.reports[0].id]
}
