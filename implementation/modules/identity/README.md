# Module: identity

Runs in the **management account**, which hosts the Identity Center organization instance (ADR-0004).

**Permission sets**

| Permission set | Session | Policies |
|---|---|---|
| `ReadOnly` | 8h | `ReadOnlyAccess` + **explicit deny on data-plane reads** (S3 objects, secrets, KMS decrypt, DynamoDB items, SQS messages, SSM parameters, RDS Data API) |
| `Developer` | 8h | `PowerUserAccess`. Assigned to NonProd only; an SCP makes it useless in Prod. |
| `PlatformAdmin` | **1h** | `AdministratorAccess`. Just-in-time: the IdP group is empty unless an approved request is active (see [runbooks/jit-elevation.md](../../docs/runbooks/jit-elevation.md)). |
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

Tests (6 runs):

- Developer only in NonProd;
- only ReadOnly, SecurityAudit and PlatformAdmin in Prod;
- auditors only in log-archive;
- PlatformAdmin session of 1h, none above 8h;
- data-plane deny on the read-only sets;
- Auditor scoped to audit resources;
- break-glass needs MFA;
- input validation.
