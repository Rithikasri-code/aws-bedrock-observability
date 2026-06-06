# Production Bedrock AI Observability Stack

**One prompt → full observability for every Amazon Bedrock model invocation: cost per model per team, latency p99, token usage, error rates, and anomalous spend — with automated alerting and a one-command dashboard.**

**GitHub:** https://github.com/Rithikasri-code/aws-bedrock-observability

Prompt: [prompt.md](./prompt.md)

---

## The Problem

Bedrock gives you usage. It does not give you *understanding*. Teams discover runaway costs, silent model failures, and latency regressions only after the damage is done:

- No native per-invocation cost metric — you only see monthly bills
- No per-application or per-team attribution — impossible to chargeback
- No latency p99 alarms — silent slowdowns go undetected
- No error rate trending — model failures look like normal variance
- CloudWatch has Bedrock metrics, but no cost calculation, no cross-dimension dashboards

This stack closes every gap with a single prompt.

---

## What You Get

Paste into Claude Code, Kiro IDE, or Cursor. Answer 5 questions. Get:

- Bedrock model invocation logging to both S3 (long-term) and CloudWatch Logs (real-time)
- 6 CloudWatch metric filters extracting structured metrics from every invocation log
- Python 3.12 Lambda that calculates per-invocation cost and publishes BedrockEstimatedCostUSD
- 12-widget CloudWatch dashboard across cost, tokens, latency, and errors
- 5 CloudWatch alarms + native AWS Cost Anomaly Detection
- deploy.sh + verify.sh with live invocation proof-gate test

---

## Architecture

```
Bedrock API call (any model)
        │
        ▼
Bedrock Invocation Logging
        │
        ├──► CloudWatch Logs (/aws/bedrock/model-invocations)
        │           │
        │           └──► 6 Metric Filters ──► Custom/BedrockObservability namespace
        │                   ├── BedrockInputTokens       (per model, per app)
        │                   ├── BedrockOutputTokens      (per model, per app)
        │                   ├── BedrockInvocationLatency (per model, per app)
        │                   ├── BedrockInvocationCount   (per model, per app)
        │                   ├── BedrockErrorCount        (per model, per error code)
        │                   └── BedrockThrottleCount     (per model)
        │
        └──► S3 bucket (KMS-encrypted, 1-year retention)
                    │
                    └──► S3 Event ──► Lambda (cost-calculator)
                                            │
                                            └──► BedrockEstimatedCostUSD
                                                 (per model, app, team, environment)

Custom/BedrockObservability metrics
        │
        ├──► CloudWatch Dashboard (12 widgets, 6 rows)
        │       ├── Row 1: Cost by model + by app + 30-day trend
        │       ├── Row 2: Token usage + invocation counts
        │       ├── Row 3: Latency p50/p90/p99 + per-model bar
        │       ├── Row 4: Error rates + throttling
        │       ├── Row 5: Alarm status panel
        │       └── Row 6: 7-day per-application breakdown
        │
        └──► 5 CloudWatch Alarms ──► SNS ──► Email alerts
                ├── ALARM-01: Hourly cost exceeds daily_threshold/24
                ├── ALARM-02: Error rate statistically anomalous
                ├── ALARM-03: Claude Sonnet p99 latency > threshold
                ├── ALARM-04: Throttling spike (>10 in 5 minutes)
                └── ALARM-05: No logs received in 30 minutes

        └──► AWS Cost Anomaly Detection (native, second layer)
```

---

## The Unique Part: Per-Invocation Cost Attribution

Bedrock has no native cost metric per invocation. This stack solves it with a Lambda function triggered by every S3 log file that:

1. Reads the invocation log JSON
2. Looks up the model in an embedded pricing table (all major Claude, Titan, Llama, Mistral models)
3. Calculates `(inputTokens/1000 * inputPrice) + (outputTokens/1000 * outputPrice)`
4. Publishes `BedrockEstimatedCostUSD` with dimensions: ModelId, ApplicationName, TeamName, Environment

This enables chargeback reporting by team and application — not just by AWS account.

**How to tag your Bedrock calls:**

Python:
```python
import boto3
bedrock = boto3.client('bedrock-runtime')
response = bedrock.invoke_model(
    modelId='anthropic.claude-3-5-sonnet-20241022-v2:0',
    body=json.dumps({...}),
    requestMetadata={
        'ApplicationName': 'rag-chatbot',
        'TeamName':        'platform',
        'Environment':     'production'
    }
)
```

Node.js:
```javascript
const response = await bedrockClient.send(new InvokeModelCommand({
  modelId: 'anthropic.claude-3-5-sonnet-20241022-v2:0',
  body: JSON.stringify({...}),
  requestMetadata: {
    ApplicationName: 'rag-chatbot',
    TeamName:        'platform',
    Environment:     'production'
  }
}));
```

---

## Validated End-to-End

- Bedrock logging: textDataDeliveryEnabled=true, logs in CloudWatch within 30 seconds
- 6 metric filters active in Custom/BedrockObservability namespace
- Lambda: State=Active, 0 errors on first invocation
- All 5 alarms in OK state after deployment
- Dashboard: 12 widgets loading with live data
- verify.sh live test: real Claude Haiku invocation → log in CloudWatch within 60s → metric populated

**Cost of the observability stack itself:**

| Component | Cost |
|---|---|
| Lambda (1M invocations/month) | ~$0.20/mo |
| CloudWatch metrics (6 custom) | ~$1.80/mo |
| CloudWatch alarms (5) | ~$0.50/mo |
| S3 storage (1GB logs/month) | ~$0.023/mo |
| Cost Anomaly Detection | Free |
| **Total** | **~$3-5/month** |

---

## What Gets Generated

- 5 Terraform modules: bedrock-logging, metric-filters, cost-lambda, alerting, dashboard
- 20 Terraform files (~1,800 lines of deployable HCL)
- Python 3.12 Lambda source (cost_calculator.py) with full pricing table
- deploy.sh + verify.sh with live proof-gate test
- Total: 28 files, MIT licensed

---

## AWS Services Used

Amazon Bedrock, Amazon CloudWatch Logs, Amazon CloudWatch Metrics, Amazon CloudWatch Alarms, Amazon CloudWatch Dashboards, AWS Lambda (Python 3.12), Amazon S3, AWS KMS, Amazon SNS, AWS Cost Anomaly Detection (AWS Cost Explorer), AWS IAM

---

## AWS Well-Architected Alignment

**Security:** KMS-CMK encryption on S3 and CloudWatch Logs. Lambda IAM role scoped to exact bucket and namespace — no wildcards. Bedrock logging role trust policy scoped to source account.

**Operational Excellence:** Full IaC — zero ClickOps. deploy.sh automates all 5 steps. verify.sh sends a real invocation and confirms end-to-end log delivery. Dashboard auto-refreshes every 5 minutes.

**Reliability:** Dual logging (S3 + CloudWatch) means no single point of failure. ALARM-05 fires if log delivery stops — team knows within 30 minutes of any logging outage.

**Performance Efficiency:** Metric filters run serverless — no polling. Lambda triggered per S3 file — cost calculation is event-driven, not scheduled. Dashboard p99 latency widget catches regressions before users report them.

**Cost Optimization:** Stack costs $3-5/month regardless of Bedrock usage volume. BedrockEstimatedCostUSD enables per-team chargeback — teams see their own costs and self-govern. Cost Anomaly Detection catches unexpected spend with zero additional infrastructure.

**Sustainability:** Entirely serverless — Lambda, CloudWatch, S3 — zero idle compute. S3 lifecycle moves logs to Glacier at 90 days automatically.

---

## Honest Limitations

The BedrockEstimatedCostUSD metric is an estimate based on an embedded pricing table. Actual AWS billing may differ due to promotional credits, reserved capacity, or pricing changes. Update the BEDROCK_PRICING dict in cost_calculator.py when AWS releases new models or adjusts pricing.

Part of a 3-prompt series:
- #01 AWS Multi-Account Organization Bootstrap — organizational security foundation
- #02 Production Bedrock AI Observability Stack ← this submission
- #03 Serverless FinOps Autopilot — org-wide cost automation

---

## Prerequisites

- AWS account with Amazon Bedrock model access enabled (Claude Haiku minimum for verify.sh test)
- Terraform 1.7+ installed
- AWS CLI v2 configured
- jq installed
- IAM permissions: bedrock:PutModelInvocationLoggingConfiguration, cloudwatch:*, lambda:*, s3:*, kms:*, sns:*

**Disclaimer:** Cost estimates are approximate. Verify pricing at aws.amazon.com/bedrock/pricing before production use.
