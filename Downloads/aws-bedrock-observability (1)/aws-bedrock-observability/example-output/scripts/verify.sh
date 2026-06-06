#!/usr/bin/env bash
# verify.sh — Proof-gate for Bedrock AI Observability Stack
set -euo pipefail

GREEN='\033[0;32m'; RED='\033[0;31m'; YELLOW='\033[1;33m'; NC='\033[0m'
PASS=0; FAIL=0
RESULTS="[]"

log_pass() { echo -e "${GREEN}✓ PASS${NC} — $1"; PASS=$((PASS+1)); RESULTS=$(echo "$RESULTS" | jq ". += [{\"test\":\"$1\",\"status\":\"PASS\"}]"); }
log_fail() { echo -e "${RED}✗ FAIL${NC} — $1"; FAIL=$((FAIL+1)); RESULTS=$(echo "$RESULTS" | jq ". += [{\"test\":\"$1\",\"status\":\"FAIL\",\"detail\":\"$2\"}]"); }
log_info() { echo -e "${YELLOW}→${NC} $1"; }

echo "════════════════════════════════════════"
echo "  Bedrock Observability — Proof-Gate"
echo "  $(date -u)"
echo "════════════════════════════════════════"

[[ -f "deployment-outputs.json" ]] || { echo "ERROR: Run deploy.sh first"; exit 1; }

LOG_GROUP=$(jq -r '.bedrock_log_group_name.value' deployment-outputs.json)
LOG_BUCKET=$(jq -r '.bedrock_log_bucket_name.value' deployment-outputs.json)
LAMBDA_NAME=$(jq -r '.cost_lambda_name.value' deployment-outputs.json)
DASHBOARD_URL=$(jq -r '.dashboard_url.value' deployment-outputs.json)

echo ""
echo "── Pre-Stimulus Checks ──────────────────"

# PG-01: Bedrock logging enabled
log_info "PG-01: Bedrock invocation logging configuration..."
LOGGING=$(aws bedrock get-model-invocation-logging-configuration \
  --query 'loggingConfig.textDataDeliveryEnabled' --output text 2>/dev/null || echo "false")
[[ "$LOGGING" == "True" ]] && log_pass "PG-01: Bedrock logging enabled" || log_fail "PG-01" "textDataDeliveryEnabled=false"

# PG-02: Log group exists with correct retention
log_info "PG-02: CloudWatch Log Group retention..."
RETENTION=$(aws logs describe-log-groups \
  --log-group-name-prefix "$LOG_GROUP" \
  --query 'logGroups[0].retentionInDays' --output text 2>/dev/null || echo "0")
[[ "$RETENTION" == "30" ]] && log_pass "PG-02: Log group retention = 30 days" || log_fail "PG-02" "retention=$RETENTION (expected 30)"

# PG-03: S3 bucket encrypted
log_info "PG-03: S3 bucket KMS encryption..."
ENC=$(aws s3api get-bucket-encryption --bucket "$LOG_BUCKET" \
  --query 'ServerSideEncryptionConfiguration.Rules[0].ApplyServerSideEncryptionByDefault.SSEAlgorithm' \
  --output text 2>/dev/null || echo "NONE")
[[ "$ENC" == "aws:kms" ]] && log_pass "PG-03: S3 bucket encrypted with aws:kms" || log_fail "PG-03" "SSEAlgorithm=$ENC"

# PG-04: Metric filters exist
log_info "PG-04: CloudWatch metric filters..."
FILTER_COUNT=$(aws logs describe-metric-filters \
  --log-group-name "$LOG_GROUP" \
  --query 'length(metricFilters)' --output text 2>/dev/null || echo "0")
[[ "$FILTER_COUNT" -ge 6 ]] && log_pass "PG-04: $FILTER_COUNT metric filters found" || log_fail "PG-04" "Only $FILTER_COUNT filters (expected 6)"

# PG-05: Lambda active
log_info "PG-05: Cost calculator Lambda state..."
LAMBDA_STATE=$(aws lambda get-function --function-name "$LAMBDA_NAME" \
  --query 'Configuration.State' --output text 2>/dev/null || echo "NOT_FOUND")
[[ "$LAMBDA_STATE" == "Active" ]] && log_pass "PG-05: Lambda is Active" || log_fail "PG-05" "State=$LAMBDA_STATE"

# PG-06: Alarms exist
log_info "PG-06: CloudWatch alarms..."
ALARM_COUNT=$(aws cloudwatch describe-alarms \
  --alarm-name-prefix "bedrock-" \
  --query 'length(MetricAlarms)' --output text 2>/dev/null || echo "0")
[[ "$ALARM_COUNT" -ge 5 ]] && log_pass "PG-06: $ALARM_COUNT alarms found" || log_fail "PG-06" "Only $ALARM_COUNT alarms (expected 5)"

# PG-07: Dashboard exists
log_info "PG-07: CloudWatch dashboard..."
DASH_COUNT=$(aws cloudwatch list-dashboards \
  --dashboard-name-prefix "Bedrock-" \
  --query 'length(DashboardEntries)' --output text 2>/dev/null || echo "0")
[[ "$DASH_COUNT" -ge 1 ]] && log_pass "PG-07: Dashboard found" || log_fail "PG-07" "No dashboard found"

echo ""
echo "── Live Invocation Test ─────────────────"

# Send real test invocation
log_info "Sending test invocation to Claude Haiku..."
aws bedrock-runtime invoke-model \
  --model-id "anthropic.claude-3-haiku-20240307-v1:0" \
  --body '{"anthropic_version":"bedrock-2023-05-31","max_tokens":10,"messages":[{"role":"user","content":"Say: OBSERVABILITY_TEST_OK"}]}' \
  --cli-binary-format raw-in-base64-out \
  --region us-east-1 \
  /tmp/bedrock-test-output.json &>/dev/null && \
  log_pass "Test invocation sent to Bedrock" || log_fail "Test invocation" "aws bedrock-runtime invoke-model failed — check model access"

# PT-01: Log appeared in CloudWatch
log_info "PT-01: Waiting 60s for log delivery..."
sleep 60
LOG_COUNT=$(aws logs filter-log-events \
  --log-group-name "$LOG_GROUP" \
  --start-time $(( ($(date +%s) - 120) * 1000 )) \
  --query 'length(events)' --output text 2>/dev/null || echo "0")
[[ "$LOG_COUNT" -gt 0 ]] && \
  log_pass "PT-01: $LOG_COUNT invocation log event(s) in CloudWatch" || \
  log_fail "PT-01" "No log events after 60s — check Bedrock logging config"

# PT-02: Custom metric appeared
log_info "PT-02: Checking for BedrockInvocationCount metric..."
sleep 30
METRIC_COUNT=$(aws cloudwatch get-metric-statistics \
  --namespace "Custom/BedrockObservability" \
  --metric-name "BedrockInvocationCount" \
  --start-time "$(date -u --date='10 minutes ago' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v-10M +%Y-%m-%dT%H:%M:%SZ)" \
  --end-time "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  --period 600 --statistics Sum \
  --query 'length(Datapoints)' --output text 2>/dev/null || echo "0")
[[ "$METRIC_COUNT" -gt 0 ]] && \
  log_pass "PT-02: BedrockInvocationCount metric populated" || \
  log_fail "PT-02" "No metric datapoints — check metric filters"

# PT-03: Lambda ran without errors
log_info "PT-03: Checking Lambda error count..."
LAMBDA_ERRORS=$(aws cloudwatch get-metric-statistics \
  --namespace "AWS/Lambda" \
  --metric-name "Errors" \
  --dimensions "Name=FunctionName,Value=$LAMBDA_NAME" \
  --start-time "$(date -u --date='15 minutes ago' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v-15M +%Y-%m-%dT%H:%M:%SZ)" \
  --end-time "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  --period 900 --statistics Sum \
  --query 'Datapoints[0].Sum' --output text 2>/dev/null || echo "None")
[[ "$LAMBDA_ERRORS" == "0" || "$LAMBDA_ERRORS" == "None" ]] && \
  log_pass "PT-03: Lambda 0 errors — cost calculator running clean" || \
  log_fail "PT-03" "Lambda errors=$LAMBDA_ERRORS — check /aws/lambda/$LAMBDA_NAME logs"

# Final summary
echo ""
echo "════════════════════════════════════════"
echo "  PROOF-GATE SUMMARY"
echo -e "  ${GREEN}PASS: $PASS${NC}   ${RED}FAIL: $FAIL${NC}"
echo ""
echo "  Dashboard: $DASHBOARD_URL"
echo "════════════════════════════════════════"

echo "$RESULTS" | jq '.' > verify-results.json
echo "  Results saved to verify-results.json"

[[ "$FAIL" -eq 0 ]] && exit 0 || exit 1
