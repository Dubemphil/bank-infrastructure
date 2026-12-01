data "aws_caller_identity" "current" {}

data "tls_certificate" "github_actions" {
  url = "https://token.actions.githubusercontent.com/.well-known/openid-configuration"
}

resource "aws_iam_openid_connect_provider" "github" {
  count = var.create_oidc_provider ? 1 : 0

  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = [data.tls_certificate.github_actions.certificates[0].sha1_fingerprint]
}

locals {
  oidc_provider_arn = var.create_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : "arn:aws:iam::${data.aws_caller_identity.current.account_id}:oidc-provider/token.actions.githubusercontent.com"

  infra_deploy_subjects = distinct([
    for org in [var.github_org, lower(var.github_org)] :
    "repo:${org}/${var.github_infra_repo}:ref:refs/heads/main"
  ])

  infra_plan_subjects = distinct([
    for org in [var.github_org, lower(var.github_org)] :
    "repo:${org}/${var.github_infra_repo}:pull_request"
  ])

  app_subjects = distinct(flatten([
    for org in [var.github_org, lower(var.github_org)] : [
      for repo in var.github_app_repos : [
        for branch in var.allowed_branches :
        "repo:${org}/${repo}:ref:refs/heads/${branch}"
      ]
    ]
  ]))
}

# ------------------------------------------------------------------------------
# S3 Bucket for Frontend & Backend Build Artifacts (pulled by EC2 ASGs)
# ------------------------------------------------------------------------------
resource "aws_s3_bucket" "artifacts" {
  bucket = "${var.project_name}-artifacts-${data.aws_caller_identity.current.account_id}-${var.aws_region}"
}

resource "aws_s3_bucket_versioning" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ------------------------------------------------------------------------------
# IAM Role for Terraform Infrastructure Repo (GitHub Actions / HCP Terraform)
# ------------------------------------------------------------------------------
data "aws_iam_policy_document" "github_infra_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.infra_deploy_subjects
    }
  }
}

resource "aws_iam_role" "github_infra_deploy" {
  name               = "${var.project_name}-github-infra-deploy"
  assume_role_policy = data.aws_iam_policy_document.github_infra_assume.json
}

# Scope down further for production; AdministratorAccess is common for initial infra bootstrap
resource "aws_iam_role_policy_attachment" "github_infra_admin" {
  role       = aws_iam_role.github_infra_deploy.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}

# ------------------------------------------------------------------------------
# Read-Only IAM Role for Terraform PR Plans (pull_request only)
# ------------------------------------------------------------------------------
data "aws_iam_policy_document" "github_infra_plan_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.infra_plan_subjects
    }
  }
}

resource "aws_iam_role" "github_infra_plan" {
  name               = "${var.project_name}-github-infra-plan"
  assume_role_policy = data.aws_iam_policy_document.github_infra_plan_assume.json
}

resource "aws_iam_role_policy_attachment" "github_infra_plan_readonly" {
  role       = aws_iam_role.github_infra_plan.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

# ------------------------------------------------------------------------------
# IAM Role for App Repos (Frontend & Backend CI/CD -> S3 + ASG Instance Refresh)
# ------------------------------------------------------------------------------
data "aws_iam_policy_document" "github_app_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.app_subjects
    }
  }
}

resource "aws_iam_role" "github_app_deploy" {
  name               = "${var.project_name}-github-app-deploy"
  assume_role_policy = data.aws_iam_policy_document.github_app_assume.json
}

data "aws_iam_policy_document" "github_app_permissions" {
  statement {
    sid    = "UploadArtifacts"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObject",
      "s3:ListBucket"
    ]
    resources = [
      aws_s3_bucket.artifacts.arn,
      "${aws_s3_bucket.artifacts.arn}/*"
    ]
  }

  statement {
    sid    = "TriggerASGRefresh"
    effect = "Allow"
    actions = [
      "autoscaling:StartInstanceRefresh",
      "autoscaling:DescribeInstanceRefreshes",
      "autoscaling:DescribeAutoScalingGroups"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "github_app_deploy" {
  name   = "${var.project_name}-app-deploy-policy"
  role   = aws_iam_role.github_app_deploy.id
  policy = data.aws_iam_policy_document.github_app_permissions.json
}

