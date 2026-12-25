variable "env" {
  description = "環境名（dev, prod）"
  type        = string
}

variable "log_lock_mode" {
  description = "認証ログの Object Lock モード。COMPLIANCE は保持期間中だれも削除できない"
  type        = string
  default     = "GOVERNANCE"

  validation {
    condition     = contains(["GOVERNANCE", "COMPLIANCE"], var.log_lock_mode)
    error_message = "GOVERNANCE か COMPLIANCE を指定してください。"
  }
}

variable "log_retention_days" {
  description = "認証ログの保持日数"
  type        = number
}

variable "throttle_rate_limit" {
  description = "API 全体の定常リクエスト数（毎秒）"
  type        = number
}

variable "throttle_burst_limit" {
  description = "API 全体のバースト上限"
  type        = number
}

variable "api_domain_name" {
  description = "API の独自ドメイン。null なら作らない"
  type        = string
  default     = null
}

variable "dns_zone_name" {
  description = "api_domain_name を登録する Route 53 ホストゾーン"
  type        = string
  default     = "democounter.jp"
}
