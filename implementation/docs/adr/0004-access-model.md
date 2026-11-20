# ADR-0004: Access model

- **Status:** Proposed
- **Date:** 2026-11-20

## Context

DORA Art. 9(4)(c) asks for access limited to legitimate, approved functions, with sound
administration of access rights. Art. 9(4)(d) asks for strong authentication, and Art. 9(4)(e) for
controlled, recorded changes. Auditors will ask who can do what in prod, how privileged access is
approved, and to see the reviews.

## Decision

### Humans: IAM Identity Center, federated from the corporate IdP

- An organization instance in each entity's home region, with SAML for sign-in and SCIM for
  groups. Groups are named `aws-<entity>-<role>`.
- **No IAM users in member accounts.** An SCP denies `iam:CreateUser`, `iam:CreateAccessKey` and
  `iam:CreateLoginProfile`.
- **Centralized root access** (`RootCredentialsManagement`, `RootSessions`): member accounts have no
  root credentials. Root tasks use `sts:AssumeRoot` sessions from the management account. The root
  SCP denies root principals except those sessions (`aws:AssumedRoot`).

| Permission set | Where | Session | Notes |
|---|---|---|---|
| `ReadOnly` | all accounts | 8h | `ReadOnlyAccess` **plus an explicit deny on data-plane reads** (S3 objects, secrets, KMS decrypt, DynamoDB items, SQS messages…). Read-only must never mean "can read customer data". |
| `Developer` | **non-prod only** | 8h | `PowerUserAccess` within the SCPs. An SCP on the Prod OU denies the Developer role even if someone assigns it there by mistake. |
| `PlatformAdmin` | all accounts | **1h** | `AdministratorAccess`, **just-in-time only**. The IdP group is empty by default; membership is granted per request for ≤ 4h, after a second engineer approves. |
| `SecurityAudit` | all accounts | 8h | `SecurityAudit` + `ViewOnlyAccess`, for Security and the SOC |
| `Auditor` | security and log-archive accounts | 4h | Runs the saved Athena queries over the audit trail. No write, no data-plane access to workloads. |

### Machines: OIDC, no long-lived keys

- **Platform pipeline** (GitHub Actions → management account):
  - `platform-plan`: read-only, for pull requests and drift checks.
  - `platform-apply`: only `main`, only through the GitHub Environment `<entity>-apply`, which has
    required reviewers. The approval record is the change-management evidence.
  - In member accounts the pipeline assumes `platform-readonly` or `platform-org-admin`. The SCPs
    protect all `platform-*` roles.
- **Product teams:** each workload account has one deploy role per product repository, trusted only
  for `repo:<org>/<repo>:environment:<entity>-<account>`.
  - The role has `PowerUserAccess` and a permissions boundary. It may only create IAM roles that
    carry the same boundary.
  - The prod GitHub environments have required reviewers.

### Break-glass

- Two IAM users in the **management account** (SCPs don't apply there): hardware MFA and a long
  password, split and sealed. They have no access keys.
- They can only act with MFA, and they reach member accounts by assuming `platform-org-admin`.
- **Any break-glass sign-in pages SEV1.** It's tested every quarter, and the test is evidence.

### Reviews

Every quarter, export the assignments and last-used data (IAM Access Analyzer unused-access findings)
and record a decision per access. Manual in v1, automated by initiative C.

## Consequences

- No human writes in Prod. Every prod change is a reviewed PR, a JIT session (logged and alerted
  SEV3 to `#platform-audit`), or break-glass (paged).
- Platform engineers in the parent company operate entity infrastructure. That's an intra-group ICT
  service and must be in each entity's register of information (Assumption #4 in INITIATIVES.md).
- GitHub is shared across entities, because the product code is the same everywhere. Credentials
  aren't shared: they are per entity and per environment, and customer data never passes through CI.
- `PowerUserAccess` on deploy roles is broad, bounded by the SCPs, the permissions boundary and
  environment reviews. As usage stabilises, narrow it with policies generated from CloudTrail
  activity (IAM Access Analyzer).
