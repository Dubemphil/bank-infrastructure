output "app_url" {
  description = "Primary HTTPS URL for the banking application."
  value       = "https://${var.domain_name}"
}

output "public_alb_dns_name" {
  description = "DNS name of the internet-facing Application Load Balancer."
  value       = module.alb.public_alb_dns_name
}

output "internal_alb_dns_name" {
  description = "DNS name of the internal Application Load Balancer."
  value       = module.alb.internal_alb_dns_name
}

output "frontend_asg_name" {
  description = "Name of the frontend Auto Scaling Group."
  value       = module.compute.frontend_asg_name
}

output "backend_asg_name" {
  description = "Name of the backend Auto Scaling Group."
  value       = module.compute.backend_asg_name
}

output "rds_endpoint" {
  description = "RDS MySQL endpoint (private)."
  value       = module.database.endpoint
}

output "rds_master_secret_arn" {
  description = "Secrets Manager ARN containing RDS MySQL master credentials."
  value       = module.database.master_secret_arn
}

output "aiops_bedrock_model_id" {
  description = "Amazon Bedrock model ID for AIOps Converse Tool Use."
  value       = module.aiops.bedrock_model_id
}

output "aiops_tools_lambda_name" {
  description = "Lambda function name providing AIOps observability tools."
  value       = module.aiops.tools_lambda_name
}

output "aiops_incidents_table_name" {
  description = "DynamoDB table storing proactive AIOps RCA incidents."
  value       = module.aiops.incidents_table_name
}

output "aiops_sns_topic_arn" {
  description = "SNS topic ARN for proactive AIOps alerts."
  value       = module.aiops.sns_topic_arn
}

output "aiops_ui_url" {
  description = "HTTPS URL for the Cognito-protected Streamlit AIOps UI."
  value       = module.aiops.aiops_ui_url
}

output "aiops_cognito_user_pool_id" {
  description = "Cognito User Pool ID for inviting SRE users."
  value       = module.aiops.cognito_user_pool_id
}

output "aiops_ui_asg_name" {
  description = "Auto Scaling Group name for the Streamlit AIOps UI."
  value       = module.aiops.aiops_ui_asg_name
}
