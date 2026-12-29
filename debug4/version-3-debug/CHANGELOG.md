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
