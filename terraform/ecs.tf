resource "aws_ecs_cluster" "main" {
  name = "${var.project_name}-cluster"

  setting {
    name  = "containerInsights"
    value = "enabled"
  }

  tags = {
    Project = var.project_name
  }
}

resource "aws_cloudwatch_log_group" "ecs" {
  name              = "/ecs/${var.project_name}"
  retention_in_days = 7

  tags = {
    Project = var.project_name
  }
}

# Service Discovery namespace for inter-service communication
resource "aws_service_discovery_private_dns_namespace" "main" {
  name        = "${var.project_name}.local"
  vpc         = data.aws_vpc.main.id
  description = "Service discovery namespace for ${var.project_name}"

  tags = {
    Project = var.project_name
  }
}

resource "aws_service_discovery_service" "alloy" {
  name = "alloy"

  dns_config {
    namespace_id = aws_service_discovery_private_dns_namespace.main.id

    dns_records {
      ttl  = 10
      type = "A"
    }

    routing_policy = "MULTIVALUE"
  }

  health_check_custom_config {
    failure_threshold = 1
  }
}

resource "aws_service_discovery_service" "order_service" {
  name = "order-service"

  dns_config {
    namespace_id = aws_service_discovery_private_dns_namespace.main.id

    dns_records {
      ttl  = 10
      type = "A"
    }

    routing_policy = "MULTIVALUE"
  }

  health_check_custom_config {
    failure_threshold = 1
  }
}

resource "aws_service_discovery_service" "payment_service" {
  name = "payment-service"

  dns_config {
    namespace_id = aws_service_discovery_private_dns_namespace.main.id

    dns_records {
      ttl  = 10
      type = "A"
    }

    routing_policy = "MULTIVALUE"
  }

  health_check_custom_config {
    failure_threshold = 1
  }
}

resource "aws_service_discovery_service" "notification_service" {
  name = "notification-service"

  dns_config {
    namespace_id = aws_service_discovery_private_dns_namespace.main.id

    dns_records {
      ttl  = 10
      type = "A"
    }

    routing_policy = "MULTIVALUE"
  }

  health_check_custom_config {
    failure_threshold = 1
  }
}

# ============================================================================
# Alloy Task Definition & Service
# ============================================================================
resource "aws_ecs_task_definition" "alloy" {
  family                   = "${var.project_name}-alloy"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "512"
  memory                   = "1024"
  execution_role_arn       = aws_iam_role.ecs_execution.arn
  task_role_arn            = aws_iam_role.ecs_task.arn

  container_definitions = jsonencode([{
    name  = "alloy"
    image = "${aws_ecr_repository.alloy.repository_url}:latest"
    portMappings = [
      { containerPort = 4317, protocol = "tcp" },
      { containerPort = 4318, protocol = "tcp" },
      { containerPort = 12345, protocol = "tcp" }
    ]
    environment = [
      { name = "GRAFANA_CLOUD_OTLP_ENDPOINT", value = var.grafana_cloud_otlp_endpoint },
      { name = "GRAFANA_CLOUD_INSTANCE_ID", value = var.grafana_cloud_instance_id },
      { name = "GRAFANA_CLOUD_API_KEY", value = var.grafana_cloud_api_key }
    ]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.ecs.name
        "awslogs-region"        = var.aws_region
        "awslogs-stream-prefix" = "alloy"
      }
    }
    healthCheck = {
      command     = ["CMD-SHELL", "wget --no-verbose --tries=1 --spider http://localhost:12345/-/ready || exit 1"]
      interval    = 30
      timeout     = 5
      retries     = 3
      startPeriod = 30
    }
  }])

  tags = {
    Project = var.project_name
  }
}

resource "aws_ecs_service" "alloy" {
  name            = "${var.project_name}-alloy"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.alloy.arn
  desired_count   = 1
  launch_type     = "FARGATE"

  network_configuration {
    subnets         = data.aws_subnets.private.ids
    security_groups = [aws_security_group.alloy.id]
  }

  service_registries {
    registry_arn = aws_service_discovery_service.alloy.arn
  }

  tags = {
    Project = var.project_name
  }
}

# ============================================================================
# Order Service Task Definition & Service
# ============================================================================
resource "aws_ecs_task_definition" "order_service" {
  family                   = "${var.project_name}-order-service"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "512"
  memory                   = "1024"
  execution_role_arn       = aws_iam_role.ecs_execution.arn
  task_role_arn            = aws_iam_role.ecs_task.arn

  container_definitions = jsonencode([{
    name  = "order-service"
    image = "${aws_ecr_repository.order_service.repository_url}:latest"
    portMappings = [
      { containerPort = 8080, protocol = "tcp" }
    ]
    environment = [
      { name = "KAFKA_SECURITY_PROTOCOL", value = "SASL_SSL" },
      { name = "OTEL_EXPORTER_OTLP_ENDPOINT", value = "http://alloy.${var.project_name}.local:4317" },
      { name = "OTEL_SERVICE_NAME", value = "order-service" },
      { name = "OTEL_RESOURCE_ATTRIBUTES", value = "deployment.environment=production,service.namespace=kering-demo" }
    ]
    secrets = [
      { name = "KAFKA_BOOTSTRAP_SERVERS", valueFrom = aws_ssm_parameter.msk_bootstrap.arn }
    ]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.ecs.name
        "awslogs-region"        = var.aws_region
        "awslogs-stream-prefix" = "order-service"
      }
    }
    healthCheck = {
      command     = ["CMD-SHELL", "wget --no-verbose --tries=1 --spider http://localhost:8080/api/orders/health || exit 1"]
      interval    = 30
      timeout     = 5
      retries     = 3
      startPeriod = 60
    }
  }])

  tags = {
    Project = var.project_name
  }
}

resource "aws_ecs_service" "order_service" {
  name            = "${var.project_name}-order-service"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.order_service.arn
  desired_count   = 1
  launch_type     = "FARGATE"

  network_configuration {
    subnets         = data.aws_subnets.private.ids
    security_groups = [aws_security_group.ecs_tasks.id]
  }

  service_registries {
    registry_arn = aws_service_discovery_service.order_service.arn
  }

  depends_on = [aws_ecs_service.alloy]

  tags = {
    Project = var.project_name
  }
}

# ============================================================================
# Payment Service Task Definition & Service
# ============================================================================
resource "aws_ecs_task_definition" "payment_service" {
  family                   = "${var.project_name}-payment-service"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "512"
  memory                   = "1024"
  execution_role_arn       = aws_iam_role.ecs_execution.arn
  task_role_arn            = aws_iam_role.ecs_task.arn

  container_definitions = jsonencode([{
    name  = "payment-service"
    image = "${aws_ecr_repository.payment_service.repository_url}:latest"
    portMappings = [
      { containerPort = 8081, protocol = "tcp" }
    ]
    environment = [
      { name = "KAFKA_SECURITY_PROTOCOL", value = "SASL_SSL" },
      { name = "OTEL_EXPORTER_OTLP_ENDPOINT", value = "http://alloy.${var.project_name}.local:4317" },
      { name = "OTEL_SERVICE_NAME", value = "payment-service" },
      { name = "OTEL_RESOURCE_ATTRIBUTES", value = "deployment.environment=production,service.namespace=kering-demo" }
    ]
    secrets = [
      { name = "KAFKA_BOOTSTRAP_SERVERS", valueFrom = aws_ssm_parameter.msk_bootstrap.arn }
    ]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.ecs.name
        "awslogs-region"        = var.aws_region
        "awslogs-stream-prefix" = "payment-service"
      }
    }
    healthCheck = {
      command     = ["CMD-SHELL", "wget --no-verbose --tries=1 --spider http://localhost:8081/api/payments/health || exit 1"]
      interval    = 30
      timeout     = 5
      retries     = 3
      startPeriod = 60
    }
  }])

  tags = {
    Project = var.project_name
  }
}

resource "aws_ecs_service" "payment_service" {
  name            = "${var.project_name}-payment-service"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.payment_service.arn
  desired_count   = 1
  launch_type     = "FARGATE"

  network_configuration {
    subnets         = data.aws_subnets.private.ids
    security_groups = [aws_security_group.ecs_tasks.id]
  }

  service_registries {
    registry_arn = aws_service_discovery_service.payment_service.arn
  }

  depends_on = [aws_ecs_service.alloy]

  tags = {
    Project = var.project_name
  }
}

# ============================================================================
# Notification Service Task Definition & Service
# ============================================================================
resource "aws_ecs_task_definition" "notification_service" {
  family                   = "${var.project_name}-notification-service"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "512"
  memory                   = "1024"
  execution_role_arn       = aws_iam_role.ecs_execution.arn
  task_role_arn            = aws_iam_role.ecs_task.arn

  container_definitions = jsonencode([{
    name  = "notification-service"
    image = "${aws_ecr_repository.notification_service.repository_url}:latest"
    portMappings = [
      { containerPort = 8082, protocol = "tcp" }
    ]
    environment = [
      { name = "KAFKA_SECURITY_PROTOCOL", value = "SASL_SSL" },
      { name = "OTEL_EXPORTER_OTLP_ENDPOINT", value = "http://alloy.${var.project_name}.local:4317" },
      { name = "OTEL_SERVICE_NAME", value = "notification-service" },
      { name = "OTEL_RESOURCE_ATTRIBUTES", value = "deployment.environment=production,service.namespace=kering-demo" }
    ]
    secrets = [
      { name = "KAFKA_BOOTSTRAP_SERVERS", valueFrom = aws_ssm_parameter.msk_bootstrap.arn }
    ]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.ecs.name
        "awslogs-region"        = var.aws_region
        "awslogs-stream-prefix" = "notification-service"
      }
    }
    healthCheck = {
      command     = ["CMD-SHELL", "wget --no-verbose --tries=1 --spider http://localhost:8082/api/notifications/health || exit 1"]
      interval    = 30
      timeout     = 5
      retries     = 3
      startPeriod = 60
    }
  }])

  tags = {
    Project = var.project_name
  }
}

resource "aws_ecs_service" "notification_service" {
  name            = "${var.project_name}-notification-service"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.notification_service.arn
  desired_count   = 1
  launch_type     = "FARGATE"

  network_configuration {
    subnets         = data.aws_subnets.private.ids
    security_groups = [aws_security_group.ecs_tasks.id]
  }

  service_registries {
    registry_arn = aws_service_discovery_service.notification_service.arn
  }

  depends_on = [aws_ecs_service.alloy]

  tags = {
    Project = var.project_name
  }
}

# ============================================================================
# Traffic Generator Task Definition & Service
# ============================================================================
resource "aws_ecs_task_definition" "traffic_generator" {
  family                   = "${var.project_name}-traffic-generator"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = aws_iam_role.ecs_execution.arn
  task_role_arn            = aws_iam_role.ecs_task.arn

  container_definitions = jsonencode([{
    name  = "traffic-generator"
    image = "${aws_ecr_repository.traffic_generator.repository_url}:latest"
    environment = [
      { name = "ORDER_SERVICE_URL", value = "http://order-service.${var.project_name}.local:8080" },
      { name = "INTERVAL_SECONDS", value = "5" },
      { name = "BATCH_SIZE", value = "3" }
    ]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.ecs.name
        "awslogs-region"        = var.aws_region
        "awslogs-stream-prefix" = "traffic-generator"
      }
    }
  }])

  tags = {
    Project = var.project_name
  }
}

resource "aws_ecs_service" "traffic_generator" {
  name            = "${var.project_name}-traffic-generator"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.traffic_generator.arn
  desired_count   = 1
  launch_type     = "FARGATE"

  network_configuration {
    subnets         = data.aws_subnets.private.ids
    security_groups = [aws_security_group.ecs_tasks.id]
  }

  depends_on = [aws_ecs_service.order_service]

  tags = {
    Project = var.project_name
  }
}
