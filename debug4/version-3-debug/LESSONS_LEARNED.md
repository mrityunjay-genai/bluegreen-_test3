# LESSONS LEARNED — Version 3 / v4 RC

---

## LL-001: CODE_DEPLOY controller blocks terraform updates

**Context**: ECS services with `deployment_controller { type = "CODE_DEPLOY" }` reject terraform updates to `load_balancer` and `task_definition`.

**Lesson**: When using CodeDeploy with ECS, the ECS service resource MUST have `lifecycle { ignore_changes = [load_balancer, task_definition] }`. Terraform creates the initial config; CodeDeploy manages all subsequent changes.

**Impact**: Without this, `terraform apply` fails with `InvalidParameterException` after any CodeDeploy deployment that changes the task definition.

**Related**: KI-005, AD-006

---

## LL-002: CodeDeploy swaps listeners — terraform must not revert them

**Context**: CodeDeploy swaps ALB listener target groups during blue-green deployment. Terraform sees this as drift and "corrects" it on next apply.

**Lesson**: Both prod and test listeners MUST have `lifecycle { ignore_changes = [default_action] }`. Without this, terraform reverts the listener swap, causing 503 errors and failed CodeDeploy deployments.

**Impact**: Caused a production outage (503) during the green deployment test. CodeDeploy deployment d-AZ3MS5VCM failed immediately.

**Related**: KI-007, AD-008

---

## LL-003: Environment variables must be explicitly passed in task definition

**Context**: The app reads APP_COLOR from environment with a default of "blue". The task definition never set this variable.

**Lesson**: Don't assume env vars will be passed through. If the app needs a config value from terraform, it must be explicitly wired: terraform variable → task definition environment block → container env var.

**Impact**: Changing `app_color` in terraform had zero effect on the running app until the environment block was added.

**Related**: KI-006, AD-007

---

## LL-004: Tool output truncation looks like failures

**Context**: The bash tool has a character limit. Long terraform/deploy outputs get truncated mid-stream, and the tool reports exit code 1 even when the command succeeded.

**Lesson**: Always verify deployment results independently (`./deploy.sh smoke`, `./deploy.sh status`, `curl`) rather than relying on the truncated output. Exit code from truncated output is unreliable.

**Related**: First deployment (CHANGELOG 2026-12-29 00:20)

---

## LL-005: ECR force_delete is essential for clean destroy cycles

**Context**: Without `force_delete = true`, `terraform destroy` fails with `RepositoryNotEmptyException` if ECR contains images.

**Lesson**: For any project that does deploy→destroy→redeploy cycles, ECR must have `force_delete = true`. Production projects should use lifecycle policies instead.

**Related**: AD-003

---

## LL-006: AWS CLI --profile flag breaks CI environments

**Context**: deploy.sh hardcoded `--profile bluegreen` on every AWS CLI call. In GitHub Actions, OIDC credentials are set as env vars (`AWS_ACCESS_KEY_ID`, etc.), not as named profiles.

**Lesson**: Scripts that must run both locally and in CI should make the `--profile` flag conditional. Use a bash array (`PROFILE_FLAG`) that's empty in CI and contains `--profile <name>` locally. Detect CI with `$GITHUB_ACTIONS` or similar env var.

**Impact**: All 3 CI/CD pipeline runs after the v3 refactor failed. The deploy workflow never reached the Docker build step.

**Related**: KI-008

---
