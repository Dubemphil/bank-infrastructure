data "aws_caller_identity" "current" {}

locals {
  prefix             = "${var.project_name}-${var.environment}"
  frontend_log_group = "/${var.project_name}/${var.environment}/frontend"
  backend_log_group  = "/${var.project_name}/${var.environment}/backend"
  rds_error_log      = "/aws/rds/instance/${var.rds_identifier}/error"
}

# ------------------------------------------------------------------------------
# CloudWatch Log Groups
# ------------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "frontend" {
  name              = local.frontend_log_group
  retention_in_days = 14
}

resource "aws_cloudwatch_log_group" "backend" {
  name              = local.backend_log_group
  retention_in_days = 14
}

# ------------------------------------------------------------------------------
# DynamoDB Table (Incident RCA Store + 15-min Deduplication Lock)
# ------------------------------------------------------------------------------
resource "aws_dynamodb_table" "incidents" {
  name         = "${local.prefix}-aiops-incidents"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "session_id"

  attribute {
    name = "session_id"
    type = "S"
  }

  ttl {
    attribute_name = "ttl"
    enabled        = true
  }

  point_in_time_recovery {
    enabled = true
  }
}

# ------------------------------------------------------------------------------
# SNS Topic & Slack Secret for Proactive AIOps Notifications
# ------------------------------------------------------------------------------
resource "aws_sns_topic" "aiops_alerts" {
  name = "${local.prefix}-aiops-alerts"
}

resource "aws_secretsmanager_secret" "slack_webhook" {
  name        = "${local.prefix}-slack-webhook"
  description = "Slack Incoming Webhook URL for proactive AIOps RCA alerts"
}

# ------------------------------------------------------------------------------
# Read-Only Action Group Lambda (get_health, get_logs, get_metrics)
# ------------------------------------------------------------------------------
data "archive_file" "tools_lambda" {
  type        = "zip"
  source_file = "${path.module}/lambdas/tools_handler.py"
  output_path = "${path.module}/.build/tools_handler.zip"
}

data "aws_iam_policy_document" "lambda_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "tools_lambda" {
  name               = "${local.prefix}-aiops-tools-lambda"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

resource "aws_iam_role_policy_attachment" "tools_basic" {
  role       = aws_iam_role.tools_lambda.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

data "aws_iam_policy_document" "tools_readonly" {
  statement {
    sid    = "ReadOnlyObservability"
    effect = "Allow"
    actions = [
      "elasticloadbalancing:DescribeTargetHealth",
      "autoscaling:DescribeAutoScalingGroups",
      "rds:DescribeDBInstances",
      "ssm:DescribeInstanceInformation",
      "logs:StartQuery",
      "logs:GetQueryResults",
      "cloudwatch:GetMetricStatistics"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "tools_readonly" {
  name   = "${local.prefix}-aiops-tools-readonly"
  role   = aws_iam_role.tools_lambda.id
  policy = data.aws_iam_policy_document.tools_readonly.json
}

resource "aws_lambda_function" "tools" {
  function_name    = "${local.prefix}-aiops-tools"
  role             = aws_iam_role.tools_lambda.arn
  handler          = "tools_handler.lambda_handler"
  runtime          = "python3.12"
  timeout          = 60
  filename         = data.archive_file.tools_lambda.output_path
  source_code_hash = data.archive_file.tools_lambda.output_base64sha256

  environment {
    variables = {
      FRONTEND_TG_ARN     = var.frontend_target_group_arn
      BACKEND_TG_ARN      = var.backend_target_group_arn
      FRONTEND_ASG_NAME   = var.frontend_asg_name
      BACKEND_ASG_NAME    = var.backend_asg_name
      RDS_IDENTIFIER      = var.rds_identifier
      PUBLIC_ALB_SUFFIX   = var.public_alb_arn_suffix
      INTERNAL_ALB_SUFFIX = var.internal_alb_arn_suffix
      BACKEND_LOG_GROUP   = local.backend_log_group
      FRONTEND_LOG_GROUP  = local.frontend_log_group
      RDS_ERROR_LOG_GROUP = local.rds_error_log
    }
  }
}

# ------------------------------------------------------------------------------
# CloudWatch Alarms -> EventBridge -> Proactive Dispatcher Lambda (Converse API)
# ------------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "public_alb_5xx" {
  alarm_name          = "${local.prefix}-public-alb-high-5xx"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "HTTPCode_Target_5XX_Count"
  namespace           = "AWS/ApplicationELB"
  period              = 60
  statistic           = "Sum"
  threshold           = 5
  treat_missing_data  = "notBreaching"

  dimensions = {
    LoadBalancer = var.public_alb_arn_suffix
  }
}

resource "aws_cloudwatch_metric_alarm" "backend_cpu_high" {
  alarm_name          = "${local.prefix}-backend-cpu-high"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 60
  statistic           = "Average"
  threshold           = 85
  treat_missing_data  = "notBreaching"

  dimensions = {
    AutoScalingGroupName = var.backend_asg_name
  }
}

resource "aws_cloudwatch_metric_alarm" "rds_cpu_high" {
  alarm_name          = "${local.prefix}-rds-cpu-high"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  metric_name         = "CPUUtilization"
  namespace           = "AWS/RDS"
  period              = 60
  statistic           = "Average"
  threshold           = 85
  treat_missing_data  = "notBreaching"

  dimensions = {
    DBInstanceIdentifier = var.rds_identifier
  }
}

data "archive_file" "dispatcher_lambda" {
  type        = "zip"
  source_file = "${path.module}/lambdas/dispatcher.py"
  output_path = "${path.module}/.build/dispatcher.zip"
}

resource "aws_iam_role" "dispatcher_lambda" {
  name               = "${local.prefix}-aiops-dispatcher"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

resource "aws_iam_role_policy_attachment" "dispatcher_basic" {
  role       = aws_iam_role.dispatcher_lambda.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

data "aws_iam_policy_document" "dispatcher_access" {
  statement {
    effect    = "Allow"
    actions   = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
    resources = ["arn:aws:bedrock:*::foundation-model/${var.bedrock_foundation_model}"]
  }

  statement {
    effect    = "Allow"
    actions   = ["lambda:InvokeFunction"]
    resources = [aws_lambda_function.tools.arn]
  }

  statement {
    effect    = "Allow"
    actions   = ["dynamodb:PutItem"]
    resources = [aws_dynamodb_table.incidents.arn]
  }

  statement {
    effect    = "Allow"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.aiops_alerts.arn]
  }

  statement {
    effect    = "Allow"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [aws_secretsmanager_secret.slack_webhook.arn]
  }
}

resource "aws_iam_role_policy" "dispatcher_access" {
  name   = "${local.prefix}-aiops-dispatcher-access"
  role   = aws_iam_role.dispatcher_lambda.id
  policy = data.aws_iam_policy_document.dispatcher_access.json
}

resource "aws_lambda_function" "dispatcher" {
  function_name    = "${local.prefix}-aiops-dispatcher"
  role             = aws_iam_role.dispatcher_lambda.arn
  handler          = "dispatcher.lambda_handler"
  runtime          = "python3.12"
  timeout          = 120
  filename         = data.archive_file.dispatcher_lambda.output_path
  source_code_hash = data.archive_file.dispatcher_lambda.output_base64sha256

  environment {
    variables = {
      INCIDENTS_TABLE          = aws_dynamodb_table.incidents.name
      BEDROCK_MODEL_ID         = var.bedrock_foundation_model
      TOOLS_LAMBDA_NAME        = aws_lambda_function.tools.function_name
      SNS_TOPIC_ARN            = aws_sns_topic.aiops_alerts.arn
      SLACK_WEBHOOK_SECRET_ARN = aws_secretsmanager_secret.slack_webhook.arn
      STREAMLIT_URL            = var.streamlit_url
    }
  }
}

resource "aws_cloudwatch_event_rule" "alarm_trigger" {
  name        = "${local.prefix}-aiops-alarm-trigger"
  description = "Trigger proactive Bedrock AIOps investigation when project CloudWatch Alarms enter ALARM state"

  event_pattern = jsonencode({
    source      = ["aws.cloudwatch"]
    detail-type = ["CloudWatch Alarm State Change"]
    detail = {
      alarmName = [
        aws_cloudwatch_metric_alarm.public_alb_5xx.alarm_name,
        aws_cloudwatch_metric_alarm.backend_cpu_high.alarm_name,
        aws_cloudwatch_metric_alarm.rds_cpu_high.alarm_name
      ]
      state = {
        value = ["ALARM"]
      }
    }
  })
}

resource "aws_cloudwatch_event_target" "dispatcher" {
  rule = aws_cloudwatch_event_rule.alarm_trigger.name
  arn  = aws_lambda_function.dispatcher.arn
}

resource "aws_lambda_permission" "eventbridge_invoke_dispatcher" {
  statement_id  = "AllowEventBridgeInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.dispatcher.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.alarm_trigger.arn
}

# ------------------------------------------------------------------------------
# Amazon Cognito + ALB Listener Rule (aiops.<domain_name>)
# ------------------------------------------------------------------------------
resource "aws_cognito_user_pool" "aiops" {
  name = "${local.prefix}-aiops-users"

  admin_create_user_config {
    allow_admin_create_user_only = true
  }

  password_policy {
    minimum_length    = 12
    require_lowercase = true
    require_uppercase = true
    require_numbers   = true
    require_symbols   = true
  }
}

resource "aws_cognito_user_pool_domain" "aiops" {
  domain       = "${local.prefix}-aiops-${data.aws_caller_identity.current.account_id}"
  user_pool_id = aws_cognito_user_pool.aiops.id
}

resource "aws_cognito_user_pool_client" "aiops" {
  name         = "${local.prefix}-aiops-alb-client"
  user_pool_id = aws_cognito_user_pool.aiops.id

  generate_secret                      = true
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_scopes                 = ["openid", "email", "profile"]
  supported_identity_providers         = ["COGNITO"]

  callback_urls = ["https://aiops.${var.domain_name}/oauth2/idpresponse"]
  logout_urls   = ["https://aiops.${var.domain_name}"]
}

resource "aws_lb_listener_rule" "aiops_cognito" {
  listener_arn = var.public_https_listener_arn
  priority     = 10

  action {
    type  = "authenticate-cognito"
    order = 1

    authenticate_cognito {
      user_pool_arn              = aws_cognito_user_pool.aiops.arn
      user_pool_client_id        = aws_cognito_user_pool_client.aiops.id
      user_pool_domain           = aws_cognito_user_pool_domain.aiops.domain
      on_unauthenticated_request = "authenticate"
    }
  }

  action {
    type             = "forward"
    order            = 2
    target_group_arn = var.aiops_target_group_arn
  }

  condition {
    host_header {
      values = ["aiops.${var.domain_name}"]
    }
  }
}

# ------------------------------------------------------------------------------
# Private Streamlit EC2 Auto Scaling Group
# ------------------------------------------------------------------------------
data "aws_ssm_parameter" "al2023_ami" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

data "aws_iam_policy_document" "ec2_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "aiops_ui" {
  name               = "${local.prefix}-aiops-ui-ec2-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
}

resource "aws_iam_role_policy_attachment" "aiops_ui_ssm" {
  role       = aws_iam_role.aiops_ui.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

data "aws_iam_policy_document" "aiops_ui_access" {
  statement {
    sid    = "ReadAIOpsArtifact"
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
    sid       = "InvokeBedrockConverse"
    effect    = "Allow"
    actions   = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
    resources = ["arn:aws:bedrock:*::foundation-model/${var.bedrock_foundation_model}"]
  }

  statement {
    sid       = "InvokeToolsLambda"
    effect    = "Allow"
    actions   = ["lambda:InvokeFunction"]
    resources = [aws_lambda_function.tools.arn]
  }

  statement {
    sid       = "ReadIncidentsTable"
    effect    = "Allow"
    actions   = ["dynamodb:Scan", "dynamodb:GetItem"]
    resources = [aws_dynamodb_table.incidents.arn]
  }
}

resource "aws_iam_role_policy" "aiops_ui_access" {
  name   = "${local.prefix}-aiops-ui-policy"
  role   = aws_iam_role.aiops_ui.id
  policy = data.aws_iam_policy_document.aiops_ui_access.json
}

resource "aws_iam_instance_profile" "aiops_ui" {
  name = "${local.prefix}-aiops-ui-profile"
  role = aws_iam_role.aiops_ui.name
}

resource "aws_launch_template" "aiops_ui" {
  name_prefix   = "${local.prefix}-aiops-ui-"
  image_id      = data.aws_ssm_parameter.al2023_ami.value
  instance_type = "t3.micro"

  iam_instance_profile {
    arn = aws_iam_instance_profile.aiops_ui.arn
  }

  vpc_security_group_ids = [var.aiops_ec2_sg_id]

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

  user_data = base64encode(templatefile("${path.module}/scripts/aiops_ui_user_data.sh.tftpl", {
    aws_region        = var.aws_region
    artifacts_bucket  = var.artifacts_bucket_name
    bedrock_model_id  = var.bedrock_foundation_model
    tools_lambda_name = aws_lambda_function.tools.function_name
    incidents_table   = aws_dynamodb_table.incidents.name
  }))

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name       = "${local.prefix}-aiops-ui"
      Tier       = "aiops"
      PatchGroup = local.prefix
      Backup     = "true"
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_autoscaling_group" "aiops_ui" {
  name                = "${local.prefix}-aiops-ui-asg"
  vpc_zone_identifier = var.private_app_subnet_ids
  target_group_arns   = [var.aiops_target_group_arn]

  min_size         = 1
  desired_capacity = 1
  max_size         = 1

  health_check_type         = "ELB"
  health_check_grace_period = 240

  launch_template {
    id      = aws_launch_template.aiops_ui.id
    version = "$Latest"
  }

  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 0
    }
  }

  tag {
    key                 = "Name"
    value               = "${local.prefix}-aiops-ui"
    propagate_at_launch = true
  }
}

