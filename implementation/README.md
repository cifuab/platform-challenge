# Implementation: the Entity Factory

This is the chosen initiative from [INITIATIVES.md](../INITIATIVES.md). It is a versioned blueprint
that turns one `entity.yaml` into a governed AWS Organization for a new regulated entity. Nothing
here has been applied to a real account. Everything can be checked offline.

## Check it (no AWS account, no credentials)

```powershell
pwsh implementation/scripts/validate.ps1      # Windows: downloads tools into .tools/ and .venv*/ first
```

```bash
bash implementation/scripts/bootstrap-tools.sh && make -C implementation validate   # Linux/macOS/CI
```

The same 27 steps run in CI ([`.github/workflows/validate.yml`](../.github/workflows/validate.yml)).

| Step | What it proves |
|---|---|
| `terraform fmt -check`, `init -backend=false`, `validate` (×9) | Every module is syntactically valid against the real AWS provider schema (v6.73). The provider validates argument formats even under mocks. |
| `terraform test` (×9, **68 runs**, mock providers) | The *behaviour* of each module. Every guardrail statement, the policy size and attachment limits, residency, the data and role-trust perimeters, Object Lock, Vault Lock, permission-set placement and denies, alert routing, the paging contract and the deploy-role trust are asserted on the planned JSON. Every validation rule has a negative test, and new security assertions were mutation-checked (a realistic regression is injected and must fail the test written for it). |
| `tflint` (×9, AWS ruleset 0.50) | Conventions and AWS-specific mistakes (unused declarations caught twice). |
| `pytest` (**178 tests**) | The entity contract (schema plus fleet invariants: approved regions, 64-character account emails, unique payers and supernets, one canary, production always pages); the alert catalog (a runbook per alert, page budget, no duplicate findings, pipeline exclusions paired with root and IAM users, sign-ins watched in every default region, tampering covers blinding, keys and state); IaC conventions (no access keys or login profiles, no `aws_iam_policy_document`, no hard-coded account ids); canary-first rollout and no lost applies; the destroy guard; the AI guard hook. |
| `entity_factory.py validate` | The same fleet invariants, as a CLI for humans and CI |
| `checkov` | 0 failures. 27 suppressions, each inline with its reason. |
| `terragrunt hcl fmt`, `stack generate`, `hcl validate --inputs --strict` (×3 entities) | For each entity, the 13 generated units resolve their `entity.yaml`, mocks and dependencies, and **every input matches a module variable**. A deliberately bogus input made this fail. |
| `actionlint` | The workflows are valid (expressions, permissions, shell). One scoped ignore: actionlint 1.7.12 doesn't know the documented `concurrency.queue` key yet ([`.github/actionlint.yaml`](../.github/actionlint.yaml)). |

`terragrunt render --format json` in any generated unit shows the exact backend, providers and inputs
that CI would use, without AWS. For example, run it in
`entities/nl/.terragrunt-stack/entity/.terragrunt-stack/guardrails`.

Tool versions used: Terraform 1.14.8, AWS provider 6.73.0, Terragrunt 1.2.2, tflint 0.64.0 (AWS
ruleset 0.50.0), Checkov 3.4.6, pytest 9.2.0, actionlint 1.7.12.

## Layout

| Path | Contents |
|---|---|
| [`entities/`](entities/) | `canary`, `de`, `nl`: an `entity.yaml` plus a one-block `terragrunt.stack.hcl` each. Also the JSON Schema and the Compliance-owned `approved-regions.yaml`. |
| [`catalog/`](catalog/) | `blueprint.yaml` (account layout), `stacks/entity` (the 13 units) and `units/*` (wiring each module to `entity.yaml`) |
| [`root.hcl`](root.hcl) | Loads the nearest `entity.yaml`, generates the S3 backend (native lockfile) and the providers (target account + management) |
| [`modules/`](modules/) | `organization`, `guardrails`, `audit-trail`, `identity`, `security-services`, `backup`, `alerting`, `account-baseline`, each with a README and tests |
| [`bootstrap/`](bootstrap/) | Per-entity state bucket and GitHub OIDC plan/apply roles (setup ceremony) |
| [`alerts/alert-catalog.yaml`](alerts/alert-catalog.yaml) | Every alert: severity, routing, pattern, runbook |
| [`docs/`](docs/) | [architecture](docs/architecture.md), [ADRs](docs/adr/README.md), [controls matrix](docs/controls-matrix.md), [on-call](docs/oncall.md), [runbooks](docs/runbooks/) |
| [`scripts/`](scripts/) | `validate.*`, `bootstrap-tools.*` (`--runtime` for deploy jobs), `entity_factory.py` (validate + scaffold), `affected_entities.py` (CI rollout rules, measured from each entity's last successful apply), `run_entity.sh` (plan, drift and apply the same way, including a new entity's staged first apply), `plan_guard.py` (refuses unapproved destroys) |
| [`tests/`](tests/) | pytest suites |

## How production would run it

See the [change path](docs/architecture.md#change-path) and [new-entity runbook](docs/runbooks/new-entity.md).

1. A PR is validated offline, then planned per affected entity with read-only OIDC roles. PR plans
   can read state but write only lock files.
2. After review and merge (code owners: Compliance alone for entity settings), it is applied through
   `<entity>-apply` (required reviewers). The apply job plans again to JSON and **refuses any destroy
   or replace** that no `Allow-Destroy:` trailer approved, then applies. Shared blueprint changes
   reach only the canary automatically; the rollout to other entities is an explicit dispatch.
3. Each entity is compared with its last *successful* apply (GitHub deployments), and pending runs
   queue instead of being cancelled. So a rejected, failed or cancelled run is picked up by the next.
4. A new entity is applied in two reviewed steps: the organization unit first, then everything,
   once the accounts and `platform-readonly` exist.
5. A nightly drift plan opens an issue on any difference.

## Independent review, and what it changed

Three AI reviewers with separate context went over this repository before delivery:

- a security reviewer, with an attacker's view;
- a wiring reviewer, on first-apply order, CI logic and AWS runtime behaviour;
- a critic playing a supervisor, a product lead and the platform lead.

They found 9 security findings, 11 wiring findings and 15 critique points. Two findings overlapped,
and each was checked against AWS or GitHub documentation before being fixed:

- **Fixed in code:** all 18 unique security and wiring findings (six `fix(...)` commits after the
  review), plus the critique points that are code: residency exemptions, evidence keys, WORM recovery
  reports, human data access, paging for every severity.
- **Written down as gates instead:** what needs a live account or another team, for example the
  outbound resource perimeter and application access logs. They are the production-readiness gates
  in [INITIATIVES.md](../INITIATIVES.md#production-readiness-gates-before-customer-data).

Details, including where the AI itself was wrong, are in the [session log](../ai/session-log.md).

## What only a real (canary) account can prove

The tests check our intent and the provider's argument schema, not AWS's server-side behaviour.
These checks happen on the first apply in the canary entity (ADR-0008), **before** any real entity:

- Organizations accepts the declarative EC2, backup, tag and AI-opt-out policy **grammar**, for
  example that `enable_continuous_backup` takes a boolean.
- EventBridge delivers **denied** API calls and matches the `$or`, `wildcard` and `anything-but`
  patterns as designed. Each catalog pattern gets a synthetic test event.
- Security Hub central configuration designates the delegated admin in linked regions from the home
  region.
- Restore testing restores S3 copies from the central vault in the backup account.
- Config delivers through the recorder role *and* through the service principal (both are allowed),
  and the `${aws:PrincipalAccount}` policy variable limits each recorder to its own prefix.
- The regions where sign-in events are recorded, which the management-account forwarding relies on.
- The review fixes that depend on AWS behaviour we cited but couldn't run:
  - the StackSets execution role name (`stacksets-exec-*`) and trusted access;
  - the `${aws:ResourceAccount}` variable in the role-trust RCP;
  - `aws:ViaAWSService` for KMS calls that services make on our behalf in other regions;
  - CloudTrail's `kms:Decrypt` under the trail's `aws:SourceArn`;
  - importing the auto-created GuardDuty detectors (`<id>@<region>`) and the organization;
  - Backup Audit Manager writing into an Object-Locked bucket;
  - `userIdentity.arn` data-event selectors;
  - email subscription confirmation on encrypted topics.

## Pseudo-code, and why

- **JIT elevation (IdP side):** the IdP's own access-request product (Entra PIM / Okta) is
  configured, not coded. The flow and pseudo-code are in
  [runbooks/jit-elevation.md](docs/runbooks/jit-elevation.md).
- **Quarterly access review:** manual in v1. It uses the `assignment_matrix` output, Access Analyzer
  unused-access findings and Athena query `30`. Automating it is initiative C.

## Cut on purpose (and the order I'd do it next)

The production-readiness gates in [INITIATIVES.md](../INITIATIVES.md#production-readiness-gates-before-customer-data)
come first: they block customer data. After them:

| # | Next | Why it waited |
|---|---|---|
| 1 | **Networking baseline**: IPAM from `network.supernet`, VPC per workload account, endpoints, central egress with an allow-list, VPC Block Public Access (ADR-0009) | Depends on the pilot team's runtime and ingress choices; easy to add, unlike the audit trail |
| 2 | **Bank file exchange**: Transfer Family SFTP per entity, PGP, malware scan, Object Lock bucket | Needs networking; the bank's onboarding lead time is the real constraint |
| 3 | **RDS/Aurora restore tests and DR copies**: a restore subnet in the backup account; cross-region copy actions when `regions.dr` is set | Needs networking; `regions.dr` is already validated |
| 4 | **Automated access reviews and evidence packs** (initiative C) | Needs a quarter of real usage to know what auditors ask |
| 5 | **SIEM/SOC streaming** of findings and CloudTrail (in-region) | The WORM archive and alerts cover the regulatory minimum; the SOC design is Security's |
| 6 | **Drift auto-remediation and Renovate** for provider and blueprint bumps | Detection first; remediation once the noise is known |
| 7 | **FinOps per entity**: budgets, anomaly detection, showback | Each entity is already its own payer, so cost is visible from day 1 |
| 8 | **Evaluate the newer org policy types** (`SECURITYHUB_POLICY`, `GUARDDUTY_POLICY`, `S3_POLICY`) | Could simplify `security-services`; it was too new to adopt within this time box |

Known simplifications:

- Provider lock files are generated per unit in CI rather than committed for modules.
- Product deploy roles use `PowerUserAccess` + a boundary. It is narrowed with policies generated by
  IAM Access Analyzer once real usage exists (ADR-0004).
- The tag policy is report-only until the canary confirms the resource types to enforce.
