output "vpc_id" {
  description = "ID of the VPC."
  value       = aws_vpc.main.id
}

output "public_subnet_ids" {
  description = "List of public subnet IDs."
  value       = [for s in aws_subnet.public : s.id]
}

output "private_app_subnet_ids" {
  description = "List of private application subnet IDs."
  value       = [for s in aws_subnet.private_app : s.id]
}

output "private_db_subnet_ids" {
  description = "List of private database subnet IDs."
  value       = [for s in aws_subnet.private_db : s.id]
}

output "public_alb_sg_id" {
  description = "Security group ID for the Public ALB."
  value       = aws_security_group.public_alb.id
}

output "frontend_ec2_sg_id" {
  description = "Security group ID for Frontend EC2 instances."
  value       = aws_security_group.frontend_ec2.id
}

output "internal_alb_sg_id" {
  description = "Security group ID for the Internal ALB."
  value       = aws_security_group.internal_alb.id
}

output "backend_ec2_sg_id" {
  description = "Security group ID for Backend EC2 instances."
  value       = aws_security_group.backend_ec2.id
}

output "rds_mysql_sg_id" {
  description = "Security group ID for RDS MySQL."
  value       = aws_security_group.rds_mysql.id
}

output "aiops_ec2_sg_id" {
  description = "Security group ID for AIOps Streamlit EC2 instances."
  value       = aws_security_group.aiops_ec2.id
}

