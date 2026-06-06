terraform {
  required_version = ">= 1.7.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0.0, < 6.0.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = ">= 2.0.0"
    }
  }
}

provider "aws" {
  region = var.region
  default_tags { tags = local.common_tags }
}

data "aws_caller_identity" "current" {}

locals {
  common_tags = {
    Project     = "BedrockObservability"
    ManagedBy   = "Terraform"
    Environment = var.environment
  }
}

# ── Module: Bedrock Logging ────────────────────
module "bedrock_logging" {
  source      = "./modules/bedrock-logging"
  common_tags = local.common_tags
}

# ── Module: Metric Filters ─────────────────────
module "metric_filters" {
  source         = "./modules/metric-filters"
  log_group_name = module.bedrock_logging.log_group_name
  common_tags    = local.common_tags
  depends_on     = [module.bedrock_logging]
}

# ── Module: Cost Lambda ────────────────────────
module "cost_lambda" {
  source                  = "./modules/cost-lambda"
  bedrock_log_bucket_arn  = module.bedrock_logging.s3_bucket_arn
  bedrock_log_bucket_name = module.bedrock_logging.s3_bucket_name
  common_tags             = local.common_tags
  depends_on              = [module.bedrock_logging]
}

# ── Module: Alerting ───────────────────────────
module "alerting" {
  source                     = "./modules/alerting"
  alert_email                = var.alert_email
  daily_cost_alert_threshold = var.daily_cost_alert_threshold
  latency_p99_threshold_ms   = var.latency_p99_threshold_ms
  bedrock_log_group_name     = module.bedrock_logging.log_group_name
  common_tags                = local.common_tags
  depends_on                 = [module.metric_filters]
}

# ── Module: Dashboard ──────────────────────────
module "dashboard" {
  source                   = "./modules/dashboard"
  environment              = var.environment
  latency_p99_threshold_ms = var.latency_p99_threshold_ms
  alarm_cost_arn           = module.alerting.alarm_cost_arn
  alarm_error_arn          = module.alerting.alarm_error_arn
  alarm_latency_arn        = module.alerting.alarm_latency_arn
  common_tags              = local.common_tags
  depends_on               = [module.alerting]
}
