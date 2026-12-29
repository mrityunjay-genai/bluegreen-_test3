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

- [ ] **Test idempotency**: Run apply twice, confirm no errors
- [ ] **Test all subcommands**: validate, plan, ~~status~~, logs, ~~smoke~~, ~~outputs~~, github-env (3/7 done)
- [ ] **Verify test_url port 9000**: Confirm ALB test listener is on port 9000
- [ ] **Create terraform.tfvars.example**: Template for new users

## Low Priority

- [ ] **Add --help flag**: Print usage when user runs `./deploy.sh --help`
- [ ] **Improve README**: Update to match v3 command interface
- [ ] **Green deployment test**: Change app_color to green, redeploy
- [ ] **Cleanup debug directories**: Archive debug-2, debug-3 contents
