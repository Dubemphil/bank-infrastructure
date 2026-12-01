output "bedrock_agent_id" {
  description = "Amazon Bedrock Agent ID."
  value       = aws_bedrockagent_agent.aiops.agent_id
}

output "bedrock_agent_alias_id" {
  description = "Amazon Bedrock Agent live alias ID."
  value       = aws_bedrockagent_agent_alias.live.agent_alias_id
}

output "incidents_table_name" {
  description = "DynamoDB table storing proactive RCA incidents."
  value       = aws_dynamodb_table.incidents.name
}

output "sns_topic_arn" {
  description = "SNS topic ARN for proactive AIOps RCA notifications."
  value       = aws_sns_topic.aiops_alerts.arn
}

