output "oidc_provider_arn" {
  description = "ARN of the GitHub Actions OIDC provider."
  value       = local.oidc_provider_arn
}

output "github_infra_deploy_role_arn" {
  description = "IAM Role ARN for Terraform apply on main."
  value       = aws_iam_role.github_infra_deploy.arn
}

output "github_infra_plan_role_arn" {
  description = "Read-only IAM Role ARN for Terraform plan on pull_request."
  value       = aws_iam_role.github_infra_plan.arn
}

output "github_app_deploy_role_arn" {
  description = "IAM Role ARN for the frontend and backend repositories."
  value       = aws_iam_role.github_app_deploy.arn
}

output "artifacts_bucket_name" {
  description = "S3 bucket name for storing frontend and backend build artifacts."
  value       = aws_s3_bucket.artifacts.bucket
}

