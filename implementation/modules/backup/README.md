# Module: backup

Runs in the **backup account** (Security OU). It turns the backup policy in `modules/guardrails`
into recovery evidence (ADR-0006, DORA Art. 12).

- **Central vault `<entity>-central`.**
  - A customer-managed KMS key (`alias/platform-backup-central`).
  - **Vault Lock**: COMPLIANCE mode for real entities, which becomes immutable after a 3-day grace
    period; GOVERNANCE for the canary. Bounds are 7–3650 days.
  - Its policy accepts copies only from this organization, and denies deleting recovery points to
    everyone.
- **Weekly restore test.**
  - Restores the latest recovery point from the *central* copies, so the restore runs on systems
    segregated from the source (Art. 12(3)).
  - Keeps the restored copy for 1 hour for validation; AWS Backup then deletes it.
  - Runs with the SCP-protected `platform-restore-testing` role.
  - S3 is tested from day one. RDS/Aurora need networking in the backup account, so they come with
    ADR-0009.
- **Evidence.** Backup Audit Manager report plans write restore-job reports and backup-job reports
  (all workload accounts) to an encrypted, versioned bucket.
- **Alerts.** A failed backup, copy or restore job raises a SEV2 alert through the alert catalog.

A precondition rejects central retentions outside the Vault Lock bounds. Without it, copies would
be refused and backups would silently stop being segregated.

Tests (5 runs):

- compliance vs governance lock;
- org-only copies;
- undeletable recovery points;
- restore tests from the central vault with the latest recovery point;
- name constraints;
- report plans;
- rejection of out-of-bounds retention and unsupported restore types.
