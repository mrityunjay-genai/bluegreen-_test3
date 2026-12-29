# KNOWN ISSUES — Version 3

---

## KI-001: Dead code after die() in unknown-command branch

**Description**: Help text on lines 662-673 of deploy.sh is unreachable because `die()` calls `exit 1`.

**Symptoms**: Running `./deploy.sh badcommand` prints the error but NOT the available commands list.

**Root Cause**: `die()` exits immediately. The echo statements after it never execute.

**Status**: RESOLVED — See CHANGELOG 2026-12-29 00:10

**Priority**: HIGH (must fix before commit)

**Related Files**: deploy.sh lines 659-673

**Fix Applied**: Replaced `die()` with inline error + help text + `exit 1`.

---

## KI-002: quiet_print() is dead code

**Description**: Function `quiet_print()` defined on lines 61-64 but never called anywhere.

**Symptoms**: No functional impact — it's just unused code.

**Root Cause**: All callers were removed during v2 refactor but the function definition was left behind.

**Status**: RESOLVED — See CHANGELOG 2026-12-29 00:11

**Priority**: MEDIUM (cleanup before commit)

**Related Files**: deploy.sh lines 61-64

**Fix Applied**: Removed quiet_print() and all QUIET_MODE references.

---

## KI-003: Double load_config calls for init and plan commands

**Description**: `main()` calls `load_config` before dispatching to `cmd_init()` and `cmd_plan()`, but both functions also call `load_config` internally.

**Symptoms**: No functional impact — `load_config` is idempotent (re-reads same values).

**Root Cause**: Refactor left duplicate calls: main() pre-loads config AND the functions do it too.

**Status**: RESOLVED — See CHANGELOG 2026-12-29 00:12

**Priority**: MEDIUM (cleanup)

**Related Files**: deploy.sh lines 230, 245-246, 632, 636-637

**Fix Applied**: Removed duplicate calls from main(). Functions handle their own config loading.

---

## KI-004: cmd_plan() suppresses terraform init output

**Description**: Line 250 runs `terraform init -input=false > /dev/null 2>&1` which suppresses init errors.

**Symptoms**: If terraform init fails during `./deploy.sh plan`, the error is hidden and `terraform plan` will fail with a confusing message.

**Root Cause**: Carried over from v1 — silent init before plan.

**Status**: RESOLVED — See CHANGELOG 2026-12-29 00:13

**Priority**: MEDIUM

**Related Files**: deploy.sh line 250

**Fix Applied**: Replaced `> /dev/null 2>&1` with `|| die "terraform init failed"`.

---

## KI-005: CODE_DEPLOY blocks terraform from updating ECS service

**Description**: Changing `app_color` in terraform.tfvars and running `terraform apply` fails because the ECS service uses `deployment_controller { type = "CODE_DEPLOY" }`, which blocks terraform from modifying `load_balancer` and `task_definition`.

**Symptoms**: `InvalidParameterException: Unable to update load balancers/task definition on services with a CODE_DEPLOY deployment controller.`

**Root Cause**: AWS CodeDeploy exclusively manages traffic routing and task definition updates for ECS services with CODE_DEPLOY controller. Terraform cannot make these changes directly.

**Status**: RESOLVED — See CHANGELOG 2026-12-29 01:00

**Priority**: HIGH (blocked green deployment test)

**Related Files**: terraform/modules/ecs/main.tf, deploy.sh

**Fix Applied**:
1. Added `lifecycle { ignore_changes = [load_balancer, task_definition] }` to ECS service
2. Added `step_codedeploy()` to deploy.sh — triggers CodeDeploy deployment after terraform creates new task definition
3. Added `environment` block to task definition (APP_COLOR, APP_VERSION, ENVIRONMENT)

---

## KI-006: APP_COLOR environment variable never set in task definition

**Description**: The app reads `APP_COLOR` from environment (`os.getenv("APP_COLOR", "blue")`) but the ECS task definition had no `environment` block. App always defaulted to blue.

**Symptoms**: Changing `app_color` in terraform.tfvars had no effect on the running app's displayed color.

**Root Cause**: The terraform ECS module container_definitions never included environment variables.

**Status**: RESOLVED — See CHANGELOG 2026-12-29 01:00

**Priority**: HIGH (core blue-green feature broken)

**Related Files**: terraform/modules/ecs/main.tf, app/main.py

**Fix Applied**: Added `environment` block with APP_COLOR, APP_VERSION, ENVIRONMENT to the container definition.

---

## KI-007: Terraform reverts CodeDeploy listener swaps, breaking deployments

**Description**: After CodeDeploy swaps the ALB listener target groups (blue↔green), terraform sees drift and reverts them on next `terraform apply`. This causes the next CodeDeploy deployment to fail with `ELASTIC_LOAD_BALANCING_INVALID`.

**Symptoms**: CodeDeploy fails immediately with "Primary taskset target group must be behind listener". App goes 503 because the listener no longer points to the target group where tasks are registered.

**Root Cause**: The prod and test listeners in `terraform/modules/alb/main.tf` had hardcoded `target_group_arn` values (prod→blue, test→green) with no lifecycle ignore. CodeDeploy swaps these during deployment, but terraform "corrects" the drift back to the hardcoded values.

**Status**: RESOLVED — See CHANGELOG 2026-12-29 01:20

**Priority**: CRITICAL (caused 503 outage during deployment)

**Related Files**: terraform/modules/alb/main.tf

**Fix Applied**: Added `lifecycle { ignore_changes = [default_action] }` to both `aws_lb_listener.prod` and `aws_lb_listener.test`. Terraform now creates the initial listener config but lets CodeDeploy manage the target group swaps afterward.

**Incident Details**: Deployment d-AZ3MS5VCM failed. App was 503 until manually fixed by pointing prod listener back to green TG. After the lifecycle fix, deployment d-2RMZM5O2A succeeded.

---

## KI-008: deploy.sh --profile bluegreen fails in GitHub Actions CI

**Description**: All GitHub Actions CI runs (last 3) fail at the `./deploy.sh github-env` step because `--profile bluegreen` is hardcoded but the named profile doesn't exist on the CI runner. OIDC credentials are injected as environment variables, not as a named AWS profile.

**Symptoms**: `aws: [ERROR]: The config profile (bluegreen) could not be found` → exit code 255

**Root Cause**: `deploy.sh` line 26 sets `AWS_PROFILE=bluegreen` and all AWS CLI calls use `--profile "$AWS_PROFILE"`. In GitHub Actions, `aws-actions/configure-aws-credentials` sets `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` as env vars — no named profile is created.

**Status**: RESOLVED — See CHANGELOG 2026-12-29 01:30

**Priority**: HIGH (all CI deployments broken)

**Related Files**: deploy.sh

**Fix Applied**: Replaced all `--profile "$AWS_PROFILE"` with a conditional `PROFILE_FLAG` bash array. In CI (`$GITHUB_ACTIONS` set), the array is empty so no `--profile` flag is passed. Locally, it expands to `--profile bluegreen`.

---
