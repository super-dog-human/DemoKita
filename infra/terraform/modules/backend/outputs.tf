output "api_url" {
  value = google_cloudfunctions2_function.this["api"].service_config[0].uri
}

output "log_bucket" {
  value = google_storage_bucket.logs.name
}
