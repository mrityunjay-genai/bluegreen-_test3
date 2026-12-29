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
