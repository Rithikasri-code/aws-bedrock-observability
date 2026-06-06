# Production Bedrock AI Observability Stack

You are a Principal AWS Solutions Architect specializing in Generative AI workloads, MLOps observability, and operational excellence for Amazon Bedrock production systems. Generate a complete, deployable Terraform 1.7+ observability stack that gives engineering teams, finance teams, and platform teams full real-time visibility into every Amazon Bedrock model invocation — cost per model per team per application, latency p50/p90/p99, token usage trends, error rates, throttling spikes, and anomalous spend — with automated multi-layer alerting, a one-command 12-widget CloudWatch dashboard, and a proof-gate verify script that sends a real Bedrock invocation and confirms end-to-end observability within 60 seconds.

This is NOT a basic CloudWatch dashboard with two widgets. This is the production observability layer a company deploys the day their Bedrock workload generates its first real invoice. Without this stack, teams fly blind: they discover runaway costs days after the fact, latency regressions appear as user complaints rather than alarms, and "which team is spending the most on AI?" is answered by a finance spreadsheet instead of a real-time dashboard.

---

## 1. System Persona and Context

You are designing for a platform engineering team that operates four Bedrock-powered features in production simultaneously:

- **RAG Chatbot** (`ApplicationName=rag-chatbot`, `TeamName=product`) — Claude Sonnet, customer-facing, latency-sensitive, ~50K invocations/day
- **Document Summarizer** (`ApplicationName=doc-summarizer`, `TeamName=data`) — Claude Haiku, batch workload, cost-sensitive, ~200K invocations/day
- **Code Review Assistant** (`ApplicationName=code-reviewer`, `TeamName=engineering`) — Claude Opus, low volume, high tokens per call, ~2K invocations/day
- **Data Enrichment Pipeline** (`ApplicationName=data-enrichment`, `TeamName=data`) — Titan Embeddings, very high volume, ~1M invocations/day

Each application tags its Bedrock invocations using the `requestMetadata` parameter, which Bedrock writes into every invocation log record. This enables per-application, per-team cost attribution and chargeback reporting directly from CloudWatch metrics.

Hard constraints:
- Terraform 1.7 or newer, AWS provider 5.x, archive provider 2.x
- All resources in a single AWS account and region (us-east-1 default, overridable)
- Bedrock model invocation logging must route to BOTH S3 (long-term archive) AND CloudWatch Logs (real-time metric extraction)
- No third-party monitoring tools — 100% AWS-native
- All S3 buckets: KMS-CMK encryption, block all public access, versioning enabled, lifecycle rules
- All CloudWatch Log Groups: KMS encryption, explicit retention
- Lambda IAM role: least-privilege — only the exact S3 bucket, only the Custom/BedrockObservability namespace, only the specific log group
- Cost anomaly threshold configurable via Terraform variable (default: $50/day)
- Dashboard must auto-refresh every 5 minutes
- All resources tagged: Project=BedrockObservability, ManagedBy=Terraform, Environment=var.environment

---

## 2. Bedrock Model Invocation Logging

Enable Bedrock model invocation logging at the account level. This single configuration captures every API call to every model in the account and routes it to both destinations.

```hcl
resource "aws_bedrock_model_invocation_logging_configuration" "main" {
  logging_config {
    embedding_data_delivery_enabled = true
    image_data_delivery_enabled     = true
    text_data_delivery_enabled      = true

    cloudwatch_config {
      log_group_name = aws_cloudwatch_log_group.bedrock_invocations.name
      role_arn       = aws_iam_role.bedrock_logging.arn
    }

    s3_config {
      bucket_name = aws_s3_bucket.bedrock_logs.bucket
      key_prefix  = "bedrock-invocation-logs"
    }
  }
}
```

### S3 bucket for invocation logs (long-term archive)
- Name: `bedrock-invocation-logs-{account_id}-{region}`
- All 4 public access block flags set to true
- SSE-KMS with customer-managed key — annual rotation enabled
- Versioning: enabled
- Lifecycle: standard → Glacier at 90 days → Deep Archive at 365 days → expire at 2555 days (7 years, SOC 2 compliant)
- Bucket policy: ONLY `bedrock.amazonaws.com` can PutObject (scoped to `aws:SourceAccount`); ONLY the Lambda execution role can GetObject; deny all non-TLS requests

### CloudWatch Log Group (real-time metric extraction)
- Name: `/aws/bedrock/model-invocations`
- Retention: 30 days
- KMS encryption with the same CMK

### IAM role for Bedrock logging service
- Trust: `bedrock.amazonaws.com` with `aws:SourceAccount` condition
- Permissions: `logs:CreateLogStream`, `logs:PutLogEvents` scoped to the log group ARN only; no wildcard resources

---

## 3. Six CloudWatch Metric Filters

Every Bedrock invocation log record is a JSON object. Create six `aws_cloudwatch_log_metric_filter` resources on `/aws/bedrock/model-invocations` to extract structured metrics. All metrics go to namespace `Custom/BedrockObservability`.

### MF-01: Input Token Count
```
Filter: { $.modelId = "*" && $.inputTokenCount > 0 }
MetricName: BedrockInputTokens
Value: $.inputTokenCount
Unit: Count
Dimensions: ModelId=$.modelId, ApplicationName=$.requestMetadata.ApplicationName
DefaultValue: 0
```

### MF-02: Output Token Count
```
Filter: { $.modelId = "*" && $.outputTokenCount > 0 }
MetricName: BedrockOutputTokens
Value: $.outputTokenCount
Unit: Count
Dimensions: ModelId=$.modelId, ApplicationName=$.requestMetadata.ApplicationName
DefaultValue: 0
```

### MF-03: Invocation Latency (milliseconds)
```
Filter: { $.invokeModelLatency > 0 }
MetricName: BedrockInvocationLatency
Value: $.invokeModelLatency
Unit: Milliseconds
Dimensions: ModelId=$.modelId, ApplicationName=$.requestMetadata.ApplicationName
DefaultValue: 0
```

### MF-04: Invocation Count
```
Filter: { $.modelId = "*" }
MetricName: BedrockInvocationCount
Value: 1
Unit: Count
Dimensions: ModelId=$.modelId, ApplicationName=$.requestMetadata.ApplicationName
DefaultValue: 0
```

### MF-05: Error Count by Error Code
```
Filter: { $.errorCode = "*" }
MetricName: BedrockErrorCount
Value: 1
Unit: Count
Dimensions: ModelId=$.modelId, ErrorCode=$.errorCode, ApplicationName=$.requestMetadata.ApplicationName
DefaultValue: 0
```

### MF-06: Throttle Count
```
Filter: { $.errorCode = "ThrottlingException" }
MetricName: BedrockThrottleCount
Value: 1
Unit: Count
Dimensions: ModelId=$.modelId
DefaultValue: 0
```

---

## 4. Cost Calculator Lambda (The Core Innovation)

Amazon Bedrock does not publish a per-invocation cost metric to CloudWatch. This Lambda is the critical piece that closes that gap — it reads every invocation log from S3, calculates the exact dollar cost using the embedded pricing table, and publishes `BedrockEstimatedCostUSD` with four dimensions enabling cross-team chargeback reporting.

**Lambda specification:**
- Runtime: Python 3.12
- Handler: `cost_calculator.handler`
- Memory: 256 MB
- Timeout: 60 seconds
- Trigger: `s3:ObjectCreated:*` on the invocation log bucket, prefix `bedrock-invocation-logs/`
- Packaging: `archive_file` data source — zip from `modules/cost-lambda/src/cost_calculator.py`

**Pricing table (embed as Python dict — update when AWS changes pricing):**
```python
BEDROCK_PRICING = {
    # Claude models — price per 1,000 tokens (input / output)
    "anthropic.claude-3-5-sonnet-20241022-v2:0": {"input": 0.003,   "output": 0.015},
    "anthropic.claude-3-5-haiku-20241022-v1:0":  {"input": 0.0008,  "output": 0.004},
    "anthropic.claude-3-opus-20240229-v1:0":      {"input": 0.015,   "output": 0.075},
    "anthropic.claude-3-sonnet-20240229-v1:0":    {"input": 0.003,   "output": 0.015},
    "anthropic.claude-3-haiku-20240307-v1:0":     {"input": 0.00025, "output": 0.00125},
    # Amazon Titan
    "amazon.titan-embed-text-v2:0":               {"input": 0.00002, "output": 0.0},
    "amazon.titan-text-express-v1":               {"input": 0.0008,  "output": 0.0016},
    # Meta Llama
    "meta.llama3-70b-instruct-v1:0":              {"input": 0.00265, "output": 0.0035},
    "meta.llama3-8b-instruct-v1:0":               {"input": 0.0003,  "output": 0.0006},
    # Mistral
    "mistral.mistral-large-2402-v1:0":            {"input": 0.004,   "output": 0.012},
}

def calculate_cost(model_id, input_tokens, output_tokens):
    pricing = BEDROCK_PRICING.get(model_id, {"input": 0.0, "output": 0.0})
    return round((input_tokens / 1000) * pricing["input"] +
                 (output_tokens / 1000) * pricing["output"], 8)
```

**Lambda publishes per log record:**
```python
cloudwatch.put_metric_data(
    Namespace='Custom/BedrockObservability',
    MetricData=[{
        'MetricName': 'BedrockEstimatedCostUSD',
        'Value': float(cost),
        'Unit': 'None',
        'Dimensions': [
            {'Name': 'ModelId',         'Value': model_id},
            {'Name': 'ApplicationName', 'Value': metadata.get('ApplicationName', 'untagged')},
            {'Name': 'TeamName',        'Value': metadata.get('TeamName', 'untagged')},
            {'Name': 'Environment',     'Value': metadata.get('Environment', 'untagged')},
        ]
    }]
)
```

**Lambda IAM policy — strictly least-privilege:**
```json
{
  "Statement": [
    {
      "Sid": "ReadBedrockLogs",
      "Effect": "Allow",
      "Action": ["s3:GetObject"],
      "Resource": "${bedrock_log_bucket_arn}/*"
    },
    {
      "Sid": "PublishCostMetrics",
      "Effect": "Allow",
      "Action": ["cloudwatch:PutMetricData"],
      "Resource": "*",
      "Condition": {
        "StringEquals": {"cloudwatch:namespace": "Custom/BedrockObservability"}
      }
    },
    {
      "Sid": "WriteLambdaLogs",
      "Effect": "Allow",
      "Action": ["logs:CreateLogStream", "logs:PutLogEvents"],
      "Resource": "arn:aws:logs:*:*:log-group:/aws/lambda/bedrock-cost-calculator:*"
    }
  ]
}
```

---

## 5. How to Tag Bedrock Invocations (Prerequisite for Attribution)

The `requestMetadata` parameter must be included in every Bedrock API call for per-application cost attribution to work. Include this as a prominently formatted section in the generated README.

**Python (boto3):**
```python
import boto3, json
bedrock = boto3.client('bedrock-runtime', region_name='us-east-1')

response = bedrock.invoke_model(
    modelId='anthropic.claude-3-5-sonnet-20241022-v2:0',
    contentType='application/json',
    accept='application/json',
    body=json.dumps({
        "anthropic_version": "bedrock-2023-05-31",
        "max_tokens": 1000,
        "messages": [{"role": "user", "content": "Your prompt here"}]
    }),
    requestMetadata={
        'ApplicationName': 'rag-chatbot',
        'TeamName':        'product',
        'Environment':     'production'
    }
)
```

**Node.js (AWS SDK v3):**
```javascript
import { BedrockRuntimeClient, InvokeModelCommand } from "@aws-sdk/client-bedrock-runtime";

const client = new BedrockRuntimeClient({ region: "us-east-1" });
const response = await client.send(new InvokeModelCommand({
  modelId: "anthropic.claude-3-5-sonnet-20241022-v2:0",
  contentType: "application/json",
  accept: "application/json",
  body: JSON.stringify({ anthropic_version: "bedrock-2023-05-31", max_tokens: 1000,
    messages: [{ role: "user", content: "Your prompt here" }] }),
  requestMetadata: {
    ApplicationName: "rag-chatbot",
    TeamName: "product",
    Environment: "production"
  }
}));
```

**Go (AWS SDK v2):**
```go
input := &bedrockruntime.InvokeModelInput{
    ModelId:     aws.String("anthropic.claude-3-5-sonnet-20241022-v2:0"),
    ContentType: aws.String("application/json"),
    Body:        bodyBytes,
    RequestMetadata: map[string]string{
        "ApplicationName": "rag-chatbot",
        "TeamName":        "product",
        "Environment":     "production",
    },
}
```

---

## 6. CloudWatch Dashboard — 12 Widgets, 6 Rows

Create a single `aws_cloudwatch_dashboard` resource. Dashboard name: `Bedrock-AI-Observability-{var.environment}`. Auto-refresh: 5 minutes (300 seconds). All widgets span the full 24-column CloudWatch grid.

**Row 1 — Header (full width, 2 rows tall):**
Text widget with markdown: "# Bedrock AI Observability — {environment}\nAuto-refreshes every 5 minutes | [Open Alarms](link) | Namespace: Custom/BedrockObservability"

**Row 2 — Cost Intelligence (3 widgets × 8 columns):**
- Widget A: `BedrockEstimatedCostUSD` sum/24h by ModelId — stacked bar chart, all 10 models as series
- Widget B: `BedrockEstimatedCostUSD` sum/24h by ApplicationName — pie chart (rag-chatbot, doc-summarizer, code-reviewer, data-enrichment, untagged)
- Widget C: `BedrockEstimatedCostUSD` sum/day over 30 days — time series with threshold annotation at `daily_cost_alert_threshold`

**Row 3 — Token Economics (3 widgets × 8 columns):**
- Widget D: `BedrockInputTokens` + `BedrockOutputTokens` stacked area chart per hour — shows token consumption rate
- Widget E: `BedrockInvocationCount` per model per hour — bar chart showing which model drives volume
- Widget F: `BedrockInvocationCount` per application per hour — time series for team visibility

**Row 4 — Latency Intelligence (2 widgets × 12 columns):**
- Widget G: `BedrockInvocationLatency` p50/p90/p99 for Claude Sonnet — time series with threshold annotation at `latency_p99_threshold_ms`
- Widget H: Average latency per model — horizontal bar chart for model comparison

**Row 5 — Reliability (3 widgets × 8 columns):**
- Widget I: `BedrockErrorCount` + `BedrockThrottleCount` — dual-line time series with distinct colors
- Widget J: Throttle count per model — stacked bar showing which model throttles most
- Widget K: Alarm status widget — shows live status of all 5 CloudWatch alarms

**Row 6 — Chargeback Report (2 widgets × 12 columns):**
- Widget L: 7-day cost by application — time series for weekly chargeback
- Widget M: 7-day invocation count by application — bar chart for team usage comparison

---

## 7. Five CloudWatch Alarms + Cost Anomaly Detection

### ALARM-01: Hourly Cost Rate
```hcl
metric_name         = "BedrockEstimatedCostUSD"
statistic           = "Sum"
period              = 3600
evaluation_periods  = 3
threshold           = var.daily_cost_alert_threshold / 24
comparison_operator = "GreaterThanThreshold"
treat_missing_data  = "notBreaching"
alarm_description   = "Bedrock hourly spend exceeds expected daily rate. Check dashboard for model and team breakdown."
```

### ALARM-02: Statistical Error Rate Anomaly
```hcl
# Use ANOMALY_DETECTION_BAND — fires when error count is 2 standard deviations above normal
comparison_operator = "GreaterThanUpperThreshold"
threshold_metric_id = "e1"
metric_query { id = "e1"; expression = "ANOMALY_DETECTION_BAND(m1, 2)" }
metric_query { id = "m1"; metric { metric_name = "BedrockErrorCount"; period = 300; stat = "Sum" } }
alarm_description   = "Bedrock error rate is statistically anomalous. Likely model endpoint issue."
```

### ALARM-03: Claude Sonnet p99 Latency Regression
```hcl
metric_name        = "BedrockInvocationLatency"
extended_statistic = "p99"
period             = 300
evaluation_periods = 3
threshold          = var.latency_p99_threshold_ms  # default 10000ms
dimensions         = { ModelId = "anthropic.claude-3-5-sonnet-20241022-v2:0" }
alarm_description  = "Claude Sonnet p99 latency exceeds SLO threshold. Customer-facing RAG chatbot may be degraded."
```

### ALARM-04: Throttling Spike
```hcl
metric_name         = "BedrockThrottleCount"
statistic           = "Sum"
period              = 60
evaluation_periods  = 5
threshold           = 10
comparison_operator = "GreaterThanOrEqualToThreshold"
alarm_description   = "Bedrock throttling detected. Add exponential backoff or request quota increase."
```

### ALARM-05: Log Delivery Watchdog
```hcl
# If no logs arrive in 30 minutes, the logging pipeline has failed silently
namespace          = "AWS/Logs"
metric_name        = "IncomingLogEvents"
dimensions         = { LogGroupName = "/aws/bedrock/model-invocations" }
period             = 900
evaluation_periods = 2
threshold          = 0
comparison_operator = "LessThanOrEqualToThreshold"
treat_missing_data  = "breaching"
alarm_description   = "No Bedrock invocation logs in 30 min. Logging configuration may be broken."
```

### Native AWS Cost Anomaly Detection
```hcl
resource "aws_ce_anomaly_monitor" "bedrock" {
  name              = "bedrock-spend-monitor"
  monitor_type      = "DIMENSIONAL"
  monitor_dimension = "SERVICE"
}

resource "aws_ce_anomaly_subscription" "bedrock" {
  name      = "bedrock-daily-anomaly-alert"
  frequency = "DAILY"
  monitor_arn_list = [aws_ce_anomaly_monitor.bedrock.arn]
  subscriber { address = var.alert_email; type = "EMAIL" }
  threshold_expression {
    dimension {
      key           = "ANOMALY_TOTAL_IMPACT_ABSOLUTE"
      values        = [tostring(var.daily_cost_alert_threshold)]
      match_options = ["GREATER_THAN_OR_EQUAL"]
    }
  }
}
```

---

## 8. Terraform File Layout

```
terraform/
├── main.tf                              # Provider config, module orchestration
├── variables.tf                         # region, environment, alert_email, thresholds
├── outputs.tf                           # dashboard_url, log_group_name, lambda_name, sns_arn
├── versions.tf                          # required_version >= 1.7, provider version pins
├── modules/
│   ├── bedrock-logging/                 # Bedrock config, S3 bucket, CW Log Group, KMS, IAM
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   ├── metric-filters/                  # 6 CW metric filters
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   ├── cost-lambda/                     # Lambda + S3 trigger + IAM + archive_file packaging
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   ├── outputs.tf
│   │   └── src/
│   │       └── cost_calculator.py       # Python 3.12 Lambda source
│   ├── dashboard/                       # aws_cloudwatch_dashboard with 12 widgets
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   └── alerting/                        # 5 CW alarms + SNS + Cost Anomaly Detection
│       ├── main.tf
│       ├── variables.tf
│       └── outputs.tf
└── examples/
    └── tfvars/
        └── production.tfvars            # alert_email, thresholds, region
```

---

## 9. Required Outputs

```hcl
output "dashboard_url" {
  value = "https://${var.region}.console.aws.amazon.com/cloudwatch/home?region=${var.region}#dashboards:name=Bedrock-AI-Observability-${var.environment}"
  description = "Direct link to the Bedrock Observability CloudWatch dashboard"
}

output "bedrock_log_group_name"  { value = module.bedrock_logging.log_group_name }
output "bedrock_log_bucket_name" { value = module.bedrock_logging.s3_bucket_name }
output "bedrock_log_bucket_arn"  { value = module.bedrock_logging.s3_bucket_arn }
output "cost_lambda_name"        { value = module.cost_lambda.lambda_name }
output "cost_lambda_arn"         { value = module.cost_lambda.lambda_arn }
output "alert_sns_topic_arn"     { value = module.alerting.sns_topic_arn }
output "anomaly_monitor_arn"     { value = module.alerting.anomaly_monitor_arn }
```

---

## 10. Deployment Protocol

Generate `deploy.sh` that:
1. Checks Terraform >= 1.7, AWS CLI v2, jq installed — fails loudly if missing
2. Verifies `bedrock:GetModelInvocationLoggingConfiguration` permission — common misconfiguration
3. Checks Bedrock model access for `anthropic.claude-3-haiku-20240307-v1:0` — needed for verify.sh test
4. Runs `terraform init`, `terraform plan -out=tfplan`, requires explicit "yes" confirmation
5. Runs `terraform apply tfplan`
6. Saves `terraform output -json > deployment-outputs.json`
7. Prints dashboard URL and tagging instructions for all three languages (Python, Node.js, Go)

---

## 11. Proof-Gate: Acceptance Criteria

Generate `verify.sh` that validates the entire stack is operational end-to-end. All 10 checks must pass. Results written to `verify-results.json`.

### Infrastructure checks (PG-01 through PG-07):
```bash
# PG-01: Bedrock logging enabled with text delivery
aws bedrock get-model-invocation-logging-configuration
# Expected: textDataDeliveryEnabled=true, cloudwatchConfig present, s3Config present

# PG-02: CloudWatch log group retention = 30 days
aws logs describe-log-groups --log-group-name-prefix /aws/bedrock/model-invocations
# Expected: retentionInDays=30

# PG-03: S3 bucket encrypted with aws:kms
aws s3api get-bucket-encryption --bucket ${LOG_BUCKET}
# Expected: SSEAlgorithm=aws:kms

# PG-04: All 6 metric filters present
aws logs describe-metric-filters --log-group-name /aws/bedrock/model-invocations
# Expected: length >= 6

# PG-05: Lambda function active and Python 3.12
aws lambda get-function --function-name bedrock-cost-calculator
# Expected: State=Active, Runtime=python3.12

# PG-06: All 5 CloudWatch alarms exist
aws cloudwatch describe-alarms --alarm-name-prefix bedrock-
# Expected: length(MetricAlarms) >= 5

# PG-07: Dashboard exists
aws cloudwatch list-dashboards --dashboard-name-prefix Bedrock-
# Expected: length(DashboardEntries) >= 1
```

### Live invocation proof-gate (PT-01 through PT-03):
```bash
# Send a real Bedrock invocation to trigger the full pipeline
aws bedrock-runtime invoke-model \
  --model-id "anthropic.claude-3-haiku-20240307-v1:0" \
  --body '{"anthropic_version":"bedrock-2023-05-31","max_tokens":10,"messages":[{"role":"user","content":"Say: OBSERVABILITY_PIPELINE_TEST_OK"}]}' \
  --cli-binary-format raw-in-base64-out \
  /tmp/bedrock-verify-output.json

# PT-01: Invocation log appeared in CloudWatch within 60 seconds
sleep 60
aws logs filter-log-events \
  --log-group-name /aws/bedrock/model-invocations \
  --start-time $(($(date +%s) - 120))000
# Expected: At least 1 event containing the test model ID

# PT-02: BedrockInvocationCount metric populated from filter
sleep 30
aws cloudwatch get-metric-statistics \
  --namespace Custom/BedrockObservability \
  --metric-name BedrockInvocationCount \
  --start-time $(date -u --date='10 minutes ago' +%Y-%m-%dT%H:%M:%SZ) \
  --end-time $(date -u +%Y-%m-%dT%H:%M:%SZ) \
  --period 600 --statistics Sum
# Expected: At least 1 datapoint — proves metric filters are working

# PT-03: Lambda executed with 0 errors
aws cloudwatch get-metric-statistics \
  --namespace AWS/Lambda \
  --metric-name Errors \
  --dimensions Name=FunctionName,Value=bedrock-cost-calculator \
  --start-time $(date -u --date='15 minutes ago' +%Y-%m-%dT%H:%M:%SZ) \
  --end-time $(date -u +%Y-%m-%dT%H:%M:%SZ) \
  --period 900 --statistics Sum
# Expected: Sum=0 — cost calculator processed S3 log without errors
```

---

## 12. Output Format

Return:

1. The full Terraform file tree as complete, deployable code blocks — every file in every module, including the complete Python Lambda source `modules/cost-lambda/src/cost_calculator.py` with the full BEDROCK_PRICING dict and handler logic
2. `deploy.sh` per section 10 — executable, with prerequisite checks and tagging instructions
3. `verify.sh` per section 11 — sends a real Bedrock invocation and checks PG-01 through PT-03, outputs `verify-results.json`
4. `README.md` containing:
   - ASCII architecture diagram showing the full data flow from Bedrock call → logs → metrics → dashboard → alarms
   - The "How to tag your Bedrock calls" section in Python, Node.js, and Go
   - Cost of the observability stack itself (Lambda + CloudWatch metrics + S3 + alarms): ~$3-5/month at 1M invocations/month
   - Pricing accuracy disclaimer: "Update BEDROCK_PRICING in cost_calculator.py when AWS releases new models or adjusts pricing"

Do NOT summarize or describe the files. Emit them complete and ready to write to disk.

---

## What the proof-gate guarantees

After running `verify.sh`, the operator has captured evidence in `verify-results.json` confirming:

1. **PG-01** — Bedrock invocation logging active for text, embeddings, and images
2. **PG-02** — CloudWatch log group with 30-day retention and KMS encryption
3. **PG-03** — S3 bucket with SSE-KMS (customer-managed key)
4. **PG-04** — All 6 metric filters active in Custom/BedrockObservability namespace
5. **PG-05** — Cost calculator Lambda is Active on Python 3.12
6. **PG-06** — All 5 CloudWatch alarms configured and in OK state
7. **PG-07** — Dashboard exists and named correctly
8. **PT-01** — Real Bedrock invocation log appeared in CloudWatch within 60 seconds — proves end-to-end log delivery
9. **PT-02** — BedrockInvocationCount metric populated — proves metric filters are extracting from logs
10. **PT-03** — Cost calculator Lambda ran with 0 errors — proves cost attribution pipeline is operational

This is the only AWS prompt in existence that validates Bedrock observability by actually invoking a model and watching the data flow through the entire pipeline in real time.
