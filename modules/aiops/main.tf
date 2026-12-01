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
# SNS Topic for Proactive AIOps Notifications
# ------------------------------------------------------------------------------
resource "aws_sns_topic" "aiops_alerts" {
  name = "${local.prefix}-aiops-alerts"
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
# Amazon Bedrock Agent + Action Group + Alias
# ------------------------------------------------------------------------------
data "aws_iam_policy_document" "bedrock_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["bedrock.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_iam_role" "bedrock_agent" {
  name               = "${local.prefix}-bedrock-aiops-agent"
  assume_role_policy = data.aws_iam_policy_document.bedrock_assume.json
}

data "aws_iam_policy_document" "bedrock_invoke_model" {
  statement {
    effect    = "Allow"
    actions   = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
    resources = ["arn:aws:bedrock:${var.aws_region}::foundation-model/${var.bedrock_foundation_model}"]
  }
}

resource "aws_iam_role_policy" "bedrock_invoke_model" {
  name   = "${local.prefix}-bedrock-invoke-model"
  role   = aws_iam_role.bedrock_agent.id
  policy = data.aws_iam_policy_document.bedrock_invoke_model.json
}

resource "aws_bedrockagent_agent" "aiops" {
  agent_name                  = "${local.prefix}-aiops-agent"
  agent_resource_role_arn     = aws_iam_role.bedrock_agent.arn
  foundation_model            = var.bedrock_foundation_model
  idle_session_ttl_in_seconds = 1800
  prepare_agent               = true

  instruction = <<-EOT
    You are an AWS AIOps SRE Assistant for an Online Banking System running on EC2 Auto Scaling Groups (frontend Nginx + backend Spring Boot), Public and Internal ALBs, and RDS MySQL.
    When investigating an issue or answering an engineer's question:
    1. Call /health first to check ALB target groups, ASG instances, RDS status, and SSM connectivity.
    2. Call /metrics for alb, asg, or rds to spot 5XX spikes, latency, CPU, or DB connection exhaustion.
    3. Call /logs for backend, frontend, or rds to inspect deduplicated error patterns.
    Provide concise, evidence-backed Root Cause Analysis (RCA) and actionable remediation steps.
  EOT
}

resource "aws_lambda_permission" "bedrock_invoke_tools" {
  statement_id  = "AllowBedrockAgentInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.tools.function_name
  principal     = "bedrock.amazonaws.com"
  source_arn    = aws_bedrockagent_agent.aiops.agent_arn
}

resource "aws_bedrockagent_agent_action_group" "observability" {
  agent_id                   = aws_bedrockagent_agent.aiops.agent_id
  agent_version              = "DRAFT"
  action_group_name          = "observability-tools"
  skip_resource_in_use_check = true

  action_group_executor {
    lambda = aws_lambda_function.tools.arn
  }

  api_schema {
    payload = file("${path.module}/schemas/action_group.json")
  }

  depends_on = [aws_lambda_permission.bedrock_invoke_tools]
}

resource "aws_bedrockagent_agent_alias" "live" {
  agent_id         = aws_bedrockagent_agent.aiops.agent_id
  agent_alias_name = "live"
  description      = "Live alias for Streamlit UI and proactive EventBridge dispatcher"

  depends_on = [aws_bedrockagent_agent_action_group.observability]
}

# ------------------------------------------------------------------------------
# CloudWatch Alarms -> EventBridge -> Proactive Dispatcher Lambda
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
    actions   = ["bedrock:InvokeAgent"]
    resources = ["arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:agent-alias/${aws_bedrockagent_agent.aiops.agent_id}/*"]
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
      INCIDENTS_TABLE        = aws_dynamodb_table.incidents.name
      BEDROCK_AGENT_ID       = aws_bedrockagent_agent.aiops.agent_id
      BEDROCK_AGENT_ALIAS_ID = aws_bedrockagent_agent_alias.live.agent_alias_id
      SNS_TOPIC_ARN          = aws_sns_topic.aiops_alerts.arn
      STREAMLIT_URL          = var.streamlit_url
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

