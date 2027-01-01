# 送信元 IP と呼び出し先を結び付けて残さないため、Cloud Run のリクエストログは保存しない
resource "google_logging_project_exclusion" "requests" {
  project = var.project_id
  name    = "${local.name}-run-requests"
  filter  = "resource.type=\"cloud_run_revision\" AND log_id(\"run.googleapis.com/requests\")"

  depends_on = [google_project_service.this]
}

# 通報を管理者に知らせる。report_url があれば通報は Apps Script がメールするので、ここではその失敗だけを知らせる
resource "google_monitoring_notification_channel" "reports" {
  count = var.report_email == "" ? 0 : 1

  project      = var.project_id
  display_name = "${local.name} 通報"
  type         = "email"
  labels = {
    email_address = var.report_email
  }

  depends_on = [google_project_service.this]
}

resource "google_monitoring_alert_policy" "reports" {
  count = var.report_email == "" ? 0 : 1

  project      = var.project_id
  display_name = "${local.name} ${var.report_url == "" ? "メッセージの通報" : "通報のメールの送信失敗"}（${var.env}）"
  combiner     = "OR"

  conditions {
    display_name = var.report_url == "" ? "通報" : "送信失敗"
    condition_matched_log {
      filter = "resource.type=\"cloud_run_revision\" AND jsonPayload.event=\"${var.report_url == "" ? "report" : "report_failed"}\""
    }
  }

  alert_strategy {
    notification_rate_limit {
      period = "300s"
    }
  }

  documentation {
    content = var.report_url == "" ? "内容はログの jsonPayload.message を参照。対応の手順は services/api/README.md" : "通報のメールを送れませんでした。Apps Script の配置と合言葉を確かめてください（apps/contact/README.md）"
  }

  notification_channels = [google_monitoring_notification_channel.reports[0].id]
}
