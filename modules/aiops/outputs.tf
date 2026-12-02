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
