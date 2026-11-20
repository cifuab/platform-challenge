# Runbook: GuardDuty finding

Alerts: `guardduty-high` (severity 7+, **SEV1**, paged) · `guardduty-medium` (4–6.9, SEV3, weekly
digest).

## What it means

GuardDuty detected likely malicious or anomalous activity: credential misuse, crypto-mining,
communication with known bad hosts, malware on EBS volumes, suspicious runtime behaviour, or RDS
brute force. The alert carries the finding's account, region and resource ARNs. The finding
details stay in GuardDuty (security account), never in the page.

## Triage

1. In the **security account** (SecurityAudit permission set), open GuardDuty in the alert's
   region and find the finding by resource ARN and time. Read the type, affected resource, actor
   and evidence.
2. Decide:
   - **true positive**: continue;
   - **expected behaviour** (for example a pentest announced through change management): archive it
     with a note and a suppression rule via PR, never by hand;
   - **unclear**: treat it as a true positive.

## Respond

- **Compromised credentials** (`UnauthorizedAccess:IAMUser/*`, `CredentialAccess:*`): revoke
  sessions, rotate, and review the principal's activity (`20-activity-by-principal`).
- **Compromised workload** (EC2, ECS, EKS findings): isolate it through the owning product team's
  runbook (security group / scale to zero). Keep the volume for forensics (snapshot; the backup
  policy also protects it).
- **Data exfiltration types** (S3 anomalous access): identify the objects and the destination. The
  RCP perimeter should have blocked principals outside the entity; check `50-denied-by-guardrails`.
- Escalate to Security for every confirmed high finding. Product teams are engaged when their
  workload is involved.

## DORA

- A confirmed compromise affecting customer data or critical services is a candidate major ICT
  incident. Classify with [oncall.md](../oncall.md#dora-classification) and hand off to Compliance.
- Keep as evidence: the finding JSON (export it from the security account), the actions taken and
  the timeline.
