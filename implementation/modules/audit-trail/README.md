# Module: audit-trail

Answers "who accessed what, and when", with logs that can't be tampered with (ADR-0003). It spans
two accounts by nature:

| Account (provider) | Resources |
|---|---|
| `log-archive` (default `aws`) | KMS key `alias/platform-audit-logs` (rotation on; CloudTrail may encrypt, describe it and decrypt for the S3 Bucket Key, all bound to the trail ARN; Config of this org may encrypt). The evidence-key SCP means nobody can disable or delete it. Archive bucket with **Object Lock** (mode and years from `entity.yaml`), versioning, Block Public Access and SSE-KMS. Its bucket policy denies **every delete, for everyone**, allows writes only from this org's trail and Config, and lets each account's Config recorder write **only under its own account id**. TLS only. Also: the delivery-gap alarm, the Athena workgroup, the Glue database and the saved queries. |
| management (`aws.management`) | Organization trail: all regions, global events, log file validation, KMS. Data events: reads of the archive ("who read the logs"), **every write to the Terraform state** (SEV1 unless the pipeline made it), and **human access to S3 objects and DynamoDB items**: Identity Center sessions and break-glass users, selected by `userIdentity.arn`. |

Human data access is the AWS-level answer to "who looked at this customer's record". Pipeline and
read-only roles can't read data at all (`readers-no-data` SCP), so the volume (and cost) of these data
events stays small. Access through the application (a back-office user opening a customer) is logged by
the product: that is part of the minimum product contract.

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
| `80-identity-center-activity` | Assignment, permission-set and SCIM group changes (JIT grants arrive as `PatchGroup` from `identitystore-scim`) |
| `90-human-data-access` | Which human session read or changed which S3 object or DynamoDB item |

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
  - Config history writable only under the recorder's own account;
  - trail and key bound to each other, including the DescribeKey and Bucket Key statements;
  - read-only data events on the archive, state-write and human data-access selectors;
  - the delivery-gap alarm;
  - Athena encryption, projection and the SCIM query;
  - rejection of bad retention, lock mode and account ids.
