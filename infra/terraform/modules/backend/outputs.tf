output "api_endpoint" {
  value = aws_apigatewayv2_api.this.api_endpoint
}

output "report_topic_arn" {
  value = aws_sns_topic.reports.arn
}

output "table_name" {
  value = aws_dynamodb_table.app.name
}

output "log_bucket" {
  value = aws_s3_bucket.logs.bucket
}
