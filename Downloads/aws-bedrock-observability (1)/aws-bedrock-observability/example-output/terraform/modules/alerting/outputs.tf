output "sns_topic_arn" {
  description = "ARN of the SNS topic for Bedrock alerts"
  value       = aws_sns_topic.bedrock_alerts.arn
}

output "anomaly_monitor_arn" {
  description = "ARN of the AWS Cost Anomaly Detection monitor"
  value       = aws_ce_anomaly_monitor.bedrock.arn
}

output "alarm_cost_arn" {
  description = "ARN of the hourly cost threshold alarm"
  value       = aws_cloudwatch_metric_alarm.cost_anomaly.arn
}

output "alarm_error_arn" {
  description = "ARN of the error rate anomaly alarm"
  value       = aws_cloudwatch_metric_alarm.error_rate_anomaly.arn
}

output "alarm_latency_arn" {
  description = "ARN of the p99 latency alarm"
  value       = aws_cloudwatch_metric_alarm.latency_p99.arn
}
