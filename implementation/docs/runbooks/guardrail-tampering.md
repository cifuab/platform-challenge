# Runbook: guardrail tampering

Alert: `guardrail-tampering` · Severity: **SEV1** · Paged: Platform on-call, escalation to Security.

## What it means

A principal other than the platform pipeline tried to stop, weaken or **blind** logging and
detection, or to tamper with the controls that protect them:

- logging: `StopLogging`, `DeleteTrail`, `UpdateTrail`, `PutEventSelectors`;
- detection disabled: `DeleteDetector`, `DisableSecurityHub`, `StopConfigurationRecorder`,
  `DeleteAnalyzer`;
- detection blinded while still "on":
  - GuardDuty suppression filters (`CreateFilter`) and trusted IP lists (`CreateIPSet`);
  - Security Hub automation rules and configuration-policy changes;
  - Access Analyzer archive rules;
  - a redirected Config recorder or delivery channel;
- encryption: `DisableEbsEncryptionByDefault`, `DeletePublicAccessBlock`;
- keys: `ScheduleKeyDeletion`, `DisableKey`, and any create, delete or retarget of an
  `alias/platform-*` alias (platform keys are protected by alias);
- **Terraform state**: an object write or policy, versioning or lifecycle change on a `*-tfstate-*`
  bucket by anyone except `platform-apply` (and `platform-plan`, which can only write lock files).
  A planted resource in state would be destroyed by the next apply;
- membership: `LeaveOrganization`.

The SCPs (member accounts) and the PlatformAdmin permission set (management account) deny these
calls, so most alerts are **attempts**. An attempt is still the signal: either a compromised identity
is probing, or someone's tooling is broken.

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
- **Terraform state was written:**
  1. **Freeze applies** for the entity: reject pending `<id>-apply` approvals.
  2. Compare the state object with its previous version (the bucket is versioned), and restore the
     last version written by `platform-apply`.
  3. The next apply's guard ([`plan_guard.py`](../../scripts/plan_guard.py)) would refuse any destroy
     a planted resource causes. Don't add an `Allow-Destroy` trailer for it.
- **A detector was blinded** (a suppression filter, IP set, automation or archive rule exists):
  1. Remove it through the pipeline (re-apply).
  2. Review the findings it hid: GuardDuty and Security Hub keep archived and suppressed findings.

## DORA

- Disabling logging or detection affects the integrity of security monitoring. Classify with
  [oncall.md](../oncall.md#dora-classification) and inform Compliance if it succeeded or involved an
  unknown principal.
- Keep as evidence: the CloudTrail event, the query exports, the timeline and the SCP fix PR.
