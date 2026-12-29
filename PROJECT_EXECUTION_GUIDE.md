# Blue-Green Deployment Project Execution Guide

This document explains how to deploy, destroy, and redeploy the project from scratch. It also lists the changes required for a new user to use this repository.

---

# Prerequisites

Install the following tools:

- Git
- Docker Desktop
- AWS CLI v2
- Terraform
- Python 3
- GitHub CLI (`gh`)

Verify:

```bash
git --version
docker --version
aws --version
terraform --version
python3 --version
gh --version
```

---

# 1. Clone Repository

```bash
git clone https://github.com/<YOUR_GITHUB_USERNAME>/<YOUR_REPOSITORY>.git

cd <YOUR_REPOSITORY>
```

Example

```bash
git clone https://github.com/mrityunjay-genai/bluegreen_test2.git

cd bluegreen_test2
```

---

# 2. Configure AWS Profile

Create or use an AWS profile.

Example

```bash
aws configure --profile bluegreen
```

Verify

```bash
aws sts get-caller-identity --profile bluegreen
```

---

# 3. Export AWS Variables

```bash
export AWS_PROFILE=bluegreen
export AWS_REGION=us-east-2
```

Verify

```bash
echo $AWS_PROFILE
echo $AWS_REGION
```

---

# 4. Login to GitHub

```bash
gh auth login
```

Verify

```bash
gh auth status
```

---

# 5. Configure terraform.tfvars

Update

```text
terraform/terraform.tfvars
```

Example

```hcl
github_repo = "mrityunjay-genai/bluegreen_test2"

project_name = "bluegreen2"

aws_region = "us-east-2"

desired_count = 2

app_color = "blue"
```

---

# 6. Validate Environment

```bash
./deploy.sh validate
```

Everything should pass.

---

# 7. Fresh Deployment

This is the only command required.

```bash
./deploy.sh apply --skip-tests
```

This performs

- Terraform init
- Create ECR
- Docker login
- Docker build
- Docker push
- Terraform apply
- ECS deployment
- ALB creation
- Smoke tests

---

# 8. Verify Deployment

Check deployment

```bash
./deploy.sh status
```

Run smoke tests

```bash
./deploy.sh smoke
```

View outputs

```bash
./deploy.sh outputs
```

---

# 9. Open Application

Open the ALB URL displayed by

```bash
./deploy.sh outputs
```

Test

```
/
```

```
/health
```

```
/metrics
```

```
/api/info
```

---

# 10. Blue-Green Deployment

Change

```text
terraform/terraform.tfvars
```

From

```hcl
app_color = "blue"
```

To

```hcl
app_color = "green"
```

Commit

```bash
git add terraform/terraform.tfvars

git commit -m "demo: switch application to green"

git push origin main
```

Monitor

GitHub Actions

CodeDeploy

ALB

Traffic Shift

Verify

```
/api/info
```

should return

```json
{
  "color":"green"
}
```

---

# 11. Destroy Infrastructure

Destroy everything

```bash
./deploy.sh destroy
```

---

# 12. Verify AWS Cleanup

ECR

```bash
aws ecr describe-repositories --region us-east-2
```

ECS

```bash
aws ecs list-clusters --region us-east-2
```

ALB

```bash
aws elbv2 describe-load-balancers --region us-east-2
```

VPC

```bash
aws ec2 describe-vpcs --region us-east-2
```

---

# Common deploy.sh Commands

Validate

```bash
./deploy.sh validate
```

Plan

```bash
./deploy.sh plan
```

Deploy

```bash
./deploy.sh apply --skip-tests
```

Destroy

```bash
./deploy.sh destroy
```

Status

```bash
./deploy.sh status
```

Outputs

```bash
./deploy.sh outputs
```

Smoke Tests

```bash
./deploy.sh smoke
```

Logs

```bash
./deploy.sh logs
```

GitHub Environment

```bash
./deploy.sh github-env
```

---

# Required Changes for a New User

A new user must update the following values before deployment.

## 1. GitHub Repository

File

```
terraform/terraform.tfvars
```

Change

```hcl
github_repo = "your-github-username/your-repository"
```

---

## 2. AWS Profile

Export

```bash
export AWS_PROFILE=your-profile
```

or

```bash
./deploy.sh --aws-profile your-profile apply --skip-tests
```

---

## 3. AWS Region (Optional)

Default

```text
us-east-2
```

If changing

Update

```hcl
aws_region = "your-region"
```

and

```bash
export AWS_REGION=your-region
```

---

## 4. Project Name

Update

```hcl
project_name = "your-project-name"
```

This value is used to derive resource names for:

- VPC
- ALB
- ECS Cluster
- ECS Service
- ECR Repository
- IAM Roles
- CloudWatch
- CodeDeploy

---

## 5. Desired ECS Tasks

```hcl
desired_count = 2
```

Adjust as needed.

---

## 6. Initial Application Color

```hcl
app_color = "blue"
```

Use `"green"` only when demonstrating a Blue-Green deployment.

---

# Complete Project Lifecycle

```text
Clone Repository
        │
        ▼
Configure AWS Profile
        │
        ▼
Export Environment Variables
        │
        ▼
Update terraform.tfvars
        │
        ▼
./deploy.sh validate
        │
        ▼
./deploy.sh apply --skip-tests
        │
        ▼
Verify Deployment
        │
        ▼
Blue → Green Deployment
        │
        ▼
Monitor GitHub Actions & CodeDeploy
        │
        ▼
./deploy.sh destroy
        │
        ▼
Verify AWS Cleanup
```

---

# Expected Result

A successful execution should provide:

- Infrastructure provisioned by Terraform
- Docker image built and pushed to Amazon ECR
- ECS service running desired tasks
- Application accessible through the Application Load Balancer
- Blue-Green deployments managed by CodeDeploy
- Successful smoke tests
- Complete cleanup using `./deploy.sh destroy`
- Fresh redeployment supported at any time