output "input_tokens_filter_name" {
  description = "Name of the input tokens metric filter"
  value       = aws_cloudwatch_log_metric_filter.input_tokens.name
}

output "output_tokens_filter_name" {
  description = "Name of the output tokens metric filter"
  value       = aws_cloudwatch_log_metric_filter.output_tokens.name
}

output "latency_filter_name" {
  description = "Name of the latency metric filter"
  value       = aws_cloudwatch_log_metric_filter.latency.name
}

output "invocation_count_filter_name" {
  description = "Name of the invocation count metric filter"
  value       = aws_cloudwatch_log_metric_filter.invocation_count.name
}

output "error_count_filter_name" {
  description = "Name of the error count metric filter"
  value       = aws_cloudwatch_log_metric_filter.error_count.name
}

output "throttle_count_filter_name" {
  description = "Name of the throttle count metric filter"
  value       = aws_cloudwatch_log_metric_filter.throttle_count.name
}
