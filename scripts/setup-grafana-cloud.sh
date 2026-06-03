#!/bin/bash
set -euo pipefail

# This script configures Grafana Cloud OTLP credentials for the Alloy collector.
# It uses gcx to authenticate and retrieve the necessary endpoints/tokens.

PROJECT_NAME="${PROJECT_NAME:-kering-otel-demo}"
AWS_PROFILE="${AWS_PROFILE:-your-aws-profile}"
AWS_REGION="${AWS_REGION:-eu-west-1}"

export AWS_PROFILE
export AWS_REGION

echo "============================================"
echo "  Grafana Cloud OTLP Configuration"
echo "============================================"
echo ""

# Check if gcx has a cloud token configured
GCX_HAS_CLOUD=$(gcx config view --agent 2>/dev/null | python3 -c "
import sys, json
data = json.loads(sys.stdin.read())
ctx = data.get('contexts', {}).get(data.get('current-context', ''), {})
has_cloud = 'cloud' in ctx and 'token' in ctx.get('cloud', {})
print('yes' if has_cloud else 'no')
" 2>/dev/null || echo "no")

if [ "$GCX_HAS_CLOUD" != "yes" ]; then
  echo "gcx does not have a Grafana Cloud token configured."
  echo "Running 'gcx login --cloud' to authenticate with Grafana Cloud..."
  echo "(This will open your browser for authentication)"
  echo ""
  gcx login --cloud
  echo ""
fi

# Get stack details
STACK_SLUG="${GRAFANA_STACK_SLUG:-your-stack-slug}"
echo "Fetching stack details for: $STACK_SLUG"

STACK_INFO=$(gcx stacks get "$STACK_SLUG" --json list 2>/dev/null || true)
if [ -z "$STACK_INFO" ]; then
  echo "ERROR: Could not fetch stack details. Please set OTLP_ENDPOINT and INSTANCE_ID manually."
  echo "Find these at: https://grafana.com → Your Stack → Connections → OpenTelemetry"
  read -p "OTLP Endpoint: " OTLP_ENDPOINT
  read -p "Instance ID: " INSTANCE_ID
else
  OTLP_ENDPOINT=$(echo "$STACK_INFO" | python3 -c "
import sys, json
data = json.loads(sys.stdin.read())
region = data.get('regionSlug', 'us-east-0')
print(f'https://otlp-gateway-prod-{region}.grafana.net/otlp')
")
  INSTANCE_ID=$(echo "$STACK_INFO" | python3 -c "
import sys, json
data = json.loads(sys.stdin.read())
print(data.get('id', ''))
")
fi

echo "  OTLP Endpoint: $OTLP_ENDPOINT"
echo "  Instance ID:   $INSTANCE_ID"
echo ""

# Create or retrieve a Cloud Access Policy token for OTLP push
echo "Creating Grafana Cloud access policy token for OTLP..."
echo ""

# Try to create via gcx API, fallback to manual entry
TOKEN=""
if command -v gcx &>/dev/null; then
  # Try creating a token via the Cloud API
  TOKEN=$(gcx api "/api/serviceaccounts" -X POST \
    -d "{\"name\":\"alloy-otel-push-${PROJECT_NAME}\",\"role\":\"Editor\"}" \
    --agent 2>/dev/null | python3 -c "
import sys, json
data = json.loads(sys.stdin.read())
print(data.get('id', ''))
" 2>/dev/null || echo "")

  if [ -n "$TOKEN" ] && [ "$TOKEN" != "" ]; then
    SA_ID="$TOKEN"
    TOKEN_RESPONSE=$(gcx api "/api/serviceaccounts/${SA_ID}/tokens" -X POST \
      -d "{\"name\":\"alloy-otel-token\"}" \
      --agent 2>/dev/null || echo "")
    TOKEN=$(echo "$TOKEN_RESPONSE" | python3 -c "
import sys, json
data = json.loads(sys.stdin.read())
print(data.get('key', ''))
" 2>/dev/null || echo "")
  fi
fi

if [ -z "$TOKEN" ] || [ "$TOKEN" = "" ]; then
  echo ""
  echo "Could not auto-generate token. Please create one manually:"
  echo ""
  echo "  1. Go to https://grafana.com/orgs/$(echo $STACK_SLUG)/access-policies"
  echo "  2. Create an Access Policy with scopes:"
  echo "     - metrics:write"
  echo "     - logs:write"
  echo "     - traces:write"
  echo "  3. Create a token under that policy"
  echo ""
  read -p "Paste your Grafana Cloud API token: " TOKEN
fi

if [ -z "$TOKEN" ]; then
  echo "ERROR: No token provided. Exiting."
  exit 1
fi

# Store credentials in AWS SSM Parameter Store (encrypted)
echo ""
echo "Storing credentials in AWS SSM Parameter Store..."

aws ssm put-parameter \
  --name "/${PROJECT_NAME}/grafana-cloud-otlp-endpoint" \
  --value "$OTLP_ENDPOINT" \
  --type "String" \
  --overwrite \
  --region "$AWS_REGION" > /dev/null

aws ssm put-parameter \
  --name "/${PROJECT_NAME}/grafana-cloud-instance-id" \
  --value "$INSTANCE_ID" \
  --type "String" \
  --overwrite \
  --region "$AWS_REGION" > /dev/null

aws ssm put-parameter \
  --name "/${PROJECT_NAME}/grafana-cloud-api-key" \
  --value "$TOKEN" \
  --type "SecureString" \
  --overwrite \
  --region "$AWS_REGION" > /dev/null

echo "  Stored: /${PROJECT_NAME}/grafana-cloud-otlp-endpoint"
echo "  Stored: /${PROJECT_NAME}/grafana-cloud-instance-id"
echo "  Stored: /${PROJECT_NAME}/grafana-cloud-api-key (encrypted)"

# Write terraform.tfvars
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TFVARS_FILE="$(dirname "$SCRIPT_DIR")/terraform/terraform.tfvars"

cat > "$TFVARS_FILE" <<EOF
aws_region  = "${AWS_REGION}"
aws_profile = "${AWS_PROFILE}"

grafana_cloud_otlp_endpoint = "${OTLP_ENDPOINT}"
grafana_cloud_instance_id   = "${INSTANCE_ID}"
grafana_cloud_api_key       = "${TOKEN}"
EOF

echo ""
echo "  Written: terraform/terraform.tfvars"
echo ""
echo "============================================"
echo "  Grafana Cloud OTLP configured!"
echo "============================================"
echo ""
echo "You can now run: ./scripts/deploy.sh"
