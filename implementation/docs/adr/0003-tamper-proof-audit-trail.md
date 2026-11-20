# ADR-0003: Tamper-proof audit trail

- **Status:** Proposed
- **Date:** 2026-11-20

## Context

The regulator wants to know **who accessed what and when**. It wants **audit and security logs
tamper-proof for years**, and **evidence** of all this. Logs can't be backfilled: if they aren't
immutable from the first day, the gap stays forever.

## Decision

Per entity:

- **Organization CloudTrail**, created in the management account:
  - multi-region, so it also records attempts in denied regions;
  - global service events included;
  - **log file integrity validation** turned on (signed digest files);
  - encrypted with a **customer-managed KMS key** owned by the log-archive account.
- **Selected data events.** Read access to the audit bucket itself, so "who read the logs" is
  logged too. Only reads are recorded: logging writes to the trail's own bucket would loop.
- **Log-archive bucket** in the `log-archive` account:
  - **S3 Object Lock in COMPLIANCE mode**, with default retention = `compliance.log_retention_years`
    from `entity.yaml`. In COMPLIANCE mode no user, including the root user, can delete or overwrite
    a locked object version, shorten its retention or change its mode.
  - Versioning, bucket-owner-enforced object ownership, Block Public Access, SSE-KMS.
  - The bucket policy denies non-TLS access and **every delete action**. It allows writes only from
    CloudTrail and Config for this org (`aws:SourceOrgID`).
  - Lifecycle moves objects to colder storage classes and expires them only after retention.
- **The canary entity uses GOVERNANCE mode.** It's synthetic, and must be cleanable.
- **Querying.** An Athena workgroup with saved queries ("all actions by principal X", "who used
  PlatformAdmin in prod", "who read the audit logs", "guardrail changes"). The Auditor permission
  set can run them without any write access.
- **A delivery-gap alarm** pages SEV1 if no new log objects arrive for an hour (ADR-0007). The SCPs
  deny `StopLogging`, `DeleteTrail` and similar actions to everyone except platform roles.

## Alternatives

- **CloudWatch Logs as the system of record.** It's easy to query, but not WORM. Retention and
  deletion are controlled by IAM, which is weaker evidence.
- **A managed query store as the primary record.** Convenient SQL, but we prefer an explicit WORM
  primitive that is independently assessed (S3 Object Lock is assessed for SEC 17a-4(f) by Cohasset).
  Athena gives SQL on top anyway.
- **Logging data events for every bucket.** Expensive and noisy. Product teams opt their
  customer-data buckets in through an advanced event selector as an increment.

## Consequences

- **COMPLIANCE retention can't be undone.** A wrong value (for example 70 years) would lock storage
  and cost for decades. So:
  - the schema caps retention at 10 years;
  - a test asserts COMPLIANCE everywhere except the canary;
  - changing retention needs an ADR and Compliance approval (CODEOWNERS).
- Storage grows for years. Lifecycle transitions keep the cost low, and the cost is visible per
  entity.
- Investigations use Athena on S3, which is slower than a SIEM. Streaming security events to a
  SIEM/SOC is a later increment and doesn't replace this archive.
