data "aws_region" "current" {}

locals {
  region = data.aws_region.current.name
  ns     = "Custom/BedrockObservability"
}

resource "aws_cloudwatch_dashboard" "bedrock" {
  dashboard_name = "Bedrock-AI-Observability-${var.environment}"

  dashboard_body = jsonencode({
    widgets = [
      # ── Row 1: Title ──────────────────────────
      {
        type   = "text"
        x = 0; y = 0; width = 24; height = 2
        properties = {
          markdown = "# Bedrock AI Observability — ${var.environment}\nAuto-refreshes every 5 minutes | Namespace: Custom/BedrockObservability | [View Alarms](https://${local.region}.console.aws.amazon.com/cloudwatch/home?region=${local.region}#alarmsV2:)"
        }
      },

      # ── Row 2: Cost ───────────────────────────
      {
        type   = "metric"
        x = 0; y = 2; width = 8; height = 6
        properties = {
          title  = "Daily Cost by Model (USD)"
          view   = "bar"
          period = 86400
          stat   = "Sum"
          metrics = [
            [local.ns, "BedrockEstimatedCostUSD", "ModelId", "anthropic.claude-3-5-sonnet-20241022-v2:0"],
            [local.ns, "BedrockEstimatedCostUSD", "ModelId", "anthropic.claude-3-5-haiku-20241022-v1:0"],
            [local.ns, "BedrockEstimatedCostUSD", "ModelId", "anthropic.claude-3-opus-20240229-v1:0"],
            [local.ns, "BedrockEstimatedCostUSD", "ModelId", "amazon.titan-embed-text-v2:0"],
          ]
          yAxis = { left = { label = "USD", min = 0 } }
        }
      },
      {
        type   = "metric"
        x = 8; y = 2; width = 8; height = 6
        properties = {
          title  = "Daily Cost by Application (USD)"
          view   = "pie"
          period = 86400
          stat   = "Sum"
          metrics = [
            [local.ns, "BedrockEstimatedCostUSD", "ApplicationName", "rag-chatbot"],
            [local.ns, "BedrockEstimatedCostUSD", "ApplicationName", "doc-summarizer"],
            [local.ns, "BedrockEstimatedCostUSD", "ApplicationName", "code-reviewer"],
            [local.ns, "BedrockEstimatedCostUSD", "ApplicationName", "data-enrichment"],
            [local.ns, "BedrockEstimatedCostUSD", "ApplicationName", "untagged"],
          ]
        }
      },
      {
        type   = "metric"
        x = 16; y = 2; width = 8; height = 6
        properties = {
          title  = "30-Day Cost Trend (USD)"
          view   = "timeSeries"
          period = 86400
          stat   = "Sum"
          metrics = [
            [local.ns, "BedrockEstimatedCostUSD", { label = "Total Daily Cost", stat = "Sum", color = "#FF9900" }]
          ]
          yAxis = { left = { label = "USD", min = 0 } }
        }
      },

      # ── Row 3: Token Usage ────────────────────
      {
        type   = "metric"
        x = 0; y = 8; width = 8; height = 6
        properties = {
          title  = "Token Usage per Hour"
          view   = "timeSeries"
          period = 3600
          stat   = "Sum"
          metrics = [
            [local.ns, "BedrockInputTokens",  { label = "Input Tokens",  color = "#1f77b4" }],
            [local.ns, "BedrockOutputTokens", { label = "Output Tokens", color = "#ff7f0e" }],
          ]
          yAxis = { left = { label = "Tokens" } }
        }
      },
      {
        type   = "metric"
        x = 8; y = 8; width = 8; height = 6
        properties = {
          title  = "Invocation Count by Model (24h)"
          view   = "bar"
          period = 86400
          stat   = "Sum"
          metrics = [
            [local.ns, "BedrockInvocationCount", "ModelId", "anthropic.claude-3-5-sonnet-20241022-v2:0"],
            [local.ns, "BedrockInvocationCount", "ModelId", "anthropic.claude-3-5-haiku-20241022-v1:0"],
            [local.ns, "BedrockInvocationCount", "ModelId", "anthropic.claude-3-opus-20240229-v1:0"],
            [local.ns, "BedrockInvocationCount", "ModelId", "amazon.titan-embed-text-v2:0"],
          ]
        }
      },
      {
        type   = "metric"
        x = 16; y = 8; width = 8; height = 6
        properties = {
          title  = "Invocations by Application (24h)"
          view   = "timeSeries"
          period = 3600
          stat   = "Sum"
          metrics = [
            [local.ns, "BedrockInvocationCount", "ApplicationName", "rag-chatbot",    { label = "RAG Chatbot" }],
            [local.ns, "BedrockInvocationCount", "ApplicationName", "doc-summarizer", { label = "Doc Summarizer" }],
            [local.ns, "BedrockInvocationCount", "ApplicationName", "code-reviewer",  { label = "Code Reviewer" }],
          ]
        }
      },

      # ── Row 4: Latency ────────────────────────
      {
        type   = "metric"
        x = 0; y = 14; width = 12; height = 6
        properties = {
          title  = "Invocation Latency — p50/p90/p99 (ms)"
          view   = "timeSeries"
          period = 300
          metrics = [
            [local.ns, "BedrockInvocationLatency", "ModelId", "anthropic.claude-3-5-sonnet-20241022-v2:0", { stat = "p50", label = "Sonnet p50", color = "#2ca02c" }],
            [local.ns, "BedrockInvocationLatency", "ModelId", "anthropic.claude-3-5-sonnet-20241022-v2:0", { stat = "p90", label = "Sonnet p90", color = "#ff7f0e" }],
            [local.ns, "BedrockInvocationLatency", "ModelId", "anthropic.claude-3-5-sonnet-20241022-v2:0", { stat = "p99", label = "Sonnet p99", color = "#d62728" }],
          ]
          yAxis = { left = { label = "ms", min = 0 } }
          annotations = {
            horizontal = [{
              label = "p99 Alert Threshold"
              value = var.latency_p99_threshold_ms
              color = "#d62728"
            }]
          }
        }
      },
      {
        type   = "metric"
        x = 12; y = 14; width = 12; height = 6
        properties = {
          title  = "Average Latency by Model (ms)"
          view   = "bar"
          period = 3600
          stat   = "Average"
          metrics = [
            [local.ns, "BedrockInvocationLatency", "ModelId", "anthropic.claude-3-5-sonnet-20241022-v2:0"],
            [local.ns, "BedrockInvocationLatency", "ModelId", "anthropic.claude-3-5-haiku-20241022-v1:0"],
            [local.ns, "BedrockInvocationLatency", "ModelId", "anthropic.claude-3-opus-20240229-v1:0"],
            [local.ns, "BedrockInvocationLatency", "ModelId", "amazon.titan-embed-text-v2:0"],
          ]
          yAxis = { left = { label = "ms" } }
        }
      },

      # ── Row 5: Errors & Reliability ──────────
      {
        type   = "metric"
        x = 0; y = 20; width = 8; height = 6
        properties = {
          title  = "Error Count by Type"
          view   = "timeSeries"
          period = 300
          stat   = "Sum"
          metrics = [
            [local.ns, "BedrockErrorCount",   { label = "Total Errors",     color = "#d62728" }],
            [local.ns, "BedrockThrottleCount", { label = "Throttle Errors",  color = "#ff7f0e" }],
          ]
          yAxis = { left = { label = "Count", min = 0 } }
        }
      },
      {
        type   = "metric"
        x = 8; y = 20; width = 8; height = 6
        properties = {
          title  = "Throttling by Model"
          view   = "timeSeries"
          period = 60
          stat   = "Sum"
          metrics = [
            [local.ns, "BedrockThrottleCount", "ModelId", "anthropic.claude-3-5-sonnet-20241022-v2:0"],
            [local.ns, "BedrockThrottleCount", "ModelId", "anthropic.claude-3-5-haiku-20241022-v1:0"],
          ]
          annotations = {
            horizontal = [{ label = "Alert Threshold", value = 10, color = "#d62728" }]
          }
        }
      },
      {
        type   = "alarm"
        x = 16; y = 20; width = 8; height = 6
        properties = {
          title = "Alarm Status"
          alarms = [
            var.alarm_cost_arn,
            var.alarm_error_arn,
            var.alarm_latency_arn,
          ]
        }
      },

      # ── Row 6: Per-Application Breakdown ─────
      {
        type   = "metric"
        x = 0; y = 26; width = 12; height = 6
        properties = {
          title  = "7-Day Cost by Application (USD)"
          view   = "timeSeries"
          period = 86400
          stat   = "Sum"
          metrics = [
            [local.ns, "BedrockEstimatedCostUSD", "ApplicationName", "rag-chatbot"],
            [local.ns, "BedrockEstimatedCostUSD", "ApplicationName", "doc-summarizer"],
            [local.ns, "BedrockEstimatedCostUSD", "ApplicationName", "code-reviewer"],
            [local.ns, "BedrockEstimatedCostUSD", "ApplicationName", "data-enrichment"],
          ]
          yAxis = { left = { label = "USD", min = 0 } }
        }
      },
      {
        type   = "metric"
        x = 12; y = 26; width = 12; height = 6
        properties = {
          title  = "7-Day Invocations by Application"
          view   = "bar"
          period = 86400
          stat   = "Sum"
          metrics = [
            [local.ns, "BedrockInvocationCount", "ApplicationName", "rag-chatbot"],
            [local.ns, "BedrockInvocationCount", "ApplicationName", "doc-summarizer"],
            [local.ns, "BedrockInvocationCount", "ApplicationName", "code-reviewer"],
            [local.ns, "BedrockInvocationCount", "ApplicationName", "data-enrichment"],
          ]
        }
      },
    ]
  })
}
