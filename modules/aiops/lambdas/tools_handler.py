"""Bedrock Agent Action Group handler for read-only AWS observability."""

import json
import os
import time
from datetime import datetime, timedelta, timezone

import boto3

elbv2 = boto3.client("elbv2")
autoscaling = boto3.client("autoscaling")
rds = boto3.client("rds")
ssm = boto3.client("ssm")
logs = boto3.client("logs")
cw = boto3.client("cloudwatch")

FRONTEND_TG_ARN = os.environ["FRONTEND_TG_ARN"]
BACKEND_TG_ARN = os.environ["BACKEND_TG_ARN"]
FRONTEND_ASG_NAME = os.environ["FRONTEND_ASG_NAME"]
BACKEND_ASG_NAME = os.environ["BACKEND_ASG_NAME"]
RDS_IDENTIFIER = os.environ["RDS_IDENTIFIER"]
PUBLIC_ALB_SUFFIX = os.environ["PUBLIC_ALB_SUFFIX"]
INTERNAL_ALB_SUFFIX = os.environ["INTERNAL_ALB_SUFFIX"]

LOG_GROUPS = {
    "backend": os.environ["BACKEND_LOG_GROUP"],
    "frontend": os.environ["FRONTEND_LOG_GROUP"],
    "rds": os.environ["RDS_ERROR_LOG_GROUP"],
}


def _params_dict(event: dict) -> dict:
    return {p["name"]: p["value"] for p in event.get("parameters", [])}


def _bedrock_response(event: dict, status_code: int, body: dict) -> dict:
    return {
        "messageVersion": "1.0",
        "response": {
            "actionGroup": event["actionGroup"],
            "apiPath": event["apiPath"],
            "httpMethod": event["httpMethod"],
            "httpStatusCode": status_code,
            "responseBody": {
                "application/json": {"body": json.dumps(body, default=str)}
            },
        },
    }


def get_health() -> dict:
    """Collect health from Target Groups, ASGs, RDS, and SSM."""
    fe_targets = elbv2.describe_target_health(TargetGroupArn=FRONTEND_TG_ARN)[
        "TargetHealthDescriptions"
    ]
    be_targets = elbv2.describe_target_health(TargetGroupArn=BACKEND_TG_ARN)[
        "TargetHealthDescriptions"
    ]

    asgs = autoscaling.describe_auto_scaling_groups(
        AutoScalingGroupNames=[FRONTEND_ASG_NAME, BACKEND_ASG_NAME]
    )["AutoScalingGroups"]

    db_info = rds.describe_db_instances(DBInstanceIdentifier=RDS_IDENTIFIER)[
        "DBInstances"
    ][0]

    ssm_instances = ssm.describe_instance_information(MaxResults=20)[
        "InstanceInformationList"
    ]

    return {
        "target_groups": {
            "frontend": [
                {"id": t["Target"]["Id"], "state": t["TargetHealth"]["State"], "reason": t["TargetHealth"].get("Reason")}
                for t in fe_targets
            ],
            "backend": [
                {"id": t["Target"]["Id"], "state": t["TargetHealth"]["State"], "reason": t["TargetHealth"].get("Reason")}
                for t in be_targets
            ],
        },
        "auto_scaling_groups": [
            {
                "name": g["AutoScalingGroupName"],
                "desired": g["DesiredCapacity"],
                "min": g["MinSize"],
                "max": g["MaxSize"],
                "instances": [
                    {"id": i["InstanceId"], "lifecycle": i["LifecycleState"], "health": i["HealthStatus"]}
                    for i in g["Instances"]
                ],
            }
            for g in asgs
        ],
        "rds": {
            "identifier": db_info["DBInstanceIdentifier"],
            "status": db_info["DBInstanceStatus"],
            "multi_az": db_info["MultiAZ"],
            "storage_gb": db_info["AllocatedStorage"],
        },
        "ssm_managed_instances": [
            {
                "instance_id": s["InstanceId"],
                "ping_status": s["PingStatus"],
                "last_ping": s.get("LastPingDateTime"),
            }
            for s in ssm_instances
        ],
    }


def get_logs(tier: str, minutes_ago: int) -> dict:
    """Run a capped, deduplicated CloudWatch Logs Insights query."""
    log_group = LOG_GROUPS.get(tier)
    if not log_group:
        return {"error": f"Unknown tier '{tier}'. Choose from backend, frontend, rds."}

    minutes_ago = max(5, min(minutes_ago, 180))
    end_dt = datetime.now(timezone.utc)
    start_dt = end_dt - timedelta(minutes=minutes_ago)

    query = (
        "fields @timestamp, @message "
        "| filter @message like /(?i)(error|exception|fatal|50[0-9]|timeout|refused)/ "
        "| stats count(*) as occurrences, max(@timestamp) as last_seen by @message "
        "| sort occurrences desc "
        "| limit 25"
    )

    try:
        started = logs.start_query(
            logGroupName=log_group,
            startTime=int(start_dt.timestamp()),
            endTime=int(end_dt.timestamp()),
            queryString=query,
        )
    except logs.exceptions.ResourceNotFoundException:
        return {"log_group": log_group, "results": [], "note": "Log group has no streams yet."}

    query_id = started["queryId"]
    for _ in range(25):
        res = logs.get_query_results(queryId=query_id)
        if res["status"] in ("Complete", "Failed", "Cancelled", "Timeout"):
            rows = [
                {f["field"]: f["value"] for f in row}
                for row in res.get("results", [])
            ]
            return {"log_group": log_group, "status": res["status"], "results": rows}
        time.sleep(1)

    return {"log_group": log_group, "status": "TimedOut", "results": []}


def _fetch_metric(namespace: str, metric_name: str, dimensions: list, minutes_ago: int, stat: str = "Average") -> list:
    end_dt = datetime.now(timezone.utc)
    start_dt = end_dt - timedelta(minutes=minutes_ago)
    resp = cw.get_metric_statistics(
        Namespace=namespace,
        MetricName=metric_name,
        Dimensions=dimensions,
        StartTime=start_dt,
        EndTime=end_dt,
        Period=300,
        Statistics=[stat],
    )
    points = sorted(resp.get("Datapoints", []), key=lambda x: x["Timestamp"])
    return [{"ts": p["Timestamp"], "value": round(p[stat], 3)} for p in points[-12:]]


def get_metrics(tier: str, minutes_ago: int) -> dict:
    """Fetch key CloudWatch metrics for alb, asg, or rds."""
    minutes_ago = max(5, min(minutes_ago, 180))

    if tier == "alb":
        return {
            "public_alb_5xx": _fetch_metric("AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", [{"Name": "LoadBalancer", "Value": PUBLIC_ALB_SUFFIX}], minutes_ago, "Sum"),
            "public_alb_latency_s": _fetch_metric("AWS/ApplicationELB", "TargetResponseTime", [{"Name": "LoadBalancer", "Value": PUBLIC_ALB_SUFFIX}], minutes_ago, "Average"),
            "internal_alb_5xx": _fetch_metric("AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", [{"Name": "LoadBalancer", "Value": INTERNAL_ALB_SUFFIX}], minutes_ago, "Sum"),
            "internal_alb_latency_s": _fetch_metric("AWS/ApplicationELB", "TargetResponseTime", [{"Name": "LoadBalancer", "Value": INTERNAL_ALB_SUFFIX}], minutes_ago, "Average"),
        }
    if tier == "asg":
        return {
            "frontend_cpu_pct": _fetch_metric("AWS/EC2", "CPUUtilization", [{"Name": "AutoScalingGroupName", "Value": FRONTEND_ASG_NAME}], minutes_ago),
            "backend_cpu_pct": _fetch_metric("AWS/EC2", "CPUUtilization", [{"Name": "AutoScalingGroupName", "Value": BACKEND_ASG_NAME}], minutes_ago),
        }
    if tier == "rds":
        dims = [{"Name": "DBInstanceIdentifier", "Value": RDS_IDENTIFIER}]
        return {
            "cpu_pct": _fetch_metric("AWS/RDS", "CPUUtilization", dims, minutes_ago),
            "connections": _fetch_metric("AWS/RDS", "DatabaseConnections", dims, minutes_ago, "Maximum"),
            "freeable_memory_bytes": _fetch_metric("AWS/RDS", "FreeableMemory", dims, minutes_ago, "Minimum"),
            "read_latency_s": _fetch_metric("AWS/RDS", "ReadLatency", dims, minutes_ago),
        }
    return {"error": f"Unknown tier '{tier}'. Choose from alb, asg, rds."}


def lambda_handler(event: dict, context) -> dict:
    # Direct invocation from Bedrock Converse loop (dispatcher / Streamlit)
    if "tool" in event:
        tool = event["tool"]
        tool_input = event.get("input") or {}
        minutes_ago = int(tool_input.get("minutes_ago", 30))
        if tool == "get_health":
            result = get_health()
        elif tool == "get_logs":
            result = get_logs(tool_input.get("tier", "backend"), minutes_ago)
        elif tool == "get_metrics":
            result = get_metrics(tool_input.get("tier", "alb"), minutes_ago)
        else:
            result = {"error": f"Unsupported tool: {tool}"}
        return json.loads(json.dumps(result, default=str))

    # Legacy Bedrock Agent Action Group invocation format
    api_path = event.get("apiPath", "")
    params = _params_dict(event)
    minutes_ago = int(params.get("minutes_ago", 30))

    if api_path == "/health":
        return _bedrock_response(event, 200, get_health())
    if api_path == "/logs":
        return _bedrock_response(event, 200, get_logs(params.get("tier", "backend"), minutes_ago))
    if api_path == "/metrics":
        return _bedrock_response(event, 200, get_metrics(params.get("tier", "alb"), minutes_ago))

    return _bedrock_response(event, 404, {"error": f"Unsupported path: {api_path}"})

