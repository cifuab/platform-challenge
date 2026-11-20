# AGENTS.md: instructions for AI coding agents (and the humans steering them)

This repository holds the **Entity Factory**. It is the platform blueprint that stands up a new
regulated entity (one country = one legal entity = **one AWS Organization**) from a single
`entity.yaml` file and one pull request, after a short setup ceremony for the steps AWS has no API
for. It is also the submission for the seQura Senior Platform Engineer challenge. See
[README.md](README.md).

This file is the **single source of truth** for agent behaviour in this repo:

- Claude Code loads it through [CLAUDE.md](CLAUDE.md).
- GitHub Copilot reads it directly and through [.github/copilot-instructions.md](.github/copilot-instructions.md).
- Cursor and Codex read `AGENTS.md` natively.

Do not fork these rules into tool-specific files. Link to this file instead.

## Ground rules (non-negotiable)

1. **Nothing is applied from a laptop or by an agent.** Never run `terraform apply`,
   `terragrunt apply`, `terragrunt stack run apply`, `terraform import`, or any AWS CLI or API call
   that changes state. Agents may run `fmt`, `validate`, `test` (mock providers), linters and scanners only.
2. **No secrets anywhere.** That covers code, tests, fixtures, prompts and logs. Account emails
   use `example.com`. PagerDuty or Slack endpoints are *references* (variables fed from CI secrets),
   never values.
3. **Never weaken a guardrail to make something pass.** Guardrails are SCPs, RCPs, bucket and key
   policies, Object Lock, Vault Lock and permission sets. If one blocks a legitimate need, stop and
   propose an ADR in `implementation/docs/adr/`.
4. **Verify AWS and tool facts; don't remember them.** This covers service names, IAM condition keys,
   policy size limits, supported services, Terraform arguments and Terragrunt syntax. Check them with
   the AWS Knowledge MCP or AWS docs and the Terraform MCP or registry docs. When a fact drives a
   design decision, cite the URL in the ADR or PR.
5. **Run the validation before saying "done"** (see "Validate") and paste the summary line.
6. **Log real AI mistakes.** When the AI was wrong and someone caught it, append an entry to
   [ai/session-log.md](ai/session-log.md): what happened, how it was noticed, what changed. Only
   real events.

## Repository map

| Path | What lives there |
|---|---|
| `INITIATIVES.md` | Challenge steps 1–2: three initiatives, the choice, and its defence |
| `AI_WORKFLOW.md` | Challenge step 4: how AI was used, where it failed, how to make it reusable |
| `ai/` | Reusable AI artifacts: Claude Code plugin (skills, sub-agents, commands), prompts, MCP config, session log |
| `implementation/entities/<id>/entity.yaml` | **The only file that differs per entity** (plus a 1-block `terragrunt.stack.hcl`) |
| `implementation/entities/entity.schema.json` | JSON Schema for `entity.yaml` |
| `implementation/catalog/` | Terragrunt catalog: the `entity` stack and its units (the blueprint composition) |
| `implementation/modules/<name>/` | Terraform modules. One concern each, each with `tests/*.tftest.hcl` |
| `implementation/bootstrap/` | One-time per-entity bootstrap (state bucket + CI OIDC roles in the management account) |
| `implementation/alerts/alert-catalog.yaml` | Every alert: severity, event pattern, runbook. Drives EventBridge rules |
| `implementation/docs/` | Architecture, ADRs, controls matrix (DORA → control → evidence), on-call, runbooks |
| `implementation/tests/` | pytest: entity schema, cross-entity invariants, alert catalog ↔ runbooks |

## Terraform conventions

- Versions: `required_version = ">= 1.11, < 2.0"` and `hashicorp/aws ~> 6.0`.
- **One module = one concern, one account.** The exception is a concern that spans accounts by
  nature (the audit trail), which uses `configuration_aliases`.
- Multi-region resources use the AWS provider v6 per-resource `region` argument with `for_each` over
  regions. Don't create one provider alias per region.
- **Build every policy document with `jsonencode()`** from HCL objects. That means IAM, SCP, RCP,
  bucket, key, topic, bus and vault policies. Never use `data "aws_iam_policy_document"`:
  `mock_provider` returns random strings for data sources, so tests could not assert on real JSON.
- Inputs are typed `object(...)` variables with `validation` blocks. Bad entity config must fail at
  plan time, with a message a product engineer understands.
- Use `for_each` over maps keyed by stable names. Never use `count` for named things.
- Use no hard-coded account IDs, regions, partitions or org IDs. Everything comes from
  `entity.yaml` through Terragrunt inputs. ARNs are built with `var.partition`.
- Tags come from provider `default_tags`, which the Terragrunt root generates:
  `entity`, `managed-by`, `blueprint-version`.
- **Tests:** every module has `tests/*.tftest.hcl` with `mock_provider "aws"`. Every guardrail
  statement has at least one assertion, and every `validation` block has an `expect_failures` run.
- Changing something that must never change (Object Lock mode, account emails, org structure)
  needs `lifecycle { prevent_destroy = true }` and an ADR.

## Terragrunt conventions

- Each entity is `implementation/entities/<id>/` holding `entity.yaml` and a `terragrunt.stack.hcl`
  with one `stack` block pointing at `catalog/stacks/entity`.
- `implementation/root.hcl` loads `entity.yaml` through `find_in_parent_folders("entity.yaml")`. It
  generates the S3 backend (`use_lockfile = true`, no DynamoDB) and a provider that assumes a role
  into the unit's target account.
- Units declare dependencies with `dependency` blocks plus `mock_outputs`, so that
  `stack generate`, `hcl validate` and `render` work offline.
- The `.terragrunt-stack/` directories are generated and gitignored. Never commit them.

## Security conventions (the tests enforce most of these)

- Organizations policy limits, verified on 2026-11-20 against the
  [Organizations quotas page](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_reference_limits.html).
  `modules/guardrails` tests enforce them:
  - **SCP:** ≤ 10,240 characters, ≤ 10 attached per root/OU/account (the AWS-managed
    `FullAWSAccess` counts).
  - **RCP:** ≤ 5,120 characters, ≤ 5 attached per target (`RCPFullAWSAccess` is always attached
    and counts).
  - **Declarative EC2, backup and tag policies:** ≤ 10,000 characters. **AI opt-out:** ≤ 2,500.
- The RCP identity perimeter never denies `sts:AssumeRoleWithWebIdentity` or
  `sts:AssumeRoleWithSAML`: that would break GitHub OIDC and Identity Center.
- Region residency applies to **every** principal, including the platform pipeline. Only global
  services are exempt (NotAction list in `modules/guardrails`).
- Platform roles are named `platform-*`. Only `platform-*` roles may modify `platform-*` roles,
  security tooling or the audit trail.
- Humans have **no write access in Prod**: there is no Developer permission set in Prod (SCP
  backstop). Privileged access is just-in-time `PlatformAdmin` with a 1h session, or break-glass.
- "Read-only" never means "can read customer data". Read-only roles carry an explicit deny on
  data-plane reads (`s3:GetObject`, `secretsmanager:GetSecretValue`, `kms:Decrypt`, DynamoDB items…).
- Alerts carry IDs, ARNs and timestamps only, never event payloads with customer data.

## Validate

```bash
make -C implementation validate          # Linux/macOS/CI
pwsh implementation/scripts/validate.ps1 # Windows
```

Both run the same steps: `terraform fmt -check`, then `init -backend=false` and `validate` per module,
`terraform test` (mock providers), `tflint`, pytest, checkov, `terragrunt hcl fmt` / `hcl validate` /
`stack generate` per entity, and actionlint. The first run downloads tools into `.tools/` and `.venv/`
(both gitignored) using `implementation/scripts/bootstrap-tools.*`.

## Definition of done

- Validation is green, with the summary pasted in the PR or chat.
- Docs are updated in the same change:
  - New decision → ADR.
  - New alert → `alert-catalog.yaml` entry and runbook.
  - New control → row in `docs/controls-matrix.md`.
- If the AI was corrected, `ai/session-log.md` has an entry.
- Commits are small, use [Conventional Commits](https://www.conventionalcommits.org/) and are
  **never squashed**. AI-written commits carry a `Co-authored-by:` trailer.

## When unsure

Ask. A question to a human is cheaper than a guardrail that blocks production, or one that silently
lets data cross an entity boundary. When you can't ask, write the assumption down where a reviewer
will see it: the PR description, an ADR or the assumptions table in `INITIATIVES.md`.
