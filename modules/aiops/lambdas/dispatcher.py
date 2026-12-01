"""Proactive EventBridge dispatcher: deduplicates alarms, runs Bedrock Agent, stores RCA in DynamoDB, notifies SNS."""

import json
import os
import time

import boto3
from botocore.exceptions import ClientError

dynamodb = boto3.resource("dynamodb")
bedrock_runtime = boto3.client("bedrock-agent-runtime")
sns = boto3.client("sns")

INCIDENTS_TABLE = os.environ["INCIDENTS_TABLE"]
BEDROCK_AGENT_ID = os.environ["BEDROCK_AGENT_ID"]
BEDROCK_AGENT_ALIAS_ID = os.environ["BEDROCK_AGENT_ALIAS_ID"]
SNS_TOPIC_ARN = os.environ["SNS_TOPIC_ARN"]
STREAMLIT_URL = os.environ.get("STREAMLIT_URL", "")
DEDUP_TTL_SECONDS = 900  # 15 minutes


def _acquire_dedup_lock(table, alarm_name: str, now_epoch: int) -> bool:
    lock_key = f"lock#{alarm_name}"
    try:
        table.put_item(
            Item={
                "session_id": lock_key,
                "ttl": now_epoch + DEDUP_TTL_SECONDS,
            },
            ConditionExpression="attribute_not_exists(session_id) OR #ttl < :now",
            ExpressionAttributeNames={"#ttl": "ttl"},
            ExpressionAttributeValues={":now": now_epoch},
        )
        return True
    except ClientError as exc:
        if exc.response["Error"]["Code"] == "ConditionalCheckFailedException":
            return False
        raise


def lambda_handler(event: dict, context) -> dict:
    detail = event.get("detail", {})
    alarm_name = detail.get("alarmName", "unknown-alarm")
    state = detail.get("state", {})
    reason = state.get("reason", "No reason provided")
    now_epoch = int(time.time())

    table = dynamodb.Table(INCIDENTS_TABLE)
    if not _acquire_dedup_lock(table, alarm_name, now_epoch):
        return {"status": "deduplicated", "alarm_name": alarm_name}

    session_id = f"incident-{alarm_name}-{now_epoch}"
    prompt = (
        f"PROACTIVE ALERT: CloudWatch Alarm '{alarm_name}' entered ALARM state.\n"
        f"Reason: {reason}\n"
        "Investigate infrastructure health (/health), relevant metrics (/metrics), and error logs (/logs) "
        "over the last 30 minutes. Provide a concise Root Cause Analysis (RCA) and recommended next steps."
    )

    completion_chunks = []
    response = bedrock_runtime.invoke_agent(
        agentId=BEDROCK_AGENT_ID,
        agentAliasId=BEDROCK_AGENT_ALIAS_ID,
        sessionId=session_id,
        inputText=prompt,
    )
    for item in response.get("completion", []):
        if "chunk" in item and "bytes" in item["chunk"]:
            completion_chunks.append(item["chunk"]["bytes"].decode("utf-8"))

    rca_summary = "".join(completion_chunks).strip() or "No RCA text returned by agent."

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

    link_line = f"\nOpen in Streamlit: {STREAMLIT_URL}/?session_id={session_id}" if STREAMLIT_URL else ""
    sns.publish(
        TopicArn=SNS_TOPIC_ARN,
        Subject=f"[AIOps RCA] {alarm_name}",
        Message=f"Alarm: {alarm_name}\nSession: {session_id}\n\n{rca_summary}{link_line}",
    )

    return {"status": "investigated", "session_id": session_id}

