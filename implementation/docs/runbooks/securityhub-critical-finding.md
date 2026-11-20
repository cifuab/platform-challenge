# Runbook: Security Hub critical finding

Alert: `securityhub-critical` · Severity: **SEV2** (same business day) · Routed to the Platform
channel and ticket queue.

## What it means

A control from AWS Foundational Security Best Practices or CIS 3.0 failed with CRITICAL severity on
a resource of the entity. Examples: a security group open to the world on an admin port, root
without MFA, a public snapshot. Most criticals are configuration problems, not active attacks, so
the response is same-day, not middle-of-the-night.

## Triage

1. In the security account, open Security Hub (home region; findings are aggregated there), filter
   by the resource ARN from the alert, and read the control ID and its remediation text.
2. Find the owner: product team resource (tags, deploy role in CloudTrail) or platform resource.

## Respond

- **Platform resource:** fix it in the blueprint (PR, canary first) unless it's drift, in which
  case re-apply.
- **Product resource:** open a ticket for the owning team, with the control ID and remediation, due
  within their SLA. If it exposes customer data, it becomes a SEV1 with them.
- **Accepted risk:** disable the control only through `securityhub_disabled_controls` in
  `modules/security-services`, with the justification in the PR. Security approves (CODEOWNERS).
- Set the finding's workflow status (NOTIFIED, then RESOLVED) so that the weekly review and
  evidence are accurate.

## DORA

- Usually not an incident; it's evidence that monitoring works (Art. 9(1)). If the finding shows
  data was actually exposed, classify with [oncall.md](../oncall.md#dora-classification).
- Keep as evidence: the finding history (Security Hub keeps it) and the fix PR.
