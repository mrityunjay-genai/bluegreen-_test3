# COMMAND HISTORY — v4 RC Validation

Every command executed during the release candidate validation is logged here.

---

## Phase 1 — Verify Current Repository (2026-12-29)

```bash
# 1. Check git status
git status
# Result: On branch main, up to date with origin/main
# 11 modified files (uncommitted from green deployment session):
#   README.md, deploy.sh, terraform/modules/alb/main.tf, terraform/modules/ecs/main.tf,
#   terraform/terraform.tfvars, debug4/version-3-debug/{ARCHITECTURE_DECISIONS,CHANGELOG,
#   KNOWN_ISSUES,SESSION_NOTES,TODO,VALIDATION}.md
# 1 untracked: debug4/version-3-debug/outputs/green-deployment-results.txt

# 2. Check current branch
git branch --show-current
# Result: main

# 3. Latest commits
git log --oneline -10
# 86e969d feat: add --help flag, update tfvars example, complete v3 validation
# 6c5305e test: validate end-to-end deployment lifecycle
# cac87e5 refactor: clean deterministic deployment pipeline with ECR force_delete
# 2178255 BlueGreen_Project_Setup_Guide file added
# 17b7896 refactor: stabilize deployment workflow and bootstrap process
# af5d2c2 Switch to green
# bc66c20 Deploy via deploy.sh
# 3342502 chore: track terraform.tfvars for CI configuration
# 18e0e55 Deploy via deploy.sh
# d2ba53c fix: add terraform variables to destroy workflow

# 4. Current tags
git tag -l
# v1-reusable-template-ready
# v2
# v3-end-to-end-lifecycle-validated

# 5. Remote
git remote -v
# origin git@github-genai:mrityunjay-genai/bluegreen_test2.git (fetch/push)
```

---

## CI/CD Pipeline Investigation (2026-12-29)

```bash
# 6. List recent GitHub Actions runs
gh run list --limit 10
# Result: Last 3 runs FAILED (52500810639, 52498785718, 52493192821)

# 7. Check latest failed run logs
gh run view 52500810639 --log-failed
# Root cause: "The config profile (bluegreen) could not be found"

# 8. Confirm same root cause for run 52498785718
gh run view 52498785718 --log-failed | grep "config profile"
# Same error confirmed

# 9. Check 3rd failed run (52493192821)
gh run view 52493192821 --log-failed | tail -20
# DIFFERENT: OIDC token validation failure (pre-existing)

# 10. Fix applied: PROFILE_FLAG conditional array in deploy.sh

# 11. Verify syntax
bash -n deploy.sh  # → SYNTAX OK

# 12. Test locally
./deploy.sh validate  # → ALL PASS
./deploy.sh smoke     # → /health=200, /metrics=200, /api/info=200
```

---
