# Module: guardrails

Runs in the **management account**. It holds every Organizations policy of the entity, built with
`jsonencode()` so the tests assert on the real JSON.

| Policy | Type | Attached to | What it enforces |
|---|---|---|---|
| `scp-root-baseline` | SCP | root | No leaving the org. No root user except centralized `sts:AssumeRoot` sessions (`aws:AssumedRoot`). No IAM users or access keys. Only `platform-*` roles may touch the trail, Config, GuardDuty, Security Hub, Access Analyzer, EBS default encryption, account-level S3 Block Public Access, platform roles, platform alarms and rules, and platform KMS keys. |
| `scp-region-residency` | SCP | root | Deny everything outside `regions.allowed`, **for every principal**. The global-service `NotAction` list is the AWS sample, verbatim. |
| `scp-prod-change-control` | SCP | Prod OU | The Developer permission set can do nothing in Prod. Deleting customer data (DBs, tables, buckets, backups, keys) is reserved for the platform pipeline. |
| `scp-security-ou` | SCP | Security OU | Audit-log buckets, backup vaults, the alert bus and alert topics can only be reconfigured by `platform-*` roles. |
| `scp-suspended` | SCP | Suspended OU | Deny all |
| `rcp-data-perimeter` | RCP | root | S3, SQS, KMS, Secrets Manager, DynamoDB, ECR, CloudWatch Logs and STS accept only this org's principals, or AWS services acting for this org. TLS only, including SNS and all of STS. |
| `ec2-baseline` | Declarative (EC2) | root | IMDSv2 required and enforced, no public AMI or snapshot sharing, no serial console. Errors link to the runbook. |
| `ai-opt-out` | AI services opt-out | root | AWS AI services must not keep content; child policies can't override it |
| `tags` | Tag policy | root | Allowed values for `data-classification` and `backup-tier`. Report-only until a canary period confirms the resource types to enforce. |
| `backup` | Backup policy | Workloads OU | `backup-tier=critical\|standard` → daily backups to `<entity>-local`, copied to `<entity>-central` in the backup account (ADR-0006) |

The design choices are deliberate, and each has a test:

- **The RCP leaves `sts:AssumeRoleWithWebIdentity` and `sts:AssumeRoleWithSAML` out of its identity
  perimeter.** Otherwise GitHub OIDC and Identity Center would break.
- **SNS isn't in the identity perimeter.** Subscription confirmation is an anonymous call, so an
  identity perimeter would stop PagerDuty and email subscriptions from ever confirming. Topics are
  protected by TLS (RCP) and org-scoped topic policies (`modules/alerting`).
- **Policy limits are asserted per type** (verified 2026-11-20): SCP 10,240 characters and 10 per
  target; RCP 5,120 and 5 per target; declarative, backup and tag 10,000; AI opt-out 2,500.

Tests: 12 runs with a mock provider (`tests/guardrails.tftest.hcl`). Mutation check: three realistic
regressions were injected (a pipeline exemption from residency, GitHub OIDC inside the RCP, `s3:*`
exempt from residency). Each one fails exactly the test written for it.

To verify on first apply in the canary entity: Organizations validates the declarative, backup and
tag policy content against its own grammar. Our tests check structure and values, not the AWS
grammar.
