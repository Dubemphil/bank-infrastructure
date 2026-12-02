import json
import os
import uuid
from datetime import datetime, timezone

import boto3
import streamlit as st

st.set_page_config(page_title="Bank App AIOps Assistant", page_icon="🛡️", layout="wide")

AWS_REGION = os.getenv("AWS_REGION", "eu-north-1")
BEDROCK_MODEL_ID = os.getenv("BEDROCK_MODEL_ID", "qwen.qwen3-coder-480b-a35b-v1:0")
TOOLS_LAMBDA_NAME = os.getenv("TOOLS_LAMBDA_NAME", "bank-app-prod-aiops-tools")
INCIDENTS_TABLE = os.getenv("INCIDENTS_TABLE", "bank-app-prod-aiops-incidents")

SYSTEM_PROMPT = (
    "You are an AWS AIOps SRE Assistant for an Online Banking System running on EC2 Auto Scaling Groups "
    "(frontend Nginx + backend Spring Boot), Public and Internal ALBs, and RDS MySQL. "
    "Use get_health, get_metrics, and get_logs to investigate live AWS telemetry before answering."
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


@st.cache_resource
def get_clients():
    return (
        boto3.client("bedrock-runtime", region_name=AWS_REGION),
        boto3.client("lambda", region_name=AWS_REGION),
        boto3.resource("dynamodb", region_name=AWS_REGION),
    )


def load_recent_incidents(dynamodb_res) -> list[dict]:
    if not INCIDENTS_TABLE:
        return []
    try:
        table = dynamodb_res.Table(INCIDENTS_TABLE)
        items = table.scan(Limit=50).get("Items", [])
        incidents = [i for i in items if not str(i.get("session_id", "")).startswith("lock#")]
        return sorted(incidents, key=lambda x: int(x.get("created_at", 0)), reverse=True)
    except Exception:
        return []


def run_converse_turn(bedrock_client, lambda_client, history: list[dict], status_box, max_steps: int = 6) -> str:
    converse_messages = [
        {"role": m["role"], "content": [{"text": m["content"]}]} for m in history
    ]

    for _ in range(max_steps):
        resp = bedrock_client.converse(
            modelId=BEDROCK_MODEL_ID,
            system=[{"text": SYSTEM_PROMPT}],
            messages=converse_messages,
            toolConfig=TOOL_CONFIG,
        )
        output_msg = resp["output"]["message"]
        converse_messages.append(output_msg)

        if resp["stopReason"] != "tool_use":
            texts = [c["text"] for c in output_msg.get("content", []) if "text" in c]
            return "\n".join(texts).strip() or "No response returned."

        tool_results = []
        for block in output_msg.get("content", []):
            if "toolUse" in block:
                tu = block["toolUse"]
                status_box.write(f"Calling `{tu['name']}` ({json.dumps(tu.get('input', {}))})...")
                inv = lambda_client.invoke(
                    FunctionName=TOOLS_LAMBDA_NAME,
                    InvocationType="RequestResponse",
                    Payload=json.dumps({"tool": tu["name"], "input": tu.get("input", {})}).encode("utf-8"),
                )
                result = json.loads(inv["Payload"].read().decode("utf-8"))
                tool_results.append(
                    {"toolResult": {"toolUseId": tu["toolUseId"], "content": [{"json": result}]}}
                )
        converse_messages.append({"role": "user", "content": tool_results})

    return "Investigation reached max tool iterations."


bedrock_client, lambda_client, dynamodb_res = get_clients()

query_session = st.query_params.get("session_id")
if "session_id" not in st.session_state:
    st.session_state.session_id = query_session or f"manual-{uuid.uuid4().hex[:12]}"
if "messages" not in st.session_state:
    st.session_state.messages = []

with st.sidebar:
    st.title("🛡️ Bank App AIOps")
    st.caption(f"Region: `{AWS_REGION}`")
    st.caption(f"Model: `{BEDROCK_MODEL_ID}`")

    if st.button("New Investigation Session", use_container_width=True):
        st.session_state.session_id = f"manual-{uuid.uuid4().hex[:12]}"
        st.session_state.messages = []
        st.rerun()

    st.divider()
    st.subheader("Proactive Incidents")
    incidents = load_recent_incidents(dynamodb_res)
    if not incidents:
        st.info("No proactive incidents recorded yet.")
    for inc in incidents:
        ts = datetime.fromtimestamp(int(inc.get("created_at", 0)), tz=timezone.utc).strftime("%m-%d %H:%M UTC")
        label = f"{inc.get('alarm_name', 'Alarm')} ({ts})"
        if st.button(label, key=inc["session_id"], use_container_width=True):
            st.session_state.session_id = inc["session_id"]
            st.session_state.messages = [
                {"role": "user", "content": inc.get("prompt", "")},
                {"role": "assistant", "content": inc.get("rca_summary", "")},
            ]
            st.rerun()

if query_session and not st.session_state.messages:
    for inc in incidents:
        if inc["session_id"] == query_session:
            st.session_state.messages = [
                {"role": "user", "content": inc.get("prompt", "")},
                {"role": "assistant", "content": inc.get("rca_summary", "")},
            ]
            break

st.header("On-Call SRE Assistant")
st.caption(f"Session ID: `{st.session_state.session_id}`")

for msg in st.session_state.messages:
    with st.chat_message(msg["role"]):
        st.markdown(msg["content"])

if prompt := st.chat_input("Ask about ALB 5XXs, backend errors, ASG health, or RDS MySQL..."):
    st.session_state.messages.append({"role": "user", "content": prompt})
    with st.chat_message("user"):
        st.markdown(prompt)

    with st.chat_message("assistant"):
        with st.status("Investigating AWS telemetry...", expanded=True) as status_box:
            answer = run_converse_turn(bedrock_client, lambda_client, st.session_state.messages, status_box)
            status_box.update(label="Investigation complete", state="complete", expanded=False)
        st.markdown(answer)

    st.session_state.messages.append({"role": "assistant", "content": answer})
