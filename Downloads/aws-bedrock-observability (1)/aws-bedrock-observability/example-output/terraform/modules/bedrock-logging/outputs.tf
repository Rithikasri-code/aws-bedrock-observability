output "log_group_name" {
  description = "Name of the CloudWatch Log Group for Bedrock invocations"
  value       = aws_cloudwatch_log_group.bedrock_invocations.name
}

output "log_group_arn" {
  description = "ARN of the CloudWatch Log Group for Bedrock invocations"
  value       = aws_cloudwatch_log_group.bedrock_invocations.arn
}

output "s3_bucket_name" {
  description = "Name of the S3 bucket storing Bedrock invocation logs"
  value       = aws_s3_bucket.bedrock_logs.bucket
}

output "s3_bucket_arn" {
  description = "ARN of the S3 bucket storing Bedrock invocation logs"
  value       = aws_s3_bucket.bedrock_logs.arn
}

output "kms_key_arn" {
  description = "ARN of the KMS key used to encrypt Bedrock logs"
  value       = aws_kms_key.bedrock_logs.arn
}
