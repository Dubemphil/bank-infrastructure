variable "project_name" {
  description = "Short project name used for resource naming."
  type        = string
}

variable "environment" {
  description = "Deployment environment name."
  type        = string
}

variable "private_db_subnet_ids" {
  description = "Subnet IDs for the RDS DB subnet group."
  type        = list(string)
}

variable "rds_mysql_sg_id" {
  description = "Security group ID attached to the RDS instance."
  type        = string
}

variable "db_instance_class" {
  description = "RDS MySQL instance class."
  type        = string
}

variable "db_name" {
  description = "Initial MySQL database name."
  type        = string
}

variable "db_username" {
  description = "Master username for RDS MySQL."
  type        = string
}

variable "db_multi_az" {
  description = "Enable Multi-AZ deployment for RDS MySQL."
  type        = bool
}

