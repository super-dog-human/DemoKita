variable "env" {
  description = "環境名（staging, production）"
  type        = string

  validation {
    condition     = contains(["staging", "production"], var.env)
    error_message = "staging か production を指定してください。"
  }
}

variable "project_id" {
  description = "環境ごとに分けた Google Cloud プロジェクト"
  type        = string
}

variable "region" {
  type    = string
  default = "asia-northeast1"
}

variable "report_email" {
  description = "通報の通知先。リポジトリに残さないため、terraform.tfvars に書く。空なら通知しない（staging だけ）"
  type        = string

  validation {
    condition     = var.env == "staging" || var.report_email != "" || var.report_url != ""
    error_message = "production では通報の通知先が必要です。"
  }
}

variable "report_url" {
  description = "通報のメールを送る Apps Script の URL（apps/contact）。合言葉は Secret Manager の demolog-report-token。空ならログのアラートで知らせる"
  type        = string
  default     = ""
}

variable "log_retention_days" {
  description = "認証ログの保持日数。この間は上書きも削除もできない"
  type        = number
}

variable "log_retention_locked" {
  description = "true にすると保持の設定を短くも外しもできなくなる。元に戻せない"
  type        = bool
  default     = false
}

variable "max_instances" {
  description = "API の同時起動数の上限。想定外の呼び出しで費用が膨らまないようにする"
  type        = number
}

variable "apple_team_id" {
  description = "Apple Developer のチーム ID。空なら App Attest と DeviceCheck を使わない（staging だけ）"
  type        = string
  default     = ""
}

variable "apple_bundle_id" {
  type    = string
  default = "jp.demokita.app"
}

variable "devicecheck_key_id" {
  description = "DeviceCheck 用の鍵の ID。空なら使わない（staging だけ）。秘密鍵の中身は Secret Manager に登録する"
  type        = string
  default     = ""
}

variable "gemini" {
  description = "掲載の依頼を Gemini で判定するか。先に Secret Manager の demolog-gemini-key に API キーを登録する。false なら人がすべて確認する"
  type        = bool
  default     = false
}

variable "auto_publish" {
  description = "判定と確認を通った依頼を、人の承認なしで掲載するか"
  type        = bool
  default     = false
}
