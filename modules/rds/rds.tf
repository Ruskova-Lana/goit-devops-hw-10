# =====================================================================
# Звичайна RDS instance (use_aurora = false)
# =====================================================================
resource "aws_db_parameter_group" "this" {
  count = var.use_aurora ? 0 : 1

  name_prefix = "${var.name}-"
  description = "Parameter group for ${var.name}"
  family      = local.parameter_group_family

  dynamic "parameter" {
    for_each = local.parameters

    content {
      name         = parameter.key
      value        = parameter.value.value
      apply_method = parameter.value.apply_method
    }
  }

  tags = local.tags

  # При зміні мажорної версії нова група створюється до видалення старої
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_db_instance" "this" {
  count = var.use_aurora ? 0 : 1

  identifier     = var.name
  engine         = local.engine
  engine_version = local.engine_version
  instance_class = local.instance_class
  multi_az       = var.multi_az

  allocated_storage     = var.allocated_storage
  max_allocated_storage = var.max_allocated_storage
  storage_type          = "gp3"
  storage_encrypted     = true

  db_name                     = var.db_name
  username                    = var.master_username
  password                    = var.master_password
  manage_master_user_password = local.manage_master_password
  port                        = local.port

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.this.id]
  parameter_group_name   = aws_db_parameter_group.this[0].name
  publicly_accessible    = var.publicly_accessible

  backup_retention_period   = var.backup_retention_period
  deletion_protection       = var.deletion_protection
  skip_final_snapshot       = var.skip_final_snapshot
  final_snapshot_identifier = local.final_snapshot_identifier
  apply_immediately         = var.apply_immediately

  tags = local.tags
}
