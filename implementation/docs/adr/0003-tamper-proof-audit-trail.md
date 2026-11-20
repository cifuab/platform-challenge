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
- **Selected data events:**
  - read access to the audit bucket itself, so "who read the logs" is logged too. Only reads are
    recorded: logging writes to the trail's own bucket would loop;
  - **every write to the Terraform state bucket**, because a resource planted in state would be
    destroyed by the next apply. Writes not made by the pipeline page SEV1;
  - **human access to S3 objects and DynamoDB items** (Identity Center sessions and break-glass
    users, selected with `userIdentity.arn`): "who looked at this customer's record" at the AWS
    level. Pipeline and read-only roles can't read data at all (`readers-no-data` SCP), so these
    events stay few.
- **Log-archive bucket** in the `log-archive` account:
  - **S3 Object Lock in COMPLIANCE mode**, with default retention = `compliance.log_retention_years`
    from `entity.yaml`. In COMPLIANCE mode no user, including the root user, can delete or overwrite
    a locked object version, shorten its retention or change its mode.
  - Versioning, bucket-owner-enforced object ownership, Block Public Access, SSE-KMS.
  - The bucket policy denies non-TLS access and **every delete action**. It allows writes only from
    CloudTrail and Config for this org (`aws:SourceOrgID`). Each account's Config recorder may write
    only under its own account id, so no account can forge another's configuration history.
  - Lifecycle moves objects to colder storage classes and expires them only after retention.
- **The key is evidence too.** Object Lock keeps ciphertext. An SCP denies disabling or deleting the
  audit key, and retargeting its alias, to **every** principal, the pipeline included.
- **The canary entity uses GOVERNANCE mode.** It's synthetic, and must be cleanable. It doesn't
  exercise COMPLIANCE semantics, so one small COMPLIANCE-mode test bucket with a 1-day retention in
  the canary is a production-readiness gate.
- **Querying.** An Athena workgroup with saved queries ("all actions by principal X", "who used
  PlatformAdmin in prod", "who read the audit logs", "guardrail changes", "which human touched which
  record"). The Auditor permission set can run them without any write access.
- **A delivery-gap alarm** pages SEV1 if no new log objects arrive for an hour (ADR-0007).
- **Who can stop the trail.** The org trail lives in the **management account, which SCPs don't
  cover**. Member accounts can't modify an organization trail at all. In the management account,
  the controls are:
  - the access model: only `platform-apply` and break-glass hold unrestricted admin there, and the
    JIT PlatformAdmin permission set explicitly denies `cloudtrail:Stop*/Delete*/Update*/Put*`;
  - the SEV1 alerts on any such call;
  - the WORM copy: whatever was delivered stays.

  Member-account trails, if anyone created one, are covered by the SCP.

**What is still missing** (production-readiness gates, [INITIATIVES.md](../../../INITIATIVES.md)):
immutable storage for **findings** (GuardDuty/Security Hub exports), **change approvals** (GitHub
review and environment approval records) and **incident records**. Today these live in the tools
that produce them. The plan is an export into the archive under its own prefixes.

## Alternatives

- **CloudWatch Logs as the system of record.** It's easy to query, but not WORM. Retention and
  deletion are controlled by IAM, which is weaker evidence.
- **A managed query store as the primary record.** Convenient SQL, but we prefer an explicit WORM
  primitive that is independently assessed (S3 Object Lock is assessed for SEC 17a-4(f) by Cohasset).
  Athena gives SQL on top anyway.
- **Logging data events for every bucket.** Expensive and noisy. Instead, human sessions are logged
  for every bucket and table (few events), and pipeline and read-only roles can't read data at all.
  A product team can add its customer-data buckets for *all* principals with an advanced event
  selector, as an increment.

## Consequences

- **COMPLIANCE retention can't be undone.** A wrong value (for example 70 years) would lock storage
  and cost for decades. So:
  - the schema caps retention at 10 years;
  - a test asserts COMPLIANCE everywhere except the canary;
  - changing retention needs an ADR and Compliance approval. Compliance is the only code owner of
    `entity.yaml`, so its approval is required.
- Storage grows for years. Lifecycle transitions keep the cost low, and the cost is visible per
  entity.
- Investigations use Athena on S3, which is slower than a SIEM. Streaming security events to a
  SIEM/SOC is a later increment and doesn't replace this archive.
