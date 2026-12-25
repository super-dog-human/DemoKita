locals {
  functions = {
    api        = { timeout = 10 }
    aggregator = { timeout = 120 }
  }

  table_actions = [
    "dynamodb:GetItem",
    "dynamodb:PutItem",
    "dynamodb:UpdateItem",
    "dynamodb:DeleteItem",
    "dynamodb:Query",
    "dynamodb:ConditionCheckItem",
  ]

  # ListBucket がないと、存在しないオブジェクトの取得が 404 ではなく 403 になる
  list_heatmap = {
    Effect   = "Allow"
    Action   = ["s3:ListBucket"]
    Resource = aws_s3_bucket.heatmap.arn
  }

  # 関数ごとの追加権限
  extra_statements = {
    api = [
      {
        Effect   = "Allow"
        Action   = ["ssm:GetParameter"]
        Resource = local.ssm_parameter_arn
      },
      {
        Effect   = "Allow"
        Action   = ["sns:Publish"]
        Resource = aws_sns_topic.reports.arn
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = "${aws_s3_bucket.heatmap.arn}/timelines/*"
      },
      local.list_heatmap,
    ]
    aggregator = [
      {
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:GetObject"]
        Resource = "${aws_s3_bucket.logs.arn}/logs/*"
      },
      {
        Effect = "Allow"
        Action = ["s3:PutObject", "s3:GetObject"]
        Resource = [
          "${aws_s3_bucket.heatmap.arn}/snapshots/*",
          "${aws_s3_bucket.heatmap.arn}/timelines/*",
        ]
      },
      local.list_heatmap,
    ]
  }

  common_environment = {
    TABLE_NAME     = aws_dynamodb_table.app.name
    LOG_BUCKET     = aws_s3_bucket.logs.bucket
    HEATMAP_BUCKET = aws_s3_bucket.heatmap.bucket
  }

  environments = {
    api = merge(local.common_environment, {
      SSM_PREFIX         = "/democounter/${var.env}"
      REPORT_TOPIC_ARN   = aws_sns_topic.reports.arn
      APPLE_TEAM_ID      = var.apple_team_id
      APPLE_BUNDLE_ID    = var.apple_bundle_id
      APPLE_ENVIRONMENT  = var.apple_environment
      DEVICECHECK_KEY_ID = var.devicecheck_key_id
    })
    aggregator = merge(local.common_environment, {
      REPORT_TOPIC_ARN = aws_sns_topic.reports.arn
    })
  }
}

# 事前に services/api で npm run build を実行しておく
data "archive_file" "lambda" {
  for_each = local.functions

  type        = "zip"
  source_dir  = "${path.module}/../../../../services/api/dist/${each.key}"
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
  handler          = "index.handler"
  filename         = data.archive_file.lambda[each.key].output_path
  source_code_hash = data.archive_file.lambda[each.key].output_base64sha256
  memory_size      = 256
  timeout          = each.value.timeout

  environment {
    variables = local.environments[each.key]
  }

  depends_on = [aws_cloudwatch_log_group.lambda, aws_iam_role_policy.lambda]
}
