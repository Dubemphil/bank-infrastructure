variable "aws_region" {
  description = "AWS region for runtime Secrets Manager lookups."
  type        = string
}

variable "project_name" {
  description = "Short project name used for resource naming."
  type        = string
}

variable "environment" {
  description = "Deployment environment name."
  type        = string
}

variable "domain_name" {
  description = "Root domain used for backend CORS configuration."
  type        = string
}

variable "artifacts_bucket_name" {
  description = "S3 bucket holding frontend and backend build artifacts."
  type        = string
}

variable "private_app_subnet_ids" {
  description = "Private app subnet IDs for frontend and backend ASGs."
  type        = list(string)
}

variable "frontend_ec2_sg_id" {
  description = "Security group ID for Frontend EC2 instances."
  type        = string
}

variable "backend_ec2_sg_id" {
  description = "Security group ID for Backend EC2 instances."
  type        = string
}

variable "frontend_target_group_arn" {
  description = "Target group ARN for Frontend ASG."
  type        = string
}

variable "backend_target_group_arn" {
  description = "Target group ARN for Backend ASG."
  type        = string
}

variable "internal_alb_dns_name" {
  description = "DNS name of the Internal ALB for Nginx /api/ proxying."
  type        = string
}

variable "db_endpoint" {
  description = "RDS MySQL endpoint."
  type        = string
}

variable "db_name" {
  description = "Initial MySQL database name."
  type        = string
}

variable "db_secret_arn" {
  description = "Secrets Manager ARN containing RDS MySQL credentials."
  type        = string
}

variable "frontend_instance_type" {
  description = "EC2 instance type for Frontend ASG."
  type        = string
}

variable "backend_instance_type" {
  description = "EC2 instance type for Backend ASG."
  type        = string
}

variable "frontend_asg_capacity" {
  description = "Min, desired, and max capacity for Frontend ASG."
  type = object({
    min     = number
    desired = number
    max     = number
  })
}

variable "backend_asg_capacity" {
  description = "Min, desired, and max capacity for Backend ASG."
  type = object({
    min     = number
    desired = number
    max     = number
  })
}

