# 🏦 Online Banking Platform & Autonomous Bedrock AIOps
## Cloud Architecture Decisions & Production-Grade AWS EC2 ASG / DevOps / AIOps Implementation

[![AWS EC2 ASG](https://img.shields.io/badge/AWS-EC2%20ASG%20%7C%20ALB%20%7C%20RDS%20MySQL-FF9900?logo=amazon-aws&logoColor=white)](https://aws.amazon.com/ec2/autoscaling/)
[![IaC Terraform](https://img.shields.io/badge/IaC-Terraform%201.17.2%20%7C%20HCP%20Cloud-7B42BC?logo=terraform&logoColor=white)](https://www.terraform.io/)
[![Zero-Trust OIDC](https://img.shields.io/badge/Security-GitHub%20OIDC%20(Two--Role)-2EA44F?logo=github&logoColor=white)](https://github.com/Dubemphil/bank-infrastructure)
[![Amazon Bedrock](https://img.shields.io/badge/AIOps-Bedrock%20Converse%20%7C%20Qwen3--Coder--480B-232F3E?logo=amazon-aws&logoColor=white)](https://aws.amazon.com/bedrock/)
[![SSM & DLM](https://img.shields.io/badge/Ops-SSM%20Auto--Patching%20%26%20DLM%20Snapshots-0073BB?logo=amazon-aws&logoColor=white)](https://aws.amazon.com/systems-manager/)
[![Route 53 & Cognito](https://img.shields.io/badge/DNS%20%26%20Auth-Route%2053%20%2B%20ACM%20%2B%20Cognito-DD344C?logo=amazon-aws&logoColor=white)](https://aws.amazon.com/cognito/)

> **Production-grade 3-Tier Online Banking Infrastructure and Autonomous AIOps Incident Response Platform on AWS (`eu-north-1`).** Built with modular Terraform (`v1.17.2` + HCP Terraform), strict private-subnet tier isolation, automated OS patching & EBS snapshots, keyless two-role GitHub OIDC pipelines, and an Amazon Bedrock (`qwen.qwen3-coder-480b-a35b-v1:0`) SRE assistant with proactive CloudWatch-to-Slack Root-Cause Analysis.

---

## 🌐 Live Production Endpoints & Platform Directory

All public interfaces are served over **HTTPS (TLS 1.2/1.3 via AWS ACM)** behind a **single shared internet-facing Application Load Balancer** with **Route 53 Alias DNS**:

| Platform Component | Live Endpoint / Channel | Purpose | Access / Auth |
| :--- | :--- | :--- | :--- |
| **Online Banking Web App** | [https://devopsstandard.name.ng](https://devopsstandard.name.ng) | React 18 SPA served by Frontend ASG (Nginx) | Public Web Access |
| **Bank App AIOps UI** | [https://aiops.devopsstandard.name.ng](https://aiops.devopsstandard.name.ng) | Streamlit SRE Assistant + Proactive Incident Browser | **Amazon Cognito** (Invite-Only) |
| **Spring Boot REST API** | Internal ALB (`/api/*` via Frontend Nginx) | Java 17 / Spring Boot 3 Banking API + `/actuator/health` | Private Subnets Only |
| **Proactive AIOps ChatOps** | Slack Channel + Amazon SNS | Automated CloudWatch RCA Alerts & Deep Links | Incoming Webhook (Secrets Manager) |

---

## 🔗 Decoupled Multi-Repository Ecosystem

This online banking platform is architected across three decoupled, independently maintained repositories to adhere strictly to separation of concerns and blast-radius isolation:

| Component | Repository Link | Tech Stack | Responsibility | Deployment Model |
| :--- | :--- | :--- | :--- | :--- |
| **Infrastructure as Code & AIOps** | [`bank-infrastructure`](https://github.com/Dubemphil/bank-infrastructure) | Terraform 1.17.2, HCP Terraform, AWS Lambda (Python 3.12), Amazon Bedrock (`Qwen3-Coder-480B`), Streamlit | Provisions VPC, Public/Internal ALBs, EC2 ASGs, RDS MySQL, Route 53/ACM, Cognito, SSM Patching, DLM Snapshots & Bedrock AIOps | Keyless Two-Role GitHub OIDC (`plan` on PR / `apply` on `main`) + `aiops-ui` S3 ASG Refresh |
| **Backend API Microservice** | [`bank-backend`](https://github.com/Dubemphil/bank-backend) | Java 17, Spring Boot 3.1.2, Spring Security/JWT, Actuator, Maven | RESTful banking APIs, account/transaction processing, PDF statements & `/actuator/health` | Maven JAR build ➔ S3 artifact ➔ Backend ASG rolling `InstanceRefresh` via OIDC |
| **Frontend Web Portal** | [`bank-frontend`](https://github.com/Dubemphil/bank-frontend) | React 18, Axios, React Router, Node.js 20, Nginx | Customer/admin/bank-manager SPA portal with `/api/*` reverse-proxied to Internal ALB | Production React bundle (`CI=false npm run build`) ➔ S3 ➔ Frontend ASG rolling `InstanceRefresh` via OIDC |

---

# Phase 1: Cloud Architecture Decisions (ADR) & Executive Strategy

```text
                                EXECUTIVE MANDATE & DRIVERS
       ┌────────────────────────────────────────────────────────────────────────┐
       │  • Problem: Hardcoded DB/API URLs, unpatched VMs, no automated EBS     │
       │    backups, and manual log-hunting across EC2/ALB/RDS during outages   │
       │  • Security Risk: Direct internet exposure to backend APIs & static    │
       │    AWS/DB credentials stored in repositories or Terraform state        │
       │  • Target: Strict 3-Tier Private Isolation, Auto-Patching & Snapshots, │
       │    Keyless Two-Role OIDC CI/CD, and Proactive Bedrock AIOps to Slack   │
       └───────────────────────────────────┬────────────────────────────────────┘
                                           │
                                           ▼
                            ARCHITECTURAL MODERNIZATION
       ┌───────────────────────────────────┴────────────────────────────────────┐
       │                                                                        │
       ▼                                                                        ▼
[ 3-Tier EC2 ASGs + Strict SGs ]                                  [ Bedrock Converse AIOps + Ops ]
Public ALB -> Frontend ASG (Nginx)                                Qwen3-Coder-480B Tool Use,
-> Internal ALB -> Backend ASG                                    EventBridge -> DynamoDB -> Slack,
-> Private RDS MySQL (Secrets Mgr)                                SSM Patch Manager & DLM Backups
```

### 1. Business Scenario & Architectural Goals

**The Scenario:**  
The Online Banking System consists of a **React 18 frontend** and a **Java 17 / Spring Boot 3.1.2 backend** backed by **MySQL 8.0**. Originally, the codebase contained hardcoded database IPs/passwords, hardcoded API domains, and unused container/deployment placeholders without repeatable cloud infrastructure, automated patching, or observability.

**Core Engineering Mandates:**
1. **Strict 3-Tier Network Isolation:** Only the Public ALB faces the internet. Frontend EC2s sit in private subnets, the Backend API sits behind an Internal ALB accessible *only* from the Frontend tier, and RDS MySQL sits in isolated DB subnets accessible *only* from the Backend tier.
2. **Zero-Touch Operations:** Instances must patch themselves on a schedule (AWS Systems Manager Patch Manager) and take daily EBS snapshots automatically (Amazon Data Lifecycle Manager).
3. **Zero Static Credentials:** No AWS keys in GitHub Actions (keyless OIDC with separate `plan` and `deploy` roles), no DB passwords in Terraform state (`manage_master_user_password = true`), and no Slack webhook URLs in code (AWS Secrets Manager).
4. **Reactive & Proactive AIOps:** On-call engineers can interrogate live AWS telemetry via a Cognito-protected Streamlit UI, while CloudWatch Alarms automatically trigger Bedrock RCA investigations pushed to Slack and DynamoDB.

---

### 2. Architecture Decision Records (ADRs)

#### ADR-001: Compute — EC2 Auto Scaling Groups (AL2023) + Rolling Instance Refresh
* **Decision:** Run Frontend (Nginx), Backend (Spring Boot `systemd`), and AIOps UI (Streamlit `systemd`) on **Amazon Linux 2023 EC2 Auto Scaling Groups** in private subnets (`eu-north-1`), pulling versioned artifacts from S3.
* **Rationale:**
  * Delivers Multi-AZ high availability and automated self-healing via ELB health checks (`/` for Frontend, `/actuator/health` for Backend, `/_stcore/health` for Streamlit).
  * Enforces **IMDSv2 (`http_tokens = "required"`)**, **gp3 EBS encryption**, and **zero SSH/bastion exposure** (management via AWS Systems Manager Session Manager).

#### ADR-002: Network & Ingress — Public ALB + Internal ALB Reverse-Proxy Pattern
* **Decision:** Route `https://devopsstandard.name.ng` through a **Public ALB** to the Frontend ASG (Nginx `:80`), which reverse-proxies `/api/*` to an **Internal ALB** in front of the Backend ASG (`:8080`).
* **Rationale:**
  * Enforces *"backend only accessed by frontend, RDS only accessed by backend"* at the Security Group layer using separate `aws_vpc_security_group_{ingress,egress}_rule` resources.
  * Eliminates browser CORS complexity by serving both SPA assets and `/api/*` from the same `https://devopsstandard.name.ng` origin.

#### ADR-003: Security & State — Two-Role Keyless GitHub OIDC + HCP Terraform + Secrets Manager
* **Decision:** Separate one-time `terraform/bootstrap/` (S3 artifacts bucket + OIDC roles) from `terraform/` (HCP Terraform workspace `Solace_Cloud_Solution / bank-infrastructure`).
* **Rationale:**
  * **Least-Privilege CI/CD:** Pull requests assume `bank-app-github-infra-plan` (`ReadOnlyAccess`, `sub: ...:pull_request`), while merges to `main` assume `bank-app-github-infra-deploy`.
  * **Zero Secret Exposure:** RDS credentials are generated and rotated in **AWS Secrets Manager** (`manage_master_user_password = true`) and fetched by Backend EC2s at boot; the Slack webhook URL is stored out-of-band in `bank-app-prod-slack-webhook`.

#### ADR-004: Automated Patching & Backups — SSM Patch Manager + Amazon DLM
* **Decision:** Tag all EC2 instances and EBS volumes with `PatchGroup = bank-app-prod` and `Backup = true`.
* **Rationale:**
  * **SSM Patch Manager** runs `AWS-RunPatchBaseline` every Sunday at `03:00 UTC` with a 3-day auto-approval baseline for Amazon Linux 2023 Security and Bugfix patches.
  * **Amazon DLM** takes daily EBS snapshots at `02:00 UTC` with a 7-day retention policy.

#### ADR-005: Agentic AIOps — Amazon Bedrock `Converse` API + Tool Use (`qwen.qwen3-coder-480b-a35b-v1:0`)
* **Decision:** Implement the AIOps agent loop using **`bedrock-runtime.converse()` with `toolConfig`** invoking `bank-app-prod-aiops-tools` Lambda (`get_health`, `get_logs`, `get_metrics`), rather than classic `aws_bedrockagent_agent`.
* **Rationale:**
  * AWS placed classic **Bedrock Agents** into Maintenance Mode (`403 AccessDeniedException` for new accounts without prior usage).
  * Bedrock `Converse` Tool Use works in every AWS account, supports **`qwen.qwen3-coder-480b-a35b-v1:0`** natively in `eu-north-1`, caps CloudWatch Logs Insights output to top 25 deduplicated error patterns, and prevents alert storms via a **15-minute DynamoDB TTL deduplication lock**.

#### ADR-006: AIOps UI Hosting — Cognito-Protected Subdomain (`aiops.devopsstandard.name.ng`)
* **Decision:** Host the Streamlit UI on a private EC2 ASG behind the existing Public ALB using an **`authenticate-cognito`** listener rule (`priority = 10`) and sticky Target Group (`:8501`).
* **Rationale:**
  * Prevents unauthenticated public access to infrastructure telemetry and Bedrock token usage without writing custom auth logic in Streamlit.
  * Reuses the existing Public ALB and ACM wildcard/SAN certificate with zero additional load balancer cost.

---

# Phase 2: Technical Architecture & DevOps Implementation

### 1. End-to-End Platform Topology

```mermaid
flowchart TD
    User["Bank Customers"] -->|HTTPS 443| R53["Route 53 + ACM TLS"]
    SRE["On-Call Engineers"] -->|HTTPS 443| R53
    R53 -->|devopsstandard.name.ng| PubALB["Public ALB"]
    R53 -->|aiops.devopsstandard.name.ng| PubALB

    subgraph VPC["VPC 10.20.0.0/16 (eu-north-1)"]
        PubALB -->|/*| FE["Frontend ASG (Nginx :80)"]
        PubALB -->|Cognito Auth -> :8501| AIOpsUI["AIOps Streamlit ASG"]
        FE -->|/api/*| IntALB["Internal ALB (:80)"]
        IntALB -->|:8080| BE["Backend ASG (Spring Boot)"]
        BE -->|:3306| RDS[("RDS MySQL 8.0")]

        AIOpsUI -->|Converse Tool Use| Bedrock["Amazon Bedrock (Qwen3-Coder-480B)"]
        AIOpsUI -->|Invoke| ToolsLambda["aiops-tools Lambda"]
        CW["CloudWatch Logs & Alarms"] -->|State Change: ALARM| EB["EventBridge"]
        EB -->|Async| Disp["aiops-dispatcher Lambda"]
        Disp -->|Converse + Tools| Bedrock
        Disp -->|Invoke| ToolsLambda
        ToolsLambda -->|Describe / Query| FE & BE & RDS & CW
        Disp -->|15m Lock & RCA| DDB[("DynamoDB Incidents")]
        AIOpsUI -->|Hydrate Session| DDB
    end

    Disp -->|RCA + Deep Link| Slack["Slack Channel & SNS"]
```

### 2. Directory Structure

```text
terraform/
├── .github/workflows/
│   └── terraform.yml                # Two-role OIDC: PR Plan, Main Apply + aiops-ui S3 deploy
├── bootstrap/                       # One-time S3 artifacts bucket + GitHub OIDC roles
│   ├── main.tf
│   ├── variables.tf
│   ├── outputs.tf
│   └── versions.tf
├── modules/
│   ├── networking/                  # VPC, 2-AZ public/private_app/private_db subnets, NAT, 3-tier SGs
│   ├── alb/                         # Route 53, ACM TLS, Public ALB, Internal ALB, 3 Target Groups
│   ├── database/                    # Private RDS MySQL 8.0 + Secrets Manager + error/slowquery logs
│   ├── compute/                     # IAM/SSM/CWAgent profile, Launch Templates, Frontend & Backend ASGs
│   ├── operations/                  # SSM Patch Manager (Baseline + Window) & Amazon DLM Snapshots
│   └── aiops/                       # CloudWatch Alarms, DynamoDB, Cognito, Tools & Dispatcher Lambdas
│       ├── lambdas/
│       │   ├── tools_handler.py     # get_health, get_logs (Logs Insights), get_metrics
│       │   └── dispatcher.py        # EventBridge -> 15m Dedup -> Converse RCA -> DynamoDB/SNS/Slack
│       └── scripts/
│           └── aiops_ui_user_data.sh.tftpl
├── aiops-ui/                        # Cognito-protected Streamlit SRE Assistant
│   ├── app.py
│   ├── requirements.txt
│   └── README.md
├── image/                           # Verified AWS & AIOps deployment screenshots
├── main.tf
├── variables.tf
├── outputs.tf
└── versions.tf                      # Terraform 1.17.2 + HCP Terraform (Solace_Cloud_Solution)
```

---

### 3. CI/CD Automation Across All 3 Repositories

| Repository | Workflow | Trigger | Pipeline Actions |
| :--- | :--- | :--- | :--- |
| **`bank-infrastructure`** | `terraform.yml` | `pull_request` (`main`) | Assumes `bank-app-github-infra-plan` via OIDC → `fmt -check` → `init` → `validate` → `plan` |
| **`bank-infrastructure`** | `terraform.yml` | `push` (`main`) | Assumes `bank-app-github-infra-deploy` via OIDC → `apply` (HCP Terraform) → uploads `aiops-ui.tar.gz` to S3 & refreshes `aiops-ui-asg` |
| **`bank-backend`** | `deploy.yml` | `push` (`master`) | Builds Spring Boot JAR (`mvn clean package -DskipTests`) → uploads to S3 via OIDC → triggers rolling `backend-asg` Instance Refresh |
| **`bank-frontend`** | `deploy.yml` | `push` (`master`) | Builds React bundle (`npm install && CI=false npm run build`) → uploads `frontend.tar.gz` to S3 via OIDC → triggers rolling `frontend-asg` Instance Refresh |

---

### 4. Live Platform Showcase & Operational Verification

#### 🏦 Online Banking Web App (`https://devopsstandard.name.ng`)
React 18 banking portal served over HTTPS via Public ALB → Frontend ASG (Nginx) → Internal ALB → Backend ASG → RDS MySQL:

![Online Banking Frontend](image/Frontend.png)

---

#### 🎯 Target Groups & EC2 Auto Scaling Instances
Healthy Frontend (`:80`), Backend (`:8080`, `/actuator/health`), and AIOps (`:8501`, `/_stcore/health`) Target Groups backed by private-subnet EC2 instances with SSM & DLM tags:

![ALB Target Groups](image/target-groups.png)

![EC2 Instances](image/Instances.png)

---

#### 📈 CloudWatch Alarms (Proactive Triggers)
Automated alarms monitoring Public ALB `5XX` spikes, Backend ASG CPU, and RDS MySQL CPU, wired to EventBridge:

![CloudWatch Alarms](image/cloudwatch%20alarms.png)

---

#### 🤖 Cognito-Protected AIOps Assistant (`https://aiops.devopsstandard.name.ng`)
On-call SRE conversational troubleshooting powered by Amazon Bedrock `Converse` (`qwen.qwen3-coder-480b-a35b-v1:0`) calling `get_health`, `get_logs`, and `get_metrics`:

![AIOps Reactive UI](image/AIops.png)

Proactive incident pre-investigated automatically by `dispatcher.py` and hydrated from DynamoDB into the **Proactive Incidents** sidebar:

![Proactive AIOps Incident](image/Proactive+AIops.png)

---

#### 💬 Slack Proactive RCA Notifications
Automated Slack alert delivering the Bedrock Root-Cause Analysis summary and a direct deep link to the incident session in `aiops.devopsstandard.name.ng`:

![Slack Proactive Alert](image/slack-test-alert.png)

---

### 5. Bootstrap & Deployment Quickstart

1. **One-Time Local Bootstrap** (creates S3 artifacts bucket and GitHub OIDC `plan`/`deploy`/`app` IAM roles):
   ```powershell
   cd terraform\bootstrap
   terraform init
   terraform apply -var="create_oidc_provider=false"
   ```
2. **Configure GitHub & HCP Terraform:**
   - In HCP Terraform (`Solace_Cloud_Solution` → `bank-infrastructure` → **Settings → General**), set **Execution Mode** to **Local**.
   - Add `AWS_PLAN_ROLE_ARN`, `AWS_DEPLOY_ROLE_ARN`, `TF_API_TOKEN`, and `ARTIFACTS_BUCKET_NAME` to `Dubemphil/bank-infrastructure`.
   - Add `AWS_ROLE_ARN` (`bank-app-github-app-deploy`) and `ARTIFACTS_BUCKET_NAME` to `Dubemphil/bank-backend` and `Dubemphil/bank-frontend`.
3. **Enable Bedrock Model & Secrets:**
   - Enable `qwen.qwen3-coder-480b-a35b-v1:0` in **Amazon Bedrock (`eu-north-1`) → Model access**.
   - Create an SRE user in **Cognito → `bank-app-prod-aiops-users`** for `https://aiops.devopsstandard.name.ng`.
   - Store your Slack Incoming Webhook URL in **AWS Secrets Manager → `bank-app-prod-slack-webhook`**.
4. **Deploy & Test Proactive Slack RCA:**
   ```powershell
   aws cloudwatch set-alarm-state --region eu-north-1 --alarm-name bank-app-prod-public-alb-high-5xx --state-value ALARM --state-reason "Testing Slack AIOps RCA"
   ```

