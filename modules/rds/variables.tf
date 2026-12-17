# ---------- Обов'язкові ----------
variable "name" {
  description = "Назва БД: ідентифікатор instance/кластера і префікс імен інших ресурсів"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9]*(-[a-z0-9]+)*$", var.name)) && length(var.name) <= 50
    error_message = "name: до 50 символів, малі латинські літери, цифри та одинарні дефіси, перша — літера."
  }
}

variable "vpc_id" {
  description = "ID VPC, у якій створюється security group"
  type        = string
}

variable "subnet_ids" {
  description = "ID підмереж для DB Subnet Group (щонайменше дві, у різних AZ)"
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "Для DB Subnet Group потрібні щонайменше дві підмережі в різних AZ."
  }
}

# ---------- Тип БД ----------
variable "use_aurora" {
  description = "true — Aurora Cluster з writer, false — одна звичайна RDS instance"
  type        = bool
  default     = false
}

variable "engine" {
  description = "Рушій БД: postgres або mysql. Для Aurora модуль сам підставляє aurora-postgresql / aurora-mysql"
  type        = string
  default     = "postgres"

  validation {
    condition     = contains(["postgres", "mysql"], var.engine)
    error_message = "engine має бути postgres або mysql (назву для Aurora модуль підставляє сам)."
  }
}

variable "engine_version" {
  description = "Версія рушія, напр. 16 або 16.6 для PostgreSQL, 8.4 для MySQL. null — типова для обраного рушія"
  type        = string
  default     = null
}

variable "instance_class" {
  description = "Клас інстансу. null — db.t4g.micro для RDS, db.t4g.medium для Aurora"
  type        = string
  default     = null
}

variable "multi_az" {
  description = "Висока доступність: standby в іншій AZ для RDS, щонайменше один reader для Aurora"
  type        = bool
  default     = false
}

variable "aurora_replica_count" {
  description = "Кількість reader-реплік Aurora (для звичайної RDS ігнорується)"
  type        = number
  default     = 0

  validation {
    condition     = var.aurora_replica_count >= 0 && var.aurora_replica_count <= 15
    error_message = "aurora_replica_count має бути від 0 до 15."
  }
}

variable "parameters" {
  description = "Параметри БД, що доповнюють або перевизначають базові. Для статичних параметрів вкажіть apply_method = \"pending-reboot\""
  type = map(object({
    value        = string
    apply_method = optional(string, "immediate")
  }))
  default = {}
}

# ---------- База та облікові дані ----------
variable "db_name" {
  description = "Назва початкової бази даних"
  type        = string
  default     = "app_db"
}

variable "master_username" {
  description = "Логін адміністратора БД (admin зарезервований у PostgreSQL)"
  type        = string
  default     = "dbadmin"
}

variable "master_password" {
  description = "Пароль адміністратора. null (рекомендовано) — пароль генерує і зберігає AWS Secrets Manager"
  type        = string
  default     = null
  sensitive   = true
}

# ---------- Мережа ----------
variable "port" {
  description = "Порт БД. null — 5432 для PostgreSQL, 3306 для MySQL"
  type        = number
  default     = null
}

variable "allowed_security_group_ids" {
  description = "Security groups, з яких дозволено підключення до БД"
  type        = list(string)
  default     = []
}

variable "allowed_cidr_blocks" {
  description = "CIDR-блоки, з яких дозволено підключення до БД"
  type        = list(string)
  default     = []
}

variable "publicly_accessible" {
  description = "Чи отримує БД публічну IP-адресу (потрібні публічні підмережі)"
  type        = bool
  default     = false
}

# ---------- Сховище (лише звичайна RDS, в Aurora воно масштабується саме) ----------
variable "allocated_storage" {
  description = "Початковий розмір диска (GiB)"
  type        = number
  default     = 20
}

variable "max_allocated_storage" {
  description = "Межа автоматичного збільшення диска (GiB). 0 — вимкнено"
  type        = number
  default     = 100
}

# ---------- Резервне копіювання та видалення ----------
variable "backup_retention_period" {
  description = "Скільки днів зберігати автоматичні резервні копії (для Aurora щонайменше 1)"
  type        = number
  default     = 7
}

variable "deletion_protection" {
  description = "Захист БД від видалення"
  type        = bool
  default     = false
}

variable "skip_final_snapshot" {
  description = "true — не робити фінальний знімок при видаленні БД"
  type        = bool
  default     = false
}

variable "apply_immediately" {
  description = "true — застосовувати зміни одразу, false — у вікно обслуговування"
  type        = bool
  default     = false
}

variable "tags" {
  description = "Додаткові теги для ресурсів"
  type        = map(string)
  default     = {}
}
