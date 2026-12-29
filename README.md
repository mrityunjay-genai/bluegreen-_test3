# Blue-Green Deployment on AWS ECS Fargate

A tiny FastAPI web app that deploys itself to AWS with **zero downtime** and
**rolls back automatically** if the new version is broken.

Everything runs through one script. No manual Terraform, Docker, or AWS CLI
commands required.

---

## Quick Start

**Prerequisites:** AWS CLI, Terraform, Docker, Git, GitHub CLI, Python 3.12+

```bash
# 1. Configure AWS
aws configure --profile bluegreen
export AWS_PROFILE=bluegreen

# 2. Log in to GitHub
gh auth login

# 3. Edit the one config file
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
# Edit terraform/terraform.tfvars — set github_repo at minimum

# 4. Deploy everything
./deploy.sh apply --skip-tests

# 5. When done, delete everything
./deploy.sh destroy
```

That's it. The script handles ECR bootstrap, Docker build/push, Terraform,
CodeDeploy, health checks, and prints all URLs when done.

---

## Commands

```bash
./deploy.sh apply                # Full deployment (tests + terraform + docker + ECS + CodeDeploy)
./deploy.sh apply --skip-tests   # Deploy without running pytest
./deploy.sh destroy              # Delete all AWS resources (prompts for confirmation)
./deploy.sh plan                 # Show what terraform would change
./deploy.sh validate             # Check tools, config, AWS credentials
./deploy.sh init                 # Initialize terraform only
./deploy.sh outputs              # Show terraform outputs (URLs, ARNs)
./deploy.sh status               # Show ECS service status
./deploy.sh logs                 # Tail CloudWatch logs
./deploy.sh smoke                # Run smoke tests against live endpoints
./deploy.sh github-env           # Output KEY=VALUE pairs for GitHub Actions
./deploy.sh --help               # Show all commands
```

---

## The Deployment Pipeline (13 Steps)

When you run `./deploy.sh apply`, the script executes:

| Step | What it does |
|------|-------------|
| 0 | Validate tools, Docker, AWS credentials, GitHub login |
| 1 | Run pytest (skippable with `--skip-tests`) |
| 2 | `terraform init` |
| 3 | Create ECR repository (`terraform apply -target`) |
| 4 | Verify ECR exists |
| 5 | Docker login to ECR |
| 6 | Docker build (linux/amd64) |
| 7 | Docker push to ECR |
| 8 | `terraform apply` (all remaining infrastructure) |
| 9 | Trigger CodeDeploy deployment (blue-green swap) |
| 10 | Retrieve terraform outputs |
| 11 | Wait for ECS service to stabilize |
| 12 | Smoke tests (/health, /metrics, /api/info) |
| 13 | Print summary with all URLs |

The pipeline is **idempotent** — running it again on existing infrastructure
makes zero changes.

---

## Blue-Green Swap

```
                    Application Load Balancer
                    ┌──────────────────────────┐
   real users ────► │ :80   production listener │──► BLUE  target group  (live)
                    │                          │
   you, testing ──► │ :9000 test listener       │──► GREEN target group  (new)
                    └──────────────────────────┘
                              CodeDeploy swaps these two
```

To swap colors, change `app_color` in `terraform/terraform.tfvars` and redeploy:

```bash
# In terraform/terraform.tfvars, change: app_color = "green"
./deploy.sh apply --skip-tests
```

The script creates a new ECS task definition with `APP_COLOR=green`, then
triggers a CodeDeploy deployment that shifts traffic from blue to green.
If the new version fails health checks, CodeDeploy automatically rolls back.

---

## Configuration

The only file you edit is `terraform/terraform.tfvars`:

```hcl
# Required
github_repo = "your-username/your-repo"

# Optional
aws_region    = "us-east-2"      # default
project_name  = "bluegreen2"     # default: derived from github_repo
desired_count = 2                # default: 2 ECS tasks
app_color     = "blue"           # "blue" or "green"
```

---

## What Gets Created

| Resource | Purpose |
|----------|---------|
| VPC + 2 public subnets | Private network |
| Internet gateway + routes | Traffic in/out |
| Application Load Balancer | Single public entry point |
| Listeners (:80, :9000) | Production and test traffic |
| Blue + Green target groups | The two swappable groups |
| ECR repository | Docker image storage |
| ECS Fargate cluster + service | Runs containers, no servers |
| ECS task definition | Container config (image, CPU, memory, env vars) |
| CodeDeploy app + deployment group | Blue-green deployment engine |
| IAM roles (ECS, CodeDeploy, GitHub OIDC) | Least-privilege access |
| CloudWatch log group + dashboard | Logs and monitoring |
| SNS topic + 5 CloudWatch alarms | Alerting |

Total: ~27 resources. Cost: ~$0.05/hour (~$35/month), mostly ALB + Fargate.

**Delete everything when done:**

```bash
./deploy.sh destroy
```

---

## App Endpoints

| Endpoint | Purpose |
|----------|---------|
| `/` | Web page showing blue or green |
| `/health` | ALB and CodeDeploy health check |
| `/api/info` | JSON: version, color, hostname |
| `/metrics` | Prometheus metrics |
| `/api/slow` | Demo: ~1s response for latency testing |
| `/api/error` | Demo: 500 error for alert testing |

---

## Run Locally

```bash
pip install -r requirements-dev.txt
pytest -v                                        # run tests
uvicorn app.main:app --reload --port 8000        # http://localhost:8000
```

Or with Docker:

```bash
docker compose up --build                        # http://localhost:8000
```

---

## Project Layout

```
bluegreen_test2/
├── app/
│   ├── main.py                   FastAPI endpoints
│   ├── observability.py          Structured logging + Prometheus metrics
│   ├── templates/index.html      Blue/green demo page
│   └── static/style.css
├── tests/                        pytest suite
├── terraform/
│   ├── main.tf                   8 modules (vpc, security, iam, ecr, alb, ecs, codedeploy, monitoring)
│   ├── variables.tf              Input variables
│   ├── outputs.tf                URLs and ARNs
│   ├── terraform.tfvars          Your configuration (not committed)
│   ├── terraform.tfvars.example  Template
│   └── modules/                  Terraform modules
├── deploy.sh                     Single entry point for all operations
├── Dockerfile
├── docker-compose.yml
├── FLOW.md                       End-to-end deployment story
├── MONITORING.md                 Observability lesson
└── debug4/version-3-debug/       Engineering history (changelog, decisions, validations)
```

---

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| `VpcLimitExceeded` | Delete unused VPCs or use another region |
| Tasks start then die | Check `./deploy.sh logs` — usually wrong platform (need `linux/amd64`) |
| Targets never healthy | `/health` not returning 200 — check container logs |
| CodeDeploy deployment fails | Check AWS Console → CodeDeploy → Deployments for error details |
| `terraform apply` fails on ECS service | Expected with CODE_DEPLOY controller — deploy.sh handles this via CodeDeploy step |
| Docker login 400 error | Ensure `AWS_PROFILE` is set and credentials are valid |

Get current status anytime:

```bash
./deploy.sh status     # ECS service state
./deploy.sh smoke      # Test all endpoints
./deploy.sh outputs    # All URLs and ARNs
```
