output "bedrock_model_id" {
  description = "Amazon Bedrock foundation model ID used by AIOps."
  value       = var.bedrock_foundation_model
}

output "tools_lambda_name" {
  description = "Lambda function name providing observability tools."
  value       = aws_lambda_function.tools.function_name
}

output "incidents_table_name" {
  description = "DynamoDB table storing proactive RCA incidents."
  value       = aws_dynamodb_table.incidents.name
}

output "sns_topic_arn" {
  description = "SNS topic ARN for proactive AIOps RCA notifications."
  value       = aws_sns_topic.aiops_alerts.arn
}

output "slack_webhook_secret_name" {
  description = "Secrets Manager secret name where the Slack Incoming Webhook URL should be stored."
  value       = aws_secretsmanager_secret.slack_webhook.name
}

output "aiops_ui_url" {
  description = "HTTPS URL for the Cognito-protected Streamlit AIOps UI."
  value       = "https://aiops.${var.domain_name}"
}

output "cognito_user_pool_id" {
  description = "Cognito User Pool ID for inviting SRE users."
  value       = aws_cognito_user_pool.aiops.id
}

output "aiops_ui_asg_name" {
  description = "Auto Scaling Group name for the Streamlit AIOps UI."
  value       = aws_autoscaling_group.aiops_ui.name
}
