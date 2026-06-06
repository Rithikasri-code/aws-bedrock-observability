# ─────────────────────────────────────────────
# CloudWatch Metric Filters
# Extracts structured metrics from Bedrock JSON invocation logs
# Namespace: Custom/BedrockObservability
# ─────────────────────────────────────────────

locals {
  namespace = "Custom/BedrockObservability"
}

# MF-01: Input Token Count per Model + Application
resource "aws_cloudwatch_log_metric_filter" "input_tokens" {
  name           = "bedrock-input-tokens"
  log_group_name = var.log_group_name
  pattern        = "{ $.modelId = \"*\" && $.inputTokenCount > 0 }"

  metric_transformation {
    name          = "BedrockInputTokens"
    namespace     = local.namespace
    value         = "$.inputTokenCount"
    default_value = "0"
    unit          = "Count"

    dimensions = {
      ModelId         = "$.modelId"
      ApplicationName = "$.requestMetadata.ApplicationName"
    }
  }
}

# MF-02: Output Token Count per Model + Application
resource "aws_cloudwatch_log_metric_filter" "output_tokens" {
  name           = "bedrock-output-tokens"
  log_group_name = var.log_group_name
  pattern        = "{ $.modelId = \"*\" && $.outputTokenCount > 0 }"

  metric_transformation {
    name          = "BedrockOutputTokens"
    namespace     = local.namespace
    value         = "$.outputTokenCount"
    default_value = "0"
    unit          = "Count"

    dimensions = {
      ModelId         = "$.modelId"
      ApplicationName = "$.requestMetadata.ApplicationName"
    }
  }
}

# MF-03: Invocation Latency in milliseconds
resource "aws_cloudwatch_log_metric_filter" "latency" {
  name           = "bedrock-invocation-latency"
  log_group_name = var.log_group_name
  pattern        = "{ $.invokeModelLatency > 0 }"

  metric_transformation {
    name          = "BedrockInvocationLatency"
    namespace     = local.namespace
    value         = "$.invokeModelLatency"
    default_value = "0"
    unit          = "Milliseconds"

    dimensions = {
      ModelId         = "$.modelId"
      ApplicationName = "$.requestMetadata.ApplicationName"
    }
  }
}

# MF-04: Invocation Count (one per log record)
resource "aws_cloudwatch_log_metric_filter" "invocation_count" {
  name           = "bedrock-invocation-count"
  log_group_name = var.log_group_name
  pattern        = "{ $.modelId = \"*\" }"

  metric_transformation {
    name          = "BedrockInvocationCount"
    namespace     = local.namespace
    value         = "1"
    default_value = "0"
    unit          = "Count"

    dimensions = {
      ModelId         = "$.modelId"
      ApplicationName = "$.requestMetadata.ApplicationName"
    }
  }
}

# MF-05: Error Count by error code
resource "aws_cloudwatch_log_metric_filter" "error_count" {
  name           = "bedrock-error-count"
  log_group_name = var.log_group_name
  pattern        = "{ $.errorCode = \"*\" }"

  metric_transformation {
    name          = "BedrockErrorCount"
    namespace     = local.namespace
    value         = "1"
    default_value = "0"
    unit          = "Count"

    dimensions = {
      ModelId         = "$.modelId"
      ErrorCode       = "$.errorCode"
      ApplicationName = "$.requestMetadata.ApplicationName"
    }
  }
}

# MF-06: Throttle Count (ThrottlingException specifically)
resource "aws_cloudwatch_log_metric_filter" "throttle_count" {
  name           = "bedrock-throttle-count"
  log_group_name = var.log_group_name
  pattern        = "{ $.errorCode = \"ThrottlingException\" }"

  metric_transformation {
    name          = "BedrockThrottleCount"
    namespace     = local.namespace
    value         = "1"
    default_value = "0"
    unit          = "Count"

    dimensions = {
      ModelId = "$.modelId"
    }
  }
}
