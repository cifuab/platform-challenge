# Runbook: backup, copy or restore test failed

Alert: `backup-or-restore-failed` · Severity: **SEV2** (same business day) · Routed to the Platform
channel and ticket queue.

## What it means

An AWS Backup job failed, aborted or expired:

- a **backup** in a workload account: a data store isn't protected today;
- a **copy** to the central vault: the segregated copy is missing (DORA Art. 12(3));
- a **restore test** in the backup account: we can't currently prove we can recover.

## Triage

1. From the alert, note the account and the job type (`detail_type`). In that account's AWS Backup
   console, open the job by time and read the status message.
2. Common causes:
   - **Backup:** the resource was deleted, the role lacks permissions, or a KMS key the backup role
     can't use (product CMK policy).
   - **Copy:** the destination retention is outside the central Vault Lock bounds. The guardrails
     tests should prevent that, so check for drift. Or the source key isn't shared with the backup
     account.
   - **Restore test:** a restore metadata problem, an expired recovery point, or the role lacks
     permissions for the resource type.

## Respond

- Fix the cause through IaC (blueprint PR or the product team's PR). Never by hand, so the next
  entity doesn't repeat it.
- Run the job again on demand (backup or copy) or wait for the next restore window. Confirm success.
- If backups of a **critical** data store failed two days in a row, escalate to SEV1 with the owning
  team: the RPO is at risk.

## DORA

- A failed restore test is not an incident, but it's exactly what auditors check (Art. 12(2)
  periodic testing). Record the failure and the fix; the Backup Audit Manager restore-job report
  keeps the history.
- If a real restore is needed while backups are failing, classify with
  [oncall.md](../oncall.md#dora-classification).
