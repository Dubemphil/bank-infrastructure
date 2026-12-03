"""Proactive EventBridge dispatcher using Amazon Bedrock Converse Tool Use."""

import json
import os
import re
import time
import urllib.request

import boto3
from botocore.exceptions import ClientError

dynamodb = boto3.resource("dynamodb")
bedrock_runtime = boto3.client("bedrock-runtime")
lambda_client = boto3.client("lambda")
secretsmanager = boto3.client("secretsmanager")
sns = boto3.client("sns")

INCIDENTS_TABLE = os.environ["INCIDENTS_TABLE"]
BEDROCK_MODEL_ID = os.environ["BEDROCK_MODEL_ID"]
TOOLS_LAMBDA_NAME = os.environ["TOOLS_LAMBDA_NAME"]
SNS_TOPIC_ARN = os.environ["SNS_TOPIC_ARN"]
SLACK_WEBHOOK_SECRET_ARN = os.environ.get("SLACK_WEBHOOK_SECRET_ARN", "")
STREAMLIT_URL = os.environ.get("STREAMLIT_URL", "")
DEDUP_TTL_SECONDS = 900  # 15 minutes

SYSTEM_PROMPT = (
    "You are an AWS AIOps SRE Assistant for an Online Banking System running on EC2 Auto Scaling Groups "
    "(frontend Nginx + backend Spring Boot), Public and Internal ALBs, and RDS MySQL. "
    "Investigate using get_health, get_metrics, and get_logs, then provide a concise Root Cause Analysis (RCA) "
    "and actionable remediation steps."
)

TOOL_CONFIG = {
    "tools": [
        {
            "toolSpec": {
                "name": "get_health",
                "description": "Check health of ALB Target Groups, EC2 ASGs, RDS MySQL, and SSM instances.",
                "inputSchema": {"json": {"type": "object", "properties": {}}},
            }
        },
        {
            "toolSpec": {
                "name": "get_logs",
                "description": "Query deduplicated error logs from CloudWatch Logs Insights.",
                "inputSchema": {
                    "json": {
                        "type": "object",
                        "properties": {
                            "tier": {"type": "string", "enum": ["backend", "frontend", "rds"]},
                            "minutes_ago": {"type": "integer", "default": 30},
                        },
                        "required": ["tier"],
                    }
                },
            }
        },
        {
            "toolSpec": {
                "name": "get_metrics",
                "description": "Fetch CloudWatch metrics for alb, asg, or rds.",
                "inputSchema": {
                    "json": {
                        "type": "object",
                        "properties": {
                            "tier": {"type": "string", "enum": ["alb", "asg", "rds"]},
                            "minutes_ago": {"type": "integer", "default": 30},
                        },
                        "required": ["tier"],
                    }
                },
            }
        },
    ]
}


def _acquire_dedup_lock(table, alarm_name: str, now_epoch: int) -> bool:
    lock_key = f"lock#{alarm_name}"
    try:
        table.put_item(
            Item={"session_id": lock_key, "ttl": now_epoch + DEDUP_TTL_SECONDS},
            ConditionExpression="attribute_not_exists(session_id) OR #ttl < :now",
            ExpressionAttributeNames={"#ttl": "ttl"},
            ExpressionAttributeValues={":now": now_epoch},
        )
        return True
    except ClientError as exc:
        if exc.response["Error"]["Code"] == "ConditionalCheckFailedException":
            return False
        raise


def _invoke_tool(name: str, tool_input: dict) -> dict:
    resp = lambda_client.invoke(
        FunctionName=TOOLS_LAMBDA_NAME,
        InvocationType="RequestResponse",
        Payload=json.dumps({"tool": name, "input": tool_input}).encode("utf-8"),
    )
    return json.loads(resp["Payload"].read().decode("utf-8"))


def _run_converse_agent(prompt: str, max_steps: int = 6) -> str:
    messages = [{"role": "user", "content": [{"text": prompt}]}]

    for _ in range(max_steps):
        resp = bedrock_runtime.converse(
            modelId=BEDROCK_MODEL_ID,
            system=[{"text": SYSTEM_PROMPT}],
            messages=messages,
            toolConfig=TOOL_CONFIG,
        )
        output_msg = resp["output"]["message"]
        messages.append(output_msg)

        if resp["stopReason"] != "tool_use":
            texts = [c["text"] for c in output_msg.get("content", []) if "text" in c]
            return "\n".join(texts).strip() or "No RCA text returned."

        tool_results = []
        for block in output_msg.get("content", []):
            if "toolUse" in block:
                tu = block["toolUse"]
                result = _invoke_tool(tu["name"], tu.get("input", {}))
                tool_results.append(
                    {
                        "toolResult": {
                            "toolUseId": tu["toolUseId"],
                            "content": [{"json": result}],
                        }
                    }
                )
        messages.append({"role": "user", "content": tool_results})

    return "Investigation reached max tool iterations without a final summary."


def _post_to_slack(alarm_name: str, session_id: str, rca_summary: str, deep_link: str) -> None:
    if not SLACK_WEBHOOK_SECRET_ARN:
        return
    try:
        secret = secretsmanager.get_secret_value(SecretId=SLACK_WEBHOOK_SECRET_ARN)
        raw = secret.get("SecretString", "").strip()
        webhook_url = ""
        if raw.startswith("https://"):
            webhook_url = raw
        else:
            try:
                webhook_url = next(iter(json.loads(raw).values()), "").strip()
            except Exception:
                match = re.search(r"https://hooks\.slack\.com/services/[^\s\"'}]+", raw)
                if match:
                    webhook_url = match.group(0)
        if not webhook_url:
            return
    except ClientError:
        return

    summary_clipped = rca_summary[:2800] + ("..." if len(rca_summary) > 2800 else "")
    link_block = f"\n<{deep_link}|Open Incident in AIOps UI>" if deep_link else ""
    payload = {
        "text": f":rotating_light: *AIOps Proactive RCA: `{alarm_name}`*\n*Session:* `{session_id}`\n\n{summary_clipped}{link_block}"
    }
    req = urllib.request.Request(
        webhook_url,
        data=json.dumps(payload).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=10):
        pass


def lambda_handler(event: dict, context) -> dict:
    detail = event.get("detail", {})
    alarm_name = detail.get("alarmName", "unknown-alarm")
    reason = detail.get("state", {}).get("reason", "No reason provided")
    now_epoch = int(time.time())

    table = dynamodb.Table(INCIDENTS_TABLE)
    if not _acquire_dedup_lock(table, alarm_name, now_epoch):
        return {"status": "deduplicated", "alarm_name": alarm_name}

    session_id = f"incident-{alarm_name}-{now_epoch}"
    prompt = (
        f"PROACTIVE ALERT: CloudWatch Alarm '{alarm_name}' entered ALARM state.\n"
        f"Reason: {reason}\n"
        "Investigate infrastructure health (get_health), relevant metrics (get_metrics), and error logs (get_logs) "
        "over the last 30 minutes. Provide a concise Root Cause Analysis (RCA) and recommended next steps."
    )

    rca_summary = _run_converse_agent(prompt)

    table.put_item(
        Item={
            "session_id": session_id,
            "alarm_name": alarm_name,
            "status": "OPEN",
            "reason": reason,
            "prompt": prompt,
            "rca_summary": rca_summary,
            "created_at": now_epoch,
            "ttl": now_epoch + (7 * 86400),
        }
    )

    deep_link = f"{STREAMLIT_URL}/?session_id={session_id}" if STREAMLIT_URL else ""
    link_line = f"\nOpen in Streamlit: {deep_link}" if deep_link else ""
    sns.publish(
        TopicArn=SNS_TOPIC_ARN,
        Subject=f"[AIOps RCA] {alarm_name}",
        Message=f"Alarm: {alarm_name}\nSession: {session_id}\n\n{rca_summary}{link_line}",
    )
    _post_to_slack(alarm_name, session_id, rca_summary, deep_link)

    return {"status": "investigated", "session_id": session_id}
