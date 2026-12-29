# ARCHITECTURE DECISIONS — Version 3

---

## AD-001: Single deploy.sh Entry Point

**Decision**: All deployment operations go through deploy.sh. No manual terraform, docker, or AWS CLI commands.

**Problem**: Users had to run multiple commands in sequence, with knowledge of which resources needed to exist first.

**Alternatives Considered**:
- Makefile with targets
- Separate scripts per phase
- CI-only deployment

**Why This Solution**: A single script with subcommands (apply, destroy, plan, etc.) is the simplest interface for new users. The script internally handles ordering, dependencies, and error recovery.

**Benefits**: One command to deploy, one command to destroy. Idempotent. Self-documenting via `--help`.

**Trade-offs**: Script is ~680 lines. Complex for a bash script but acceptable since it replaces 5+ manual commands.

---

## AD-002: ECR-First Terraform Bootstrap

**Decision**: Create ECR repository via `terraform apply -target=module.ecr.aws_ecr_repository.app` before Docker build, then run full `terraform apply` after Docker push.

**Problem**: Terraform needs a Docker image in ECR for the ECS task definition, but ECR doesn't exist yet on first deploy.

**Alternatives Considered**:
- Dummy/placeholder image in task definition
- Two separate Terraform configurations
- Create ECR via AWS CLI outside Terraform

**Why This Solution**: Keeps ECR in Terraform state (single source of truth). The `-target` flag is the standard Terraform pattern for bootstrap dependencies.

**Benefits**: Clean state management. No resources outside Terraform. Idempotent — running target after ECR exists is a no-op.

**Trade-offs**: Two terraform apply calls per deployment (target + full). Acceptable overhead.

---

## AD-003: force_delete on ECR

**Decision**: ECR repository has `force_delete = true`.

**Problem**: `terraform destroy` fails with `RepositoryNotEmptyException` if ECR contains images.

**Why**: Eliminates the need for custom AWS CLI cleanup during destroy. `./deploy.sh destroy` just calls `terraform destroy` — nothing else needed.

**Benefits**: Destroy is a single terraform command. No custom cleanup logic.

**Trade-offs**: Accidental destroy deletes all images. Acceptable for a learning/template project; production would use lifecycle policies instead.

---

## AD-004: Removed GitHub Actions Dependency from deploy.sh

**Decision**: deploy.sh does NOT commit code, push to GitHub, or watch GitHub Actions runs.

**Problem**: The v1 script mixed infrastructure provisioning with CI/CD pipeline watching — 100+ lines of git/GitHub logic.

**Why**: Infrastructure deployment must be independent of the CI/CD platform. A template should work with any CI system.

**Benefits**: Faster deploys (no GitHub Actions wait). Works without GitHub. Cleaner separation of concerns.

**Trade-offs**: Users must commit/push code themselves. GitHub Actions integration is handled separately.

---

## AD-005: 13-Step Modular Pipeline (was 12)

**Decision**: cmd_apply() calls 13 discrete step functions instead of containing all logic inline.

**Problem**: The v1 cmd_apply() was 230 lines with mixed concerns.

**Why**: Each step has a single responsibility. Easier to debug, test, and modify.

**Steps**: tests → terraform init → create ECR → verify ECR → docker login → docker build → docker push → terraform apply → **CodeDeploy** → get outputs → wait ECS → smoke tests → summary

**Benefits**: Can isolate failures to specific steps. Can add/remove steps without touching others.

**Trade-offs**: More function definitions. Acceptable for clarity.

---

## AD-006: CodeDeploy for Task Definition Updates

**Decision**: Use CodeDeploy (not terraform) to deploy task definition changes to the ECS service.

**Problem**: ECS services with `deployment_controller { type = "CODE_DEPLOY" }` block terraform from updating `load_balancer` and `task_definition`. Running `terraform apply` after changing `app_color` fails with `InvalidParameterException`.

**Alternatives Considered**:
- Remove CODE_DEPLOY controller and use ECS rolling updates (loses blue-green)
- Use `terraform taint` to force recreate the service (downtime)
- Manage task definition outside terraform (splits state)

**Why This Solution**: Terraform creates the task definition revision (with updated env vars). deploy.sh triggers a CodeDeploy deployment using the new revision. CodeDeploy handles the blue-green traffic swap. This is the AWS-intended workflow.

**Implementation**:
- `lifecycle { ignore_changes = [load_balancer, task_definition] }` on ECS service
- `step_codedeploy()` in deploy.sh creates an AppSpec and calls `aws deploy create-deployment`
- Polls deployment status until Succeeded/Failed

**Benefits**: Proper blue-green deployment with zero downtime. Auto-rollback on failure. Test traffic route on port 9000 during deployment.

**Trade-offs**: Deployment takes ~2 minutes (CodeDeploy spin-up + health checks + termination wait). Requires CodeDeploy IAM permissions.

---

## AD-007: Environment Variables in Task Definition

**Decision**: Pass `APP_COLOR`, `APP_VERSION`, and `ENVIRONMENT` as environment variables in the ECS task definition.

**Problem**: The app reads `APP_COLOR` from `os.getenv("APP_COLOR", "blue")` but terraform never set it. The app always showed blue regardless of the terraform `app_color` variable.

**Why**: Environment variables in the task definition are the standard ECS mechanism for runtime configuration. The terraform variable now flows through to the running container.

**Benefits**: Changing `app_color` in terraform.tfvars actually changes what the app displays. Visible in `/api/info` and `/health` responses.

---

## AD-008: Listener lifecycle ignore_changes for CodeDeploy Compatibility

**Decision**: Both ALB listeners (prod and test) have `lifecycle { ignore_changes = [default_action] }`.

**Problem**: CodeDeploy swaps listener target groups during blue-green deployment. Without lifecycle ignore, terraform sees this as drift and reverts it on next apply, breaking the deployment and causing 503 errors.

**Incident**: Deployment d-AZ3MS5VCM failed because terraform had reverted the prod listener from green TG (where CodeDeploy put it) back to blue TG (where terraform wanted it). App was 503 until manually fixed.

**Why This Solution**: The initial listener→TG mapping (prod→blue, test→green) is only needed at creation time. After that, CodeDeploy exclusively manages which listener points to which target group. Terraform must not interfere.

**Resources with lifecycle ignore_changes**:
- `module.alb.aws_lb_listener.prod` → ignore `[default_action]`
- `module.alb.aws_lb_listener.test` → ignore `[default_action]`
- `module.ecs.aws_ecs_service.app` → ignore `[load_balancer, task_definition]`

**Benefits**: Terraform and CodeDeploy don't fight. Deployments are reliable. No 503 incidents.

**Trade-offs**: Terraform can't reconfigure listeners after creation. Acceptable since CodeDeploy manages this.

---
