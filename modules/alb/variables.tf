variable "project_name" {
  description = "Short project name used for resource naming."
  type        = string
}

variable "environment" {
  description = "Deployment environment name."
  type        = string
}

variable "vpc_id" {
  description = "VPC ID where target groups are created."
  type        = string
}

variable "domain_name" {
  description = "Root domain hosted in Route 53."
  type        = string
}

variable "public_subnet_ids" {
  description = "Public subnet IDs for the internet-facing ALB."
  type        = list(string)
}

variable "private_app_subnet_ids" {
  description = "Private app subnet IDs for the internal ALB."
  type        = list(string)
}

variable "public_alb_sg_id" {
  description = "Security group ID for the Public ALB."
  type        = string
}

variable "internal_alb_sg_id" {
  description = "Security group ID for the Internal ALB."
  type        = string
}

