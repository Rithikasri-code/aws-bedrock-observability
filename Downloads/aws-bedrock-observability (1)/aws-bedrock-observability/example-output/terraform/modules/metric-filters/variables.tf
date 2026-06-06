variable "log_group_name" {
  description = "Name of the CloudWatch Log Group receiving Bedrock invocation logs"
  type        = string
}

variable "common_tags" {
  description = "Common tags applied to all resources"
  type        = map(string)
}
