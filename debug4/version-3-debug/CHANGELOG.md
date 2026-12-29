# CHANGELOG — Version 3 Engineering History

All code modifications are recorded here. Never overwrite — always append.

---

## 2026-12-29 00:00 — Version 3 Initialized

**Summary**: Version 3 engineering workspace created. Starting from the refactored deploy.sh (v2 output) with a clean AWS environment (no infrastructure deployed).

**Starting State**:
- deploy.sh: 677 lines, refactored with 12 step functions (uncommitted)
- terraform/modules/ecr/main.tf: added `force_delete = true` (uncommitted)
- AWS: empty (no ECR, no ECS, no TF state)
- Credentials: working (account 386986622779, profile bluegreen)
- terraform.tfvars: configured (project_name=bluegreen2, region=us-east-2)

**Uncommitted Changes Inherited from V2**:
- deploy.sh: 326 insertions, 521 deletions (full refactor)
- terraform/modules/ecr/main.tf: 11-line diff (force_delete + comments)

---

## 2026-12-29 00:10 — Fix KI-001: Dead help text after die()

**File**: deploy.sh
**Function**: main() — unknown-command branch
**Reason**: `die()` calls `exit 1`, so help text after it was unreachable dead code.
**Root Cause**: die() exits immediately; echo statements after it never execute.
**Previous Behaviour**: `./deploy.sh badcmd` → error message only, no help text.
**New Behaviour**: Error message + full command list + exit 1.
**Expected Outcome**: Users see available commands when they mistype.
**Validation**: `bash -n deploy.sh` → SYNTAX OK
**Status**: PASS

---

## 2026-12-29 00:11 — Fix KI-002: Remove dead quiet_print() and QUIET_MODE

**File**: deploy.sh
**Function**: quiet_print() (removed), QUIET_MODE variable (removed)
**Reason**: Function defined but never called; variable set but never read.
**Root Cause**: All callers removed during v2 refactor; definitions left behind.
**Previous Behaviour**: Dead code present (no functional impact).
**New Behaviour**: Clean codebase, no unused functions or variables.
**Expected Outcome**: Smaller, cleaner script.
**Validation**: `grep QUIET_MODE deploy.sh` → no matches. `bash -n deploy.sh` → SYNTAX OK
**Status**: PASS

---

## 2026-12-29 00:12 — Fix KI-003: Remove duplicate load_config calls

**File**: deploy.sh
**Function**: main() — init and plan branches
**Reason**: main() called load_config/derive_resource_names before dispatching, but cmd_init() and cmd_plan() also called them internally.
**Root Cause**: Refactor left duplicate calls in both main() and the command functions.
**Previous Behaviour**: load_config called twice per invocation for init/plan.
**New Behaviour**: load_config called once (inside cmd_init/cmd_plan).
**Expected Outcome**: Cleaner control flow, no redundant work.
**Validation**: `bash -n deploy.sh` → SYNTAX OK
**Status**: PASS

---

## 2026-12-29 00:13 — Fix KI-004: Stop suppressing terraform init errors in cmd_plan()

**File**: deploy.sh
**Function**: cmd_plan()
**Reason**: `terraform init > /dev/null 2>&1` hid init failures, causing confusing plan errors.
**Root Cause**: Carried over from v1 — silent init before plan.
**Previous Behaviour**: terraform init errors hidden; terraform plan fails with confusing message.
**New Behaviour**: Init errors shown; explicit `die "terraform init failed"` on failure.
**Expected Outcome**: Clear error messages when init fails during plan.
**Validation**: `bash -n deploy.sh` → SYNTAX OK
**Status**: PASS

---

## 2026-12-29 00:15 — Phase 1: Commit & Push

**Commit**: cac87e5
**Branch**: main
**Files**: deploy.sh (327+, 530-), terraform/modules/ecr/main.tf (11 lines changed)
**Push**: origin/main — successful
**Working tree**: clean (only untracked debug4/ and imp_DEPLOY_QUICK_START.md remain)

---

## 2026-12-29 00:20 — Phase 2: First Deployment SUCCESS

**Command**: `./deploy.sh apply --skip-tests`
**Result**: All 12 steps completed successfully. Full infrastructure created.
**Resources**: 27 terraform resources (VPC, ALB, ECS, ECR, CodeDeploy, IAM, Monitoring)
**ECS**: bluegreen2-service ACTIVE, 2/2 tasks running
**Endpoints**: /health=200, /metrics=200, /api/info=200
**App URL**: http://bluegreen2-alb-1270029845.us-east-2.elb.amazonaws.com
**Dashboard**: https://us-east-2.console.aws.amazon.com/cloudwatch/home?region=us-east-2#dashboards:name=bluegreen2-dashboard

**Note**: Tool reported exit code 1 due to output character limit truncation (not a script failure). Verified independently via smoke/status/outputs commands.

**Subcommand Verification**:
- `./deploy.sh smoke` → PASS
- `./deploy.sh status` → PASS
- `./deploy.sh outputs` → PASS

**Full output saved**: outputs/first-deployment-results.txt

---

## 2026-12-29 00:30 — Phase 3: Destroy Test SUCCESS

**Command**: `echo "DELETE" | ./deploy.sh destroy`
**Result**: 36 resources destroyed. Clean slate.
**Verification**: ECR=empty, ECS=empty, TF state=0 resources
**ECR force_delete**: Worked correctly — repo deleted with images inside, no manual cleanup needed.

---

## 2026-12-29 00:35 — Phase 4: Redeploy After Destroy SUCCESS

**Command**: `./deploy.sh apply --skip-tests`
**Result**: All 12 steps completed. Fresh infrastructure created.
**New App URL**: http://bluegreen2-alb-561635871.us-east-2.elb.amazonaws.com (new ALB DNS as expected)
**ECS**: 2/2 running immediately
**Smoke**: /health=200, /metrics=200, /api/info=200
**Note**: New ALB URL is expected — destroy removes the ALB, recreate gives new DNS.

---

## 2026-12-29 00:40 — Idempotency Test SUCCESS

**Command**: `./deploy.sh apply --skip-tests` on running infrastructure
**Result**: All 12 steps completed with zero changes.
**Terraform**: "No changes. 0 added, 0 changed, 0 destroyed" (both ECR target and full apply)
**Docker**: All layers cached (instant build)
**ECS**: Already 2/2 stable (no restart)
**Smoke**: All endpoints 200

---

## 2026-12-29 00:45 — All Subcommands Verified

All 11 commands tested and passing:

| Command | Result |
|---------|--------|
| apply | PASS |
| apply --skip-tests | PASS |
| destroy | PASS |
| validate | PASS |
| plan | PASS |
| init | PASS |
| outputs | PASS |
| status | PASS |
| logs | PASS (tails correctly, killed by timeout) |
| smoke | PASS |
| github-env | PASS |
| (unknown command) | PASS (shows help text + exit 1 — KI-001 fix confirmed) |

**test_url port 9000**: Returns 503 — correct (green listener, no green deployment active).

**Full results saved**: outputs/subcommand-test-results.txt

---

## 2026-12-29 00:50 — Add --help flag and usage() function

**File**: deploy.sh
**Function**: usage() (new), main() (updated)
**Reason**: Users need `--help` to discover available commands.
**Previous Behaviour**: `./deploy.sh --help` → "Unknown command" + help text + exit 1.
**New Behaviour**: `--help`, `-h`, `help` all print usage and exit 0. Unknown commands still show help but exit 1.
**Validation**: All three help variants work. `bash -n deploy.sh` → SYNTAX OK.
**Status**: PASS

---

## 2026-12-29 00:51 — Update terraform.tfvars.example

**File**: terraform/terraform.tfvars.example
**Reason**: Old example had outdated references (old `--skip-tests` format, mentions "push code to main").
**New Behaviour**: Clean example with correct v3 command format and minimal comments.
**Status**: PASS

---

## 2026-12-29 01:00 — Green Deployment: Fix CODE_DEPLOY incompatibility

**Files**: terraform/modules/ecs/main.tf, deploy.sh
**Reason**: Changing `app_color` in tfvars and running `terraform apply` fails because ECS services with CODE_DEPLOY deployment controller cannot have their load_balancer or task_definition updated via terraform. Must go through CodeDeploy.

**Root Cause**: The ECS service uses `deployment_controller { type = "CODE_DEPLOY" }`. AWS blocks terraform from modifying `load_balancer` and `task_definition` on such services. The proper mechanism is to create a new task definition revision via terraform, then trigger a CodeDeploy deployment.

**Changes Made**:

1. **terraform/modules/ecs/main.tf — Add environment variables to task definition**:
   - Added `environment` block with `APP_COLOR`, `APP_VERSION`, `ENVIRONMENT` to container definition
   - Previously, the app always defaulted to `APP_COLOR=blue` (env var was never set by terraform)

2. **terraform/modules/ecs/main.tf — Add lifecycle ignore_changes**:
   - Added `lifecycle { ignore_changes = [load_balancer, task_definition] }` to `aws_ecs_service.app`
   - Prevents terraform from trying to update the service directly (CodeDeploy manages this)

3. **deploy.sh — Add step_codedeploy() function (Step 9)**:
   - Gets latest task definition ARN from AWS
   - Creates AppSpec JSON for ECS CodeDeploy deployment
   - Triggers `aws deploy create-deployment` with the new task definition
   - Polls deployment status until Succeeded/Failed/Stopped
   - Pipeline is now 13 steps (was 12)
   - Step numbers shifted: get_outputs=10, wait_ecs=11, smoke=12, summary=13

**Validation**: Changed app_color to "green", ran `./deploy.sh apply --skip-tests`:
- Terraform created new task definition revision with APP_COLOR=green
- CodeDeploy deployment d-YSBFQHVCM triggered and Succeeded
- `/api/info` returns `{"color":"green","environment":"production"}`
- `/health` returns `{"color":"green"}`
- Blue-green swap confirmed working

**Status**: PASS

---

## 2026-12-29 01:05 — Revert app_color to blue (default)

**File**: terraform/terraform.tfvars
**Reason**: Green deployment test completed. Reverting to blue as the default starting color.
**Status**: DONE

---

## 2026-12-29 01:10 — Rewrite README.md for v3 interface

**File**: README.md
**Reason**: README was completely outdated — referenced PowerShell, Windows, `deploy.ps1`, manual terraform steps, old project name "bluegreen", branch-based deployment workflow, and `--create-tfvars` flag that no longer exists.
**Previous Behaviour**: 458 lines of outdated Windows/PowerShell instructions with manual terraform steps.
**New Behaviour**: Clean README matching v3 single-script interface. Covers: quick start, all commands, 13-step pipeline, blue-green swap instructions, configuration, resource table, app endpoints, local dev, project layout, troubleshooting.
**Status**: DONE

---

## 2026-12-29 01:20 — Fix KI-007: ALB listeners need lifecycle ignore_changes

**Files**: terraform/modules/alb/main.tf
**Reason**: After CodeDeploy swaps listener target groups, terraform sees drift and reverts them on next apply. This causes CodeDeploy to fail with `ELASTIC_LOAD_BALANCING_INVALID` because the primary taskset target group is no longer behind the expected listener.

**Root Cause**: CodeDeploy swaps the prod and test listeners' default_action target_group_arn during deployment. Without `lifecycle { ignore_changes = [default_action] }`, terraform "corrects" the drift back to the hardcoded values, breaking the relationship between listeners and task sets.

**Incident**: CodeDeploy deployment d-AZ3MS5VCM failed immediately after terraform swapped the prod listener back to blue TG. App went 503. Fixed by manually pointing prod listener back to green TG, then adding lifecycle ignore_changes.

**Changes**:
- Added `lifecycle { ignore_changes = [default_action] }` to both `aws_lb_listener.prod` and `aws_lb_listener.test`

**Validation**: Re-ran `./deploy.sh apply --skip-tests`:
- Terraform: "No changes. 0 added, 0 changed, 0 destroyed" (didn't touch listeners)
- CodeDeploy d-2RMZM5O2A: Succeeded (~3 min)
- `/api/info` returns `"color":"green","environment":"production"`
- All endpoints 200, ECS 2/2 ACTIVE

**Status**: PASS

---

## 2026-12-29 01:30 — Fix KI-008: deploy.sh fails in CI with --profile bluegreen

**File**: deploy.sh
**Reason**: GitHub Actions CI runs all failed with `The config profile (bluegreen) could not be found`. The `deploy.sh` script hardcodes `--profile "$AWS_PROFILE"` on every AWS CLI call, but in CI the OIDC credentials are injected as environment variables — no named profile exists.

**Root Cause**: `derive_resource_names()` calls `aws sts get-caller-identity --profile bluegreen` which fails on the GitHub Actions runner. The workflow's `./deploy.sh github-env` step calls this function.

**Fix**: Replaced `--profile "$AWS_PROFILE"` with a conditional `PROFILE_FLAG` bash array:
- Local: `PROFILE_FLAG=(--profile "$AWS_PROFILE")` — uses the named profile
- CI (`$GITHUB_ACTIONS` set): `PROFILE_FLAG=()` — expands to nothing, uses env var creds
- All 15+ `--profile "$AWS_PROFILE"` usages replaced with `"${PROFILE_FLAG[@]}"`

**Affected CI Runs**:
- Run 52500810639 (86e969d): profile not found → FIXED by this change
- Run 52498785718 (6c5305e): profile not found → FIXED by this change
- Run 52493192821 (cac87e5): different issue (OIDC token validation) → pre-existing

**Local Validation**: `./deploy.sh validate` → PASS, `./deploy.sh smoke` → PASS
**Status**: PASS (pending CI verification after commit+push)

---
