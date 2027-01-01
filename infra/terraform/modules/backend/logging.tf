# 送信元 IP と呼び出し先を結び付けて残さないため、Cloud Run のリクエストログは保存しない
resource "google_logging_project_exclusion" "requests" {
  project = var.project_id
  name    = "${local.name}-run-requests"
  filter  = "resource.type=\"cloud_run_revision\" AND log_id(\"run.googleapis.com/requests\")"

  depends_on = [google_project_service.this]
}

# メッセージの通報を、メールで管理者に知らせる
resource "google_monitoring_notification_channel" "reports" {
  count = var.report_email == "" || var.report_url != "" ? 0 : 1

  project      = var.project_id
  display_name = "${local.name} 通報"
  type         = "email"
  labels = {
    email_address = var.report_email
  }

  depends_on = [google_project_service.this]
}

resource "google_monitoring_alert_policy" "reports" {
  count = var.report_email == "" || var.report_url != "" ? 0 : 1

  project      = var.project_id
  display_name = "${local.name} メッセージの通報（${var.env}）"
  combiner     = "OR"

  conditions {
    display_name = "通報"
    condition_matched_log {
      filter = "resource.type=\"cloud_run_revision\" AND jsonPayload.event=\"report\""
    }
  }

  alert_strategy {
    notification_rate_limit {
      period = "300s"
    }
  }

  documentation {
    content = "内容はログの jsonPayload.message を参照。対応の手順は services/api/README.md"
  }

  notification_channels = [google_monitoring_notification_channel.reports[0].id]
}
