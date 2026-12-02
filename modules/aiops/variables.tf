variable "aws_region" {
  description = "AWS region for Bedrock and CloudWatch."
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

variable "bedrock_foundation_model" {
  description = "Bedrock foundation model ID supporting Bedrock Agents tool use."
  type        = string
  default     = "qwen.qwen3-coder-480b-a35b-v1:0"
}

variable "frontend_target_group_arn" {
  description = "ARN of the frontend ALB Target Group."
  type        = string
}

variable "backend_target_group_arn" {
  description = "ARN of the backend ALB Target Group."
  type        = string
}

variable "public_alb_arn_suffix" {
  description = "ARN suffix of the Public ALB."
  type        = string
}

variable "internal_alb_arn_suffix" {
  description = "ARN suffix of the Internal ALB."
  type        = string
}

variable "frontend_asg_name" {
  description = "Name of the frontend Auto Scaling Group."
  type        = string
}

variable "backend_asg_name" {
  description = "Name of the backend Auto Scaling Group."
  type        = string
}

variable "rds_identifier" {
  description = "RDS MySQL instance identifier."
  type        = string
}

variable "streamlit_url" {
  description = "Optional URL of the Streamlit AIOps UI for alert deep links."
  type        = string
  default     = ""
}

variable "domain_name" {
  description = "Root domain hosted in Route 53."
  type        = string
}

variable "artifacts_bucket_name" {
  description = "S3 bucket holding aiops-ui artifact."
  type        = string
}

variable "private_app_subnet_ids" {
  description = "Private app subnet IDs for the Streamlit ASG."
  type        = list(string)
}

variable "aiops_ec2_sg_id" {
  description = "Security group ID for the AIOps Streamlit EC2 instance."
  type        = string
}

variable "aiops_target_group_arn" {
  description = "Target group ARN for AIOps Streamlit."
  type        = string
}

variable "public_https_listener_arn" {
  description = "Public ALB HTTPS listener ARN for attaching the Cognito-protected rule."
  type        = string
}

