output "identifier" {
  description = "RDS MySQL instance identifier."
  value       = aws_db_instance.mysql.identifier
}

output "endpoint" {
  description = "RDS MySQL endpoint."
  value       = aws_db_instance.mysql.endpoint
}

output "master_secret_arn" {
  description = "Secrets Manager ARN containing RDS MySQL master credentials."
  value       = aws_db_instance.mysql.master_user_secret[0].secret_arn
}

