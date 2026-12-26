# 確定した認証ログ。保持期間の間は上書きも削除もできない
resource "google_storage_bucket" "logs" {
  project                     = var.project_id
  name                        = "${var.project_id}-logs"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  retention_policy {
    retention_period = var.log_retention_days * 24 * 60 * 60
    is_locked        = var.log_retention_locked
  }

  depends_on = [google_project_service.this]
}

# 5分ごとのヒートマップ（ID なし）と、Web 向けの時系列データ。
# 公開に問題があれば消せるように、保持の設定はしない
resource "google_storage_bucket" "heatmap" {
  project                     = var.project_id
  name                        = "${var.project_id}-heatmap"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  depends_on = [google_project_service.this]
}

# 関数のソース
resource "google_storage_bucket" "source" {
  project                     = var.project_id
  name                        = "${var.project_id}-source"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  lifecycle_rule {
    condition {
      age = 30
    }
    action {
      type = "Delete"
    }
  }

  depends_on = [google_project_service.this]
}
