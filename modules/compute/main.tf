data "aws_ssm_parameter" "al2023_ami" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

data "aws_iam_policy_document" "ec2_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ec2_app" {
  name               = "${var.project_name}-${var.environment}-ec2-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume_role.json
}

resource "aws_iam_role_policy_attachment" "ec2_ssm" {
  role       = aws_iam_role.ec2_app.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy_attachment" "ec2_cw_agent" {
  role       = aws_iam_role.ec2_app.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
}

data "aws_iam_policy_document" "ec2_app_access" {
  statement {
    sid    = "ReadBuildArtifacts"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:ListBucket"
    ]
    resources = [
      "arn:aws:s3:::${var.artifacts_bucket_name}",
      "arn:aws:s3:::${var.artifacts_bucket_name}/*"
    ]
  }

  statement {
    sid       = "ReadRdsMasterSecret"
    effect    = "Allow"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [var.db_secret_arn]
  }
}

resource "aws_iam_role_policy" "ec2_app_access" {
  name   = "${var.project_name}-${var.environment}-ec2-app-policy"
  role   = aws_iam_role.ec2_app.id
  policy = data.aws_iam_policy_document.ec2_app_access.json
}

resource "aws_iam_instance_profile" "ec2_app" {
  name = "${var.project_name}-${var.environment}-ec2-profile"
  role = aws_iam_role.ec2_app.name
}

# ------------------------------------------------------------------------------
# Frontend Launch Template & Auto Scaling Group
# ------------------------------------------------------------------------------
resource "aws_launch_template" "frontend" {
  name_prefix   = "${var.project_name}-${var.environment}-frontend-"
  image_id      = data.aws_ssm_parameter.al2023_ami.value
  instance_type = var.frontend_instance_type

  iam_instance_profile {
    arn = aws_iam_instance_profile.ec2_app.arn
  }

  vpc_security_group_ids = [var.frontend_ec2_sg_id]

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  block_device_mappings {
    device_name = "/dev/xvda"

    ebs {
      volume_size           = 16
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  user_data = base64encode(templatefile("${path.module}/scripts/frontend_user_data.sh.tftpl", {
    artifacts_bucket = var.artifacts_bucket_name
    internal_alb_dns = var.internal_alb_dns_name
    log_group_name   = "/${var.project_name}/${var.environment}/frontend"
  }))

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name       = "${var.project_name}-${var.environment}-frontend"
      Tier       = "frontend"
      PatchGroup = "${var.project_name}-${var.environment}"
      Backup     = "true"
    }
  }

  tag_specifications {
    resource_type = "volume"
    tags = {
      Name   = "${var.project_name}-${var.environment}-frontend-vol"
      Backup = "true"
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_autoscaling_group" "frontend" {
  name                = "${var.project_name}-${var.environment}-frontend-asg"
  vpc_zone_identifier = var.private_app_subnet_ids
  target_group_arns   = [var.frontend_target_group_arn]

  min_size         = var.frontend_asg_capacity.min
  desired_capacity = var.frontend_asg_capacity.desired
  max_size         = var.frontend_asg_capacity.max

  health_check_type         = "ELB"
  health_check_grace_period = 180

  launch_template {
    id      = aws_launch_template.frontend.id
    version = "$Latest"
  }

  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 50
    }
  }

  tag {
    key                 = "Name"
    value               = "${var.project_name}-${var.environment}-frontend"
    propagate_at_launch = true
  }
}

# ------------------------------------------------------------------------------
# Backend Launch Template & Auto Scaling Group
# ------------------------------------------------------------------------------
resource "aws_launch_template" "backend" {
  name_prefix   = "${var.project_name}-${var.environment}-backend-"
  image_id      = data.aws_ssm_parameter.al2023_ami.value
  instance_type = var.backend_instance_type

  iam_instance_profile {
    arn = aws_iam_instance_profile.ec2_app.arn
  }

  vpc_security_group_ids = [var.backend_ec2_sg_id]

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  block_device_mappings {
    device_name = "/dev/xvda"

    ebs {
      volume_size           = 20
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  user_data = base64encode(templatefile("${path.module}/scripts/backend_user_data.sh.tftpl", {
    aws_region           = var.aws_region
    artifacts_bucket     = var.artifacts_bucket_name
    db_endpoint          = var.db_endpoint
    db_name              = var.db_name
    db_secret_arn        = var.db_secret_arn
    cors_allowed_origins = "https://${var.domain_name},https://www.${var.domain_name}"
    log_group_name       = "/${var.project_name}/${var.environment}/backend"
  }))

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name       = "${var.project_name}-${var.environment}-backend"
      Tier       = "backend"
      PatchGroup = "${var.project_name}-${var.environment}"
      Backup     = "true"
    }
  }

  tag_specifications {
    resource_type = "volume"
    tags = {
      Name   = "${var.project_name}-${var.environment}-backend-vol"
      Backup = "true"
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_autoscaling_group" "backend" {
  name                = "${var.project_name}-${var.environment}-backend-asg"
  vpc_zone_identifier = var.private_app_subnet_ids
  target_group_arns   = [var.backend_target_group_arn]

  min_size         = var.backend_asg_capacity.min
  desired_capacity = var.backend_asg_capacity.desired
  max_size         = var.backend_asg_capacity.max

  health_check_type         = "ELB"
  health_check_grace_period = 240

  launch_template {
    id      = aws_launch_template.backend.id
    version = "$Latest"
  }

  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 50
    }
  }

  tag {
    key                 = "Name"
    value               = "${var.project_name}-${var.environment}-backend"
    propagate_at_launch = true
  }
}

