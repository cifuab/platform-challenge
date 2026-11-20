# ADR-0006: Recovery evidence

- **Status:** Proposed
- **Date:** 2026-11-20

## Context

DORA Art. 12 asks for documented backup policies based on criticality. It asks for periodic testing
of backup and restore procedures (12(2)), and for restoring on systems **physically and logically
segregated** from the source (12(3)). The regulator wants proof that we *can* recover, not a plan
saying we would.

## Decision

- **Backups are opt-in by tag, with policy-enforced defaults.** An Organizations **backup policy**
  on the Workloads OU defines two plans:

  | Tag `backup-tier` | Plan | Local vault | Copy in the backup account |
  |---|---|---|---|
  | `critical` | Daily, plus continuous backups (point-in-time restore) | 35 days | 90 days |
  | `standard` | Daily | 14 days | 35 days |

  Product teams only tag their data stores. Untagged prod data stores are reported by a Config rule
  (later increment) and appear in the access/backup review.
- **Segregation.**
  - Each workload account has a local vault (`<entity>-local`, its own KMS key).
  - Every recovery point is copied to `<entity>-central` in the dedicated **backup account** (Security
    OU). That vault has **Vault Lock in compliance mode**, with minimum and maximum retention. Not even
    the backup account's administrators can delete recovery points early.
  - A compromised workload account can't destroy its backups.
- **Proof.**
  - A **restore testing plan** in the backup account restores the latest copy from the central vault
    every week, validates it, and AWS Backup deletes it afterwards. That's a restore on segregated
    systems, Art. 12(3).
  - Failed backup, copy or restore jobs alert SEV2 (ADR-0007).
  - A Backup Audit Manager report plan writes restore-job reports to an evidence bucket.
- **Disaster recovery.** At launch the entity runs in one approved region across several AZs
  (Assumption #6). If `regions.dr` is set, adding a cross-region copy action to the backup policy is a
  small increment (see `implementation/README.md`).

## Consequences

- v1 restore tests cover S3, because that needs no networking in the backup account.
  RDS/Aurora restore tests need a subnet group in the backup account, so they arrive with the
  networking baseline (ADR-0009).
- Cross-account copies of encrypted resources need customer-managed keys that the backup account can
  use. AWS-managed keys can't be shared. The data-store modules for product teams (initiative B) must
  use CMKs. That is documented in the account contract.
- Compliance-mode Vault Lock can't be removed once its grace period ends. As with Object Lock, the
  canary uses governance mode, and any retention change needs an ADR.
