variable "project_name" {
  description = "Short project name used for resource naming."
  type        = string
}

variable "environment" {
  description = "Deployment environment name."
  type        = string
}

variable "patch_schedule_cron" {
  description = "SSM Maintenance Window cron expression for automated OS patching (UTC)."
  type        = string
}

