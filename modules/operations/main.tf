# ------------------------------------------------------------------------------
# Automated OS Patching via AWS Systems Manager (SSM Patch Manager)
# ------------------------------------------------------------------------------
resource "aws_ssm_patch_baseline" "al2023" {
  name             = "${var.project_name}-${var.environment}-al2023-baseline"
  description      = "Auto-approve security and bugfix updates for Amazon Linux 2023"
  operating_system = "AMAZON_LINUX_2023"

  approval_rule {
    approve_after_days = 3
    compliance_level   = "HIGH"

    patch_filter {
      key    = "CLASSIFICATION"
      values = ["Security", "Bugfix"]
    }
  }
}

resource "aws_ssm_patch_group" "main" {
  baseline_id = aws_ssm_patch_baseline.al2023.id
  patch_group = "${var.project_name}-${var.environment}"
}

resource "aws_ssm_maintenance_window" "patching" {
  name                       = "${var.project_name}-${var.environment}-patch-window"
  schedule                   = var.patch_schedule_cron
  duration                   = 2
  cutoff                     = 1
  allow_unassociated_targets = false
}

resource "aws_ssm_maintenance_window_target" "ec2_instances" {
  window_id     = aws_ssm_maintenance_window.patching.id
  name          = "${var.project_name}-${var.environment}-ec2-targets"
  resource_type = "INSTANCE"

  targets {
    key    = "tag:PatchGroup"
    values = ["${var.project_name}-${var.environment}"]
  }
}

resource "aws_ssm_maintenance_window_task" "run_patch_baseline" {
  window_id       = aws_ssm_maintenance_window.patching.id
  name            = "RunPatchBaselineInstall"
  task_type       = "RUN_COMMAND"
  task_arn        = "AWS-RunPatchBaseline"
  priority        = 1
  max_concurrency = "50%"
  max_errors      = "1"

  targets {
    key    = "WindowTargetIds"
    values = [aws_ssm_maintenance_window_target.ec2_instances.id]
  }

  task_invocation_parameters {
    run_command_parameters {
      parameter {
        name   = "Operation"
        values = ["Install"]
      }

      parameter {
        name   = "RebootOption"
        values = ["RebootIfNeeded"]
      }
    }
  }
}

# ------------------------------------------------------------------------------
# Automated EBS Snapshots via Amazon Data Lifecycle Manager (DLM)
# ------------------------------------------------------------------------------
data "aws_iam_policy_document" "dlm_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["dlm.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "dlm" {
  name               = "${var.project_name}-${var.environment}-dlm-role"
  assume_role_policy = data.aws_iam_policy_document.dlm_assume.json
}

resource "aws_iam_role_policy_attachment" "dlm" {
  role       = aws_iam_role.dlm.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSDataLifecycleManagerServiceRole"
}

resource "aws_dlm_lifecycle_policy" "ebs_snapshots" {
  description        = "Daily EBS snapshots for bank-app EC2 volumes"
  execution_role_arn = aws_iam_role.dlm.arn
  state              = "ENABLED"

  policy_details {
    resource_types = ["VOLUME"]

    target_tags = {
      Backup = "true"
    }

    schedule {
      name = "DailySnapshots"

      create_rule {
        interval      = 24
        interval_unit = "HOURS"
        times         = ["02:00"]
      }

      retain_rule {
        count = 7
      }

      copy_tags = true
    }
  }
}

