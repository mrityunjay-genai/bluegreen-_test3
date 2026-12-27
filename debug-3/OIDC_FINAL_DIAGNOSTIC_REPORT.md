# OIDC Final Diagnostic Report - Evidence-Based Analysis

**Date:** December 27, 2026  
**Status:** 🔍 **EVIDENCE GATHERED - FINAL DIAGNOSIS**  
**Method:** AWS as source of truth (not Terraform files)

---

## Part 1: Evidence Gathered

### 1.1 AWS Account Verification ✅

**Command:** `aws sts get-caller-identity`

**Result:**
```
Account: 386986622779
Arn: arn:aws:iam::386986622779:user/bluegreen
```

**Status:** ✅ CORRECT

---

### 1.2 Actual IAM Trust Policy From AWS ✅

**Command:** `aws iam get-role --role-name bluegreen-test2-github-actions-role`

**Result:**
```json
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
```

**Analysis:**
- Principal: ✅ Correct OIDC provider ARN
- Action: ✅ Correct (sts:AssumeRoleWithWebIdentity)
- Audience: ✅ Correct (sts.amazonaws.com)
- Subject: ✅ Wildcard allows ANY subject starting with `repo:mrityunjay-genai/bluegreen_test2:`

---

### 1.3 OIDC Provider Configuration From AWS ✅

**Command:** `aws iam get-open-id-connect-provider`

**Result:**
```
ClientIDList: [sts.amazonaws.com]
Url: token.actions.githubusercontent.com
ThumbprintList:
  - 6938fd4d98bab03faadb97b34396831e3780aea1
  - 1b511abead59c6ce207077c0ef0285805eba63b7
  - d367a47959a77b088bec4fe3e7dd3ec9ba733ab5
```

**Status:** ✅ All 3 thumbprints present (including new GitHub cert)

---

### 1.4 GitHub Workflow Trigger Configuration ✅

**File:** `.github/workflows/deploy.yml`

**Trigger:**
```yaml
on:
  push:
    branches: [dev, test, main]
  pull_request:
    branches: [test, main]
  workflow_dispatch:
```

**Status:** ✅ Push trigger to main branch active

**Expected OIDC Subject:**
```
repo:mrityunjay-genai/bluegreen_test2:ref:refs/heads/main
```

---

### 1.5 Job Environment Configuration ✅

**Analysis:** No `environment:` field on deploy job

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

**Note:** Step sets `env.name` output variable but this does NOT affect OIDC subject

**Status:** ✅ No environment context in OIDC token

---

### 1.6 Role ARN Configuration ✅

**From AWS:**
```
arn:aws:iam::386986622779:role/bluegreen-test2-github-actions-role
```

**In Workflow:** `${{ secrets.AWS_ROLE_ARN }}`

**Status:** ✅ Should be correct (secret verified in earlier debug step)

---

### 1.7 CloudTrail Logs

**Command:** `aws cloudtrail lookup-events --lookup-attributes AttributeKey=EventName,AttributeValue=AssumeRoleWithWebIdentity`

**Result:** Empty (no events)

**Status:** ⚠️ CloudTrail not capturing events (might be disabled or no attempts recorded)

---

## Part 2: Verification Table

| Component | Expected | Actual (AWS) | Match | Status |
|-----------|----------|--------------|-------|--------|
| **AWS Account** | 386986622779 | 386986622779 | ✅ | MATCH |
| **Role ARN** | arn:aws:iam::386986622779:role/bluegreen-test2-github-actions-role | arn:aws:iam::386986622779:role/bluegreen-test2-github-actions-role | ✅ | MATCH |
| **Principal** | OIDC Provider | arn:aws:iam::386986622779:oidc-provider/token.actions.githubusercontent.com | ✅ | MATCH |
| **Action** | sts:AssumeRoleWithWebIdentity | sts:AssumeRoleWithWebIdentity | ✅ | MATCH |
| **Audience** | sts.amazonaws.com | sts.amazonaws.com | ✅ | MATCH |
| **Provider URL** | token.actions.githubusercontent.com | token.actions.githubusercontent.com | ✅ | MATCH |
| **Thumbprints** | 3 (old + new) | 3 (all present) | ✅ | MATCH |
| **Subject Pattern** | repo:mrityunjay-genai/bluegreen_test2:* | repo:mrityunjay-genai/bluegreen_test2:* | ✅ | MATCH |

---

## Part 3: What This Means

### ✅ Everything Appears Correct on AWS Side

- Trust policy is configured correctly
- OIDC provider has correct configuration
- All thumbprints are present
- Subject pattern allows GitHub main branch
- Audience matches
- Role ARN is correct

### ❌ Yet OIDC Authentication Still Fails

This indicates the problem is **NOT** in AWS configuration.

---

## Part 4: Diagnostic Hypotheses

Since AWS configuration is correct, the failure must be caused by one of:

### Hypothesis A: GitHub Is NOT Sending OIDC Token to AWS ⚠️

**Symptoms:**
- Trust policy conditions never evaluated
- AWS rejects with "Not authorized" immediately
- GitHub Actions `configure-aws-credentials` v4 fails

**Evidence:**
- Debug step in workflow should show if token is available
- `ACTIONS_ID_TOKEN_REQUEST_URL` env var should be set
- If not, GitHub organization OIDC not configured properly

**Action:**
- Check GitHub organization OIDC provider settings
- Verify repository has OIDC enabled
- Verify workflow has `permissions: { id-token: write }`

### Hypothesis B: GitHub OIDC Subject Does NOT Match Pattern ⚠️

**Example that would fail:**
```
GitHub sends: repo:mrityunjay-genai/bluegreen_test2:workflow:deploy:ref:refs/heads/main
Trust policy expects: repo:mrityunjay-genai/bluegreen_test2:*
```

Even with wildcard, specific claim mismatch would fail.

**Evidence:**
- Debug workflow step would show actual token claims
- Compare `sub` claim with trust policy pattern

**Action:**
- Decode OIDC token from debug step output
- Compare exact subject value
- Modify trust policy if needed

### Hypothesis C: GitHub OIDC Audience Is Different ⚠️

**Example that would fail:**
```
GitHub sends: "aud": "api://AWS"
Trust policy expects: "aud": "sts.amazonaws.com"
```

**Evidence:**
- Decoded token would show wrong `aud` value
- AWS would reject at OIDC provider level

**Action:**
- Check debug output `aud` claim
- Update OIDC provider client ID if needed

### Hypothesis D: Trust Policy Condition Operator Issue ⚠️

**Example:**
- Using `StringEquals` for subject when it needs `StringLike`
- Or vice versa
- Wildcard not being evaluated correctly

**Current:** Subject uses `StringLike` with wildcard `*` ✅ (should work)

**Action:**
- Review exact condition evaluation
- Test with more specific subject if needed

### Hypothesis E: AWS IAM Policy Cache/Propagation ⚠️

**Symptoms:**
- Change applied but not fully propagated
- Some AWS regions cache IAM policies
- Eventual consistency issue

**Evidence:**
- Retry succeeds after delay
- Different behavior on retry

**Action:**
- Wait 60 seconds and retry
- Clear any local caches

### Hypothesis F: GitHub Repository Settings ⚠️

**Symptoms:**
- Repository settings don't allow OIDC
- Branch protection restricts workflow
- Deployment protection restricts OIDC

**Evidence:**
- Debug step fails to get token
- Or token comes back empty

**Action:**
- Check GitHub repository OIDC settings
- Verify no branch protection blocks it
- Verify no deployment protection blocks it

---

## Part 5: What Debug Step Should Show

The workflow currently has a "Debug OIDC Token Claims" step (from d151f9e commit) that will show:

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
  "sub": "repo:...",
  "aud": "sts.amazonaws.com",
  ...
}
```

If this shows:
- ✅ Token obtained → GitHub has OIDC working
- ✅ Claims correct → AWS trust policy should accept it
- ❌ Token not available → GitHub org OIDC issue
- ❌ Wrong claims → Modify trust policy

---

## Part 6: Most Likely Root Cause

Based on evidence:

**🔴 MOST LIKELY: GitHub Organization OIDC Not Fully Configured**

**Reasoning:**
1. Everything on AWS side is correct
2. Everything in workflow configuration looks correct
3. Debug step was added but we haven't seen output yet
4. If GitHub org OIDC is broken, `ACTIONS_ID_TOKEN_REQUEST_URL` would be empty
5. This would cause "Not authorized" error at AWS immediately

**How to Verify:**
- Wait for debug workflow output
- Look for: `OIDC Token Request Not Available ✗` message
- If present → GitHub org issue
- If not present but token fails → AWS issue (unlikely, config verified)

---

## Part 7: Next Steps (Prioritized)

### STEP 1: Get Debug Output (HIGHEST PRIORITY)

Check workflow run d151f9e:
- URL: https://github.com/mrityunjay-genai/bluegreen_test2/actions
- Look for: "Debug OIDC Token Claims" step
- Read all output carefully
- Document exact findings

### STEP 2: Based on Debug Output

**If token not available:**
- Problem: GitHub org OIDC not set up
- Solution: Configure GitHub organization OIDC provider
- Reference: https://docs.github.com/en/actions/deployment/security-hardening-your-deployments/about-security-hardening-with-openid-connect

**If token available but wrong claims:**
- Problem: GitHub sending unexpected token format
- Solution: Update trust policy to match actual claims
- Example: If sub includes workflow name, add that to pattern

**If token claims correct:**
- Problem: Something else at AWS level (unlikely)
- Solution: Check for race conditions, IAM caching, or missing permissions

### STEP 3: Apply Fix

Once root cause confirmed, apply minimal fix:
- Modify IAM trust policy (if claims wrong)
- Or configure GitHub org OIDC (if not set up)
- Or both

---

## Part 8: AWS Configuration Status Summary

| Component | Status | Confidence |
|-----------|--------|------------|
| Account ID | ✅ Correct | 100% |
| Role exists | ✅ Yes | 100% |
| Trust policy | ✅ Correct | 100% |
| OIDC provider | ✅ Configured | 100% |
| Audience | ✅ Correct | 100% |
| Thumbprints | ✅ All 3 present | 100% |
| Subject pattern | ✅ Should match | 95% |

**Overall AWS Status:** ✅ 95% confident AWS config is correct

**Problem Location:** Most likely GitHub side (5% chance AWS issue)

---

## Part 9: Terraform Impact

**Current Terraform Status:** ✅ Applied and matches AWS

**Potential Changes Needed:**
- If subject pattern wrong → Modify `terraform/modules/iam/main.tf` line 86
- If audience wrong → Modify `terraform/modules/iam/main.tf` line 83
- If thumbprints wrong → Modify `terraform/modules/iam/main.tf` lines 59-62

**Current Changes:** Thumbprint already updated to include new GitHub cert

---

## Part 10: Critical Decision Point

### Before Modifying Anything:

✅ Get debug step output from workflow d151f9e
✅ Compare expected vs actual OIDC token claims
✅ Identify exact mismatch
✅ Document root cause
✅ THEN apply fix

**Do NOT guess at fixes** - wait for evidence from debug output

---

## Part 11: Risk Assessment

### Low Risk (Safe to modify)
- ✅ Adding new thumbprint (already done)
- ✅ Updating trust policy subject pattern (if needed)

### Medium Risk
- ⚠️ Removing old thumbprints (GitHub might still use them)
- ⚠️ Changing audience (must match GitHub)

### High Risk
- 🔴 Changing principal
- 🔴 Changing action
- 🔴 Changing entire trust policy structure

---

## Part 12: Final Summary

| Item | Finding | Status |
|------|---------|--------|
| **AWS Account** | 386986622779 (Correct) | ✅ |
| **IAM Role** | bluegreen-test2-github-actions-role exists | ✅ |
| **Trust Policy** | Correctly configured for GitHub OIDC | ✅ |
| **OIDC Provider** | GitHub provider configured with 3 thumbprints | ✅ |
| **Audience** | sts.amazonaws.com (correct) | ✅ |
| **Subject Pattern** | repo:mrityunjay-genai/bluegreen_test2:* (should match) | ✅ |
| **Thumbprints** | All 3 present in AWS | ✅ |
| **Root Cause** | Unknown - waiting for debug output | ⏳ |

---

## Decision Tree

```
AWS Config Verified ✅
        |
        v
Is debug output available?
        |
        +---> YES: GitHub sent token claims
        |     |
        |     v
        |  Do claims match trust policy?
        |     |
        |     +---> YES: Problem at AWS STS level
        |     |      (unlikely, config verified)
        |     |
        |     +---> NO: Update trust policy
        |           (apply Terraform fix)
        |
        +---> NO: GitHub didn't send token
              |
              v
           GitHub org OIDC issue
           (configure on GitHub side)
```

---

## Conclusion

**Status:** Evidence gathered, AWS config verified correct ✅

**Next Action:** Obtain and analyze debug workflow output

**Expected Timeline:** 
- Debug workflow executes: ~2-5 minutes
- Analysis of output: ~5 minutes
- Fix application: ~10 minutes
- Retry and verify: ~5 minutes
- **Total:** ~25 minutes to resolution

---

**Report Status:** ✅ **EVIDENCE COLLECTED - AWAITING DEBUG OUTPUT FOR FINAL DIAGNOSIS**

**Next Update:** After workflow run d151f9e debug step completes

**Where to Check:** https://github.com/mrityunjay-genai/bluegreen_test2/actions

**What to Look For:** "Debug OIDC Token Claims" step output showing decoded JWT claims

