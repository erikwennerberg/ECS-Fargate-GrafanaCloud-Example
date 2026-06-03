output "ecs_cluster_name" {
  description = "Name of the ECS cluster"
  value       = aws_ecs_cluster.main.name
}

output "ecs_cluster_arn" {
  description = "ARN of the ECS cluster"
  value       = aws_ecs_cluster.main.arn
}

output "msk_cluster_arn" {
  description = "ARN of the MSK Serverless cluster"
  value       = aws_msk_serverless_cluster.main.arn
}

output "ecr_order_service_url" {
  description = "ECR repository URL for order-service"
  value       = aws_ecr_repository.order_service.repository_url
}

output "ecr_payment_service_url" {
  description = "ECR repository URL for payment-service"
  value       = aws_ecr_repository.payment_service.repository_url
}

output "ecr_notification_service_url" {
  description = "ECR repository URL for notification-service"
  value       = aws_ecr_repository.notification_service.repository_url
}

output "ecr_alloy_url" {
  description = "ECR repository URL for alloy"
  value       = aws_ecr_repository.alloy.repository_url
}

output "ecr_traffic_generator_url" {
  description = "ECR repository URL for traffic-generator"
  value       = aws_ecr_repository.traffic_generator.repository_url
}

output "vpc_id" {
  description = "VPC ID"
  value       = data.aws_vpc.main.id
}

output "private_subnet_ids" {
  description = "Private subnet IDs"
  value       = data.aws_subnets.private.ids
}

output "service_discovery_namespace" {
  description = "Service discovery namespace"
  value       = aws_service_discovery_private_dns_namespace.main.name
}

output "alloy_endpoint" {
  description = "Alloy OTLP endpoint (internal DNS)"
  value       = "alloy.${var.project_name}.local:4317"
}
