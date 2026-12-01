output "patch_baseline_id" {
  description = "SSM Patch Baseline ID for Amazon Linux 2023."
  value       = aws_ssm_patch_baseline.al2023.id
}

output "dlm_policy_id" {
  description = "Amazon DLM lifecycle policy ID for EBS snapshots."
  value       = aws_dlm_lifecycle_policy.ebs_snapshots.id
}

