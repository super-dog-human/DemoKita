locals {
  name    = "demokita"
  staging = var.env == "staging"

  services = [
    "artifactregistry", "cloudbuild", "cloudfunctions", "cloudscheduler", "firestore",
    "iam", "logging", "monitoring", "run", "secretmanager", "storage",
  ]

  # 秘密の値は手で登録する（state に残さないため）。staging だけ開発用の合言葉を使う
  secrets = merge(
    { SESSION_TOKEN_KEY = "demokita-session-token-key" },
    local.staging ? { DEV_ACCESS_KEY = "demokita-dev-access-key" } : {},
    var.devicecheck_key_id == "" ? {} : { DEVICECHECK_KEY = "demokita-devicecheck-key" },
    var.report_url == "" ? {} : { REPORT_TOKEN = "demokita-report-token" },
    var.gemini_secret == "" ? {} : { GEMINI_API_KEY = var.gemini_secret },
  )
}

resource "google_project_service" "this" {
  for_each = toset(local.services)

  project            = var.project_id
  service            = "${each.value}.googleapis.com"
  disable_on_destroy = false
}
