locals {
  functions = {
    api        = { timeout = 10 }
    aggregator = { timeout = 50 }
  }

  table_actions = [
    "dynamodb:GetItem",
    "dynamodb:PutItem",
    "dynamodb:UpdateItem",
    "dynamodb:DeleteItem",
    "dynamodb:Query",
    "dynamodb:ConditionCheckItem",
  ]

  # 関数ごとの追加権限
  extra_statements = {
    api = [{
      Effect   = "Allow"
      Action   = ["ssm:GetParameter"]
      Resource = local.ssm_parameter_arn
      }, {
      Effect   = "Allow"
      Action   = ["sns:Publish"]
      Resource = aws_sns_topic.reports.arn
    }]
    aggregator = [{
      Effect   = "Allow"
      Action   = ["s3:PutObject"]
      Resource = "${aws_s3_bucket.logs.arn}/logs/*"
      }, {
      Effect   = "Allow"
      Action   = ["s3:PutObject"]
      Resource = "${aws_s3_bucket.heatmap.arn}/snapshots/*"
    }]
  }
}

data "archive_file" "lambda" {
  for_each = local.functions

  type        = "zip"
  source_file = "${path.module}/../../../../services/api/src/${each.key}.mjs"
  output_path = "${path.root}/.build/${each.key}.zip"
}

resource "aws_cloudwatch_log_group" "lambda" {
  for_each = local.functions

  name              = "/aws/lambda/${local.name}-${each.key}"
  retention_in_days = 14
}

resource "aws_iam_role" "lambda" {
  for_each = local.functions

  name = "${local.name}-${each.key}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy" "lambda" {
  for_each = local.functions

  name = "app"
  role = aws_iam_role.lambda[each.key].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.lambda[each.key].arn}:*"
      },
      {
        Effect   = "Allow"
        Action   = local.table_actions
        Resource = aws_dynamodb_table.app.arn
      },
    ], local.extra_statements[each.key])
  })
}

resource "aws_lambda_function" "this" {
  for_each = local.functions

  function_name    = "${local.name}-${each.key}"
  role             = aws_iam_role.lambda[each.key].arn
  runtime          = "nodejs24.x"
  architectures    = ["arm64"]
  handler          = "${each.key}.handler"
  filename         = data.archive_file.lambda[each.key].output_path
  source_code_hash = data.archive_file.lambda[each.key].output_base64sha256
  memory_size      = 256
  timeout          = each.value.timeout

  environment {
    variables = {
      TABLE_NAME       = aws_dynamodb_table.app.name
      LOG_BUCKET       = aws_s3_bucket.logs.bucket
      HEATMAP_BUCKET   = aws_s3_bucket.heatmap.bucket
      SSM_PREFIX       = "/democounter/${var.env}"
      REPORT_TOPIC_ARN = aws_sns_topic.reports.arn
    }
  }

  depends_on = [aws_cloudwatch_log_group.lambda, aws_iam_role_policy.lambda]
}
