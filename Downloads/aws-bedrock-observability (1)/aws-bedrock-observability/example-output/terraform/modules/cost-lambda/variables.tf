variable "bedrock_log_bucket_arn" {
  description = "ARN of the S3 bucket containing Bedrock invocation logs"
  type        = string
}

variable "bedrock_log_bucket_name" {
  description = "Name of the S3 bucket containing Bedrock invocation logs"
  type        = string
}

variable "common_tags" {
  description = "Common tags applied to all resources"
  type        = map(string)
}
