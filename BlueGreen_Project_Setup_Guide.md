# Blue-Green Deployment Project Guide

See conversation summary.

## First-Time Deployment

``` bash
export AWS_PROFILE=bluegreen
export AWS_REGION=us-east-2
./deploy.sh validate
cd terraform
terraform init
terraform plan
terraform apply
cd ..
./deploy.sh apply --skip-tests
```

## Blue → Green

Edit `terraform/terraform.tfvars`:

``` hcl
app_color = "green"
```

Then:

``` bash
git add .
git commit -m "Switch to green"
git push
```

## Destroy

``` bash
cd terraform
terraform destroy
```

## New User Setup

-   Install Git, Docker Desktop, Terraform, AWS CLI, GitHub CLI, Python
    3.12+
-   Configure AWS profile:

``` bash
aws configure --profile bluegreen
export AWS_PROFILE=bluegreen
export AWS_REGION=us-east-2
```

-   Login to GitHub:

``` bash
gh auth login
```

-   Create `terraform/terraform.tfvars` from the example and update:

``` hcl
github_repo="username/repository"
project_name="myproject"
aws_region="us-east-2"
desired_count=2
app_color="blue"
```

-   Run:

``` bash
./deploy.sh validate
```

## Current Limitation

For a fresh AWS account, run:

``` bash
cd terraform
terraform init
terraform apply
cd ..
./deploy.sh apply --skip-tests
```

Reason: the ECR repository must exist before Docker can push images.

## Recommended Improvement

Update `deploy.sh apply` so it runs: 1. terraform init 2. terraform
apply 3. docker build 4. docker push 5. ECS/CodeDeploy deployment 6.
smoke tests

Then a new user can simply run:

``` bash
./deploy.sh apply
```
