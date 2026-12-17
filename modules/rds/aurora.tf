# =====================================================================
# Aurora Cluster + writer (use_aurora = true)
# =====================================================================
resource "aws_rds_cluster_parameter_group" "this" {
  count = var.use_aurora ? 1 : 0

  name_prefix = "${var.name}-"
  description = "Cluster parameter group for ${var.name}"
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

resource "aws_rds_cluster" "this" {
  count = var.use_aurora ? 1 : 0

  cluster_identifier = var.name
  engine             = local.engine
  engine_version     = local.engine_version
  storage_encrypted  = true

  database_name               = var.db_name
  master_username             = var.master_username
  master_password             = var.master_password
  manage_master_user_password = local.manage_master_password
  port                        = local.port

  db_subnet_group_name            = aws_db_subnet_group.this.name
  vpc_security_group_ids          = [aws_security_group.this.id]
  db_cluster_parameter_group_name = aws_rds_cluster_parameter_group.this[0].name

  backup_retention_period   = var.backup_retention_period
  deletion_protection       = var.deletion_protection
  skip_final_snapshot       = var.skip_final_snapshot
  final_snapshot_identifier = local.final_snapshot_identifier
  apply_immediately         = var.apply_immediately

  tags = local.tags
}

# Перший інстанс кластера стає writer
resource "aws_rds_cluster_instance" "writer" {
  count = var.use_aurora ? 1 : 0

  identifier           = "${var.name}-writer"
  cluster_identifier   = aws_rds_cluster.this[0].id
  engine               = aws_rds_cluster.this[0].engine
  engine_version       = aws_rds_cluster.this[0].engine_version
  instance_class       = local.instance_class
  db_subnet_group_name = aws_db_subnet_group.this.name
  publicly_accessible  = var.publicly_accessible
  apply_immediately    = var.apply_immediately

  tags = local.tags
}

# Reader-репліки. multi_az = true гарантує щонайменше одну:
# Aurora розміщує її в іншій AZ і перемикається на неї при відмові writer.
resource "aws_rds_cluster_instance" "reader" {
  count = var.use_aurora ? max(var.aurora_replica_count, var.multi_az ? 1 : 0) : 0

  identifier           = "${var.name}-reader-${count.index + 1}"
  cluster_identifier   = aws_rds_cluster.this[0].id
  engine               = aws_rds_cluster.this[0].engine
  engine_version       = aws_rds_cluster.this[0].engine_version
  instance_class       = local.instance_class
  db_subnet_group_name = aws_db_subnet_group.this.name
  publicly_accessible  = var.publicly_accessible
  apply_immediately    = var.apply_immediately

  tags = local.tags

  # Writer має бути створений першим
  depends_on = [aws_rds_cluster_instance.writer]
}
