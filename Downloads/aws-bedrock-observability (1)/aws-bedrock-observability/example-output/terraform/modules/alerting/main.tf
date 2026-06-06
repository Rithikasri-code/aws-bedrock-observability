data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# ─────────────────────────────────────────────
# SNS Topic for all Bedrock alerts
# ─────────────────────────────────────────────
resource "aws_sns_topic" "bedrock_alerts" {
  name              = "bedrock-observability-alerts"
  kms_master_key_id = "alias/aws/sns"
  tags              = var.common_tags
}

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.bedrock_alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# ─────────────────────────────────────────────
# ALARM-01: Daily Cost Anomaly
# Fires when hourly spend exceeds expected rate
# ─────────────────────────────────────────────
resource "aws_cloudwatch_metric_alarm" "cost_anomaly" {
  alarm_name          = "bedrock-hourly-cost-threshold"
  alarm_description   = "Bedrock hourly spend exceeds expected rate. Check dashboard for model breakdown."
  namespace           = "Custom/BedrockObservability"
  metric_name         = "BedrockEstimatedCostUSD"
  statistic           = "Sum"
  period              = 3600
  evaluation_periods  = 3
  threshold           = var.daily_cost_alert_threshold / 24
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.bedrock_alerts.arn]
  ok_actions          = [aws_sns_topic.bedrock_alerts.arn]
  tags                = var.common_tags
}

# ─────────────────────────────────────────────
# ALARM-02: High Error Rate (anomaly detection)
# Fires when error count is statistically anomalous
# ─────────────────────────────────────────────
resource "aws_cloudwatch_metric_alarm" "error_rate_anomaly" {
  alarm_name          = "bedrock-error-rate-anomaly"
  alarm_description   = "Bedrock error rate is statistically anomalous. Check model health."
  comparison_operator = "GreaterThanUpperThreshold"
  evaluation_periods  = 3
  threshold_metric_id = "e1"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.bedrock_alerts.arn]
  tags                = var.common_tags

  metric_query {
    id          = "e1"
    expression  = "ANOMALY_DETECTION_BAND(m1, 2)"
    label       = "BedrockErrorCount (expected)"
    return_data = true
  }

  metric_query {
    id          = "m1"
    return_data = false
    metric {
      namespace   = "Custom/BedrockObservability"
      metric_name = "BedrockErrorCount"
      period      = 300
      stat        = "Sum"
    }
  }
}

# ─────────────────────────────────────────────
# ALARM-03: Latency Regression (Claude Sonnet)
# p99 latency threshold breach
# ─────────────────────────────────────────────
resource "aws_cloudwatch_metric_alarm" "latency_p99" {
  alarm_name          = "bedrock-claude-sonnet-latency-p99"
  alarm_description   = "Claude Sonnet p99 latency exceeds threshold. May indicate Bedrock service degradation."
  namespace           = "Custom/BedrockObservability"
  metric_name         = "BedrockInvocationLatency"
  extended_statistic  = "p99"
  period              = 300
  evaluation_periods  = 3
  threshold           = var.latency_p99_threshold_ms
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.bedrock_alerts.arn]
  tags                = var.common_tags

  dimensions = {
    ModelId = "anthropic.claude-3-5-sonnet-20241022-v2:0"
  }
}

# ─────────────────────────────────────────────
# ALARM-04: Throttling Spike
# ─────────────────────────────────────────────
resource "aws_cloudwatch_metric_alarm" "throttling" {
  alarm_name          = "bedrock-throttling-spike"
  alarm_description   = "Bedrock throttling detected. Consider request retry logic or quota increase."
  namespace           = "Custom/BedrockObservability"
  metric_name         = "BedrockThrottleCount"
  statistic           = "Sum"
  period              = 60
  evaluation_periods  = 5
  threshold           = 10
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.bedrock_alerts.arn]
  tags                = var.common_tags
}

# ─────────────────────────────────────────────
# ALARM-05: Log Delivery Failure
# Fires if no Bedrock logs received in 30 minutes
# ─────────────────────────────────────────────
resource "aws_cloudwatch_metric_alarm" "log_delivery_failure" {
  alarm_name          = "bedrock-log-delivery-failure"
  alarm_description   = "No Bedrock invocation logs received in 30 minutes. Logging may be misconfigured."
  namespace           = "AWS/Logs"
  metric_name         = "IncomingLogEvents"
  statistic           = "Sum"
  period              = 900
  evaluation_periods  = 2
  threshold           = 0
  comparison_operator = "LessThanOrEqualToThreshold"
  treat_missing_data  = "breaching"
  alarm_actions       = [aws_sns_topic.bedrock_alerts.arn]
  tags                = var.common_tags

  dimensions = {
    LogGroupName = var.bedrock_log_group_name
  }
}

# ─────────────────────────────────────────────
# Native AWS Cost Anomaly Detection for Bedrock
# Second layer of cost protection
# ─────────────────────────────────────────────
resource "aws_ce_anomaly_monitor" "bedrock" {
  name              = "bedrock-spend-monitor"
  monitor_type      = "DIMENSIONAL"
  monitor_dimension = "SERVICE"
  tags              = var.common_tags
}

resource "aws_ce_anomaly_subscription" "bedrock" {
  name      = "bedrock-anomaly-alerts"
  frequency = "DAILY"

  monitor_arn_list = [aws_ce_anomaly_monitor.bedrock.arn]

  subscriber {
    address = var.alert_email
    type    = "EMAIL"
  }

  threshold_expression {
    dimension {
      key           = "ANOMALY_TOTAL_IMPACT_ABSOLUTE"
      values        = [tostring(var.daily_cost_alert_threshold)]
      match_options = ["GREATER_THAN_OR_EQUAL"]
    }
  }

  tags = var.common_tags
}
