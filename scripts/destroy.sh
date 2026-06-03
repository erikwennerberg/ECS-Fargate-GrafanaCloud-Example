#!/bin/bash
set -euo pipefail

AWS_PROFILE="${AWS_PROFILE:-your-aws-profile}"
AWS_REGION="${AWS_REGION:-eu-west-1}"

export AWS_PROFILE
export AWS_REGION

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TERRAFORM_DIR="$(dirname "$SCRIPT_DIR")/terraform"

echo "============================================"
echo "  Destroying Kering OTEL Demo Infrastructure"
echo "============================================"
echo ""
echo "WARNING: This will destroy ALL resources!"
read -p "Are you sure? (yes/no): " confirm

if [ "$confirm" != "yes" ]; then
  echo "Aborted."
  exit 0
fi

cd "$TERRAFORM_DIR"
terraform destroy -auto-approve

echo ""
echo "All resources destroyed."
