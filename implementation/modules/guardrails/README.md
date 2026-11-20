# Module: guardrails

Runs in the **management account**. It holds every Organizations policy of the entity, built with
`jsonencode()` so the tests assert on the real JSON.

| Policy | Type | Attached to | What it enforces |
|---|---|---|---|
| `scp-root-baseline` | SCP | root | No leaving the org. No root user except centralized `sts:AssumeRoot` sessions (`aws:AssumedRoot`). No IAM users or access keys. Only `platform-*` roles may disable **or blind** the trail, Config, GuardDuty, Security Hub and Access Analyzer (suppression and archive rules, trusted IP lists, automation rules, redirected Config delivery), or touch EBS default encryption, account-level S3 Block Public Access, platform roles (and the StackSets roles that create `platform-readonly`), platform alarms and rules, platform KMS keys **and their aliases**. Nobody, the pipeline included, may disable or delete the evidence keys, retarget their aliases, or bypass the KMS lockout check. |
| `scp-readers-no-data` | SCP | root | `platform-readonly` and the ReadOnly and SecurityAudit permission sets can't read data in any service: S3 objects, DynamoDB items (PartiQL and streams included), Kinesis, CloudWatch Logs events, secrets, parameters, queues, user pools, search domains, data APIs. `ReadOnlyAccess` grants many of these. |
| `scp-region-residency` | SCP | root | Deny everything outside `regions.allowed`, **for every principal**. The global-service `NotAction` list is the AWS sample except `config:*` (not exempt). `kms:*` is exempt only for calls made by AWS services on our behalf; direct KMS calls outside the approved regions are denied, because `kms:Encrypt` sends plaintext to the key's region. |
| `scp-prod-change-control` | SCP | Prod OU | The Developer permission set can do nothing in Prod. Humans can't chain into other roles (except JIT PlatformAdmin). Deleting customer data (DBs, tables, buckets, backups, keys) is reserved for the platform pipeline. |
| `scp-security-ou` | SCP | Security OU | Audit-log buckets, backup vaults, the alert bus and alert topics can only be reconfigured by `platform-*` roles. |
| `scp-suspended` | SCP | Suspended OU | Deny all |
| `rcp-data-perimeter` | RCP | root | S3, SQS, KMS, Secrets Manager, DynamoDB, ECR, CloudWatch Logs and STS accept only this org's principals, or AWS services acting for this org. TLS only, including SNS and all of STS. This is an *inbound* perimeter; the outbound resource perimeter is a production-readiness gate (ADR-0005). |
| `rcp-role-trust` | RCP | root | Who may assume roles, whatever their trust policies say: only `platform-apply` and break-glass assume `platform-org-admin` (Organizations created it trusting the whole management account); only `platform-plan` assumes `platform-readonly`; `app-*` roles are assumable only from their own account or by AWS services, never by OIDC or SAML federation. |
| `ec2-baseline` | Declarative (EC2) | root | IMDSv2 required and enforced, no public AMI or snapshot sharing, no serial console. Errors link to the runbook. |
| `ai-opt-out` | AI services opt-out | root | AWS AI services must not keep content; child policies can't override it |
| `tags` | Tag policy | root | Allowed values for `data-classification` and `backup-tier`. Report-only until a canary period confirms the resource types to enforce. |
| `backup` | Backup policy | Workloads OU | `backup-tier=critical\|standard` → daily backups to `<entity>-local`, copied to `<entity>-central` in the backup account (ADR-0006) |

SCPs don't apply to the management account. There, the equivalent controls are the explicit denies of
the PlatformAdmin permission set (`modules/identity`), the bucket policies, and the SEV1 alerts.

The design choices are deliberate, and each has a test:

- **The data-perimeter RCP leaves `sts:AssumeRoleWithWebIdentity` and `sts:AssumeRoleWithSAML` out
  of its identity perimeter.** Otherwise GitHub OIDC and Identity Center would break. The role-trust
  RCP then denies federation into `app-*` roles specifically.
- **SNS isn't in the identity perimeter.** Subscription confirmation is an anonymous call, so an
  identity perimeter would stop PagerDuty and email subscriptions from ever confirming. Topics are
  protected by TLS (RCP) and org-scoped topic policies (`modules/alerting`).
- **Policy limits are asserted per type** (verified 2026-11-20): SCP 10,240 characters and 10 per
  target; RCP 5,120 and 5 per target; declarative, backup and tag 10,000; AI opt-out 2,500.

Tests: 17 runs with a mock provider (`tests/guardrails.tftest.hcl`). Mutation checks: six realistic
regressions were injected, and each one fails exactly the test written for it:

- a pipeline exemption from residency;
- GitHub OIDC inside the RCP;
- `s3:*` exempt from residency;
- a pipeline exception on the evidence keys;
- PartiQL reads allowed again;
- any management role allowed to assume `platform-org-admin`.

To verify on first apply in the canary entity:

- Organizations validates the declarative, backup and tag policy content against its own grammar;
  our tests check structure and values, not the AWS grammar;
- the `${aws:ResourceAccount}` policy variable in the role-trust RCP;
- the `stacksets-exec-*` role name that service-managed StackSets use.
