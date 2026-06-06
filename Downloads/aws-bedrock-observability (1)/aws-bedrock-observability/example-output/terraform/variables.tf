variable "region" {
  description = "AWS region to deploy the Bedrock observability stack"
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Environment name (production, staging, development)"
  type        = string
  default     = "production"
  validation {
    condition     = contains(["production", "staging", "development"], var.environment)
    error_message = "environment must be one of: production, staging, development."
  }
}

variable "alert_email" {
  description = "Email address to receive Bedrock cost and performance alerts"
  type        = string
  validation {
    condition     = can(regex("^[a-zA-Z0-9._%+\\-]+@[a-zA-Z0-9.\\-]+\\.[a-zA-Z]{2,}$", var.alert_email))
    error_message = "alert_email must be a valid email address."
  }
}

variable "daily_cost_alert_threshold" {
  description = "Daily Bedrock spend in USD that triggers a cost alert"
  type        = number
  default     = 50
}

variable "latency_p99_threshold_ms" {
  description = "p99 latency threshold in milliseconds — Claude Sonnet alarm fires above this"
  type        = number
  default     = 10000
}
