variable "environment" {
  description = "Environment name shown in dashboard title"
  type        = string
  default     = "production"
}

variable "latency_p99_threshold_ms" {
  description = "p99 latency threshold shown as annotation line on latency chart"
  type        = number
  default     = 10000
}

variable "alarm_cost_arn" {
  description = "ARN of the cost alarm to show in alarm status widget"
  type        = string
}

variable "alarm_error_arn" {
  description = "ARN of the error alarm to show in alarm status widget"
  type        = string
}

variable "alarm_latency_arn" {
  description = "ARN of the latency alarm to show in alarm status widget"
  type        = string
}

variable "common_tags" {
  description = "Common tags applied to all resources"
  type        = map(string)
}
