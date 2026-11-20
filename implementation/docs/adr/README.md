# Architecture Decision Records

Each important decision is written down: its context, the options considered, and what it costs us.
Status values are `Proposed`, `Accepted` and `Superseded by ADR-xxxx`. Every ADR here is marked
**Proposed**: in real life each one is reviewed with Security and Compliance before entity #1 goes
to prod.

| ADR | Decision |
|---|---|
| [0001](0001-one-aws-organization-per-entity.md) | One AWS Organization per regulated entity |
| [0002](0002-toolchain-terraform-terragrunt-github-actions.md) | Terraform + Terragrunt stacks + GitHub Actions OIDC (not Control Tower, LZA or Atlantis) |
| [0003](0003-tamper-proof-audit-trail.md) | Org CloudTrail into S3 Object Lock (COMPLIANCE), queried with Athena |
| [0004](0004-access-model.md) | Identity Center + JIT for humans, OIDC for machines, break-glass, no human writes in Prod |
| [0005](0005-data-perimeter-and-residency.md) | Region SCP for every principal, RCP data perimeter, Access Analyzer zone of trust |
| [0006](0006-recovery-evidence.md) | Tag-based org backup policy, central Vault Lock vault in another account, weekly restore tests |
| [0007](0007-on-call-model.md) | One Platform rotation for all entities, ~10 page-worthy alerts, catalog as code |
| [0008](0008-blueprint-versioning-and-canary-entity.md) | Versioned blueprint, canary entity as ring 0, rollout rings |
| [0009](0009-networking-designed-not-built.md) | Networking baseline: designed, deliberately not built in v1 |

New ADRs: copy the structure of any ADR, take the next number, and open a PR (`/adr <title>` in
Claude Code drafts one).
