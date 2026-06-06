output "lambda_arn" {
  description = "ARN of the Bedrock cost calculator Lambda function"
  value       = aws_lambda_function.cost_calculator.arn
}

output "lambda_name" {
  description = "Name of the Bedrock cost calculator Lambda function"
  value       = aws_lambda_function.cost_calculator.function_name
}

output "log_group_name" {
  description = "CloudWatch Log Group name for the Lambda function"
  value       = aws_cloudwatch_log_group.cost_lambda.name
}
