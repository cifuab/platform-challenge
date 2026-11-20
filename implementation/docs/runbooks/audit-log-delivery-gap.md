# Runbook: audit log delivery gap

Alert: `audit-log-delivery-gap` · Severity: **SEV1** · Paged: Platform on-call.

## What it means

No organization-trail log object has reached the WORM archive in the log-archive account for an
hour. Every minute without delivery is a gap in the evidence regulators rely on ("who did what and
when"). Possible causes, roughly from most to least likely:

1. A KMS key policy or bucket policy change broke CloudTrail's permissions.
2. The trail was stopped or deleted. This should also have raised `guardrail-tampering`.
3. A regional CloudTrail or S3 issue (check the AWS Health Dashboard).
4. Very low activity across the whole entity (unlikely: AWS services make calls constantly).

## Triage

1. Management account, CloudTrail console or CLI: `aws cloudtrail get-trail-status --name <entity>-org-trail`.
   Check `IsLogging`, `LatestDeliveryError` and `LatestDeliveryTime`.
2. `LatestDeliveryError` names the problem (`AccessDenied`, `KMS.*`, `NoSuchBucket`).
3. Check AWS Health for CloudTrail or S3 events in the home region.

## Respond

- **Permission errors:** find the last change to the bucket policy or KMS key policy (Athena
  `40-guardrail-changes` or the Git history of `modules/audit-trail`). Re-apply the entity through
  the pipeline, which restores the declared policies.
- **Trail stopped:** re-apply through the pipeline, and open `guardrail-tampering` handling in
  parallel.
- **AWS-side issue:** follow AWS Health. CloudTrail delivers events retained during the outage
  later. Confirm the gap closes and record it.
- After recovery, confirm the gap with Athena (`10-activity-in-account` around the time window),
  and validate log integrity for the window with
  `aws cloudtrail validate-logs --trail-arn <arn> --start-time <t>`.

## DORA

- Loss of logging is a failure of a detection control (Art. 10) and can affect the integrity of
  evidence. Classify with [oncall.md](../oncall.md#dora-classification). Compliance must know the
  exact gap window, even if it was AWS-side.
- Keep as evidence: the trail status, the `validate-logs` output, the gap window and the cause.
