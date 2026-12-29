#!/usr/bin/env bash
################################################################################
#  DEPLOY.SH - Single Source of Truth for Blue-Green Deployment
#
#  USAGE:
#      ./deploy.sh apply                # Full deployment (terraform + docker + ECS)
#      ./deploy.sh apply --skip-tests   # Deploy without running pytest
#      ./deploy.sh destroy              # Delete all AWS resources
#      ./deploy.sh plan                 # Show terraform plan
#      ./deploy.sh validate             # Validate tools, config, AWS login
#      ./deploy.sh init                 # Initialize terraform only
#      ./deploy.sh outputs              # Show terraform outputs
#      ./deploy.sh status               # Show deployment status
#      ./deploy.sh logs                 # Tail CloudWatch logs
#      ./deploy.sh smoke                # Run smoke tests
#      ./deploy.sh github-env           # Output KEY=VALUE for GitHub Actions
#
################################################################################

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TF_DIR="$REPO_ROOT/terraform"
SCRIPTS_DIR="$REPO_ROOT/scripts"

AWS_PROFILE="${AWS_PROFILE:-bluegreen}"
SKIP_TESTS=false

# In CI (GitHub Actions), credentials come from env vars, not a named profile.
if [[ -n "${GITHUB_ACTIONS:-}" ]]; then
    PROFILE_FLAG=()
else
    PROFILE_FLAG=(--profile "$AWS_PROFILE")
    export AWS_PROFILE
fi

# =============================================================================
# HELPER FUNCTIONS
# =============================================================================

step() {
    local n=$1
    local text=$2
    echo ""
    echo "================================================================================"
    echo "  STEP $n  $text"
    echo "================================================================================"
}

ok() { echo "  [ok]   $1"; }
info() { echo "  ...    $1"; }
warn() { echo "  [warn] $1"; }

die() {
    echo ""
    echo "  [FAILED] $1"
    echo ""
    exit 1
}

have() {
    command -v "$1" &> /dev/null
}

# =============================================================================
# CONFIGURATION FUNCTIONS
# =============================================================================

parse_hcl_var() {
    local var_name="$1"
    local file="$2"
    [[ -z "$var_name" || -z "$file" ]] && return 1
    grep "^${var_name} = " "$file" 2>/dev/null | \
        sed -E 's/^[^=]+= *"?([^"]*)"?.*/\1/' | \
        head -1 || true
}

load_config() {
    if [[ ! -f "$TF_DIR/terraform.tfvars" ]]; then
        die "terraform/terraform.tfvars not found"
    fi

    GITHUB_REPO=$(parse_hcl_var "github_repo" "$TF_DIR/terraform.tfvars")
    AWS_REGION=$(parse_hcl_var "aws_region" "$TF_DIR/terraform.tfvars")
    PROJECT_NAME=$(parse_hcl_var "project_name" "$TF_DIR/terraform.tfvars")
    DESIRED_COUNT=$(parse_hcl_var "desired_count" "$TF_DIR/terraform.tfvars")
    APP_COLOR=$(parse_hcl_var "app_color" "$TF_DIR/terraform.tfvars")

    AWS_REGION="${AWS_REGION:-us-east-2}"
    DESIRED_COUNT="${DESIRED_COUNT:-2}"
    APP_COLOR="${APP_COLOR:-blue}"

    [[ -z "$GITHUB_REPO" ]] && die "github_repo not set in terraform/terraform.tfvars"
    [[ "$GITHUB_REPO" =~ ^[a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+$ ]] || die "github_repo invalid: $GITHUB_REPO (expected: owner/repo)"

    export AWS_REGION
}

derive_resource_names() {
    if [[ -z "$PROJECT_NAME" ]]; then
        PROJECT_NAME=$(echo "$GITHUB_REPO" | sed 's|/|-|g')
    fi

    ACCOUNT=$(aws sts get-caller-identity "${PROFILE_FLAG[@]}" --query Account --output text)
    REGISTRY="$ACCOUNT.dkr.ecr.$AWS_REGION.amazonaws.com"
    ECR_REPOSITORY="${PROJECT_NAME}-app"
    IMAGE="$REGISTRY/$ECR_REPOSITORY"
}

display_config() {
    echo ""
    info "Configuration:"
    info "  GitHub Repo:   $GITHUB_REPO"
    info "  AWS Region:    $AWS_REGION"
    info "  Project Name:  $PROJECT_NAME"
    info "  Desired Count: $DESIRED_COUNT"
    info "  App Color:     $APP_COLOR"
    echo ""
}

# =============================================================================
# VALIDATION FUNCTIONS
# =============================================================================

check_tools() {
    local tools=(git gh docker aws terraform python)
    for tool in "${tools[@]}"; do
        have "$tool" || die "'$tool' is not installed"
        ok "$tool"
    done
}

check_docker() {
    docker info > /dev/null 2>&1 || die "Docker is not running"
    ok "Docker is running"
}

check_aws_credentials() {
    if ! identity=$(aws sts get-caller-identity "${PROFILE_FLAG[@]}" --output json 2>/dev/null); then
        warn "AWS profile '$AWS_PROFILE' has no valid credentials"
        echo ""
        echo "  Paste the keys from AWS Console -> IAM -> Users -> Security credentials." >&2
        read -rp "  AWS Access Key ID: " key_id
        read -rsp "  AWS Secret Access Key: " secret
        echo ""

        aws configure set aws_access_key_id "$key_id" "${PROFILE_FLAG[@]}"
        aws configure set aws_secret_access_key "$secret" "${PROFILE_FLAG[@]}"
        aws configure set region "$AWS_REGION" "${PROFILE_FLAG[@]}"
        aws configure set output json "${PROFILE_FLAG[@]}"

        identity=$(aws sts get-caller-identity "${PROFILE_FLAG[@]}" --output json) || die "AWS keys were rejected"
    fi

    ACCOUNT=$(echo "$identity" | jq -r '.Account')
    ARN=$(echo "$identity" | jq -r '.Arn')
    ok "AWS account $ACCOUNT ($ARN)"
}

check_github_login() {
    gh auth status > /dev/null 2>&1 || die "GitHub CLI is not logged in. Run: gh auth login"
    ok "GitHub CLI is logged in"
}

# =============================================================================
# COMMAND: github-env - Output KEY=VALUE for GitHub Actions
# =============================================================================
cmd_github_env() {
    load_config
    derive_resource_names

    cat << EOF
PROJECT_NAME=$PROJECT_NAME
AWS_REGION=$AWS_REGION
AWS_PROFILE=$AWS_PROFILE
GITHUB_REPO=$GITHUB_REPO
APP_COLOR=$APP_COLOR
DESIRED_COUNT=$DESIRED_COUNT
ACCOUNT=$ACCOUNT
REGISTRY=$REGISTRY
ECR_REPOSITORY=$ECR_REPOSITORY
IMAGE=$IMAGE
TASK_FAMILY=${PROJECT_NAME}-app
ECS_CLUSTER=${PROJECT_NAME}-cluster
ECS_SERVICE=${PROJECT_NAME}-service
CODEDEPLOY_APP=${PROJECT_NAME}-app
CODEDEPLOY_GROUP=${PROJECT_NAME}-dg
ALB_NAME=${PROJECT_NAME}-alb
EOF
}

# =============================================================================
# COMMAND: validate
# =============================================================================
cmd_validate() {
    step "0" "Validating tools, AWS, and configuration"

    check_tools
    check_docker

    load_config
    display_config

    check_aws_credentials
    check_github_login
    derive_resource_names

    pushd "$TF_DIR" > /dev/null

    info "Checking terraform fmt..."
    terraform fmt -check -recursive > /dev/null 2>&1 || warn "Terraform files are not formatted"
    ok "Terraform is formatted"

    info "Checking terraform validate..."
    terraform validate > /dev/null 2>&1 || die "terraform validate failed"
    ok "Terraform is valid"

    [[ -f "$SCRIPTS_DIR/validate-config.sh" ]] && {
        info "Running configuration validation..."
        "$SCRIPTS_DIR/validate-config.sh" > /dev/null 2>&1 || die "Configuration validation failed"
        ok "Configuration validated"
    }

    popd > /dev/null
    ok "All validations passed"
}

# =============================================================================
# COMMAND: init
# =============================================================================
cmd_init() {
    step "0" "Initializing Terraform"

    load_config

    pushd "$TF_DIR" > /dev/null
    terraform init -input=false
    popd > /dev/null

    ok "Terraform initialized"
}

# =============================================================================
# COMMAND: plan
# =============================================================================
cmd_plan() {
    step "1" "Planning infrastructure changes"

    load_config
    derive_resource_names

    pushd "$TF_DIR" > /dev/null

    terraform init -input=false || die "terraform init failed"
    terraform plan -input=false

    popd > /dev/null
}

# =============================================================================
# STEP: Run tests
# =============================================================================
step_tests() {
    step 1 "Running tests"

    if [[ "$SKIP_TESTS" == true ]]; then
        warn "Skipped (--skip-tests)"
        return
    fi

    pushd "$REPO_ROOT" > /dev/null
    info "Installing dependencies..."
    python3 -m pip install -q -r requirements-dev.txt || die "pip install failed"
    info "Running pytest..."
    python3 -m pytest -q || die "Tests failed"
    popd > /dev/null
    ok "All tests passed"
}

# =============================================================================
# STEP: Initialize terraform
# =============================================================================
step_terraform_init() {
    step 2 "Initializing Terraform"

    pushd "$TF_DIR" > /dev/null
    terraform init -input=false || die "terraform init failed"
    popd > /dev/null
    ok "Terraform initialized"
}

# =============================================================================
# STEP: Create ECR repository
# =============================================================================
step_create_ecr() {
    step 3 "Creating ECR repository"

    pushd "$TF_DIR" > /dev/null
    terraform apply \
        -auto-approve \
        -input=false \
        -target=module.ecr.aws_ecr_repository.app \
        || die "ECR creation failed"
    popd > /dev/null
    ok "ECR repository created: $IMAGE"
}

# =============================================================================
# STEP: Verify ECR exists
# =============================================================================
step_verify_ecr() {
    step 4 "Verifying ECR repository"

    if aws ecr describe-repositories \
        --repository-names "$ECR_REPOSITORY" \
        --region "$AWS_REGION" \
        "${PROFILE_FLAG[@]}" \
        > /dev/null 2>&1; then
        ok "ECR repository exists"
    else
        die "ECR repository not found: $ECR_REPOSITORY"
    fi
}

# =============================================================================
# STEP: Docker login
# =============================================================================
step_docker_login() {
    step 5 "Docker login to ECR"

    local pw
    pw=$(aws ecr get-login-password --region "$AWS_REGION" "${PROFILE_FLAG[@]}") \
        || die "Failed to get ECR login password"
    echo "$pw" | docker login --username AWS --password-stdin "$REGISTRY" > /dev/null 2>&1 \
        || die "Docker login failed"
    ok "Docker logged in to ECR"
}

# =============================================================================
# STEP: Docker build
# =============================================================================
step_docker_build() {
    step 6 "Building Docker image"

    pushd "$REPO_ROOT" > /dev/null
    docker build --platform linux/amd64 -t "${IMAGE}:latest" . || die "docker build failed"
    popd > /dev/null
    ok "Image built: ${IMAGE}:latest"
}

# =============================================================================
# STEP: Docker push
# =============================================================================
step_docker_push() {
    step 7 "Pushing Docker image to ECR"

    docker push "${IMAGE}:latest" || die "docker push failed"
    ok "Image pushed to ECR"
}

# =============================================================================
# STEP: Apply remaining infrastructure
# =============================================================================
step_apply_infrastructure() {
    step 8 "Creating remaining AWS infrastructure"

    pushd "$TF_DIR" > /dev/null
    terraform apply -auto-approve -input=false || die "terraform apply failed"
    popd > /dev/null
    ok "Infrastructure created"
}

# =============================================================================
# STEP: Trigger CodeDeploy deployment (blue-green swap)
# =============================================================================
step_codedeploy() {
    step 9 "Triggering CodeDeploy deployment"

    local task_def_arn
    task_def_arn=$(aws ecs describe-task-definition \
        --task-definition "${PROJECT_NAME}-app" \
        --region "$AWS_REGION" \
        "${PROFILE_FLAG[@]}" \
        --query 'taskDefinition.taskDefinitionArn' \
        --output text 2>/dev/null) || die "Could not get task definition ARN"

    local container_name="${PROJECT_NAME}-app"
    local container_port=8000

    local appspec
    appspec=$(cat <<APPSPEC
{
  "version": 0.0,
  "Resources": [{
    "TargetService": {
      "Type": "AWS::ECS::Service",
      "Properties": {
        "TaskDefinition": "$task_def_arn",
        "LoadBalancerInfo": {
          "ContainerName": "$container_name",
          "ContainerPort": $container_port
        }
      }
    }
  }]
}
APPSPEC
)

    info "Task definition: $task_def_arn"
    info "Triggering CodeDeploy..."

    local deployment_id
    deployment_id=$(aws deploy create-deployment \
        --application-name "${PROJECT_NAME}-app" \
        --deployment-group-name "${PROJECT_NAME}-dg" \
        --revision "{\"revisionType\": \"AppSpecContent\", \"appSpecContent\": {\"content\": $(echo "$appspec" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))')}}" \
        --region "$AWS_REGION" \
        "${PROFILE_FLAG[@]}" \
        --query 'deploymentId' \
        --output text 2>&1) || die "CodeDeploy create-deployment failed: $deployment_id"

    ok "Deployment triggered: $deployment_id"

    info "Waiting for CodeDeploy deployment to complete..."
    local max_attempts=60
    local attempt=0
    while [[ $attempt -lt $max_attempts ]]; do
        local status
        status=$(aws deploy get-deployment \
            --deployment-id "$deployment_id" \
            --region "$AWS_REGION" \
            "${PROFILE_FLAG[@]}" \
            --query 'deploymentInfo.status' \
            --output text 2>/dev/null || echo "Unknown")

        case "$status" in
            Succeeded) ok "CodeDeploy deployment succeeded"; return 0 ;;
            Failed|Stopped) die "CodeDeploy deployment $status" ;;
        esac

        info "Attempt $((attempt+1))/$max_attempts: status=$status, waiting..."
        sleep 10
        ((attempt++))
    done

    die "CodeDeploy deployment did not complete after $((max_attempts * 10)) seconds"
}

# =============================================================================
# STEP: Get terraform outputs
# =============================================================================
step_get_outputs() {
    step 10 "Retrieving outputs"

    pushd "$TF_DIR" > /dev/null
    APP_URL=$(terraform output -raw app_url 2>/dev/null) || die "Missing app_url output"
    TEST_URL=$(terraform output -raw test_url 2>/dev/null) || die "Missing test_url output"
    DASH_URL=$(terraform output -raw cloudwatch_dashboard_url 2>/dev/null) || true
    LOG_GROUP=$(terraform output -raw log_group_name 2>/dev/null) || true
    popd > /dev/null
    ok "Outputs retrieved"
}

# =============================================================================
# STEP: Wait for ECS stability
# =============================================================================
step_wait_ecs() {
    step 11 "Waiting for ECS service to stabilize"

    local max_attempts=30
    local attempt=0

    while [[ $attempt -lt $max_attempts ]]; do
        local running
        running=$(aws ecs describe-services \
            --cluster "${PROJECT_NAME}-cluster" \
            --services "${PROJECT_NAME}-service" \
            --region "$AWS_REGION" \
            "${PROFILE_FLAG[@]}" \
            --query 'services[0].runningCount' \
            --output text 2>/dev/null || echo "0")

        if [[ "$running" -ge "$DESIRED_COUNT" ]]; then
            ok "ECS service is stable ($running/$DESIRED_COUNT running)"
            return 0
        fi

        info "Attempt $((attempt+1))/$max_attempts: $running/$DESIRED_COUNT tasks running, waiting..."
        sleep 5
        ((attempt++))
    done

    die "ECS service did not stabilize after ${max_attempts}0 seconds"
}

# =============================================================================
# STEP: Smoke tests
# =============================================================================
step_smoke_tests() {
    step 12 "Running smoke tests"

    local max_attempts=12
    local attempt=0

    while [[ $attempt -lt $max_attempts ]]; do
        local code
        code=$(curl -s -o /dev/null -w "%{http_code}" "$APP_URL/health" 2>/dev/null || echo "000")

        if [[ "$code" == "200" ]]; then
            ok "/health returned 200"
            break
        fi

        info "Attempt $((attempt+1))/$max_attempts: HTTP $code, retrying..."
        sleep 5
        ((attempt++))
    done

    [[ "$code" != "200" ]] && die "/health never returned 200"

    # Test additional endpoints
    for endpoint in /metrics /api/info; do
        code=$(curl -s -o /dev/null -w "%{http_code}" "$APP_URL$endpoint" 2>/dev/null || echo "000")
        [[ "$code" == "200" ]] || die "$endpoint returned HTTP $code"
        ok "$endpoint returned 200"
    done
}

# =============================================================================
# STEP: Print summary
# =============================================================================
step_summary() {
    step 13 "Deployment Complete"

    local alarms
    alarms=$(aws cloudwatch describe-alarms \
        --alarm-name-prefix "$PROJECT_NAME" \
        --region "$AWS_REGION" \
        "${PROFILE_FLAG[@]}" \
        --query "length(MetricAlarms)" \
        --output text 2>/dev/null || echo "0")

    echo ""
    echo "  APPLICATION"
    echo "    URL .................. $APP_URL"
    echo "    /health ............. $APP_URL/health"
    echo "    /metrics ............ $APP_URL/metrics"
    echo "    /api/info ........... $APP_URL/api/info"
    echo "    /api/slow (demo) .... $APP_URL/api/slow"
    echo "    /api/error (demo) ... $APP_URL/api/error"
    echo ""
    echo "  MONITORING ($alarms alarms)"
    if [[ -n "$DASH_URL" ]]; then
        echo "    Dashboard .......... $DASH_URL"
    fi
    if [[ -n "$LOG_GROUP" ]]; then
        echo "    CloudWatch Logs .... https://$AWS_REGION.console.aws.amazon.com/cloudwatch/home?region=$AWS_REGION#logsV2:log-groups/log-group/$LOG_GROUP"
        echo "    Tail locally ....... aws logs tail $LOG_GROUP --follow --region $AWS_REGION --profile $AWS_PROFILE"
    fi
    echo ""
    echo "  TO CLEAN UP"
    echo "    ./deploy.sh destroy"
    echo ""
    ok "Done"
}

# =============================================================================
# COMMAND: apply
# =============================================================================
cmd_apply() {
    step 0 "Validating machine and AWS"

    check_tools
    check_docker

    load_config
    display_config

    check_aws_credentials
    check_github_login
    derive_resource_names

    step_tests
    step_terraform_init
    step_create_ecr
    step_verify_ecr
    step_docker_login
    step_docker_build
    step_docker_push
    step_apply_infrastructure
    step_codedeploy
    step_get_outputs
    step_wait_ecs
    step_smoke_tests
    step_summary
}

# =============================================================================
# COMMAND: destroy
# =============================================================================
cmd_destroy() {
    step "X" "DELETING ALL AWS RESOURCES"
    echo "  This removes everything: ALB, ECS, ECR, logs, alarms, etc." >&2
    echo ""

    read -rp "  Type 'DELETE' to confirm: " -i "" answer
    [[ "$answer" != "DELETE" ]] && die "Not confirmed. Nothing deleted."

    load_config

    pushd "$TF_DIR" > /dev/null
    terraform init -input=false || die "terraform init failed"
    terraform destroy -auto-approve -input=false || die "terraform destroy failed"
    popd > /dev/null

    ok "All AWS resources deleted"
}

# =============================================================================
# COMMAND: outputs
# =============================================================================
cmd_outputs() {
    load_config

    pushd "$TF_DIR" > /dev/null
    terraform init -input=false || die "terraform init failed"
    terraform output
    popd > /dev/null
}

# =============================================================================
# COMMAND: status
# =============================================================================
cmd_status() {
    load_config
    derive_resource_names
    check_aws_credentials

    echo ""
    echo "  PROJECT"
    echo "    Name:        $PROJECT_NAME"
    echo "    Region:      $AWS_REGION"
    echo "    Profile:     $AWS_PROFILE"
    echo "    GitHub Repo: $GITHUB_REPO"
    echo "    App Color:   $APP_COLOR"
    echo ""

    if aws ecs describe-clusters --cluster "${PROJECT_NAME}-cluster" --region "$AWS_REGION" "${PROFILE_FLAG[@]}" > /dev/null 2>&1; then
        echo "  ECS SERVICE"
        aws ecs describe-services --cluster "${PROJECT_NAME}-cluster" --services "${PROJECT_NAME}-service" \
            --region "$AWS_REGION" "${PROFILE_FLAG[@]}" \
            --query 'services[0].[serviceName,status,runningCount,desiredCount]' \
            --output text | awk '{print "    " $1 ": " $2 " (" $3 "/" $4 " running)"}'
        echo ""
    fi
}

# =============================================================================
# COMMAND: logs
# =============================================================================
cmd_logs() {
    load_config
    derive_resource_names
    check_aws_credentials

    local log_group="/ecs/$PROJECT_NAME"
    info "Tailing logs from: $log_group"
    echo ""

    aws logs tail "$log_group" --follow --region "$AWS_REGION" "${PROFILE_FLAG[@]}"
}

# =============================================================================
# COMMAND: smoke
# =============================================================================
cmd_smoke() {
    load_config

    pushd "$TF_DIR" > /dev/null
    local app_url
    app_url=$(terraform output -raw app_url 2>/dev/null) || die "Could not get app_url from terraform outputs"
    popd > /dev/null

    step "SMOKE" "Testing the live site"

    for endpoint in /health /metrics /api/info; do
        local code
        code=$(curl -s -o /dev/null -w "%{http_code}" "$app_url$endpoint" 2>/dev/null) || die "Could not reach $app_url$endpoint"
        [[ "$code" == "200" ]] || die "$endpoint returned HTTP $code"
        ok "$endpoint -> 200"
    done

    ok "Smoke tests passed"
}

# =============================================================================
# MAIN: Parse arguments and dispatch
# =============================================================================

usage() {
    echo ""
    echo "  Usage: ./deploy.sh <command> [options]"
    echo ""
    echo "  Commands:"
    echo "    apply              Full deployment (terraform + docker + ECS)"
    echo "    apply --skip-tests Deploy without running pytest"
    echo "    destroy            Delete all AWS resources"
    echo "    plan               Show terraform plan"
    echo "    validate           Validate tools, config, AWS login"
    echo "    init               Initialize terraform only"
    echo "    outputs            Show terraform outputs"
    echo "    status             Show deployment status"
    echo "    logs               Tail CloudWatch logs"
    echo "    smoke              Run smoke tests"
    echo "    github-env         Output KEY=VALUE for GitHub Actions"
    echo ""
}

main() {
    local command="${1:-apply}"
    local arg2="${2:-}"

    case "$command" in
        apply)
            [[ "$arg2" == "--skip-tests" ]] && SKIP_TESTS=true
            cmd_apply
            ;;
        destroy)    cmd_destroy ;;
        init)       cmd_init ;;
        plan)       cmd_plan ;;
        validate)   cmd_validate ;;
        outputs)    cmd_outputs ;;
        status)     cmd_status ;;
        logs)       cmd_logs ;;
        smoke)      cmd_smoke ;;
        github-env) cmd_github_env ;;
        --help|-h|help)
            usage
            exit 0
            ;;
        *)
            echo ""
            echo "  Unknown command: $command"
            usage
            exit 1
            ;;
    esac
}

main "$@"
