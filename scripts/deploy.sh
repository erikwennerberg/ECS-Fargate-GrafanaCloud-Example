#!/bin/bash
set -euo pipefail

# Configuration — override via environment variables or edit here
AWS_PROFILE="${AWS_PROFILE:-your-aws-profile}"
AWS_REGION="${AWS_REGION:-eu-west-1}"
PROJECT_NAME="${PROJECT_NAME:-kering-otel-demo}"

export AWS_PROFILE
export AWS_REGION

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"
TERRAFORM_DIR="$ROOT_DIR/terraform"

echo "============================================"
echo "  Kering OTEL Demo - ECS Fargate Deployment"
echo "============================================"
echo ""

# Step 1: Terraform Init & Apply
echo "[1/5] Running Terraform..."
cd "$TERRAFORM_DIR"
terraform init
terraform apply -auto-approve

# Step 2: Get outputs
echo ""
echo "[2/6] Fetching infrastructure outputs..."
ECR_ORDER=$(terraform output -raw ecr_order_service_url)
ECR_PAYMENT=$(terraform output -raw ecr_payment_service_url)
ECR_NOTIFICATION=$(terraform output -raw ecr_notification_service_url)
ECR_ALLOY=$(terraform output -raw ecr_alloy_url)
ECR_TRAFFIC=$(terraform output -raw ecr_traffic_generator_url)
MSK_ARN=$(terraform output -raw msk_cluster_arn)
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

echo "  ECR Order Service:        $ECR_ORDER"
echo "  ECR Payment Service:      $ECR_PAYMENT"
echo "  ECR Notification Service: $ECR_NOTIFICATION"
echo "  ECR Alloy:                $ECR_ALLOY"
echo "  ECR Traffic Generator:    $ECR_TRAFFIC"
echo "  MSK ARN:                  $MSK_ARN"

# Step 3: Get MSK bootstrap servers and update SSM
echo ""
echo "[3/6] Fetching MSK bootstrap servers..."
BOOTSTRAP_SERVERS=$(aws kafka get-bootstrap-brokers \
  --cluster-arn "$MSK_ARN" \
  --query 'BootstrapBrokerStringSaslIam' \
  --output text \
  --region "$AWS_REGION")

echo "  Bootstrap Servers: $BOOTSTRAP_SERVERS"

aws ssm put-parameter \
  --name "/${PROJECT_NAME}/msk-bootstrap-servers" \
  --value "$BOOTSTRAP_SERVERS" \
  --type String \
  --overwrite \
  --region "$AWS_REGION"

echo "  Updated SSM parameter with bootstrap servers"

# Step 4: Build and push Docker images
echo ""
echo "[4/6] Building and pushing Docker images..."

# ECR Login
aws ecr get-login-password --region "$AWS_REGION" | \
  docker login --username AWS --password-stdin "$ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com"

# Build and push order-service
echo "  Building order-service..."
docker build -t "$ECR_ORDER:latest" "$ROOT_DIR/apps/order-service"
docker push "$ECR_ORDER:latest"

# Build and push payment-service
echo "  Building payment-service..."
docker build -t "$ECR_PAYMENT:latest" "$ROOT_DIR/apps/payment-service"
docker push "$ECR_PAYMENT:latest"

# Build and push notification-service
echo "  Building notification-service..."
docker build -t "$ECR_NOTIFICATION:latest" "$ROOT_DIR/apps/notification-service"
docker push "$ECR_NOTIFICATION:latest"

# Build and push alloy
echo "  Building alloy..."
docker build -t "$ECR_ALLOY:latest" "$ROOT_DIR/alloy"
docker push "$ECR_ALLOY:latest"

# Build and push traffic-generator
echo "  Building traffic-generator..."
docker build -t "$ECR_TRAFFIC:latest" "$ROOT_DIR/apps/traffic-generator"
docker push "$ECR_TRAFFIC:latest"

# Step 5: Force new deployment of ECS services
echo ""
echo "[5/6] Forcing ECS service redeployments..."
CLUSTER_NAME=$(terraform output -raw ecs_cluster_name)

aws ecs update-service --cluster "$CLUSTER_NAME" --service "${PROJECT_NAME}-alloy" \
  --force-new-deployment --region "$AWS_REGION" > /dev/null
echo "  Redeployed: alloy"

sleep 30  # Give Alloy time to start

aws ecs update-service --cluster "$CLUSTER_NAME" --service "${PROJECT_NAME}-order-service" \
  --force-new-deployment --region "$AWS_REGION" > /dev/null
echo "  Redeployed: order-service"

aws ecs update-service --cluster "$CLUSTER_NAME" --service "${PROJECT_NAME}-payment-service" \
  --force-new-deployment --region "$AWS_REGION" > /dev/null
echo "  Redeployed: payment-service"

aws ecs update-service --cluster "$CLUSTER_NAME" --service "${PROJECT_NAME}-notification-service" \
  --force-new-deployment --region "$AWS_REGION" > /dev/null
echo "  Redeployed: notification-service"

sleep 15  # Give app services time to register in service discovery

# Step 6: Start traffic generator
echo ""
echo "[6/6] Starting traffic generator..."
aws ecs update-service --cluster "$CLUSTER_NAME" --service "${PROJECT_NAME}-traffic-generator" \
  --force-new-deployment --region "$AWS_REGION" > /dev/null
echo "  Redeployed: traffic-generator"

echo ""
echo "============================================"
echo "  Deployment Complete!"
echo "============================================"
echo ""
echo "Services:"
echo "  - order-service:        Listening on port 8080"
echo "  - payment-service:      Listening on port 8081"
echo "  - notification-service: Listening on port 8082"
echo "  - alloy:                OTLP gRPC on :4317, HTTP on :4318, UI on :12345"
echo "  - traffic-generator:    Sending orders every ${INTERVAL_SECONDS:-5}s"
echo ""
echo "Alloy endpoint (internal): alloy.${PROJECT_NAME}.local:4317"
echo ""
echo "Traffic is being generated automatically!"
echo "Check CloudWatch Logs at: /ecs/${PROJECT_NAME}"
echo ""
echo "View traces in Grafana Cloud -> Explore -> Tempo"
echo "View metrics in Grafana Cloud -> Explore -> Prometheus"
echo "View logs in Grafana Cloud -> Explore -> Loki"
echo ""
