# SESSION NOTES — Version 3

Engineering notebook. Append only.

---

## Session 1 — 2026-12-29

### Investigation: Pre-deployment Code Audit

Reviewed the full refactored deploy.sh (677 lines) before first deployment.

**Bugs Found During Audit:**

1. **Dead code after die() on line 660-673**: `die()` calls `exit 1`, so the help text printed after it on the unknown-command branch never executes.

2. **`quiet_print()` is dead code (line 61-64)**: Function defined but never called anywhere in the refactored script. It was used in the pre-refactor version but all callers were removed.

3. **Double `load_config` calls for `init` and `plan` commands**: `main()` calls `load_config` before dispatching to `cmd_init()` (line 632) and `cmd_plan()` (lines 636-637), but those functions also call `load_config` internally (lines 230 and 245). Harmless but wasteful.

4. **`cmd_init()` has internal `load_config` call AND main() calls it too**: Lines 230 and 632 both call `load_config`.

**Observations:**
- Terraform outputs include `app_url`, `test_url`, `cloudwatch_dashboard_url`, `log_group_name` — all referenced by deploy.sh
- Test URL uses port 9000 (needs to verify ALB listener config)
- Dockerfile is clean: python:3.12-slim, uvicorn on port 8000
- ECR `force_delete = true` confirmed in terraform/modules/ecr/main.tf

**Commands Executed:**
```
bash -n deploy.sh                    → SYNTAX OK
git status                           → 2 modified files, 2 untracked
aws sts get-caller-identity          → account 386986622779
aws ecr describe-repositories        → empty
aws ecs list-clusters                → empty
terraform state list                 → empty
```

**Decisions:**
- Fix all 4 bugs before committing
- Commit refactored code before first deployment
- Run `./deploy.sh apply --skip-tests` for first deployment

**Remaining Work:**
- Fix bugs found in audit
- Commit + push
- First deployment
- Validate all 12 steps
- Test destroy
- Test redeploy after destroy

---

### Phase 1: Commit & Push — DONE

Committed cac87e5 with refactored deploy.sh + ECR force_delete fix. Pushed to origin/main.

### Phase 2: First Deployment — SUCCESS

Ran `./deploy.sh apply --skip-tests`. All 12 steps completed. 27 resources created.
App URL: http://bluegreen2-alb-1270029845.us-east-2.elb.amazonaws.com
ECS: 2/2 running. All endpoints healthy.

Independently verified with `./deploy.sh smoke`, `./deploy.sh status`, `./deploy.sh outputs`.

### Phase 3: Destroy — SUCCESS

Ran `echo "DELETE" | ./deploy.sh destroy`. 36 resources destroyed.
Verified clean slate: no ECR repos, no ECS clusters, empty TF state.
ECR `force_delete=true` worked — repo deleted with images inside, no manual cleanup.

### Phase 4: Redeploy After Destroy — SUCCESS

Ran `./deploy.sh apply --skip-tests` on clean slate. All 12 steps completed.
New ALB URL (expected — destroy removes ALB, recreate gives new DNS).
ECS: 2/2 running immediately. Smoke tests all PASS.

### Summary

All 4 deployment scenarios validated:
1. First deployment: PASS
2. Subcommand verification (smoke/status/outputs): PASS
3. Destroy: PASS (36 resources, ECR force_delete works)
4. Redeploy after destroy: PASS (fresh infrastructure, new ALB URL)

**Remaining at that point**: idempotency test, remaining subcommand tests, green deployment test.

---

### Idempotency Test — SUCCESS

Ran `./deploy.sh apply --skip-tests` on running infrastructure.
Terraform: "No changes. 0 added, 0 changed, 0 destroyed" (both ECR target and full apply).
Docker: All layers cached. ECS: Already 2/2 stable. Smoke: All 200.

### All Subcommands Verified — ALL PASS

| Command | Result |
|---------|--------|
| apply, apply --skip-tests | PASS |
| destroy | PASS |
| validate | PASS |
| plan | PASS |
| init | PASS |
| outputs | PASS |
| status | PASS |
| logs | PASS (tails correctly) |
| smoke | PASS |
| github-env | PASS |
| --help / -h / help | PASS (added this session) |
| (unknown command) | PASS (help text + exit 1) |

### Additional Improvements

- Added `usage()` function and `--help`/`-h`/`help` command
- Updated `terraform.tfvars.example` to match v3 command interface
- Committed as 86e969d, pushed to origin/main

### End-of-Session Status

**Infrastructure**: UP (bluegreen2, us-east-2, 2/2 ECS tasks)
**App URL**: http://bluegreen2-alb-561635871.us-east-2.elb.amazonaws.com
**Commits this session**: cac87e5 (refactor), 86e969d (--help + validation)

**All validations PASS**:
- First deployment ✓
- Idempotency ✓
- All 11 subcommands ✓
- Destroy ✓
- Redeploy after destroy ✓

**Remaining (low priority)**:
- Green deployment test (change app_color to green, redeploy)
- README update to match v3 interface
- Cleanup debug-2, debug-3 directories

---

### Green Deployment Test — SUCCESS (after fixes)

**Problem Discovered**: Changing `app_color` in terraform.tfvars and running `terraform apply` fails with:
```
InvalidParameterException: Unable to update load balancers on services with a CODE_DEPLOY deployment controller
```
And after fixing load_balancer:
```
InvalidParameterException: Unable to update task definition on services with a CODE_DEPLOY deployment controller
```

**Root Cause**: ECS services with `CODE_DEPLOY` deployment controller block terraform from modifying `load_balancer` and `task_definition`. Updates must go through CodeDeploy.

**Additional Issue**: The task definition never passed `APP_COLOR` env var to the container. The app always defaulted to blue via `os.getenv("APP_COLOR", "blue")`.

**Fixes Applied**:
1. Added `environment` block to ECS task definition (APP_COLOR, APP_VERSION, ENVIRONMENT)
2. Added `lifecycle { ignore_changes = [load_balancer, task_definition] }` to ECS service
3. Added `step_codedeploy()` to deploy.sh — triggers CodeDeploy deployment after terraform creates new task definition
4. Pipeline is now 13 steps (CodeDeploy is Step 9)

**Result**: Changed app_color to green → `./deploy.sh apply --skip-tests` → CodeDeploy deployment d-YSBFQHVCM succeeded → `/api/info` returns `"color":"green"`, `"environment":"production"`.

**Key Learning**: With CODE_DEPLOY deployment controller, the deployment flow is:
1. Terraform creates new task definition revision (with updated env vars)
2. CodeDeploy creates deployment using the new task definition + AppSpec
3. CodeDeploy manages the target group swap (blue → green)
4. Old tasks terminated after 1 minute (configured in deployment group)

Reverted app_color back to "blue" as default.

---

### Green Deployment Test (Session 2) — SUCCESS after KI-007 fix

**Goal**: Change app_color to green and monitor the full CI/CD pipeline.

**Problem Found (KI-007)**: After the previous session's successful CodeDeploy swap (d-YSBFQHVCM), the prod listener was pointing to green TG (CodeDeploy swapped it). When `terraform apply` ran, it saw drift and reverted the listener back to blue TG. This caused:
1. App went **503** (tasks on green TG, listener pointing to blue TG)
2. CodeDeploy d-AZ3MS5VCM **failed** immediately: "Primary taskset target group must be behind listener"

**Fix**: Added `lifecycle { ignore_changes = [default_action] }` to both prod and test listeners in terraform/modules/alb/main.tf. Manually fixed the broken listener via AWS CLI.

**Re-run Results**:
- Terraform: "No changes. 0 added, 0 changed, 0 destroyed" (didn't touch listeners)
- CodeDeploy d-2RMZM5O2A: **Succeeded** (~3 min)
- All endpoints 200, color=green, environment=production
- ECS: 2/2 ACTIVE
- CloudWatch: cpu-high=OK, app-errors=ALARM (expected from demo endpoint), others=INSUFFICIENT_DATA

**Updated Architecture Decision**: AD-008 added for listener lifecycle ignore_changes.

**README Rewrite**: Complete rewrite of README.md from 458-line Windows/PowerShell doc to clean v3 interface doc.

---
