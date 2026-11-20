# ADR-0008: Blueprint versioning, canary entity and rollout rings

- **Status:** Proposed
- **Date:** 2026-11-20

## Context

With N identical entities, a bad change to a guardrail or the audit trail has N× the blast radius.
SCP mistakes either lock out the pipeline or silently open a hole. Some resources (Object Lock,
Vault Lock) can't be undone.

## Decision

- **The blueprint is versioned.** The modules and the Terragrunt catalog are released together as
  semver git tags. Each `entity.yaml` pins `blueprint_version`.
- **In this repository,** stacks point at the catalog by local path, so everything validates
  offline. **In production,** `entities/<id>/terragrunt.stack.hcl` points at
  `git::…//catalog/stacks/entity?ref=<blueprint_version>`.
- **Canary entity (ring 0).** A real but synthetic organization (`entities/canary`): no customer
  data, GOVERNANCE-mode locks, the cheapest settings. Every blueprint release goes there first,
  plans run nightly, and SCP changes are exercised there (including the IAM policy simulator)
  before any other entity.
- **Rings:**
  1. canary;
  2. non-prod OUs of all entities;
  3. the newest entity;
  4. all entities.

  Moving to the next ring is a PR that bumps `blueprint_version`, after at least 24h without an
  alert in the previous ring.
- **Guardrail changes are attached to the narrowest scope first** (one OU), then widened.
- **Breaking changes ship with `moved` / `import` blocks and migration notes.** Never destroy and
  recreate.

## Consequences

- Entities can run different blueprint versions for a while. The drift job reports the version per
  entity, and the goal is ≤ 2 versions in the fleet.
- The canary costs a little every month. That's the price of not testing guardrails in a regulated
  entity.
