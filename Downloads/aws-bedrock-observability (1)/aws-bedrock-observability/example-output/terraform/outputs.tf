output "dashboard_url" {
  description = "Direct link to the Bedrock Observability CloudWatch dashboard"
  value       = "https://${var.region}.console.aws.amazon.com/cloudwatch/home?region=${var.region}#dashboards:name=${module.dashboard.dashboard_name}"
}

output "bedrock_log_group_name" {
  description = "CloudWatch Log Group receiving Bedrock invocation logs"
  value       = module.bedrock_logging.log_group_name
}

output "bedrock_log_bucket_name" {
  description = "S3 bucket storing Bedrock invocation logs (long-term)"
  value       = module.bedrock_logging.s3_bucket_name
}

output "cost_lambda_name" {
  description = "Name of the cost calculator Lambda function"
  value       = module.cost_lambda.lambda_name
}

output "alert_sns_topic_arn" {
  description = "SNS topic ARN for Bedrock cost and performance alerts"
  value       = module.alerting.sns_topic_arn
}

output "anomaly_monitor_arn" {
  description = "AWS Cost Anomaly Detection monitor ARN"
  value       = module.alerting.anomaly_monitor_arn
}
