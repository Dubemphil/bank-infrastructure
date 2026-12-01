# Terraform Bootstrap (GitHub OIDC + Artifact S3 Bucket)

Run this **once** locally using an AWS admin profile before running CI/CD or the main `terraform/` stack.

## Usage

```bash
cd terraform/bootstrap
terraform init
terraform apply -var="github_org=<YOUR_GITHUB_ORG>"
```

## Outputs to Save

1. `github_infra_deploy_role_arn` → Add to HCP Terraform / GitHub Actions (`AWS_ROLE_ARN`).
2. `github_app_deploy_role_arn` → Add to `bank-frontend` and `bank-backend` GitHub Actions (`AWS_ROLE_ARN`).
3. `artifacts_bucket_name` → Pass to the main `terraform/` stack as `artifacts_bucket_name` and to app CI workflows.

