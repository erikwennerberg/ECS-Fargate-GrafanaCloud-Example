# Instrumenting ECS Fargate Applications with OpenTelemetry and Grafana Cloud

A complete, production-ready example of how to instrument Java microservices running on AWS ECS Fargate with **OpenTelemetry** auto-instrumentation, collect telemetry via **Grafana Alloy**, and ship traces, metrics, and logs to **Grafana Cloud**.

![Architecture Diagram](docs/architecture-diagram.png)

## What You'll Build

A three-service event-driven pipeline on ECS Fargate:

| Service | Role | Port |
|---------|------|------|
| **order-service** | REST API — creates orders, publishes to Kafka `orders` topic | 8080 |
| **payment-service** | Consumes from `orders`, processes payment, publishes to `payments` topic | 8081 |
| **notification-service** | Consumes from `payments`, sends notifications | 8082 |
| **traffic-generator** | Continuously sends orders to generate telemetry | — |
| **Grafana Alloy** | OTLP collector — receives telemetry and forwards to Grafana Cloud | 4317/4318 |

All Java services are **automatically instrumented** using the OpenTelemetry Java Agent — no code changes required. Distributed traces propagate across Kafka via W3C trace context headers.

## Architecture Overview

```
┌─────────────────── AWS ECS Fargate ───────────────────────────┐
│                                                                │
│  ┌──────────────┐  Kafka   ┌─────────────────┐  Kafka         │
│  │order-service │────────▶│ payment-service  │────────▶       │
│  │ + OTEL Agent │ "orders" │  + OTEL Agent   │ "payments"     │
│  └──────┬───────┘          └────────┬────────┘                │
│         │                           │       ┌────────────────┐│
│         │ OTLP                      │ OTLP  │notification-svc││
│         │ gRPC                      │ gRPC  │ + OTEL Agent   ││
│         │                           │       └───────┬────────┘│
│         ▼                           ▼               │ OTLP    │
│  ┌──────────────────────────────────────────────────▼────┐    │
│  │                   Grafana Alloy                        │    │
│  │            OTLP Receiver → Batch → Export              │    │
│  └────────────────────────┬───────────────────────────────┘    │
│                           │                                    │
│  ┌────────────────┐       │  Service Discovery: Cloud Map     │
│  │ Amazon MSK     │       │  DNS: alloy.project.local:4317    │
│  │ (Serverless)   │       │                                    │
│  └────────────────┘       │                                    │
└───────────────────────────┼────────────────────────────────────┘
                            │ OTLP HTTP + Basic Auth
                            ▼
                ┌────────────────────────┐
                │     Grafana Cloud      │
                │  ┌──────┐ ┌────────┐  │
                │  │Tempo │ │Mimir   │  │
                │  │traces│ │metrics │  │
                │  └──────┘ └────────┘  │
                │  ┌──────┐             │
                │  │ Loki │             │
                │  │ logs │             │
                │  └──────┘             │
                └────────────────────────┘
```

## How the Instrumentation Works

### 1. OpenTelemetry Java Agent (zero-code instrumentation)

Each Java service's Dockerfile downloads the OTEL Java Agent and attaches it at startup:

```dockerfile
# Download the agent at build time
ADD https://github.com/open-telemetry/opentelemetry-java-instrumentation/releases/download/v2.4.0/opentelemetry-javaagent.jar /opt/opentelemetry-javaagent.jar

# Attach via JAVA_TOOL_OPTIONS (no app code changes needed)
ENV JAVA_TOOL_OPTIONS="-javaagent:/opt/opentelemetry-javaagent.jar"
ENV OTEL_EXPORTER_OTLP_ENDPOINT="http://alloy:4317"
ENV OTEL_EXPORTER_OTLP_PROTOCOL="grpc"
ENV OTEL_METRICS_EXPORTER="otlp"
ENV OTEL_LOGS_EXPORTER="otlp"
ENV OTEL_TRACES_EXPORTER="otlp"
```

The agent auto-instruments:
- **HTTP** — Spring MVC request/response spans
- **Kafka** — Producer/consumer spans with trace context propagation via message headers
- **JVM** — Memory, GC, thread pool metrics
- **Logging** — SLF4J/Logback logs correlated with trace IDs

> See: [`apps/order-service/Dockerfile`](apps/order-service/Dockerfile)

### 2. Grafana Alloy (OTLP Collector)

Alloy runs as a separate ECS service, reachable via AWS Cloud Map DNS (`alloy.<project>.local:4317`). It receives OTLP from all services, batches it, and exports to Grafana Cloud with authentication.

```river
// Receive OTLP from all services
otelcol.receiver.otlp "default" {
  grpc { endpoint = "0.0.0.0:4317" }
  http { endpoint = "0.0.0.0:4318" }
  output {
    traces  = [otelcol.processor.batch.default.input]
    metrics = [otelcol.processor.batch.default.input]
    logs    = [otelcol.processor.batch.default.input]
  }
}

// Batch for efficient export
otelcol.processor.batch "default" {
  timeout = "5s"
  send_batch_size = 1024
  output {
    traces  = [otelcol.exporter.otlphttp.grafana_cloud.input]
    metrics = [otelcol.exporter.otlphttp.grafana_cloud.input]
    logs    = [otelcol.exporter.otlphttp.grafana_cloud.input]
  }
}

// Authenticate and export to Grafana Cloud
otelcol.auth.basic "grafana_cloud" {
  username = env("GRAFANA_CLOUD_INSTANCE_ID")
  password = env("GRAFANA_CLOUD_API_KEY")
}

otelcol.exporter.otlphttp "grafana_cloud" {
  client {
    endpoint = env("GRAFANA_CLOUD_OTLP_ENDPOINT")
    auth     = otelcol.auth.basic.grafana_cloud.handler
  }
}
```

> See: [`alloy/config.alloy`](alloy/config.alloy)

### 3. ECS Task Definition (Terraform)

The OTEL endpoint is overridden at the ECS level to use service discovery DNS:

```hcl
environment = [
  { name = "OTEL_EXPORTER_OTLP_ENDPOINT", value = "http://alloy.${var.project_name}.local:4317" },
  { name = "OTEL_SERVICE_NAME",           value = "order-service" },
  { name = "OTEL_RESOURCE_ATTRIBUTES",    value = "deployment.environment=production,service.namespace=kering-demo" }
]
```

> See: [`terraform/ecs.tf`](terraform/ecs.tf)

## Prerequisites

- **AWS CLI v2** with a configured profile that has admin access
- **Terraform** >= 1.5
- **Docker** (for building container images)
- **Grafana Cloud** account with an OTLP token
- An **existing VPC** with private subnets (tagged `*private*`) and NAT gateway for internet access

## Step-by-Step Deployment

### Step 1: Clone and Configure

```bash
git clone <this-repo>
cd ECS-Fargate-POV

# Copy the example and fill in your values
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
```

Edit `terraform/terraform.tfvars`:

```hcl
aws_region  = "eu-west-1"
aws_profile = "your-aws-profile"
vpc_id      = "vpc-xxxxxxxxxxxxxxxxx"

grafana_cloud_otlp_endpoint = "https://otlp-gateway-prod-<region>.grafana.net/otlp"
grafana_cloud_instance_id   = "your-instance-id"
grafana_cloud_api_key       = "glc_your-api-key"
```

**To get your Grafana Cloud OTLP credentials:**
1. Log in to [grafana.com](https://grafana.com)
2. Go to your stack → **Connections** → **OpenTelemetry (OTLP)**
3. Copy the endpoint and instance ID
4. Click **Generate a token** (ensure it has `metrics:write`, `logs:write`, `traces:write` scopes)

### Step 2: Deploy Infrastructure

```bash
# Set your AWS profile
export AWS_PROFILE="your-aws-profile"
export AWS_REGION="eu-west-1"

# Initialize Terraform
cd terraform
terraform init

# Review the plan
terraform plan

# Apply (creates ECS cluster, MSK, ECR repos, IAM roles, security groups, Cloud Map)
terraform apply
```

### Step 3: Get MSK Bootstrap Servers

After Terraform creates the MSK cluster, retrieve and store the bootstrap servers:

```bash
MSK_ARN=$(terraform output -raw msk_cluster_arn)
BOOTSTRAP=$(aws kafka get-bootstrap-brokers \
  --cluster-arn "$MSK_ARN" \
  --query 'BootstrapBrokerStringSaslIam' \
  --output text)

aws ssm put-parameter \
  --name "/kering-otel-demo/msk-bootstrap-servers" \
  --value "$BOOTSTRAP" \
  --type String \
  --overwrite
```

### Step 4: Build and Push Docker Images

```bash
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
REGION=$(terraform output -raw aws_region 2>/dev/null || echo $AWS_REGION)

# Authenticate Docker with ECR
aws ecr get-login-password --region "$REGION" | \
  docker login --username AWS --password-stdin "$ACCOUNT_ID.dkr.ecr.$REGION.amazonaws.com"

# Build and push each service
for service in order-service payment-service notification-service; do
  ECR_URL=$(terraform output -raw ecr_${service//-/_}_url)
  docker build -t "$ECR_URL:latest" ../apps/$service
  docker push "$ECR_URL:latest"
done

# Build and push Alloy
ECR_ALLOY=$(terraform output -raw ecr_alloy_url)
docker build -t "$ECR_ALLOY:latest" ../alloy
docker push "$ECR_ALLOY:latest"

# Build and push traffic generator
ECR_TRAFFIC=$(terraform output -raw ecr_traffic_generator_url)
docker build -t "$ECR_TRAFFIC:latest" ../apps/traffic-generator
docker push "$ECR_TRAFFIC:latest"
```

### Step 5: Force ECS Redeployment

```bash
CLUSTER=$(terraform output -raw ecs_cluster_name)

# Deploy Alloy first (other services depend on it)
aws ecs update-service --cluster "$CLUSTER" \
  --service "kering-otel-demo-alloy" --force-new-deployment

# Wait for Alloy to be healthy
sleep 30

# Deploy application services
for service in order-service payment-service notification-service traffic-generator; do
  aws ecs update-service --cluster "$CLUSTER" \
    --service "kering-otel-demo-$service" --force-new-deployment
done
```

### Step 6: Verify in Grafana Cloud

In your Grafana Cloud stack, go to **Explore** and query:

**Traces (Tempo):**
```
{ resource.service.namespace = "kering-demo" }
```

**Metrics (Prometheus):**
```
{service_namespace="kering-demo"}
```

**Logs (Loki):**
```
{service_namespace="kering-demo"}
```

You should see distributed traces spanning across all three services via Kafka.

## Automated Deployment

For convenience, a single script handles everything after initial configuration:

```bash
export AWS_PROFILE="your-aws-profile"
export AWS_REGION="eu-west-1"
./scripts/deploy.sh
```

## Project Structure

```
.
├── README.md
├── docs/
│   └── architecture-diagram.png
├── alloy/
│   ├── Dockerfile                    # Grafana Alloy container
│   └── config.alloy                  # Alloy pipeline configuration
├── apps/
│   ├── order-service/
│   │   ├── Dockerfile                # Java 17 + OTEL Agent
│   │   ├── pom.xml                   # Spring Boot 3.2.5 dependencies
│   │   └── src/                      # REST controller + Kafka producer
│   ├── payment-service/
│   │   ├── Dockerfile
│   │   ├── pom.xml
│   │   └── src/                      # Kafka consumer/producer
│   ├── notification-service/
│   │   ├── Dockerfile
│   │   ├── pom.xml
│   │   └── src/                      # Kafka consumer
│   └── traffic-generator/
│       ├── Dockerfile                # Alpine + curl
│       └── generate-traffic.sh       # Sends orders every 5s
├── scripts/
│   ├── deploy.sh                     # Full deployment automation
│   ├── destroy.sh                    # Tear down all resources
│   └── setup-grafana-cloud.sh        # Grafana Cloud credential setup (uses gcx)
└── terraform/
    ├── ecs.tf                        # ★ ECS task definitions with OTEL config
    ├── msk.tf                        # Amazon MSK Serverless (Kafka)
    ├── vpc.tf                        # VPC data source
    ├── iam.tf                        # IAM roles (ECS execution + task)
    ├── ecr.tf                        # Container registries
    ├── security-groups.tf            # Network access rules
    ├── ssm.tf                        # Parameter Store for secrets
    ├── variables.tf                  # Input variables
    ├── terraform.tfvars.example      # ← Copy this to terraform.tfvars
    └── outputs.tf                    # Useful outputs
```

## Key Design Decisions

| Decision | Rationale |
|----------|-----------|
| **Alloy as a separate ECS service** (not sidecar) | Single collector instance, easier credential management, independent scaling |
| **Cloud Map for service discovery** | Services find Alloy via DNS (`alloy.project.local:4317`) without hardcoded IPs |
| **OTEL Java Agent** (not SDK) | Zero-code instrumentation — attach the agent and get traces/metrics/logs automatically |
| **MSK Serverless** | Fully managed Kafka with IAM auth — no cluster management |
| **Grafana Alloy** (not OTEL Collector) | Native Grafana Cloud auth, simpler config syntax, built-in health endpoint |

## Adapting for Your Application

To instrument your own ECS Fargate app:

1. **Add the OTEL agent to your Dockerfile:**
   ```dockerfile
   ADD https://github.com/open-telemetry/opentelemetry-java-instrumentation/releases/download/v2.4.0/opentelemetry-javaagent.jar /opt/opentelemetry-javaagent.jar
   ENV JAVA_TOOL_OPTIONS="-javaagent:/opt/opentelemetry-javaagent.jar"
   ```

2. **Set OTEL environment variables in your ECS task definition:**
   ```json
   { "name": "OTEL_EXPORTER_OTLP_ENDPOINT", "value": "http://alloy.<namespace>.local:4317" },
   { "name": "OTEL_SERVICE_NAME", "value": "your-service-name" },
   { "name": "OTEL_RESOURCE_ATTRIBUTES", "value": "deployment.environment=production" }
   ```

3. **Deploy Alloy with your Grafana Cloud credentials** (see `alloy/config.alloy`)

4. **Ensure network connectivity** — your app's security group must allow outbound traffic to Alloy on port 4317

## Other Languages

The OTEL agent approach works for Java. For other languages:

| Language | Approach | Env Vars |
|----------|----------|----------|
| **Python** | `opentelemetry-instrument` CLI wrapper | Same `OTEL_*` vars |
| **Node.js** | `@opentelemetry/auto-instrumentations-node` | `NODE_OPTIONS="--require @opentelemetry/auto-instrumentations-node/register"` |
| **Go** | Manual SDK instrumentation | Same `OTEL_*` vars |
| **PHP** | `opentelemetry-php` extension | `OTEL_PHP_AUTOLOAD_ENABLED=true` |
| **.NET** | `OpenTelemetry.AutoInstrumentation` | `CORECLR_ENABLE_PROFILING=1` |

## Cost Estimate

Running this demo in `eu-west-1`:

| Resource | Estimated Daily Cost |
|----------|---------------------|
| ECS Fargate (5 tasks) | ~$4–6 |
| MSK Serverless | ~$2–3 |
| NAT Gateway | ~$1 |
| CloudWatch Logs | < $0.50 |
| **Total** | **~$7–10/day** |

## Tear Down

```bash
export AWS_PROFILE="your-aws-profile"
./scripts/destroy.sh
```

This runs `terraform destroy` and removes all AWS resources.

## Troubleshooting

| Symptom | Likely Cause | Fix |
|---------|-------------|-----|
| Alloy logs show `401 Unauthenticated` | Invalid API key or wrong instance ID | Regenerate token from Connections → OTLP page |
| Services can't reach Alloy | Cloud Map DNS not resolving | Check Alloy service is healthy, security groups allow :4317 |
| No traces in Tempo | OTEL agent not attached | Verify `JAVA_TOOL_OPTIONS` env var in task definition |
| Traces don't span across Kafka | Missing trace propagation | OTEL agent handles this automatically — ensure agent is on both producer and consumer |
| MSK connection errors | Bootstrap servers not in SSM | Re-run Step 3 to update the SSM parameter |
