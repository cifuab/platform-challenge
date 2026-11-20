---
name: aws-guardrails
description: Change SCPs, the RCP data perimeter or other Organizations policies in the Entity Factory safely. Use when editing implementation/modules/guardrails, adding a protected action or exempt principal, touching region residency, or when a request is "denied by a service control policy".
---

# Changing guardrails safely

Guardrails are the controls the regulator relies on, and they apply to every entity at once. A
mistake either opens a hole silently or locks the pipeline out of N organizations. Work in this
order:

## 1. Verify before you write

- **Check the action names and condition keys in the docs, not in memory.** Use the AWS Knowledge
  MCP (`search_documentation`, `read_documentation`), or the service authorization reference.
  Write the URL in the PR.
- **Check the current limits** on the Organizations quotas page. As verified on 2026-11-20:
  - SCP: 10,240 characters and 10 per target, with `FullAWSAccess` counting;
  - RCP: 5,120 characters and 5 per target, with `RCPFullAWSAccess` counting.
  - The tests assert these limits, so if AWS changes them, update the tests with a link.
- **Check whether an RCP covers the service.** See the supported-services list in the Organizations
  docs. If it doesn't, the control is detective only (Access Analyzer).

## 2. Keep the invariants (tests enforce them)

- Residency applies to **every** principal. Only the global services in the AWS sample `NotAction`
  list are exempt, and data-plane services never are.
- Only `arn:<partition>:iam::*:role/platform-*` may modify security tooling, platform roles,
  `platform-*` alarms and rules, or `alias/platform-*` keys.
- The RCP identity perimeter never includes:
  - `sts:AssumeRoleWithWebIdentity` (GitHub OIDC);
  - `sts:AssumeRoleWithSAML` (Identity Center);
  - `sns:*` (anonymous `ConfirmSubscription`).
- The Developer permission set stays useless in Prod (`DenyDeveloperPermissionSetInProd`).
- Build documents with `jsonencode()`. Never use `aws_iam_policy_document`.

## 3. Prove the change

1. Add an assertion in `modules/guardrails/tests/guardrails.tftest.hcl` for the new statement, plus
   an `expect_failures` run if you added a variable validation.
2. **Mutation check:** break your own statement (remove the action, widen the exemption) and confirm
   that a test fails. Then revert. A guardrail test that can't fail is decoration.
3. Run `/validate`.

## 4. Roll out

1. Shared changes apply automatically only to the **canary** entity (ADR-0008).
2. Exercise the new statement there with a real denied call. Check `50-denied-by-guardrails` in
   Athena and the `guardrail-tampering` alert if relevant.
3. Roll out by `workflow_dispatch`, one entity at a time. Attach to the narrowest OU first when the
   change could block workloads.

## 5. Document

- If the change alters what a control guarantees: update the row in `docs/controls-matrix.md`, and
  add or update an ADR if it changes a decision (ADR-0004 access, ADR-0005 residency and perimeter).
- If product teams can now hit the guardrail: update `docs/runbooks/guardrail-denied.md`.
