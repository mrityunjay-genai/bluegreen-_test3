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

**Remaining**: idempotency test (run apply on running infra), remaining subcommand tests (validate, plan, logs, github-env), green deployment test.

---
