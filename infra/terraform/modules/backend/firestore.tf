resource "google_firestore_database" "app" {
  project     = var.project_id
  name        = "(default)"
  location_id = var.region
  type        = "FIRESTORE_NATIVE"

  point_in_time_recovery_enablement = local.staging ? "POINT_IN_TIME_RECOVERY_DISABLED" : "POINT_IN_TIME_RECOVERY_ENABLED"
  delete_protection_state           = local.staging ? "DELETE_PROTECTION_DISABLED" : "DELETE_PROTECTION_ENABLED"

  depends_on = [google_project_service.this]
}

# 期限を過ぎた項目を消す
resource "google_firestore_field" "ttl" {
  project    = var.project_id
  database   = google_firestore_database.app.name
  collection = "items"
  field      = "ttl"

  ttl_config {}

  # 時刻順に増える値の索引は書き込みが偏るので、作らない
  index_config {}
}
