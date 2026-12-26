resource "google_service_account" "this" {
  for_each = toset(["api", "aggregator", "scheduler", "build"])

  project    = var.project_id
  account_id = "${local.name}-${each.value}"

  depends_on = [google_project_service.this]
}

resource "google_project_iam_member" "firestore" {
  for_each = toset(["api", "aggregator"])

  project = var.project_id
  role    = "roles/datastore.user"
  member  = google_service_account.this[each.value].member
}

resource "google_project_iam_member" "build" {
  project = var.project_id
  role    = "roles/cloudbuild.builds.builder"
  member  = google_service_account.this["build"].member
}

# api は確定した時系列を読むだけ
resource "google_storage_bucket_iam_member" "api_heatmap" {
  bucket = google_storage_bucket.heatmap.name
  role   = "roles/storage.objectViewer"
  member = google_service_account.this["api"].member
}

# 認証ログは、追加と読み取りだけ
resource "google_storage_bucket_iam_member" "aggregator_logs" {
  for_each = toset(["roles/storage.objectCreator", "roles/storage.objectViewer"])

  bucket = google_storage_bucket.logs.name
  role   = each.value
  member = google_service_account.this["aggregator"].member
}

resource "google_storage_bucket_iam_member" "aggregator_heatmap" {
  bucket = google_storage_bucket.heatmap.name
  role   = "roles/storage.objectUser"
  member = google_service_account.this["aggregator"].member
}

resource "google_secret_manager_secret_iam_member" "api" {
  for_each = local.secrets

  project   = var.project_id
  secret_id = each.value
  role      = "roles/secretmanager.secretAccessor"
  member    = google_service_account.this["api"].member
}
