# Runbook: resource shared outside the entity

Alert: `external-access-found` · Severity: **SEV2** · Routed to the Platform channel and ticket
queue; Security is informed.

## What it means

IAM Access Analyzer (zone of trust = this entity's organization) found a resource policy that grants
access to a principal **outside the entity**: another entity, the group, a vendor, or the public.
"One entity must never be able to read another entity's data", so every finding is either a
documented exception or a bug.

The RCP data perimeter already blocks outside principals for the services it covers (S3, KMS, SQS,
Secrets Manager, DynamoDB, ECR, CloudWatch Logs, STS). Access Analyzer is the detective backstop,
including for services the RCP doesn't cover.

## Triage

1. In the security account, open IAM Access Analyzer (alert region) and find the finding by
   resource ARN. Note the external principal, the access level and whether it's public.
2. Is there an ADR or approved exception for this sharing (for example the bank partner
   integration)? If yes, archive the finding with an archive rule via PR, referencing the ADR.

## Respond

- **Not approved:** remove the statement through the owning team's IaC (or the blueprint if it's a
  platform resource). Confirm with Access Analyzer that the finding resolves.
- **Public access:** escalate to SEV1 with the owner and Security. Check what was accessed with
  CloudTrail data events, if enabled for that bucket, or S3 access logs.
- Check why the guardrails didn't prevent it (service not covered by the RCP, or an exempt resource)
  and add the gap to the backlog.

## DORA

- Exposure of customer data to an outside party is a candidate major incident and a GDPR personal
  data breach (72-hour clock). Classify with [oncall.md](../oncall.md#dora-classification) and
  involve the DPO.
- Keep as evidence: the finding, the remediation PR and the access review of the exposure window.
