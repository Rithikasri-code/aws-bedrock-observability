#!/usr/bin/env bash
# deploy.sh — Bedrock AI Observability Stack deployment
set -euo pipefail

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
info()  { echo -e "${YELLOW}→${NC} $1"; }
pass()  { echo -e "${GREEN}✓${NC} $1"; }
error() { echo -e "${RED}✗ ERROR:${NC} $1"; exit 1; }

echo "════════════════════════════════════════"
echo "  Bedrock AI Observability Stack"
echo "  Deployment — $(date -u)"
echo "════════════════════════════════════════"

# Step 1: Prerequisites
info "Step 1/5: Checking prerequisites..."
terraform version | grep -q "Terraform v1\.[789]\|Terraform v[2-9]" || error "Terraform 1.7+ required"
pass "Terraform OK"
aws --version &>/dev/null || error "AWS CLI v2 not found"
pass "AWS CLI OK"
jq --version &>/dev/null || error "jq not found"
pass "jq OK"

ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
info "Deploying to account: $ACCOUNT_ID"

# Step 2: Verify Bedrock permission
info "Step 2/5: Verifying Bedrock permissions..."
aws bedrock get-model-invocation-logging-configuration &>/dev/null && \
  pass "Bedrock logging permission confirmed" || \
  error "Missing bedrock:GetModelInvocationLoggingConfiguration — check IAM permissions"

# Step 3: Terraform init
info "Step 3/5: Initializing Terraform..."
TFVARS="terraform/examples/tfvars/production.tfvars"
[[ -f "$TFVARS" ]] || error "Fill in $TFVARS before deploying"
terraform -chdir=terraform init -reconfigure
pass "Terraform initialized"

# Step 4: Plan
info "Step 4/5: Planning..."
terraform -chdir=terraform plan \
  -var-file="../examples/tfvars/production.tfvars" \
  -out=tfplan 2>&1 | tee /tmp/plan-out.txt
echo ""
read -r -p "  Continue with apply? (yes/no): " CONFIRM
[[ "$CONFIRM" == "yes" ]] || error "Deployment cancelled"

# Step 5: Apply
info "Step 5/5: Applying..."
terraform -chdir=terraform apply tfplan
terraform -chdir=terraform output -json > deployment-outputs.json
pass "Deployment complete"

DASHBOARD_URL=$(jq -r '.dashboard_url.value' deployment-outputs.json)
echo ""
echo "════════════════════════════════════════"
echo -e "  ${GREEN}DONE!${NC}"
echo ""
echo "  Dashboard: $DASHBOARD_URL"
echo ""
echo "  Next: Tag your Bedrock invocations with requestMetadata:"
echo "  Python: client.invoke_model(modelId='...', body='...'"
echo "    clientRequestToken='req-id',"
echo "    requestMetadata={'ApplicationName':'your-app','TeamName':'your-team','Environment':'production'})"
echo ""
echo "  Run verify.sh to confirm the stack is operational"
echo "════════════════════════════════════════"
