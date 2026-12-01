import os
import uuid
from datetime import datetime, timezone

import boto3
import streamlit as st

st.set_page_config(page_title="Bank App AIOps Assistant", page_icon="🛡️", layout="wide")

AWS_REGION = os.getenv("AWS_REGION", "eu-north-1")
AGENT_ID = os.getenv("BEDROCK_AGENT_ID", "")
AGENT_ALIAS_ID = os.getenv("BEDROCK_AGENT_ALIAS_ID", "")
INCIDENTS_TABLE = os.getenv("INCIDENTS_TABLE", "bank-app-prod-aiops-incidents")


@st.cache_resource
def get_clients():
    return (
        boto3.client("bedrock-agent-runtime", region_name=AWS_REGION),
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


def invoke_aiops_agent(bedrock_client, session_id: str, prompt: str, status_box) -> str:
    response = bedrock_client.invoke_agent(
        agentId=AGENT_ID,
        agentAliasId=AGENT_ALIAS_ID,
        sessionId=session_id,
        inputText=prompt,
        enableTrace=True,
    )

    chunks = []
    for event in response.get("completion", []):
        if "trace" in event:
            orch = event["trace"].get("trace", {}).get("orchestrationTrace", {})
            inv = orch.get("invocationInput", {}).get("actionGroupInvocationInput", {})
            if inv:
                api_path = inv.get("apiPath", "tool")
                status_box.write(f"Calling `{api_path}`...")
        elif "chunk" in event and "bytes" in event["chunk"]:
            chunks.append(event["chunk"]["bytes"].decode("utf-8"))

    return "".join(chunks).strip() or "No response returned."


bedrock_client, dynamodb_res = get_clients()

# Support deep-linking from Slack/SNS: ?session_id=incident-...
query_session = st.query_params.get("session_id")
if "session_id" not in st.session_state:
    st.session_state.session_id = query_session or f"manual-{uuid.uuid4().hex[:12]}"
if "messages" not in st.session_state:
    st.session_state.messages = []

with st.sidebar:
    st.title("🛡️ Bank App AIOps")
    st.caption(f"Region: `{AWS_REGION}`")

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

# Hydrate from DynamoDB if opened via deep link on first load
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

if not AGENT_ID or not AGENT_ALIAS_ID:
    st.warning("Set `BEDROCK_AGENT_ID` and `BEDROCK_AGENT_ALIAS_ID` environment variables (from Terraform outputs).")

for msg in st.session_state.messages:
    with st.chat_message(msg["role"]):
        st.markdown(msg["content"])

if prompt := st.chat_input("Ask about ALB 5XXs, backend errors, ASG health, or RDS MySQL..."):
    st.session_state.messages.append({"role": "user", "content": prompt})
    with st.chat_message("user"):
        st.markdown(prompt)

    with st.chat_message("assistant"):
        with st.status("Investigating AWS telemetry...", expanded=True) as status_box:
            answer = invoke_aiops_agent(bedrock_client, st.session_state.session_id, prompt, status_box)
            status_box.update(label="Investigation complete", state="complete", expanded=False)
        st.markdown(answer)

    st.session_state.messages.append({"role": "assistant", "content": answer})

