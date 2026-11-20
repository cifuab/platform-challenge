# Runbook: access model changed outside the pipeline

Alert: `access-model-change-outside-pipeline` · Severity: **SEV1** · Paged: Platform on-call,
escalation to Security.

## What it means

The access model was changed by a principal other than the pipeline roles (`platform-apply`,
`platform-org-admin`):

- Organizations policies, accounts or delegated administrators;
- Identity Center permission sets and assignments;
- **IAM in the management account**: users, access keys, login profiles, roles and their trust or
  policies, MFA devices, identity providers. SCPs don't apply there, so this alert is what makes
  persistence (a new user or key, a re-trusted role) visible.

Every legitimate change to the access model is a reviewed PR, so this is either an emergency fix by
break-glass (which should also have paged) or a compromise.

## Triage

1. Note `event_id`, `time` and the event name from the alert (`detail_type`, `resources`).
2. Athena: `40-guardrail-changes` (Organizations) or `80-identity-center-activity` (Identity
   Center) for today. Identify the principal and the exact change.
3. Is there an open incident with break-glass use? If yes, attach this alert to it.

## Respond

1. Restore the declared state: run the `apply` workflow for the entity, which reverts SCP, RCP and
   assignment changes. **Don't** fix it by hand.
2. If a permission set or assignment was added, check what the new access was used for
   (`20-activity-by-principal`).
3. Remove the access path that allowed the change. Assume compromise until the principal is
   identified and confirmed.
4. If the change was a legitimate emergency, open the PR that makes it permanent, or confirm it is
   reverted.

## DORA

- Unauthorised changes to access rights are in scope of Art. 9(4)(c) and change management
  (Art. 9(4)(e)). Classify with [oncall.md](../oncall.md#dora-classification), and inform
  Compliance.
- Keep as evidence: the query exports, the revert apply run (GitHub Environment approval), and the
  timeline.
