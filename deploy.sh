#!/usr/bin/env bash
################################################################################
#  DEPLOY.SH - Single Source of Truth for Blue-Green Deployment
#
#  Usage:
#      ./deploy.sh                    # Full deployment (default)
#      ./deploy.sh init               # Initialize terraform
#      ./deploy.sh validate           # Validate tools and config
#      ./deploy.sh plan               # Show terraform plan
#      ./deploy.sh apply              # Apply terraform changes
#      ./deploy.sh destroy            # Delete all resources
#      ./deploy.sh outputs            # Show terraform outputs
#      ./deploy.sh status             # Show deployment status
#      ./deploy.sh logs               # Tail CloudWatch logs
#      ./deploy.sh smoke              # Run smoke tests
#      ./deploy.sh github-env         # Output KEY=VALUE for GitHub Actions
#
#  Legacy flags (backward compatible):
#      ./deploy.sh --create-tfvars                 create terraform.tfvars
#      ./deploy.sh --alert-email you@example.com   email alerts on alarms
#      ./deploy.sh --preflight-only                check machine readiness
#      ./deploy.sh --skip-tests                    skip pytest
#      ./deploy.sh --destroy                       delete everything
#
################################################################################

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TF_DIR="$REPO_ROOT/terraform"
SCRIPTS_DIR="$REPO_ROOT/scripts"

# Default configuration
AWS_PROFILE="bluegreen"
ALERT_EMAIL=""
SKIP_TESTS=false
PREFLIGHT_ONLY=false
CREATE_TFVARS=false
QUIET_MODE=false

export AWS_PROFILE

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

quiet_print() {
    if [[ "$QUIET_MODE" != true ]]; then
        echo "$@"
    fi
}

# =============================================================================
# CONFIGURATION FUNCTIONS
# =============================================================================

parse_hcl_var() {
    local var_name="${1:-}"
    local file="${2:-}"
    [[ -z "$var_name" || -z "$file" ]] && return 1
    grep "^${var_name} = " "$file" 2>/dev/null | \
        sed -E 's/^[^=]+= *"?([^"]*)"?.*/\1/' | \
        head -1 || true
}

load_config() {
    if [[ ! -f "$TF_DIR/terraform.tfvars" ]]; then
        die "terraform/terraform.tfvars not found. Run: ./deploy.sh --create-tfvars"
    fi

    GITHUB_REPO=$(parse_hcl_var "github_repo" "$TF_DIR/terraform.tfvars")
    AWS_REGION=$(parse_hcl_var "aws_region" "$TF_DIR/terraform.tfvars")
    PROJECT_NAME=$(parse_hcl_var "project_name" "$TF_DIR/terraform.tfvars")
    DESIRED_COUNT=$(parse_hcl_var "desired_count" "$TF_DIR/terraform.tfvars")
    APP_COLOR=$(parse_hcl_var "app_color" "$TF_DIR/terraform.tfvars")

    AWS_REGION="${AWS_REGION:-us-east-2}"
    DESIRED_COUNT="${DESIRED_COUNT:-2}"
    APP_COLOR="${APP_COLOR:-blue}"

    if [[ -z "$GITHUB_REPO" ]]; then
        die "github_repo not set in terraform/terraform.tfvars"
    fi

    if ! [[ "$GITHUB_REPO" =~ ^[a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+$ ]]; then
        die "github_repo invalid format: $GITHUB_REPO (expected: owner/repo)"
    fi

    export AWS_REGION
}

derive_resource_names() {
    local github_repo="${1:-$GITHUB_REPO}"

    if [[ -z "$PROJECT_NAME" ]]; then
        PROJECT_NAME=$(echo "$github_repo" | sed 's|/|-|g')
    fi

    ACCOUNT=$(aws sts get-caller-identity --profile "$AWS_PROFILE" --query Account --output text 2>/dev/null || echo "")
    REGISTRY="$ACCOUNT.dkr.ecr.$AWS_REGION.amazonaws.com"

    ECR_REPOSITORY="${PROJECT_NAME}-app"
    ECS_CLUSTER="${PROJECT_NAME}-cluster"
    ECS_SERVICE="${PROJECT_NAME}-service"
    TASK_FAMILY="${PROJECT_NAME}-app"
    CONTAINER_NAME="${PROJECT_NAME}-app"
    CODEDEPLOY_APP="${PROJECT_NAME}-app"
    CODEDEPLOY_GROUP="${PROJECT_NAME}-dg"
    ALB_NAME="${PROJECT_NAME}-alb"

    IMAGE="$REGISTRY/$ECR_REPOSITORY"
}

export_resource_names() {
    export PROJECT_NAME
    export AWS_REGION
    export AWS_PROFILE
    export GITHUB_REPO
    export ACCOUNT
    export REGISTRY
    export ECR_REPOSITORY
    export ECS_CLUSTER
    export ECS_SERVICE
    export TASK_FAMILY
    export CONTAINER_NAME
    export CODEDEPLOY_APP
    export CODEDEPLOY_GROUP
    export ALB_NAME
    export IMAGE
    export APP_COLOR
    export DESIRED_COUNT
}

display_config() {
    if [[ "$QUIET_MODE" == true ]]; then
        return
    fi
    echo ""
    info "========================================"
    info "Deployment Configuration"
    info "========================================"
    info "GitHub Repo:   $GITHUB_REPO"
    info "AWS Region:    $AWS_REGION"
    info "Project Name:  $PROJECT_NAME"
    info "Desired Count: $DESIRED_COUNT"
    info "App Color:     $APP_COLOR"
    info "========================================"
    echo ""
}

# =============================================================================
# VALIDATION FUNCTIONS
# =============================================================================

check_tools() {
    for tool in git gh docker aws terraform python; do
        if ! have "$tool"; then
            die "'$tool' is not installed or not on PATH"
        fi
        quiet_print "  [ok] $tool"
    done
}

check_docker_running() {
    if ! docker info &> /dev/null; then
        die "Docker is not running. Start Docker and try again."
    fi
    quiet_print "  [ok] Docker is running"
}

check_aws_credentials() {
    if ! identity=$(aws sts get-caller-identity --profile "$AWS_PROFILE" --output json 2>/dev/null); then
        warn "AWS profile '$AWS_PROFILE' has no valid credentials"
        echo ""
        echo "  Paste the keys from AWS Console -> IAM -> Users -> Security credentials." >&2
        read -rp "  AWS Access Key ID: " key_id
        read -rsp "  AWS Secret Access Key: " secret
        echo ""

        aws configure set aws_access_key_id "$key_id" --profile "$AWS_PROFILE"
        aws configure set aws_secret_access_key "$secret" --profile "$AWS_PROFILE"
        aws configure set region "$AWS_REGION" --profile "$AWS_PROFILE"
        aws configure set output json --profile "$AWS_PROFILE"

        if ! identity=$(aws sts get-caller-identity --profile "$AWS_PROFILE" --output json 2>/dev/null); then
            die "Those AWS keys were rejected."
        fi
    fi

    ACCOUNT=$(echo "$identity" | jq -r '.Account')
    quiet_print "  [ok] AWS account $ACCOUNT ($(echo "$identity" | jq -r '.Arn'))"
}

check_github_login() {
    if ! gh auth status &> /dev/null; then
        die "GitHub CLI is not logged in. Run: gh auth login"
    fi
    quiet_print "  [ok] GitHub CLI is logged in"
}

# =============================================================================
# COMMAND: github-env
# =============================================================================
# Output ONLY KEY=VALUE pairs for GitHub Actions.
# No colors, no logging, no step messages.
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
ECS_CLUSTER=$ECS_CLUSTER
ECS_SERVICE=$ECS_SERVICE
TASK_FAMILY=$TASK_FAMILY
CONTAINER_NAME=$CONTAINER_NAME
CODEDEPLOY_APP=$CODEDEPLOY_APP
CODEDEPLOY_GROUP=$CODEDEPLOY_GROUP
ALB_NAME=$ALB_NAME
IMAGE=$IMAGE
EOF
}

# =============================================================================
# COMMAND: validate
# =============================================================================
cmd_validate() {
    step "V" "Validating tools, AWS, and configuration"

    check_tools
    check_docker_running

    load_config
    display_config

    check_aws_credentials
    check_github_login
    derive_resource_names

    pushd "$TF_DIR" > /dev/null

    quiet_print "  Checking terraform fmt..."
    if ! terraform fmt -check -recursive > /dev/null 2>&1; then
        warn "Terraform files are not formatted. Run: terraform fmt -recursive"
    else
        quiet_print "    [ok] Terraform is formatted"
    fi

    quiet_print "  Checking terraform validate..."
    terraform validate > /dev/null 2>&1 || die "terraform validate failed"
    quiet_print "    [ok] Terraform config is valid"

    if [[ -f "$SCRIPTS_DIR/validate-config.sh" ]]; then
        quiet_print "  Running configuration validation script..."
        if ! "$SCRIPTS_DIR/validate-config.sh" > /dev/null 2>&1; then
            die "Configuration validation failed"
        fi
        quiet_print "    [ok] Configuration validation passed"
    fi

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

    terraform init -input=false > /dev/null 2>&1
    terraform plan -input=false

    popd > /dev/null
}

# =============================================================================
# COMMAND: apply
# =============================================================================
cmd_apply() {
    step 0 "Checking your machine, AWS login, and GitHub login"

    check_tools
    check_docker_running

    load_config
    display_config

    check_aws_credentials
    check_github_login
    derive_resource_names
    export_resource_names

    # Step 1: Tests
    step 1 "Running the tests locally"
    if [[ "$SKIP_TESTS" == true ]]; then
        warn "Skipped (--skip-tests)"
    else
        pushd "$REPO_ROOT" > /dev/null
        python3 -m pip install -q -r requirements-dev.txt || die "pip install failed"
        python3 -m pytest -q || die "Tests failed"
        popd > /dev/null
        ok "All tests passed"
    fi

    # Step 1.5: Validate
    step 1.5 "Validating configuration"
    if [[ -f "$SCRIPTS_DIR/validate-config.sh" ]]; then
        if ! "$SCRIPTS_DIR/validate-config.sh" > /dev/null 2>&1; then
            die "Configuration validation failed"
        fi
    fi
    ok "Configuration validated"

    # Step 2: Create ECR
    step 2 "Creating the ECR registry"
    pushd "$TF_DIR" > /dev/null
    terraform init -input=false > /dev/null 2>&1 || die "terraform init failed"
    terraform apply -auto-approve -input=false -target=aws_ecr_repository.app > /dev/null 2>&1 || die "Could not create ECR repository"
    popd > /dev/null
    ok "ECR registry ready: $IMAGE"

    # Step 3: Build and push image
    step 3 "Building the Docker image and pushing to ECR"
    pushd "$REPO_ROOT" > /dev/null

    info "Logging Docker in to ECR"
    pw=$(aws ecr get-login-password --region "$AWS_REGION" --profile "$AWS_PROFILE")
    echo "$pw" | docker login --username AWS --password-stdin "$REGISTRY" > /dev/null 2>&1 || die "docker login to ECR failed"

    info "Building (this takes a minute the first time)"
    docker build --platform linux/amd64 -t "${IMAGE}:latest" . || die "docker build failed"
    docker push "${IMAGE}:latest" || die "docker push failed"

    popd > /dev/null
    ok "Image pushed"

    # Step 4: Create all AWS infrastructure
    step 4 "Creating all AWS infrastructure"
    pushd "$TF_DIR" > /dev/null

    if [[ -n "$ALERT_EMAIL" ]]; then
        info "Alarms will be emailed to $ALERT_EMAIL (confirm the email AWS sends)"
        terraform apply -auto-approve -input=false -var "alert_email=$ALERT_EMAIL" > /dev/null 2>&1 || die "terraform apply failed"
    else
        terraform apply -auto-approve -input=false > /dev/null 2>&1 || die "terraform apply failed"
    fi

    APP_URL=$(terraform output -raw app_url 2>/dev/null)
    TEST_URL=$(terraform output -raw test_url 2>/dev/null)
    ROLE_ARN=$(terraform output -raw github_actions_role_arn 2>/dev/null)
    DASH_URL=$(terraform output -raw cloudwatch_dashboard_url 2>/dev/null)
    LOG_GROUP=$(terraform output -raw log_group_name 2>/dev/null)

    popd > /dev/null
    ok "Infrastructure ready"
    ok "App URL: $APP_URL"

    # Step 5: Set GitHub secret
    step 5 "Telling GitHub which AWS role the pipeline may assume"
    gh secret set AWS_ROLE_ARN --body "$ROLE_ARN" --repo "$GITHUB_REPO" || die "could not set AWS_ROLE_ARN secret"
    ok "GitHub secret AWS_ROLE_ARN set successfully"

    # Step 6: Push to GitHub
    step 6 "Sending the code to GitHub"
    pushd "$REPO_ROOT" > /dev/null

    BRANCH=$(git rev-parse --abbrev-ref HEAD)
    if [[ "$BRANCH" != "main" ]]; then
        warn "You are on branch '$BRANCH', not 'main'"
    fi

    DIRTY=$(git status --porcelain)
    if [[ -n "$DIRTY" ]]; then
        info "Committing your local changes"
        git add -A
        git commit -q -m "Deploy via deploy.sh" || die "git commit failed"
        ok "Committed"
    else
        info "Working tree is clean"
    fi

    SHA=$(git rev-parse HEAD)

    REMOTE_URL=$(git config --get remote.origin.url)
    SSH_ALIAS=""
    if [[ "$REMOTE_URL" =~ git@github-([a-z-]+): ]]; then
        SSH_ALIAS="${BASH_REMATCH[1]}"
        info "Detected SSH alias: $SSH_ALIAS"
    fi

    if [[ -n "$SSH_ALIAS" ]]; then
        if ssh -T "git@github-$SSH_ALIAS" &> /dev/null; then
            : # SSH works
        else
            EXIT_CODE=$?
            if [[ $EXIT_CODE -ne 1 ]]; then
                die "SSH authentication failed with git@github-$SSH_ALIAS"
            fi
        fi
        info "SSH authentication verified"
    fi

    set +e
    git push origin "$BRANCH" 2>&1
    PUSH_EXIT=$?
    set -e

    if [[ $PUSH_EXIT -ne 0 ]]; then
        die "git push failed (exit code: $PUSH_EXIT)"
    fi
    ok "Pushed ${SHA:0:7} to origin/$BRANCH"
    popd > /dev/null

    # Step 7: Watch GitHub Actions
    step 7 "Watching the GitHub Actions pipeline"
    pushd "$REPO_ROOT" > /dev/null

    RUN=""
    for i in {1..12}; do
        if RUN=$(gh run list --repo "$GITHUB_REPO" --branch "$BRANCH" --limit 10 --json databaseId,headSha,status,conclusion -q ".[] | select(.headSha == \"$SHA\") | .databaseId" 2>/dev/null | head -1); then
            [[ -n "$RUN" ]] && break
        fi
        sleep 5
    done

    if [[ -z "$RUN" ]]; then
        info "No run started automatically - starting manually"
        gh workflow run deploy.yml --repo "$GITHUB_REPO" --ref "$BRANCH"
        sleep 10
        for i in {1..12}; do
            if RUN=$(gh run list --repo "$GITHUB_REPO" --branch "$BRANCH" --limit 5 --json databaseId -q ".[0].databaseId" 2>/dev/null); then
                [[ -n "$RUN" ]] && break
            fi
            sleep 5
        done
    fi

    [[ -z "$RUN" ]] && die "Could not find a GitHub Actions run to watch"

    ok "Run $RUN started: https://github.com/$GITHUB_REPO/actions/runs/$RUN"
    info "Stages: test -> build -> push to ECR -> CodeDeploy -> smoke test"

    CONCLUSION=""
    for i in {1..60}; do
        r=$(gh run view "$RUN" --repo "$GITHUB_REPO" --json status,conclusion 2>/dev/null)
        status=$(echo "$r" | jq -r '.status')
        echo "         $(date +%H:%M:%S)  $status"
        if [[ "$status" == "completed" ]]; then
            CONCLUSION=$(echo "$r" | jq -r '.conclusion')
            break
        fi
        sleep 20
    done

    if [[ "$CONCLUSION" != "success" ]]; then
        warn "Pipeline did not succeed (conclusion: '$CONCLUSION')"
        die "Pipeline failed"
    fi
    ok "Pipeline succeeded"
    popd > /dev/null

    # Step 8: Confirm blue-green swap
    step 8 "Confirming the blue-green swap"
    DEP=$(aws deploy list-deployments --application-name "$CODEDEPLOY_APP" \
        --deployment-group-name "$CODEDEPLOY_GROUP" --region "$AWS_REGION" --profile "$AWS_PROFILE" \
        --query "deployments[0]" --output text 2>/dev/null || echo "")

    if [[ -n "$DEP" && "$DEP" != "None" ]]; then
        STATUS=$(aws deploy get-deployment --deployment-id "$DEP" --region "$AWS_REGION" --profile "$AWS_PROFILE" \
            --query "deploymentInfo.status" --output text)
        ok "CodeDeploy $DEP -> $STATUS"
    else
        info "No CodeDeploy deployment found yet"
    fi

    # Step 9: Smoke test
    step 9 "Smoke-testing the live site"
    HEALTHY=false
    for i in {1..12}; do
        if code=$(curl -s -o /dev/null -w "%{http_code}" "$APP_URL/health"); then
            if [[ "$code" == "200" ]]; then
                HEALTHY=true
                break
            fi
        fi
        info "Attempt $i/12: got HTTP $code, retrying in 5s"
        sleep 5
    done

    if [[ "$HEALTHY" != true ]]; then
        die "$APP_URL/health never returned 200"
    fi
    ok "/health  200"

    METRICS=$(curl -s -o /dev/null -w "%{http_code}" "$APP_URL/metrics")
    if [[ "$METRICS" != "200" ]]; then
        die "/metrics returned HTTP $METRICS"
    fi
    ok "/metrics  200"

    INFO=$(curl -s "$APP_URL/api/info")
    ok "Live: $INFO"

    # Step 10: Summary
    step 10 "Everything is ready"

    ALARMS=$(aws cloudwatch describe-alarms --alarm-name-prefix "$PROJECT_NAME" --region "$AWS_REGION" \
        --profile "$AWS_PROFILE" --query "length(MetricAlarms)" --output text)

    echo ""
    echo "  THE APP"
    echo "    page ................ $APP_URL"
    echo "    health .............. $APP_URL/health"
    echo "    info ................ $APP_URL/api/info"
    echo "    metrics ............. $APP_URL/metrics"
    echo "    slow (demo) ......... $APP_URL/api/slow"
    echo "    error (demo) ........ $APP_URL/api/error"
    echo "    green test listener . $TEST_URL"
    echo ""
    echo "  MONITORING ON AWS  ($ALARMS alarms)"
    echo "    dashboard ........... $DASH_URL"
    echo "    logs ................ https://$AWS_REGION.console.aws.amazon.com/cloudwatch/home?region=$AWS_REGION#logsV2:log-groups/log-group/%252Fecs%252F$PROJECT_NAME"
    echo "    alarms .............. https://$AWS_REGION.console.aws.amazon.com/cloudwatch/home?region=$AWS_REGION#alarmsV2:"
    echo "    tail logs here ...... aws logs tail $LOG_GROUP --follow --region $AWS_REGION --profile $AWS_PROFILE"
    echo ""
    echo "  THE PIPELINE"
    echo "    this run ............ https://github.com/$GITHUB_REPO/actions/runs/$RUN"
    echo "    all runs ............ https://github.com/$GITHUB_REPO/actions"
    echo "    CodeDeploy .......... https://$AWS_REGION.console.aws.amazon.com/codesuite/codedeploy/applications/$CODEDEPLOY_APP/deployment-groups/$CODEDEPLOY_GROUP?region=$AWS_REGION"
    echo ""
    echo "  MONITORING CLASS ON YOUR LAPTOP  (see MONITORING.md)"
    echo "    docker compose --profile obs --profile load up --build"
    echo "    Grafana ............. http://localhost:3000"
    echo "    Prometheus .......... http://localhost:9090"
    echo "    Alertmanager ........ http://localhost:9093"
    echo ""
    echo "  WHEN CLASS IS OVER"
    echo "    ./deploy.sh destroy  (costs ~\$0.05/hour until you do)"
    echo ""
    ok "Done"
}

# =============================================================================
# COMMAND: destroy
# =============================================================================
cmd_destroy() {
    step "X" "DELETING ALL AWS RESOURCES"
    echo "  This removes everything: load balancer, ECS, ECR, logs, alarms." >&2

    read -rp "  Type DELETE to confirm: " answer
    if [[ "$answer" != "DELETE" ]]; then
        die "Not confirmed. Nothing was deleted."
    fi

    load_config

    pushd "$TF_DIR" > /dev/null
    terraform init -input=false > /dev/null 2>&1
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
    terraform init -input=false > /dev/null 2>&1

    echo ""
    echo "================================================================================"
    echo "  Terraform Outputs"
    echo "================================================================================"
    echo ""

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
    echo "================================================================================"
    echo "  Deployment Status"
    echo "================================================================================"
    echo ""

    echo "  PROJECT CONFIGURATION"
    echo "    Project Name:    $PROJECT_NAME"
    echo "    AWS Region:      $AWS_REGION"
    echo "    AWS Profile:     $AWS_PROFILE"
    echo "    GitHub Repo:     $GITHUB_REPO"
    echo "    App Color:       $APP_COLOR"
    echo ""

    echo "  AWS RESOURCES"
    echo "    ECR Repository:  $ECR_REPOSITORY"
    echo "    ECS Cluster:     $ECS_CLUSTER"
    echo "    ECS Service:     $ECS_SERVICE"
    echo "    Task Family:     $TASK_FAMILY"
    echo "    CodeDeploy App:  $CODEDEPLOY_APP"
    echo "    CodeDeploy Group: $CODEDEPLOY_GROUP"
    echo "    ALB Name:        $ALB_NAME"
    echo ""

    if aws ecs describe-clusters --cluster "$ECS_CLUSTER" --region "$AWS_REGION" --profile "$AWS_PROFILE" &> /dev/null; then
        echo "  CLUSTER STATUS"
        aws ecs describe-services --cluster "$ECS_CLUSTER" --services "$ECS_SERVICE" \
            --region "$AWS_REGION" --profile "$AWS_PROFILE" --query 'services[0].[serviceName,status,runningCount,desiredCount]' \
            --output text | awk '{print "    Service: " $1 ", Status: " $2 ", Running: " $3 "/" $4}'
        echo ""
    fi

    echo "================================================================================"
}

# =============================================================================
# COMMAND: logs
# =============================================================================
cmd_logs() {
    load_config
    derive_resource_names
    check_aws_credentials

    if ! LOG_GROUP=$(aws ecs describe-services --cluster "$ECS_CLUSTER" --services "$ECS_SERVICE" \
        --region "$AWS_REGION" --profile "$AWS_PROFILE" --query 'services[0].taskDefinition' \
        --output text 2>/dev/null); then
        die "Could not find log group for service"
    fi

    LOG_GROUP="/ecs/$PROJECT_NAME"

    echo "Tailing logs from: $LOG_GROUP"
    echo ""

    aws logs tail "$LOG_GROUP" --follow --region "$AWS_REGION" --profile "$AWS_PROFILE"
}

# =============================================================================
# COMMAND: smoke
# =============================================================================
cmd_smoke() {
    load_config

    pushd "$TF_DIR" > /dev/null
    APP_URL=$(terraform output -raw app_url 2>/dev/null || echo "")
    popd > /dev/null

    if [[ -z "$APP_URL" ]]; then
        die "Could not get app URL from terraform outputs"
    fi

    if [[ -f "$SCRIPTS_DIR/smoke-test.sh" ]]; then
        chmod +x "$SCRIPTS_DIR/smoke-test.sh"
        "$SCRIPTS_DIR/smoke-test.sh" "$APP_URL"
    else
        step "SMOKE" "Testing the live site"

        for endpoint in /health /metrics /api/info; do
            if code=$(curl -s -o /dev/null -w "%{http_code}" "$APP_URL$endpoint"); then
                if [[ "$code" == "200" ]]; then
                    ok "$endpoint -> $code"
                else
                    die "$endpoint returned HTTP $code (expected 200)"
                fi
            else
                die "Could not reach $APP_URL$endpoint"
            fi
        done

        ok "Smoke tests passed"
    fi
}

# =============================================================================
# CREATE-TFVARS (Legacy Support)
# =============================================================================
create_tfvars() {
    echo ""
    echo "================================================================================"
    echo "  Creating terraform/terraform.tfvars interactively"
    echo "================================================================================"
    echo ""

    if [[ -f "$TF_DIR/terraform.tfvars" ]]; then
        warn "terraform/terraform.tfvars already exists"
        read -rp "  Overwrite it? [y/N]: " overwrite
        if [[ "$overwrite" != "y" ]]; then
            info "Skipping terraform.tfvars creation"
            exit 0
        fi
    fi

    echo "  Detecting your GitHub repository from git remote..."
    REMOTE_URL=$(git config --get remote.origin.url 2>/dev/null || echo "")

    if [[ -n "$REMOTE_URL" ]]; then
        GITHUB_REPO_AUTO=$(echo "$REMOTE_URL" | sed -E 's|.*[:/]([^/]+)/([^/]+?)(\.git)?/?$|\1/\2|')
        read -rp "  GitHub repo [${GITHUB_REPO_AUTO}]: " GITHUB_REPO_INPUT
        GITHUB_REPO="${GITHUB_REPO_INPUT:-$GITHUB_REPO_AUTO}"
    else
        read -rp "  GitHub repo (format: owner/repo): " GITHUB_REPO
        if [[ -z "$GITHUB_REPO" ]]; then
            die "GitHub repo is required"
        fi
    fi

    read -rp "  AWS region [us-east-2]: " REGION_INPUT
    REGION="${REGION_INPUT:-us-east-2}"

    echo ""
    info "Creating terraform/terraform.tfvars..."
    cat > "$TF_DIR/terraform.tfvars" << EOF
# Configuration for Blue-Green Deployment
# This is the ONLY file you should customize

github_repo = "${GITHUB_REPO}"
aws_region = "${REGION}"

# Demo Configuration - Change this to "green" to flip the demo
app_color = "blue"

# Optional: Override these if needed
# project_name = "myapp"
# desired_count = 2
# alert_email = "you@example.com"
EOF

    ok "Created terraform/terraform.tfvars"
    echo ""
    echo "  Next step: ./deploy.sh --skip-tests"
    echo ""
}

# =============================================================================
# MAIN: Parse arguments and dispatch
# =============================================================================

main() {
    local command="${1:-}"

    case "$command" in
        "")
            # Default to full apply
            cmd_apply
            ;;
        init)
            cmd_init
            ;;
        validate)
            cmd_validate
            ;;
        plan)
            cmd_plan
            ;;
        apply)
            cmd_apply
            ;;
        destroy)
            cmd_destroy
            ;;
        outputs)
            cmd_outputs
            ;;
        status)
            cmd_status
            ;;
        logs)
            cmd_logs
            ;;
        smoke)
            cmd_smoke
            ;;
        github-env)
            QUIET_MODE=true
            cmd_github_env
            ;;
        # Legacy flags for backward compatibility
        --create-tfvars)
            create_tfvars
            ;;
        --preflight-only)
            shift
            PREFLIGHT_ONLY=true
            check_tools
            check_docker_running
            load_config
            check_aws_credentials
            check_github_login
            ok "Preflight passed. Your machine is ready. Run ./deploy.sh to deploy."
            ;;
        --skip-tests)
            SKIP_TESTS=true
            cmd_apply "${@:2}"
            ;;
        --destroy)
            cmd_destroy
            ;;
        --alert-email)
            ALERT_EMAIL="$2"
            shift 2
            cmd_apply "${@}"
            ;;
        --aws-profile)
            AWS_PROFILE="$2"
            export AWS_PROFILE
            shift 2
            main "${@}"
            ;;
        *)
            die "Unknown command or option: $command. Run ./deploy.sh for full deploy, or see the script header for available commands."
            ;;
    esac
}

main "$@"
