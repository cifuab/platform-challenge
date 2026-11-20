# Runbook: guardrail tampering

Alert: `guardrail-tampering` · Severity: **SEV1** · Paged: Platform on-call, escalation to Security.

## What it means

A principal other than the platform pipeline tried to stop or weaken logging, detection, encryption
or key protection:

- logging: `StopLogging`, `DeleteTrail`;
- detection: `DeleteDetector`, `DisableSecurityHub`, `StopConfigurationRecorder`, `DeleteAnalyzer`;
- encryption: `DisableEbsEncryptionByDefault`, `DeletePublicAccessBlock`;
- keys: `ScheduleKeyDeletion`, `DisableKey`;
- membership: `LeaveOrganization`.

The SCPs deny these calls, so most alerts are **attempts**. An attempt is still the signal: either
a compromised identity is probing, or someone's tooling is broken.

## Triage

1. From the alert, note `account`, `region`, `event_id`, `resources`.
2. Find the event and the principal: Athena query `50-denied-by-guardrails` (attempts) or
   `20-activity-by-principal` with the principal ARN. Was the call **denied**
   (`errorCode = AccessDenied`) or did it **succeed**?
3. If it succeeded, the guardrail failed. Go straight to SEV1 incident handling with Security.

## Respond

- **Denied attempt by a known automation:** contact the owning team, stop the automation, and fix it
  through the paved road. It's a product bug if the paved road made them try.
- **Denied attempt by a human or unknown principal:**
  1. Disable the session. For Identity Center, remove the user from the group; for roles, revoke
     sessions via an `aws:TokenIssueTime` deny.
  2. Review everything that principal did (`20-activity-by-principal`).
- **Succeeded:**
  1. Re-enable the service through the pipeline: re-run apply for the entity.
  2. Check the delivery gap: did logs stop? See [audit-log-delivery-gap.md](audit-log-delivery-gap.md).
  3. Find out why the SCP didn't stop it: an exempt principal, or a new API not covered. Fix the SCP
     in the canary first.

## DORA

- Disabling logging or detection affects the integrity of security monitoring. Classify with
  [oncall.md](../oncall.md#dora-classification) and inform Compliance if it succeeded or involved an
  unknown principal.
- Keep as evidence: the CloudTrail event, the query exports, the timeline and the SCP fix PR.
