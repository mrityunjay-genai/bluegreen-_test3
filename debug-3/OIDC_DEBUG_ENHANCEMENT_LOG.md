# OIDC Debug Enhancement - Workflow Updated

**Date:** December 27, 2026  
**Commit:** ce19b79  
**Status:** ✅ **IMPROVED DEBUG STEP DEPLOYED**

---

## What Changed

### File Modified
```
.github/workflows/deploy.yml
```

### Step Updated
```
- name: Debug OIDC Token Claims
```

---

## Improvements Made

### Before
- Basic shell script token retrieval
- Bash base64 decoding (error-prone)
- Limited error messages
- No proper base64url padding

### After
- Installs `jq` for JSON processing
- Requests token with explicit `sts.amazonaws.com` audience
- Uses Python for robust JWT base64url decoding
- Displays all JWT claims in formatted JSON
- Shows raw OIDC response for troubleshooting
- Better error handling

---

## What This Will Show

When workflow runs, the "Debug OIDC Token Claims" step will display:

```
GitHub Actions Context:
Repository : mrityunjay-genai/bluegreen_test2
Ref        : refs/heads/main
Branch     : main
Event      : push

OIDC Response:
{...raw response...}

===== JWT CLAIMS =====
{
  "iss": "https://token.actions.githubusercontent.com",
  "sub": "repo:mrityunjay-genai/bluegreen_test2:ref:refs/heads/main",
  "aud": "sts.amazonaws.com",
  "iat": <timestamp>,
  "exp": <timestamp>,
  "ref": "refs/heads/main",
  "sha": "<commit>",
  "repository": "mrityunjay-genai/bluegreen_test2",
  "repository_owner": "mrityunjay-genai",
  "run_id": "<id>",
  "actor": "mrityunjay-genai",
  "environment": "",
  ...
}
======================
```

---

## Why This Helps

### Hypothesis Testing

With these claims visible, we can test:

✅ **Does "sub" match the trust policy pattern?**
- Trust policy expects: `repo:mrityunjay-genai/bluegreen_test2:*`
- If actual sub starts with this → pattern matches
- If not → need to update trust policy

✅ **Is "aud" correct?**
- Must be: `sts.amazonaws.com`
- If different → update OIDC provider

✅ **Is "environment" field empty?**
- Should be empty for regular branch push
- If has value → might affect subject matching

✅ **Are all required fields present?**
- `iss`, `sub`, `aud` are critical
- Missing fields would cause failure

---

## Next Steps

1. ⏳ Wait for workflow to run with this updated debug step
2. 👀 Check GitHub Actions logs for "Debug OIDC Token Claims" output
3. 📋 Copy the JWT CLAIMS JSON output
4. ✅ Compare against IAM trust policy conditions
5. 🔧 Apply fix if mismatch found

---

## Workflow URL

🔗 https://github.com/mrityunjay-genai/bluegreen_test2/actions

**Look for:** Commit `ce19b79`  
**Step:** "Debug OIDC Token Claims"

---

## Expected Findings

### Scenario A: Claims Look Correct
- Subject matches pattern: ✅
- Audience is sts.amazonaws.com: ✅
- No environment conflicts: ✅
- **Action:** Problem is elsewhere (AWS STS level or permission issue)

### Scenario B: Subject Different Format
- Subject has workflow name: ⚠️
- Subject has environment: ⚠️
- Subject format unexpected: ⚠️
- **Action:** Update trust policy to match actual subject

### Scenario C: Audience Wrong
- Audience is not sts.amazonaws.com: ⚠️
- **Action:** Update OIDC provider client ID

### Scenario D: Token Not Available
- OIDC response shows error: ⚠️
- Token is empty/null: ⚠️
- **Action:** GitHub org OIDC not set up

---

## Technical Details

### Token Request
```bash
curl -s \
  -H "Authorization: bearer $ACTIONS_ID_TOKEN_REQUEST_TOKEN" \
  "${ACTIONS_ID_TOKEN_REQUEST_URL}&audience=sts.amazonaws.com"
```

**Key Points:**
- Requests token with explicit audience
- Uses GitHub-provided request token
- Uses GitHub-provided request URL

### JWT Decoding
```python
import base64
import json

token = "<token>"
parts = token.split(".")
payload = parts[1]
payload += "=" * (-len(payload) % 4)  # Proper padding
claims = json.loads(base64.urlsafe_b64decode(payload))
```

**Key Points:**
- Handles base64url encoding properly
- Adds padding for valid base64 decoding
- Uses urlsafe alphabet (- and _ instead of + and /)

---

## Safe to Deploy

✅ **Only changed:** Debug step  
✅ **Not changed:** AWS configuration  
✅ **Not changed:** IAM policies  
✅ **Not changed:** Terraform  
✅ **Not changed:** GitHub secrets  
✅ **Not changed:** configure-aws-credentials step  

**Risk:** None - purely diagnostic

---

## Information This Step Cannot Break

- 🟢 Does not authenticate to AWS
- 🟢 Does not create resources
- 🟢 Does not modify anything
- 🟢 Is read-only (curl + display)
- 🟢 Runs before AWS authentication
- 🟢 If it fails, workflow stops (as expected)

---

## Debug Output Analysis Guide

When you see the JWT CLAIMS JSON output:

| Field | Should Be | If Different |
|-------|-----------|-------------|
| `iss` | https://token.actions.githubusercontent.com | GitHub changed their OIDC provider |
| `aud` | sts.amazonaws.com | Need to update OIDC provider audience |
| `sub` | repo:mrityunjay-genai/bluegreen_test2:ref:refs/heads/main | Need to update trust policy |
| `repository` | mrityunjay-genai/bluegreen_test2 | Repository name mismatch |
| `environment` | (empty string) | Workflow uses environment (unexpected) |
| `ref` | refs/heads/main | Different branch (but we're on main) |

---

## Expected Next Step After Getting Output

Once you have the JWT CLAIMS JSON:

1. Send it to me
2. I'll compare against trust policy
3. I'll identify exact mismatch
4. I'll provide exact fix
5. Apply fix to terraform/modules/iam/main.tf
6. Retry workflow

---

## Status

**Commit:** ce19b79  
**Message:** debug: improve OIDC token claims debugging with Python JWT decoding  
**Branch:** main  
**Status:** ✅ Pushed to GitHub  
**Workflow:** Starting now

**Next:** Wait for workflow to complete debug step and capture output

