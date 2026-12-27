#!/usr/bin/env bash
################################################################################
# Validate Configuration - Check that terraform.tfvars matches git and workflow
################################################################################

set -euo pipefail

# Get repo root - handles both direct script execution and sourcing
if [[ -n "${BASH_SOURCE[0]:-}" ]]; then
    REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
else
    REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
fi
TF_DIR="$REPO_ROOT/terraform"
WORKFLOW_FILE="$REPO_ROOT/.github/workflows/deploy.yml"

# Color codes
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

# Counters
PASSED=0
FAILED=0
WARNINGS=0

pass() {
    echo -e "${GREEN}✓${NC} $1"
    ((PASSED+=1))
}

fail() {
    echo -e "${RED}✗${NC} $1"
    ((FAILED+=1))
}

warn() {
    echo -e "${YELLOW}⚠${NC} $1"
    ((WARNINGS+=1))
}

echo ""
echo "Validating Blue-Green Deployment Configuration"
echo "=============================================="
echo ""

# Check 1: terraform.tfvars exists
echo "Check 1: terraform.tfvars exists"
if [[ -f "$TF_DIR/terraform.tfvars" ]]; then
    pass "terraform/terraform.tfvars found"
else
    fail "terraform/terraform.tfvars not found"
    echo "  Run: cp terraform/terraform.tfvars.example terraform/terraform.tfvars"
    exit 1
fi

# Check 2: Extract github_repo from tfvars
echo ""
echo "Check 2: Extracting configuration from terraform.tfvars"
GITHUB_REPO=$(grep "^github_repo = " "$TF_DIR/terraform.tfvars" 2>/dev/null | cut -d'"' -f2 || echo "")
if [[ -z "$GITHUB_REPO" ]]; then
    fail "github_repo not found in terraform.tfvars"
    exit 1
fi
pass "github_repo: $GITHUB_REPO"

# Check 3: Verify github_repo format
echo ""
echo "Check 3: Validating github_repo format"
if [[ $GITHUB_REPO =~ ^[a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+$ ]]; then
    pass "github_repo format valid (owner/repo)"
else
    fail "github_repo format invalid. Expected format: owner/repo (got: $GITHUB_REPO)"
    exit 1
fi

# Check 4: Extract project_name from tfvars if set, or derive it
echo ""
echo "Check 4: Determining project_name"
PROJECT_NAME_TFVARS=$(grep "^project_name = " "$TF_DIR/terraform.tfvars" 2>/dev/null | cut -d'"' -f2 || echo "")
if [[ -z "$PROJECT_NAME_TFVARS" ]]; then
    # Auto-derive from github_repo
    PROJECT_NAME=$(echo "$GITHUB_REPO" | sed 's|/|-|g')
    pass "project_name auto-derived: $PROJECT_NAME (from github_repo)"
else
    PROJECT_NAME="$PROJECT_NAME_TFVARS"
    pass "project_name explicitly set: $PROJECT_NAME"
fi

# Check 5: Verify git remote matches terraform.tfvars
echo ""
echo "Check 5: Verifying git repository matches terraform.tfvars"
GIT_REMOTE=$(cd "$REPO_ROOT" && git config --get remote.origin.url 2>/dev/null || echo "")
if [[ -z "$GIT_REMOTE" ]]; then
    warn "Could not determine git remote URL"
else
    # Extract owner/repo from SSH or HTTPS URL
    # SSH: git@github.com:owner/repo.git → owner/repo
    # HTTPS: https://github.com/owner/repo.git → owner/repo
    # GIT_REPO=$(echo "$GIT_REMOTE" | sed -E 's|.*[:/]([^/]+)/([^/]+?)(\.git)?$|\1/\2|')
    # GIT_REPO=$(echo "$GIT_REMOTE" | sed -E 's|.*[:/]([^/]+)/([^/]+)(\.git)?$|\1/\2|')
    GIT_REPO=$(echo "$GIT_REMOTE" \
    | sed -E 's#\.git$##' \
    | sed -E 's#.*github[^:/]*[:/]##')
    
    if [[ "$GIT_REPO" == "$GITHUB_REPO" ]]; then
        pass "git remote matches terraform.tfvars: $GIT_REPO"
    else
        warn "git remote ($GIT_REPO) differs from terraform.tfvars ($GITHUB_REPO)"
        warn "  This is OK if you forked the repository with a different name"
        warn "  GitHub Actions will only work if you match your actual repository"
    fi
fi

# Check 6: Terraform outputs
echo ""
echo "Check 6: Checking Terraform outputs"
if cd "$TF_DIR" && terraform validate > /dev/null 2>&1; then
    pass "terraform files are valid"
    
    # Try to get outputs if terraform has been initialized
    if [[ -f "$TF_DIR/.terraform/terraform.tfstate" ]]; then
        ECR_NAME=$(terraform output -raw ecr_repository_name 2>/dev/null || echo "")
        if [[ -n "$ECR_NAME" ]]; then
            pass "ECR repository name: $ECR_NAME"
            EXPECTED_ECR_NAME="${PROJECT_NAME}-app"

            if [[ "$ECR_NAME" == "$EXPECTED_ECR_NAME" ]]; then
                pass "ECR repository name matches expected naming"
            else
                fail "ECR repository name should be '$EXPECTED_ECR_NAME' but found '$ECR_NAME'"
                exit 1
            fi
        fi
    fi
else
    warn "Terraform validation failed (might need 'terraform init')"
fi

# Check 7: Validate deploy.sh does not source terraform.tfvars
echo ""
echo "Check 7: Validating deploy.sh HCL handling"
DEPLOY_SH="$REPO_ROOT/deploy.sh"
if [[ -f "$DEPLOY_SH" ]]; then
    if grep -q "source.*terraform\.tfvars\|eval.*terraform\.tfvars" "$DEPLOY_SH"; then
        fail "deploy.sh incorrectly sources terraform.tfvars (HCL syntax, not Bash)"
        echo "  terraform.tfvars must be parsed safely using grep/sed, never executed"
        exit 1
    else
        pass "deploy.sh correctly avoids sourcing terraform.tfvars"
    fi
else
    fail "deploy.sh not found: $DEPLOY_SH"
    exit 1
fi

# Check 8: Workflow uses Terraform outputs
# =============================================================================
# Check 8: Workflow uses deploy.sh as Single Source of Truth
# =============================================================================
echo ""
echo "Check 8: Verifying GitHub Actions workflow uses deploy.sh"

if [[ -f "$WORKFLOW_FILE" ]]; then

    # -------------------------------------------------------------------------
    # Workflow must use deploy.sh as the Single Source of Truth
    # -------------------------------------------------------------------------
    if grep -q "./deploy.sh github-env" "$WORKFLOW_FILE"; then
        pass "Workflow loads configuration from deploy.sh"
    else
        fail "Workflow does not use deploy.sh github-env"
        exit 1
    fi

    # -------------------------------------------------------------------------
    # Workflow must make deploy.sh executable
    # -------------------------------------------------------------------------
    if grep -q "chmod +x deploy.sh" "$WORKFLOW_FILE"; then
        pass "Workflow makes deploy.sh executable"
    else
        fail "Workflow does not make deploy.sh executable"
        exit 1
    fi

    # -------------------------------------------------------------------------
    # Workflow must export deploy.sh output to GitHub Actions
    # -------------------------------------------------------------------------
    if grep -q 'github-env >> "\$GITHUB_OUTPUT"' "$WORKFLOW_FILE"; then
        pass "Workflow exports deploy.sh configuration to GITHUB_OUTPUT"
    else
        fail "Workflow does not export deploy.sh output to GITHUB_OUTPUT"
        exit 1
    fi

    # -------------------------------------------------------------------------
    # Workflow must NOT derive resource names itself
    # -------------------------------------------------------------------------
    if grep -Eq \
'PROJECT_NAME=.*sed|PROJECT_NAME=.*tr|GITHUB_REPO=.*sed|ECR_REPOSITORY=.*-app|ECS_CLUSTER=.*-cluster|TASK_FAMILY=.*-app|CODEDEPLOY_APP=.*-app|CODEDEPLOY_GROUP=.*-dg' \
"$WORKFLOW_FILE"; then
        fail "Workflow still derives resource names internally"
        exit 1
    else
        pass "Workflow does not derive resource names internally"
    fi

    # -------------------------------------------------------------------------
    # Required outputs from deploy.sh github-env
    # -------------------------------------------------------------------------
    REQUIRED_OUTPUTS=(
    ECR_REPOSITORY
    ECS_CLUSTER
    ECS_SERVICE
    TASK_FAMILY
    CODEDEPLOY_APP
    CODEDEPLOY_GROUP
)

for output in "${REQUIRED_OUTPUTS[@]}"; do
    if grep -q "steps.terraform.outputs.${output}" "$WORKFLOW_FILE"; then
        pass "Output '${output}' referenced"
    else
        fail "Missing output '${output}'"
        exit 1
    fi
done

if grep -Eq "CONTAINER_NAME:[[:space:]]*app" "$WORKFLOW_FILE"; then
    pass "Workflow defines CONTAINER_NAME environment variable"
else
    fail "Workflow missing CONTAINER_NAME environment variable"
    exit 1
fi

else
    fail "GitHub Actions workflow not found: $WORKFLOW_FILE"
    exit 1
fi

# Summary
echo ""
echo "=============================================="
echo "Validation Summary"
echo "=============================================="
echo -e "Passed:  ${GREEN}$PASSED${NC}"
echo -e "Failed:  ${RED}$FAILED${NC}"
echo -e "Warnings: ${YELLOW}$WARNINGS${NC}"
echo ""

if [[ $FAILED -gt 0 ]]; then
    echo -e "${RED}Configuration has errors - fix them before deploying${NC}"
    exit 1
elif [[ $WARNINGS -gt 0 ]]; then
    echo -e "${YELLOW}Configuration has warnings - review them${NC}"
    exit 0
else
    echo -e "${GREEN}All validations passed!${NC}"
    exit 0
fi
