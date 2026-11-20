# Runbook: drift detected

Trigger: the nightly `drift` workflow opened or updated an issue "Drift detected in entity `<id>`"
· Severity: SEV3 (next business day), unless the drift is on a guardrail, identity or the audit
trail. Then treat it as `access-model-change-outside-pipeline` (SEV1).

## What it means

The live configuration of the entity differs from the code. Either someone changed something outside
the pipeline (break-glass, JIT console work, a product team with too much access), or AWS changed a
default, or a provider upgrade changed how a resource reads.

## Triage

1. Open the drift run from the issue and read the plan for the affected unit. What would Terraform
   change?
2. Who changed it? Athena `20-activity-by-principal`, or search the event name from the plan in
   `10-activity-in-account` for the last 24 hours.

## Respond

- **Unauthorised change:** re-apply through the pipeline to restore it. If it touched guardrails,
  identity or logging, escalate to SEV1.
- **A legitimate emergency change:** make it permanent with a PR, or revert it, within 2 business
  days. Comment on the issue with the PR link.
- **AWS or provider noise:** fix the code (`ignore_changes` with a comment, or a provider pin), and
  roll the fix out through the canary.
- Close the issue when the next drift run is clean.

## DORA

- Drift is the change-management control working (Art. 9(4)(e)): unrecorded changes are found within
  24 hours. Keep the issue as evidence of detection and resolution.
