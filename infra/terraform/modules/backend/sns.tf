# メッセージの通報を管理者に知らせる。
# 宛先のメールアドレスをリポジトリに残さないため、購読は手動で登録する
resource "aws_sns_topic" "reports" {
  name = "${local.name}-reports"
}
