# 確定した認証ログ。Object Lock で上書きと削除を防ぐ
resource "aws_s3_bucket" "logs" {
  bucket              = "${local.name}-logs-${data.aws_caller_identity.current.account_id}"
  object_lock_enabled = true
}

resource "aws_s3_bucket_versioning" "logs" {
  bucket = aws_s3_bucket.logs.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_object_lock_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id

  rule {
    default_retention {
      mode = var.log_lock_mode
      days = var.log_retention_days
    }
  }

  depends_on = [aws_s3_bucket_versioning.logs]
}

resource "aws_s3_bucket_public_access_block" "logs" {
  bucket                  = aws_s3_bucket.logs.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# 5分ごとのヒートマップ（ID なし）と、Web 向けの時系列データ。
# 公開に問題があれば消せるように、Object Lock は使わない
resource "aws_s3_bucket" "heatmap" {
  bucket = "${local.name}-heatmap-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket_public_access_block" "heatmap" {
  bucket                  = aws_s3_bucket.heatmap.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "heatmap" {
  bucket = aws_s3_bucket.heatmap.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}
