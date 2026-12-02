output "public_alb_dns_name" {
  description = "DNS name of the Public ALB."
  value       = aws_lb.public.dns_name
}

output "public_alb_arn_suffix" {
  description = "ARN suffix of the Public ALB for CloudWatch metrics."
  value       = aws_lb.public.arn_suffix
}

output "internal_alb_dns_name" {
  description = "DNS name of the Internal ALB."
  value       = aws_lb.internal.dns_name
}

output "internal_alb_arn_suffix" {
  description = "ARN suffix of the Internal ALB for CloudWatch metrics."
  value       = aws_lb.internal.arn_suffix
}

output "frontend_target_group_arn" {
  description = "ARN of the frontend Target Group."
  value       = aws_lb_target_group.frontend.arn
}

output "backend_target_group_arn" {
  description = "ARN of the backend Target Group."
  value       = aws_lb_target_group.backend.arn
}

output "aiops_target_group_arn" {
  description = "ARN of the AIOps Streamlit Target Group."
  value       = aws_lb_target_group.aiops.arn
}

output "public_https_listener_arn" {
  description = "ARN of the Public ALB HTTPS listener."
  value       = aws_lb_listener.public_https.arn
}

