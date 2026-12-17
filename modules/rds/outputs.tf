# Виводи однакові для обох режимів, тож код, що використовує модуль,
# не залежить від use_aurora.

output "endpoint" {
  description = "Адреса БД для читання і запису (без порту)"
  value       = var.use_aurora ? one(aws_rds_cluster.this[*].endpoint) : one(aws_db_instance.this[*].address)
}

output "reader_endpoint" {
  description = "Адреса для читання. Для звичайної RDS збігається з endpoint"
  value       = var.use_aurora ? one(aws_rds_cluster.this[*].reader_endpoint) : one(aws_db_instance.this[*].address)
}

output "port" {
  description = "Порт БД"
  value       = local.port
}

output "db_name" {
  description = "Назва початкової бази даних"
  value       = var.db_name
}

output "master_username" {
  description = "Логін адміністратора"
  value       = var.master_username
}

output "master_user_secret_arn" {
  description = "ARN секрету з паролем у Secrets Manager (null, якщо пароль задано через master_password)"
  value = try(
    var.use_aurora ? aws_rds_cluster.this[0].master_user_secret[0].secret_arn : aws_db_instance.this[0].master_user_secret[0].secret_arn,
    null
  )
}

output "engine" {
  description = "Фактичний рушій (напр. postgres або aurora-postgresql)"
  value       = local.engine
}

output "engine_version" {
  description = "Фактична версія рушія"
  value       = var.use_aurora ? one(aws_rds_cluster.this[*].engine_version_actual) : one(aws_db_instance.this[*].engine_version_actual)
}

output "security_group_id" {
  description = "ID security group бази даних"
  value       = aws_security_group.this.id
}

output "subnet_group_name" {
  description = "Назва DB Subnet Group"
  value       = aws_db_subnet_group.this.name
}

output "parameter_group_name" {
  description = "Назва parameter group (для Aurora — cluster parameter group)"
  value       = var.use_aurora ? one(aws_rds_cluster_parameter_group.this[*].name) : one(aws_db_parameter_group.this[*].name)
}
