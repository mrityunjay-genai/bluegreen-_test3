# Deploy Quick Start

## Prerequisites

1. **AWS Credentials** - Configure your AWS profile:
   ```bash
   export AWS_PROFILE=bluegreen
   ```

2. **terraform.tfvars** - Create this file in the `terraform/` directory:
   ```hcl
   github_repo = "your-org/your-repo"
   aws_region  = "us-east-2"
   app_color   = "blue"
   ```

3. **Tools Installed** - git, gh, docker, aws, terraform, python3

## First Deployment

```bash
./deploy.sh apply --skip-tests
```

**What happens:**
- Validates tools and AWS credentials
- Loads configuration from terraform.tfvars
- Runs pytest (or skips with --skip-tests)
- Initializes Terraform
- Creates ECR repository
- Builds and pushes Docker image
- Creates all AWS infrastructure (ALB, ECS, CodeDeploy, Monitoring)
- Waits for ECS service to stabilize
- Runs smoke tests against live endpoints
- Prints application URLs and monitoring dashboards

**Expected output:**
```
================================================================================
  STEP 0  Validating machine and AWS
================================================================================
  [ok] git
  [ok] gh
  [ok] docker
  [ok] aws
  [ok] terraform
  [ok] python
  [ok] Docker is running
  [ok] AWS account 123456789012 (arn:aws:iam::123456789012:user/deploy)
  [ok] GitHub CLI is logged in

Configuration:
  GitHub Repo:   your-org/your-repo
  AWS Region:    us-east-2
  Project Name:  your-org-your-repo
  Desired Count: 2
  App Color:     blue

================================================================================
  STEP 1  Running tests
================================================================================
  [warn] Skipped (--skip-tests)

================================================================================
  STEP 2  Initializing Terraform
================================================================================
  [ok] Terraform initialized

... (steps 3-11 execute)

================================================================================
  STEP 12  Deployment Complete
================================================================================

  APPLICATION
    URL .................. https://alb-123abc.us-east-2.elb.amazonaws.com
    /health ............. https://alb-123abc.us-east-2.elb.amazonaws.com/health
    /metrics ............ https://alb-123abc.us-east-2.elb.amazonaws.com/metrics
    /api/info ........... https://alb-123abc.us-east-2.elb.amazonaws.com/api/info

  MONITORING (5 alarms)
    Dashboard .......... https://console.aws.amazon.com/cloudwatch/home?region=us-east-2#dashboards:name=your-org-your-repo

  TO CLEAN UP
    ./deploy.sh destroy
```

## Common Operations

### Full Deploy (with tests)
```bash
./deploy.sh apply
```

### Quick Deploy (skip tests)
```bash
./deploy.sh apply --skip-tests
```

### Check Status
```bash
./deploy.sh status
```

### View Logs
```bash
./deploy.sh logs
```

### Run Smoke Tests
```bash
./deploy.sh smoke
```

### See Terraform Plan
```bash
./deploy.sh plan
```

### View Outputs
```bash
./deploy.sh outputs
```

### Delete Everything
```bash
./deploy.sh destroy
```

## Troubleshooting

### "terraform init failed"
- Check AWS credentials: `aws sts get-caller-identity --profile bluegreen`
- Verify terraform is installed: `terraform version`

### "Docker is not running"
- Start Docker Desktop (Mac/Windows) or Docker daemon (Linux)
- Verify: `docker ps`

### "GitHub CLI is not logged in"
- Run: `gh auth login`

### "ECR creation failed"
- Check AWS permissions for the user
- Verify terraform state: `cd terraform && terraform state list`

### "/health never returned 200"
- Wait a bit longer (ECS tasks might still be starting)
- Check ECS logs: `./deploy.sh logs`
- Check CloudWatch dashboard

### "terraform destroy failed"
- Verify no manual changes in AWS console
- Check for dependencies: `terraform plan -destroy`

## Tips

1. **Faster Redeploy** - Use `--skip-tests` during iteration:
   ```bash
   ./deploy.sh apply --skip-tests
   ```

2. **Watch Logs** - In another terminal while deploying:
   ```bash
   ./deploy.sh logs
   ```

3. **Check Everything** - Before deploying:
   ```bash
   ./deploy.sh validate
   ```

4. **Dry Run** - See what will be created:
   ```bash
   ./deploy.sh plan
   ```

5. **Clean Up** - Always destroy after class:
   ```bash
   ./deploy.sh destroy
   ```

## Understanding the Deployment

The deployment creates this architecture:

```
┌──────────────────────────────────────┐
│  AWS Account (us-east-2)             │
├──────────────────────────────────────┤
│  VPC (10.0.0.0/16)                   │
│  ├─ Public Subnet (AZ-1)             │
│  │  └─ ALB (Load Balancer)           │
│  │     ├─ Listener :80 (Prod)        │
│  │     └─ Listener :8080 (Test)      │
│  ├─ Public Subnet (AZ-2)             │
│  │  └─ ECS Tasks (Blue/Green)        │
│  ├─ ECR (Docker Registry)            │
│  └─ CloudWatch (Logs & Alarms)       │
└──────────────────────────────────────┘
```

**Blue/Green Deployment:**
- Blue and green target groups both registered with ALB
- CodeDeploy orchestrates the swap
- Instant rollback if health checks fail

**Components:**
- **ECR** - Container registry (push: `docker push $IMAGE:latest`)
- **ECS** - Container orchestration (runs tasks)
- **ALB** - Load balancer (routes traffic)
- **CodeDeploy** - Deployment service (blue/green swap)
- **CloudWatch** - Monitoring (logs, alarms, dashboard)

## Next Steps After Deployment

1. **Test the app:**
   ```bash
   curl https://alb-123abc.us-east-2.elb.amazonaws.com/health
   ```

2. **Watch the dashboard:**
   - Visit the CloudWatch dashboard URL printed at the end

3. **Make code changes:**
   ```bash
   # Edit code
   git commit -m "my changes"
   git push origin main
   ./deploy.sh apply  # Rebuild and redeploy
   ```

4. **Clean up when done:**
   ```bash
   ./deploy.sh destroy
   ```

## Production Deployment

For CI/CD (GitHub Actions, etc.), use:

```bash
export AWS_PROFILE=bluegreen
./deploy.sh apply --skip-tests
```

The script outputs environment variables for GitHub Actions:
```bash
./deploy.sh github-env
```

Output:
```
PROJECT_NAME=your-org-your-repo
AWS_REGION=us-east-2
ACCOUNT=123456789012
REGISTRY=123456789012.dkr.ecr.us-east-2.amazonaws.com
ECR_REPOSITORY=your-org-your-repo-app
IMAGE=123456789012.dkr.ecr.us-east-2.amazonaws.com/your-org-your-repo-app
```

Use these in your CI pipeline to build and deploy.
