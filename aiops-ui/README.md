# Bank App AIOps UI (Streamlit + Amazon Bedrock Agent)

Internal on-call SRE interface for querying the Amazon Bedrock AIOps Agent and viewing proactive CloudWatch-triggered RCA reports stored in DynamoDB.

## Run Locally (with AWS SSO / IAM credentials)

```bash
cd aiops-ui
pip install -r requirements.txt

export AWS_REGION=eu-north-1
export BEDROCK_AGENT_ID=<from terraform output aiops_bedrock_agent_id>
export BEDROCK_AGENT_ALIAS_ID=<from terraform output aiops_bedrock_agent_alias_id>
export INCIDENTS_TABLE=<from terraform output aiops_incidents_table_name>

streamlit run app.py
```

