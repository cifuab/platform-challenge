# Module: audit-trail

Answers "who accessed what, and when", with logs that can't be tampered with (ADR-0003). It spans
two accounts by nature:

| Account (provider) | Resources |
|---|---|
| `log-archive` (default `aws`) | KMS key `alias/platform-audit-logs` (rotation on, bound to the trail ARN and the org's Config). Archive bucket with **Object Lock** (mode and years from `entity.yaml`), versioning, Block Public Access and SSE-KMS. Its bucket policy denies **every delete, for everyone** and allows writes only from this org's trail and Config, over TLS only. Also: the delivery-gap alarm, the Athena workgroup, the Glue database and the saved queries. |
| management (`aws.management`) | Organization trail: all regions, global events, log file validation, KMS, plus read-only data events on the archive ("who read the logs") |

**Saved queries** ([`queries/`](queries/)) use Athena execution parameters (`?`), so auditors
don't edit SQL:

| Query | Evidence for |
|---|---|
| `00-create-cloudtrail-table` | Run once: CloudTrail table with partition projection over the org trail layout |
| `10-activity-in-account` | Who did what, and when, in one account |
| `20-activity-by-principal` | Everything one person or role did |
| `30-privileged-sessions` | Root, break-glass, JIT PlatformAdmin and pipeline sessions (privileged access review) |
| `40-guardrail-changes` | Changes to policies, OUs and accounts (change management) |
| `50-denied-by-guardrails` | Requests blocked by SCPs, RCPs or IAM |
| `60-audit-log-reads` | Who read the audit logs |
| `70-console-sign-ins` | Sign-ins, with MFA and outcome |
| `80-identity-center-activity` | Assignment, permission-set and SCIM group changes (JIT grants) |

Notes:

- `terraform validate` isn't run on this module directly: a module with `configuration_aliases`
  can't be validated as a root module. `terraform test` (mock providers for both aliases) validates
  and plans it instead.
- S3 Lifecycle doesn't transition objects smaller than 128 KB by default, so many small CloudTrail
  files stay in STANDARD. The cost is small and visible per entity.
- Tests (8 runs):
  - COMPLIANCE/GOVERNANCE retention;
  - absolute deny on deletes;
  - TLS only;
  - trail and key bound to each other;
  - read-only data events;
  - the delivery-gap alarm;
  - Athena encryption and projection;
  - rejection of bad retention, lock mode and account ids.
