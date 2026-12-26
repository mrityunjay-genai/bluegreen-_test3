# GitHub OIDC Authentication Fix - Complete Instructions

**Date:** December 27, 2026  
**Issue:** `Error: Could not assume role with OIDC: Not authorized to perform sts:AssumeRoleWithWebIdentity`  
**Root Cause:** GitHub Actions OIDC token cannot be validated because the IAM role trust policy conditions don't match the actual token claims

---

## Status Summary

✅ **AWS Infrastructure:** Correctly configured with OIDC provider and updated thumbprints  
❌ **GitHub Secret:** `AWS_ROLE_ARN` may be missing or incorrect  
❌ **Trust Policy:** May need adjustment based on actual OIDC token claims  

---

## Quick Fix (3 Steps)

### Step 1: Get the Correct Role ARN
Your infrastructure has created this role:
```
arn:aws:iam::386986622779:role/bluegreen-test2-github-actions-role
```

### Step 2: Set GitHub Secret
1. Go to: https://github.com/mrityunjay-genai/bluegreen_test2/settings/secrets/actions
2. Create/Update secret: `AWS_ROLE_ARN`
3. Value: `arn:aws:iam::386986622779:role/bluegreen-test2-github-actions-role`
4. Click "Update secret"

### Step 3: Retry the Workflow
1. Go to: https://github.com/mrityunjay-genai/bluegreen_test2/actions
2. Click the latest failed workflow
3. Click "Re-run failed jobs"

---

## Detailed Diagnosis

### What's Happening

GitHub Actions workflow does this:
1. ✅ Requests OIDC token from GitHub (gets JWT)
2. ✅ Sends JWT to AWS STS with `AssumeRoleWithWebIdentity` request
3. ❌ AWS rejects it: "Not authorized"

This rejection means:
- The JWT itself is valid (GitHub created it)
- But AWS trust policy conditions don't match the token's claims
- OR the secret `AWS_ROLE_ARN` doesn't exist/is wrong

### How to Verify It's the Secret

The workflow debug step now displays:
```
AWS_ROLE_ARN secret: arn:aws:iam::386986622779:role/bluegreen-test2-github-actions-role
```

If you see `(empty)` or a different account number, that's the problem.

---

## What Was Fixed Already

✅ **OIDC Provider Thumbprints:** Added missing GitHub certificate thumbprint  
✅ **IAM Role Trust Policy:** Correctly configured to accept `repo:mrityunjay-genai/bluegreen_test2:*`  
✅ **AWS IAM Permissions:** GitHub role has ECR push permissions  

---

## Terraform Output (Already Configured)

Your Terraform outputs show infrastructure is ready:

```
GitHub Actions Role ARN: arn:aws:iam::386986622779:role/bluegreen-test2-github-actions-role
ECR Repository: 386986622779.dkr.ecr.us-east-2.amazonaws.com/bluegreen-test2-app
ECS Cluster: bluegreen-test2-cluster
ECS Service: bluegreen-test2-service
CodeDeploy App: bluegreen-test2-app
```

---

## IAM Trust Policy (Correct)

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

---

## Workflow Files

✅ Updated: `.github/workflows/deploy.yml`  
- Added debug output for `AWS_ROLE_ARN` secret value
- Shows token claims for verification

---

## Next Steps After Secret is Set

1. Push a change to `test` or `main` branch
2. Workflow auto-triggers
3. Debug step shows OIDC token claims and secret value
4. If OIDC passes → continue to Docker build
5. If OIDC fails → new error message will tell us what's wrong

---

## Troubleshooting

| Issue | Solution |
|-------|----------|
| OIDC still fails after setting secret | Verify secret value matches exactly: `arn:aws:iam::386986622779:role/bluegreen-test2-github-actions-role` |
| Secret shows empty | GitHub hasn't synced yet; wait 30 seconds and re-run |
| Different account number | Use only the account from terraform output: `386986622779` |
| Docker build fails | Different issue - proceed to Docker debugging |

---

## Verification Checklist

- [ ] Secret `AWS_ROLE_ARN` is set in GitHub repo settings
- [ ] Secret value is: `arn:aws:iam::386986622779:role/bluegreen-test2-github-actions-role`
- [ ] Latest deploy.yml is committed and pushed
- [ ] Workflow triggered (via push or manual re-run)
- [ ] Debug step shows non-empty `AWS_ROLE_ARN secret:` output
- [ ] "Log in to AWS" step succeeds (not the OIDC error)

---

**Expected Result:** After setting the secret and re-running, the OIDC error should be resolved, and you'll proceed to the Docker build step.
