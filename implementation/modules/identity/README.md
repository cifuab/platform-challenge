# Module: identity

Runs in the **management account**, which hosts the Identity Center organization instance (ADR-0004).

**Permission sets**

| Permission set | Session | Policies |
|---|---|---|
| `ReadOnly` | 8h | `ReadOnlyAccess` + **explicit deny on data-plane reads**: S3 objects, DynamoDB items (PartiQL and streams included), Kinesis records, CloudWatch Logs events, secrets, KMS decrypt, SQS messages, SSM parameters, RDS Data API, user pools, search domains. `ReadOnlyAccess` grants many of these; the `readers-no-data` SCP repeats the deny in every member account. |
| `Developer` | 8h | `PowerUserAccess`. Assigned to NonProd only; an SCP makes it useless in Prod. |
| `PlatformAdmin` | **1h** | `AdministratorAccess` plus explicit denies: it can't assume, pass or change pipeline roles or break-glass users, create users or keys, change Organizations, Identity Center or StackSets, stop or blind the trail and the detectors, touch platform keys or their aliases, write Terraform state, or change the alert path. These denies hold in the management account too, where SCPs don't apply. Just-in-time: the IdP group is empty unless an approved request is active (see [runbooks/jit-elevation.md](../../docs/runbooks/jit-elevation.md)). |
| `SecurityAudit` | 8h | `SecurityAudit` + `job-function/ViewOnlyAccess` + the same data-plane deny |
| `Auditor` | 4h | `job-function/ViewOnlyAccess` + Athena, Glue, S3 and KMS scoped to the audit trail resources only |

**Assignment matrix** (computed from the account's OU, exported as `assignment_matrix` for the
quarterly access review):

| IdP group | Management | Security OU | NonProd | Prod |
|---|---|---|---|---|
| `aws-<id>-readonly` | ReadOnly | ReadOnly | ReadOnly | ReadOnly |
| `aws-<id>-developers` | — | — | **Developer** | ReadOnly |
| `aws-<id>-platform-admins-jit` | PlatformAdmin | PlatformAdmin | PlatformAdmin | PlatformAdmin |
| `aws-<id>-security` | SecurityAudit | SecurityAudit | SecurityAudit | SecurityAudit |
| `aws-<id>-auditors` | — | Auditor (log-archive only) | — | — |

**Break-glass:** two IAM users under `/break-glass/` in the management account, in a group that can
act only with MFA, plus a strong password policy. Terraform never creates passwords, login profiles
or access keys. They are set in a recorded ceremony with hardware MFA. Every sign-in pages SEV1.

**Prerequisites** (setup ceremony, [runbooks/new-entity.md](../../docs/runbooks/new-entity.md)):

- The Identity Center organization instance is enabled in the home region. There's no API for this
  in a management account.
- The IdP is connected (SAML + SCIM), and the five groups exist.

Tests (7 runs):

- Developer only in NonProd;
- only ReadOnly, SecurityAudit and PlatformAdmin in Prod;
- auditors only in log-archive;
- PlatformAdmin session of 1h, none above 8h;
- data-plane deny on the read-only sets, PartiQL, streams and logs included;
- JIT PlatformAdmin can't change the pipeline identities, the trail and detectors, guardrails or the
  Terraform state;
- Auditor scoped to audit resources;
- break-glass needs MFA;
- input validation.
