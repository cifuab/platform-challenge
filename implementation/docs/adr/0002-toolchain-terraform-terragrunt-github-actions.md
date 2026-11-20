# ADR-0002: Terraform + Terragrunt stacks + GitHub Actions OIDC

- **Status:** Proposed
- **Date:** 2026-11-20

## Context

We must create and evolve N identical organizations (ADR-0001) with a 5-person team, and prove every
change was reviewed. Today the team uses Terraform, Terragrunt, Atlantis, Helm, Jenkins and GitHub
Actions. Reviewers must be able to check the code without an AWS account.

## Options

| Option | Good | Bad for us |
|---|---|---|
| **AWS Control Tower** per org (plus AFT/CfCT) | AWS-maintained controls catalog; known to auditors; account vending | N landing zones, each with its own version upgrades and drift states. Account vending and customisations are another pipeline per org. CT also owns parts of Config and CloudTrail that we want stricter (Object Lock COMPLIANCE). Hard to test offline. |
| **Landing Zone Accelerator** | Built for regulated industries; YAML config, similar to `entity.yaml` | A CDK/CloudFormation pipeline stack *inside every org*, a big footprint per entity, slow iteration, and a different skill set from the team's |
| **Terraform modules + Terragrunt explicit stacks** | One code path for N orgs; the team's skills; `terraform test` with mock providers; plan in PRs | We maintain the guardrails ourselves, so they need tests (we have them) and must track AWS changes |
| PR automation: **Atlantis** | The team uses it today; good UX | One server holding credentials into every entity is a privileged component that crosses entity boundaries, or N servers to patch |
| PR automation: **GitHub Actions + OIDC** | Short-lived credentials per entity and environment; Environment approvals are change evidence; nothing to host | Workflow YAML has to be written carefully (pinned actions, least-privilege `permissions`) |

## Decision

- **Terraform** modules hold one concern each, and every module has `terraform test` with mock
  providers.
- **Terragrunt explicit stacks** compose them. Each entity is an `entity.yaml` plus a one-block
  `terragrunt.stack.hcl` that points at the shared `catalog/stacks/entity`.
- **GitHub Actions with OIDC** runs plan and apply, using per-entity roles in that entity's
  management account. Apply runs only from `main`, through a GitHub Environment `<entity>-apply`
  with required reviewers.

## Consequences

- We own the guardrails. Each guardrail statement has a test, policy limits are asserted, and
  changes reach the canary entity first (ADR-0008).
- Provider lock files are generated per unit in CI. Modules don't commit them (see
  `implementation/README.md`).
- Atlantis isn't used for entities, so the UX differs from the existing business. The plan output
  is posted to the PR to keep the review experience.

## Revisit when

- Maintaining our own guardrails costs more than a few engineer-days per quarter. Then evaluate
  Control Tower controls managed from Terraform, keeping one org per entity.
- The team decides on per-entity Atlantis for UX reasons. The OIDC role model in
  `implementation/bootstrap` works for both.
