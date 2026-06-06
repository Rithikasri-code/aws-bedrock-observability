data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  function_name = "bedrock-cost-calculator"
  src_path      = "${path.module}/src/cost_calculator.py"
  zip_path      = "${path.module}/cost_calculator.zip"
}

# ─────────────────────────────────────────────
# Package Lambda source into zip
# ─────────────────────────────────────────────
data "archive_file" "lambda" {
  type        = "zip"
  source_file = local.src_path
  output_path = local.zip_path
}

# ─────────────────────────────────────────────
# IAM Role for Lambda
# ─────────────────────────────────────────────
resource "aws_iam_role" "cost_lambda" {
  name = "BedrockCostCalculatorRole"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
  tags = var.common_tags
}

resource "aws_iam_role_policy" "cost_lambda" {
  name = "BedrockCostCalculatorPolicy"
  role = aws_iam_role.cost_lambda.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ReadBedrockLogs"
        Effect = "Allow"
        Action = ["s3:GetObject"]
        Resource = "${var.bedrock_log_bucket_arn}/*"
      },
      {
        Sid    = "PublishMetrics"
        Effect = "Allow"
        Action = ["cloudwatch:PutMetricData"]
        Resource = "*"
        Condition = {
          StringEquals = {
            "cloudwatch:namespace" = "Custom/BedrockObservability"
          }
        }
      },
      {
        Sid    = "WriteLogs"
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:log-group:/aws/lambda/${local.function_name}:*"
      }
    ]
  })
}

# ─────────────────────────────────────────────
# Lambda Function
# ─────────────────────────────────────────────
resource "aws_cloudwatch_log_group" "cost_lambda" {
  name              = "/aws/lambda/${local.function_name}"
  retention_in_days = 14
  tags              = var.common_tags
}

resource "aws_lambda_function" "cost_calculator" {
  function_name    = local.function_name
  role             = aws_iam_role.cost_lambda.arn
  handler          = "cost_calculator.handler"
  runtime          = "python3.12"
  filename         = local.zip_path
  source_code_hash = data.archive_file.lambda.output_base64sha256
  memory_size      = 256
  timeout          = 60

  environment {
    variables = {
      LOG_LEVEL = "INFO"
    }
  }

  depends_on = [
    aws_iam_role_policy.cost_lambda,
    aws_cloudwatch_log_group.cost_lambda,
  ]

  tags = merge(var.common_tags, { Name = local.function_name })
}

# ─────────────────────────────────────────────
# S3 → Lambda trigger
# ─────────────────────────────────────────────
resource "aws_lambda_permission" "s3_invoke" {
  statement_id  = "AllowS3Invoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.cost_calculator.function_name
  principal     = "s3.amazonaws.com"
  source_arn    = var.bedrock_log_bucket_arn
  source_account = data.aws_caller_identity.current.account_id
}

resource "aws_s3_bucket_notification" "bedrock_logs" {
  bucket = var.bedrock_log_bucket_name

  lambda_function {
    lambda_function_arn = aws_lambda_function.cost_calculator.arn
    events              = ["s3:ObjectCreated:*"]
    filter_prefix       = "bedrock-invocation-logs/"
  }

  depends_on = [aws_lambda_permission.s3_invoke]
}
