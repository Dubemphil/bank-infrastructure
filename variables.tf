variable "aws_region" {
  description = "AWS region to deploy the bank application infrastructure."
  type        = string
  default     = "eu-north-1"
}

variable "project_name" {
  description = "Short project name used for resource naming and tagging."
  type        = string
  default     = "bank-app"
}

variable "environment" {
  description = "Deployment environment name (e.g., dev, staging, prod)."
  type        = string
  default     = "prod"
}

variable "domain_name" {
  description = "Root domain hosted in Route 53."
  type        = string
  default     = "devopsstandard.name.ng"
}

variable "vpc_cidr" {
  description = "CIDR block for the dedicated VPC."
  type        = string
  default     = "10.20.0.0/16"
}

variable "artifacts_bucket_name" {
  description = "S3 bucket name created by terraform/bootstrap holding frontend and backend artifacts."
  type        = string
}

variable "frontend_instance_type" {
  description = "EC2 instance type for the frontend Auto Scaling Group."
  type        = string
  default     = "t3.micro"
}

variable "backend_instance_type" {
  description = "EC2 instance type for the backend Auto Scaling Group."
  type        = string
  default     = "t3.small"
}

variable "frontend_asg_capacity" {
  description = "Min, desired, and max capacity for the frontend ASG."
  type = object({
    min     = number
    desired = number
    max     = number
  })
  default = {
    min     = 2
    desired = 2
    max     = 4
  }
}

variable "backend_asg_capacity" {
  description = "Min, desired, and max capacity for the backend ASG."
  type = object({
    min     = number
    desired = number
    max     = number
  })
  default = {
    min     = 2
    desired = 2
    max     = 4
  }
}

variable "db_instance_class" {
  description = "RDS MySQL instance class."
  type        = string
  default     = "db.t3.micro"
}

variable "db_name" {
  description = "Initial MySQL database name."
  type        = string
  default     = "online_banking_system"
}

variable "db_username" {
  description = "Master username for RDS MySQL."
  type        = string
  default     = "bankadmin"
}

variable "db_multi_az" {
  description = "Enable Multi-AZ deployment for RDS MySQL."
  type        = bool
  default     = false
}

variable "patch_schedule_cron" {
  description = "SSM Maintenance Window cron expression for automated OS patching (UTC)."
  type        = string
  default     = "cron(0 3 ? * SUN *)"
}

variable "bedrock_foundation_model" {
  description = "Bedrock foundation model ID supporting Bedrock Agents tool use."
  type        = string
  default     = "qwen.qwen3-coder-480b-a35b-v1:0"
}

variable "streamlit_url" {
  description = "Optional URL of the Streamlit AIOps UI for proactive alert deep links."
  type        = string
  default     = ""
}

