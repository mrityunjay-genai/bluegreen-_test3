# TODO — Version 3

---

## High Priority

- [x] **Fix KI-001**: Dead code after die() in unknown-command branch — CHANGELOG 2026-12-29 00:10
- [x] **Fix KI-002**: Remove dead `quiet_print()` function — CHANGELOG 2026-12-29 00:11
- [x] **Fix KI-003**: Remove duplicate load_config calls in main() — CHANGELOG 2026-12-29 00:12
- [x] **Fix KI-004**: Stop suppressing terraform init errors in cmd_plan() — CHANGELOG 2026-12-29 00:13
- [x] **Commit**: Stage and commit deploy.sh + ECR changes — cac87e5
- [x] **Push**: Push to origin/main — successful
- [x] **First deployment**: Run `./deploy.sh apply --skip-tests` — SUCCESS, all 12 steps PASS
- [x] **Validate all 12 steps**: All PASS — see VALIDATION.md
- [x] **Test destroy**: 36 resources destroyed, clean slate verified — CHANGELOG 2026-12-29 00:30
- [x] **Test redeploy**: Fresh deploy after destroy, smoke PASS — CHANGELOG 2026-12-29 00:35

## Medium Priority

- [x] **Test idempotency**: 0 added, 0 changed, 0 destroyed — CHANGELOG 2026-12-29 00:40
- [x] **Test all subcommands**: All 11 commands PASS — CHANGELOG 2026-12-29 00:45
- [x] **Verify test_url port 9000**: Returns 503 (correct — green listener, no green active)
- [x] **Create terraform.tfvars.example**: Updated with v3 command format — CHANGELOG 2026-12-29 00:51

## Low Priority

- [x] **Add --help flag**: `--help`, `-h`, `help` all work — CHANGELOG 2026-12-29 00:50
- [x] **Improve README**: Complete rewrite for v3 — single-script interface, 13-step pipeline, all commands documented. See CHANGELOG 2026-12-29 01:10
- [x] **Green deployment test**: CodeDeploy swap blue→green PASS. Required 3 fixes (env vars, lifecycle ignore, step_codedeploy). See CHANGELOG 2026-12-29 01:00
- [ ] **Cleanup debug directories**: Archive debug-2, debug-3 contents
