# Bank App AIOps UI (Streamlit + Amazon Bedrock Converse Tool Use)

Internal on-call SRE interface for querying the Amazon Bedrock `Converse` API (`qwen.qwen3-coder-480b-a35b-v1:0`) with live AWS Lambda observability tools and viewing proactive CloudWatch-triggered RCA reports stored in DynamoDB.

## Run Locally (with AWS SSO / IAM credentials)

```bash
cd terraform/aiops-ui
pip install -r requirements.txt

export AWS_REGION=eu-north-1
export BEDROCK_MODEL_ID=qwen.qwen3-coder-480b-a35b-v1:0
export TOOLS_LAMBDA_NAME=<from terraform output aiops_tools_lambda_name>
export INCIDENTS_TABLE=<from terraform output aiops_incidents_table_name>

streamlit run app.py
```
