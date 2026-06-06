variable "alert_email" {
  description = "Email address to receive Bedrock cost and error alerts"
  type        = string
  validation {
    condition     = can(regex("^[a-zA-Z0-9._%+\\-]+@[a-zA-Z0-9.\\-]+\\.[a-zA-Z]{2,}$", var.alert_email))
    error_message = "alert_email must be a valid email address."
  }
}

variable "daily_cost_alert_threshold" {
  description = "Daily Bedrock spend threshold in USD — alerts fire when hourly rate exceeds this/24"
  type        = number
  default     = 50
  validation {
    condition     = var.daily_cost_alert_threshold > 0
    error_message = "daily_cost_alert_threshold must be greater than 0."
  }
}

variable "latency_p99_threshold_ms" {
  description = "p99 latency threshold in milliseconds for Claude Sonnet alarm"
  type        = number
  default     = 10000
}

variable "bedrock_log_group_name" {
  description = "CloudWatch Log Group name for Bedrock invocations (for log delivery alarm)"
  type        = string
}

variable "common_tags" {
  description = "Common tags applied to all resources"
  type        = map(string)
}
