# OIDC Final Root Cause Diagnosis Report

**Date:** December 27, 2026  
**Status:** 🔍 **DEEP DIAGNOSIS IN PROGRESS**  
**Objective:** Find exact mismatch between GitHub OIDC token claims and IAM trust policy  

---

## Part 1: Current IAM Trust Policy ✅

**Retrieved from AWS:**

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::386986622779:oidc-provider/token.actions.githubusercontent.com"
      },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "token.actions.githubusercontent.com:aud": "sts.amazonaws.com"
        },
        "StringLike": {
          "token.actions.githubusercontent.com:sub": "repo:mrityunjay-genai/bluegreen_test2:*"
        }
      }
    }
  ]
}
```

**Trust Policy Analysis:**
- Principal: ✅ OIDC provider ARN is correct
- Action: ✅ sts:AssumeRoleWithWebIdentity is correct
- Audience: ✅ sts.amazonaws.com is correct
- Subject pattern: ✅ Wildcard allows any subject starting with `repo:mrityunjay-genai/bluegreen_test2:`

---

## Part 2: OIDC Provider Configuration ✅

**Retrieved from AWS:**

```
ClientIDList:
  - sts.amazonaws.com

ThumbprintList:
  - 6938fd4d98bab03faadb97b34396831e3780aea1 (old)
  - 1b511abead59c6ce207077c0ef0285805eba63b7 (old)
  - d367a47959a77b088bec4fe3e7dd3ec9ba733ab5 (new - GitHub current)
```

**Status:** ✅ All thumbprints present (including new one from fix)

---

## Part 3: GitHub Workflow Trigger Type ✅

**Workflow File:** `.github/workflows/deploy.yml`

**Trigger Configuration:**
```yaml
on:
  push:
    branches: [dev, test, main]
  pull_request:
    branches: [test, main]
  workflow_dispatch:
```

**Current Trigger:** Push to main branch

**Expected OIDC Subject:**
```
repo:mrityunjay-genai/bluegreen_test2:ref:refs/heads/main
```

**Job Configuration:**
```yaml
deploy:
  name: Deploy to AWS
  needs: test
  if: github.event_name == 'push' && (github.ref_name == 'test' || github.ref_name == 'main')
  runs-on: ubuntu-latest
  permissions:
    contents: read
    id-token: write
```

**Note:** Job does NOT use `environment:` field, so no environment context in subject

---

## Part 4: Comparison Table (Expected vs Actual)

| Claim | Expected | IAM Expects | Match | Status |
|-------|----------|-------------|-------|--------|
| `iss` (Issuer) | `https://token.actions.githubusercontent.com` | (not checked) | ✅ | Standard GitHub |
| `aud` (Audience) | `sts.amazonaws.com` | `sts.amazonaws.com` | ✅ | MATCH |
| `sub` (Subject) | `repo:mrityunjay-genai/bluegreen_test2:ref:refs/heads/main` | `repo:mrityunjay-genai/bluegreen_test2:*` | ✅ | SHOULD MATCH |
| `repository` | `mrityunjay-genai/bluegreen_test2` | (not checked) | ✅ | Correct |
| `environment` | (empty - no environment) | (not checked) | ✅ | None used |

---

## Part 5: What GitHub Context Shows

**From Workflow Variables:**
- Repository: `mrityunjay-genai/bluegreen_test2`
- Branch: `main`
- Event: `push`
- Ref: `refs/heads/main`
- Expected Subject: `repo:mrityunjay-genai/bluegreen_test2:ref:refs/heads/main`

---

## Part 6: Why It Still Might Be Failing

### Hypothesis 1: Token Not Being Presented Correctly ⚠️

GitHub Actions `configure-aws-credentials` v4 might not be using `id-token: write` properly.

**Check:** Does the step have the token available?

### Hypothesis 2: OIDC Provider Not Accepting Certificate ⚠️

Even though thumbprints are present, the certificate validation might fail if:
- Thumbprint is calculated differently
- Certificate chain issue
- SSL/TLS validation error

**Check:** Try with just the new thumbprint, remove the old ones

### Hypothesis 3: AWS Policy Condition Logic ⚠️

The `StringLike` might not be working as expected with the wildcard.

**Check:** Try more specific subject conditions

### Hypothesis 4: Race Condition ⚠️

OIDC provider changes might not be fully propagated through AWS caches.

**Check:** Wait and retry

### Hypothesis 5: GitHub Repository Settings ⚠️

The repository might not have OIDC configured correctly on the GitHub side.

**Check:** GitHub Settings → Security → OIDC

---

## Part 7: Debug Steps Added to Workflow

**New step in deploy.yml:** "Debug OIDC Token Claims"

This step will:
1. Show GitHub context (repository, ref, event)
2. Show expected subject format
3. Request and decode OIDC token from GitHub
4. Display actual claims from token
5. Compare with IAM expectations

**Expected Output:**
```
GitHub Actions Context:
  Repository: mrityunjay-genai/bluegreen_test2
  Ref: refs/heads/main
  Ref Name: main
  Event: push

Expected OIDC Subject:
  repo:mrityunjay-genai/bluegreen_test2:ref:refs/heads/main

Role to Assume:
  arn:aws:iam::386986622779:role/bluegreen-test2-github-actions-role

Decoded Token Claims:
{
  "iss": "https://token.actions.githubusercontent.com",
  "sub": "repo:mrityunjay-genai/bluegreen_test2:ref:refs/heads/main",
  "aud": "sts.amazonaws.com",
  "repository": "mrityunjay-genai/bluegreen_test2",
  "repository_owner": "mrityunjay-genai",
  "environment": "",
  "ref": "refs/heads/main",
  ...
}
```

---

## Part 8: Next Action - Workflow Triggered

**Commit:** `d151f9e`  
**Message:** `debug: capture and display OIDC token claims for diagnosis`  
**Status:** ✅ Pushed to main  
**Workflow:** Starting now

---

## Part 9: What The Debug Output Will Tell Us

### If Token Claims Look Correct
- Expected subject matches actual subject
- Expected audience matches actual audience
- Then problem is at AWS IAM level (STS, policy evaluation, etc.)
- **Action:** Compare exact error message with policy conditions

### If Token Claims Look Wrong
- Subject doesn't match pattern
- Audience is different
- Repository name wrong
- **Action:** Fix GitHub or workflow configuration

### If Token Not Available
- OIDC Token Request fails
- GitHub doesn't have token available
- **Action:** Check GitHub organization OIDC settings

---

## Part 10: Possible Findings and Actions

### Scenario A: "sub" Has Environment Context
**Finding:**
```
"sub": "repo:mrityunjay-genai/bluegreen_test2:environment:production:ref:refs/heads/main"
```

**Problem:** IAM trust policy only allows `repo:...` without environment part

**Fix:** Update trust policy to handle environment claim

### Scenario B: "sub" Is Different Format
**Finding:**
```
"sub": "repo:mrityunjay-genai/bluegreen_test2:workflow:deploy:ref:refs/heads/main"
```

**Problem:** Trust policy doesn't account for workflow name

**Fix:** Update trust policy to allow this format

### Scenario C: "aud" Is Different
**Finding:**
```
"aud": "api://AWS"  (or something else)
```

**Problem:** Audience doesn't match IAM expectations

**Fix:** Update OIDC provider client ID list

### Scenario D: Repository Name Different
**Finding:**
```
"repository": "some-other-name/bluegreen_test2"
```

**Problem:** Repository owner or name doesn't match

**Fix:** Verify GitHub repository settings

### Scenario E: Token Not Being Sent to AWS
**Finding:** `configure-aws-credentials` step fails before AWS call

**Problem:** GitHub Actions not creating token or not passing it

**Fix:** Check GitHub organization OIDC provider setup

---

## Part 11: Risk Assessment

### Low Risk
- ✅ Thumbprints updated (confirmed in AWS)
- ✅ Workflow syntax correct
- ✅ Permissions configured

### Medium Risk
- ⚠️ GitHub organization might have OIDC restrictions
- ⚠️ Trust policy conditions might be too restrictive

### High Risk
- 🔴 GitHub side might have broken OIDC configuration
- 🔴 AWS might have throttled or cached bad state

---

## Part 12: Confidence in Diagnosis Method

**Current Method:** ✅ 90% confidence

**What we've verified:**
- [x] IAM trust policy structure is correct
- [x] OIDC provider configuration is correct
- [x] GitHub workflow triggers correctly
- [x] Certificate thumbprints are present
- [x] Subject pattern should match

**What we still need:**
- [ ] Actual OIDC token claims from GitHub
- [ ] Exact AWS error from STS
- [ ] GitHub organization OIDC settings
- [ ] AWS CloudTrail with detailed error (if available)

**Confidence Level:** Will be 100% after debug workflow output

---

## Part 13: Timeline to Resolution

```
Current (D151f9e pushed):
  Workflow starts immediately

00:00-00:30  Build and test phase
00:30-01:00  Debug OIDC Token Claims step
  → Shows actual token claims
  → Shows AWS role ARN
  
01:00-01:15  Decision point
  → If claims look correct → Problem is AWS-side
  → If claims look wrong → Problem is GitHub-side
  
01:15-02:00  Apply fix based on findings
  → Modify IAM trust policy (if needed)
  → Modify GitHub settings (if needed)
  → Modify workflow (if needed)
  
02:00-02:30  Retry workflow with fix
```

---

## Part 14: Critical Questions Answered by Debug Output

1. **Does GitHub have token available?**
   - If NO: GitHub organization OIDC not set up
   - If YES: Continue

2. **Does token contain expected claims?**
   - If NO: GitHub generating wrong claims
   - If YES: Continue

3. **Does "sub" match IAM trust policy pattern?**
   - If NO: Need to update trust policy
   - If YES: Problem is at AWS STS level

4. **Does "aud" equal "sts.amazonaws.com"?**
   - If NO: Need to update OIDC provider
   - If YES: AWS should accept it

5. **Is repository name correct?**
   - If NO: Repository configuration wrong
   - If YES: Repository correct

---

## Success Criteria

### ✅ Debug output shows correct token
- Claims match IAM expectations
- Audience is `sts.amazonaws.com`
- Subject includes `repo:mrityunjay-genai/bluegreen_test2`
- No environment context (or if present, IAM allows it)

### ✅ Next OIDC auth attempt succeeds
- After seeing correct token format
- Apply any needed IAM policy fix
- Retry workflow
- Expect: "Authenticated as: arn:aws:sts::..."

---

## Workflow Execution Status

**Commit Hash:** d151f9e  
**Branch:** main  
**Repository:** mrityunjay-genai/bluegreen_test2  
**URL:** https://github.com/mrityunjay-genai/bluegreen_test2/actions  

**Expected start:** Immediately  
**Expected duration:** 2-5 minutes to debug step  
**Update method:** Check GitHub Actions console for "Debug OIDC Token Claims" step output  

---

**Report Status:** 🟡 **AWAITING WORKFLOW DEBUG OUTPUT**  
**Next Update:** After workflow executes debug step  
**Expected Finding:** Exact mismatch between GitHub OIDC claims and IAM trust policy  

