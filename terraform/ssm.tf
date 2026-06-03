resource "aws_ssm_parameter" "msk_bootstrap" {
  name  = "/${var.project_name}/msk-bootstrap-servers"
  type  = "String"
  value = "placeholder"

  lifecycle {
    ignore_changes = [value]
  }

  tags = {
    Project = var.project_name
  }
}
