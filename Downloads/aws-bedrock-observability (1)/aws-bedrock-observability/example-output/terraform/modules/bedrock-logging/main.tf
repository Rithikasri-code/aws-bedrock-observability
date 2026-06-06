data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.name
  bucket_name = "bedrock-invocation-logs-${local.account_id}-${local.region}"
}

# ─────────────────────────────────────────────
# KMS key for Bedrock logs
# ─────────────────────────────────────────────
resource "aws_kms_key" "bedrock_logs" {
  description             = "KMS key for Bedrock invocation logs (S3 + CloudWatch)"
  deletion_window_in_days = 14
  enable_key_rotation     = true

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "EnableRootManagement"
        Effect = "Allow"
        Principal = { AWS = "arn:aws:iam::${local.account_id}:root" }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "AllowCloudWatchLogs"
        Effect = "Allow"
        Principal = { Service = "logs.${local.region}.amazonaws.com" }
        Action = ["kms:Encrypt*", "kms:Decrypt*", "kms:ReEncrypt*",
                  "kms:GenerateDataKey*", "kms:DescribeKey"]
        Resource = "*"
        Condition = {
          ArnLike = {
            "kms:EncryptionContext:aws:logs:arn" = "arn:aws:logs:${local.region}:${local.account_id}:*"
          }
        }
      }
    ]
  })

  tags = merge(var.common_tags, { Name = "bedrock-logs-kms" })
}

resource "aws_kms_alias" "bedrock_logs" {
  name          = "alias/bedrock-logs"
  target_key_id = aws_kms_key.bedrock_logs.key_id
}

# ─────────────────────────────────────────────
# S3 bucket for Bedrock invocation logs
# ─────────────────────────────────────────────
resource "aws_s3_bucket" "bedrock_logs" {
  bucket        = local.bucket_name
  force_destroy = false
  tags = merge(var.common_tags, {
    Name      = local.bucket_name
    DataClass = "AIAuditLogs"
  })
}

resource "aws_s3_bucket_public_access_block" "bedrock_logs" {
  bucket                  = aws_s3_bucket.bedrock_logs.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "bedrock_logs" {
  bucket = aws_s3_bucket.bedrock_logs.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.bedrock_logs.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_versioning" "bedrock_logs" {
  bucket = aws_s3_bucket.bedrock_logs.id
  versioning_configuration { status = "Enabled" }
}

resource "aws_s3_bucket_lifecycle_configuration" "bedrock_logs" {
  bucket = aws_s3_bucket.bedrock_logs.id
  rule {
    id     = "bedrock-log-retention"
    status = "Enabled"
    transition {
      days          = 90
      storage_class = "GLACIER"
    }
    expiration { days = 365 }
    noncurrent_version_expiration { noncurrent_days = 30 }
  }
}

resource "aws_s3_bucket_policy" "bedrock_logs" {
  bucket = aws_s3_bucket.bedrock_logs.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowBedrockPutLogs"
        Effect = "Allow"
        Principal = { Service = "bedrock.amazonaws.com" }
        Action   = "s3:PutObject"
        Resource = "${aws_s3_bucket.bedrock_logs.arn}/bedrock-invocation-logs/*"
        Condition = {
          StringEquals = {
            "s3:x-amz-acl"      = "bucket-owner-full-control"
            "aws:SourceAccount" = local.account_id
          }
        }
      },
      {
        Sid    = "DenyNonTLS"
        Effect = "Deny"
        Principal = "*"
        Action   = "s3:*"
        Resource = [
          aws_s3_bucket.bedrock_logs.arn,
          "${aws_s3_bucket.bedrock_logs.arn}/*"
        ]
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      }
    ]
  })
}

# ─────────────────────────────────────────────
# CloudWatch Log Group for real-time metrics
# ─────────────────────────────────────────────
resource "aws_cloudwatch_log_group" "bedrock_invocations" {
  name              = "/aws/bedrock/model-invocations"
  retention_in_days = 30
  kms_key_id        = aws_kms_key.bedrock_logs.arn
  tags              = var.common_tags
}

# ─────────────────────────────────────────────
# IAM role for Bedrock logging service
# ─────────────────────────────────────────────
resource "aws_iam_role" "bedrock_logging" {
  name = "BedrockModelInvocationLoggingRole"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "bedrock.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = { "aws:SourceAccount" = local.account_id }
      }
    }]
  })
  tags = var.common_tags
}

resource "aws_iam_role_policy" "bedrock_logging" {
  name = "BedrockLoggingPolicy"
  role = aws_iam_role.bedrock_logging.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.bedrock_invocations.arn}:*"
      },
      {
        Effect   = "Allow"
        Action   = ["kms:GenerateDataKey", "kms:Decrypt"]
        Resource = aws_kms_key.bedrock_logs.arn
      }
    ]
  })
}

# ─────────────────────────────────────────────
# Enable Bedrock model invocation logging
# ─────────────────────────────────────────────
resource "aws_bedrock_model_invocation_logging_configuration" "main" {
  logging_config {
    embedding_data_delivery_enabled = true
    image_data_delivery_enabled     = true
    text_data_delivery_enabled      = true

    cloudwatch_config {
      log_group_name = aws_cloudwatch_log_group.bedrock_invocations.name
      role_arn       = aws_iam_role.bedrock_logging.arn
    }

    s3_config {
      bucket_name = aws_s3_bucket.bedrock_logs.bucket
      key_prefix  = "bedrock-invocation-logs"
    }
  }

  depends_on = [
    aws_s3_bucket_policy.bedrock_logs,
    aws_iam_role_policy.bedrock_logging,
    aws_cloudwatch_log_group.bedrock_invocations
  ]
}
