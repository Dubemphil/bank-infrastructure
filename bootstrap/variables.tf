variable "aws_region" {
  description = "AWS region where bootstrap resources (S3 artifact bucket, IAM OIDC) are created."
  type        = string
  default     = "eu-north-1"
}

variable "project_name" {
  description = "Short project identifier used for naming and tagging."
  type        = string
  default     = "bank-app"
}

variable "create_oidc_provider" {
  description = "Set to false if the AWS account already has an IAM OIDC provider for token.actions.githubusercontent.com."
  type        = bool
  default     = true
}

variable "github_org" {
  description = "GitHub organization or username owning the repositories."
  type        = string
  default     = "Dubemphil"
}

variable "github_infra_repo" {
  description = "GitHub repository name for Terraform infrastructure (e.g. bank-infrastructure)."
  type        = string
  default     = "bank-infrastructure"
}

variable "github_app_repos" {
  description = "GitHub repository names for frontend and backend apps allowed to push artifacts and trigger ASG refreshes."
  type        = list(string)
  default     = ["bank-frontend", "bank-backend"]
}

variable "allowed_branches" {
  description = "Git branches allowed to assume the GitHub OIDC roles."
  type        = list(string)
  default     = ["main", "master"]
}

