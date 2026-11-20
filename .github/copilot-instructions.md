# Copilot instructions

The rules for this repository live in [AGENTS.md](../AGENTS.md). Read it first and follow it. The
short version, for inline suggestions and Copilot code review:

- Never suggest `terraform apply`, `terragrunt apply`, imports or mutating AWS CLI calls.
  Validation is offline only (`fmt`, `validate`, `test` with mock providers, linters).
- Build policies with `jsonencode()`, never with `data "aws_iam_policy_document"`.
- Use no hard-coded account IDs, regions or org IDs. Values come from `entity.yaml` through Terragrunt.
- Never weaken an SCP, RCP, bucket policy, Object Lock, Vault Lock or permission set to make
  something pass. Flag it and propose an ADR.
- Policy limits (tests enforce them): SCP ≤ 10,240 characters and ≤ 10 per target. RCP ≤ 5,120
  characters and ≤ 5 per target, where `RCPFullAWSAccess` counts. The RCP must not deny
  `sts:AssumeRoleWithWebIdentity` / `sts:AssumeRoleWithSAML`.
- Read-only roles must not read customer data (explicit data-plane deny).
- In code review, flag any change that adds a human write path to Prod, a `count` on named
  resources, a missing test for a new guardrail statement, or a new alert without a runbook.
