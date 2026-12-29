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

## AD-005: 12-Step Modular Pipeline

**Decision**: cmd_apply() calls 12 discrete step functions instead of containing all logic inline.

**Problem**: The v1 cmd_apply() was 230 lines with mixed concerns.

**Why**: Each step has a single responsibility. Easier to debug, test, and modify.

**Steps**: tests → terraform init → create ECR → verify ECR → docker login → docker build → docker push → terraform apply → get outputs → wait ECS → smoke tests → summary

**Benefits**: Can isolate failures to specific steps. Can add/remove steps without touching others.

**Trade-offs**: More function definitions. Acceptable for clarity.

---
