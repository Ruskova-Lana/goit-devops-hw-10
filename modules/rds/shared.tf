# =====================================================================
# Спільна логіка: який рушій, версію, клас і параметри використати
# =====================================================================
locals {
  is_postgres = var.engine == "postgres"

  # В Aurora ті самі рушії мають інші назви
  aurora_engines = {
    postgres = "aurora-postgresql"
    mysql    = "aurora-mysql"
  }
  engine = var.use_aurora ? local.aurora_engines[var.engine] : var.engine

  default_engine_versions = {
    "postgres"          = "16"
    "mysql"             = "8.4"
    "aurora-postgresql" = "16"
    "aurora-mysql"      = "8.0"
  }
  engine_version = coalesce(var.engine_version, local.default_engine_versions[local.engine])

  # Aurora не підтримує micro-класи, тому типове значення залежить від режиму
  instance_class = coalesce(var.instance_class, var.use_aurora ? "db.t4g.medium" : "db.t4g.micro")

  port = coalesce(var.port, local.is_postgres ? 5432 : 3306)

  # Family для parameter group: postgres16, aurora-postgresql16, mysql8.4, aurora-mysql8.0.
  # У PostgreSQL мажорна версія — одне число, у MySQL — два.
  version_parts          = split(".", local.engine_version)
  major_version          = local.is_postgres ? local.version_parts[0] : join(".", slice(local.version_parts, 0, min(2, length(local.version_parts))))
  parameter_group_family = "${local.engine}${local.major_version}"

  # Базові параметри. log_statement і work_mem існують лише в PostgreSQL,
  # для MySQL використовуються найближчі аналоги.
  default_parameters = {
    postgres = {
      max_connections = { value = "100", apply_method = "pending-reboot" } # статичний параметр
      log_statement   = { value = "ddl", apply_method = "immediate" }
      work_mem        = { value = "8192", apply_method = "immediate" } # КБ
    }
    mysql = {
      max_connections  = { value = "100", apply_method = "immediate" }
      slow_query_log   = { value = "1", apply_method = "immediate" }
      sort_buffer_size = { value = "524288", apply_method = "immediate" } # байти
    }
  }
  parameters = merge(local.default_parameters[var.engine], var.parameters)

  # Якщо пароль не задано, його генерує і зберігає AWS Secrets Manager
  manage_master_password = var.master_password == null ? true : null

  final_snapshot_identifier = var.skip_final_snapshot ? null : "${var.name}-final-snapshot"

  tags = merge(var.tags, { Name = var.name })
}

# =====================================================================
# DB Subnet Group
# =====================================================================
resource "aws_db_subnet_group" "this" {
  name        = "${var.name}-subnet-group"
  description = "Subnet group for ${var.name}"
  subnet_ids  = var.subnet_ids

  tags = local.tags
}

# =====================================================================
# Security Group
# =====================================================================
resource "aws_security_group" "this" {
  name_prefix = "${var.name}-db-"
  description = "Access to database ${var.name}"
  vpc_id      = var.vpc_id

  tags = local.tags

  lifecycle {
    create_before_destroy = true
  }
}

# count, а не for_each: ID security group ще невідомі під час першого plan
resource "aws_vpc_security_group_ingress_rule" "security_groups" {
  count = length(var.allowed_security_group_ids)

  security_group_id            = aws_security_group.this.id
  description                  = "Database access from security group"
  referenced_security_group_id = var.allowed_security_group_ids[count.index]
  ip_protocol                  = "tcp"
  from_port                    = local.port
  to_port                      = local.port
}

resource "aws_vpc_security_group_ingress_rule" "cidr_blocks" {
  count = length(var.allowed_cidr_blocks)

  security_group_id = aws_security_group.this.id
  description       = "Database access from CIDR"
  cidr_ipv4         = var.allowed_cidr_blocks[count.index]
  ip_protocol       = "tcp"
  from_port         = local.port
  to_port           = local.port
}

resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.this.id
  description       = "Allow all outbound traffic"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}
