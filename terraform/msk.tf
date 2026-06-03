resource "aws_msk_serverless_cluster" "main" {
  cluster_name = "${var.project_name}-kafka"

  vpc_config {
    subnet_ids         = data.aws_subnets.private.ids
    security_group_ids = [aws_security_group.msk.id]
  }

  client_authentication {
    sasl {
      iam {
        enabled = true
      }
    }
  }

  tags = {
    Name    = "${var.project_name}-kafka"
    Project = var.project_name
  }
}
