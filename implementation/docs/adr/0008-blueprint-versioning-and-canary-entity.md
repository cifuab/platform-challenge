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
  data, GOVERNANCE-mode locks, the cheapest settings, and the full paging path (low-urgency
  service). Every blueprint release goes there first, plans run nightly, and SCP changes are
  exercised there (including the IAM policy simulator) before any other entity.
- **Rings are entities, not OUs.** An entity pins one `blueprint_version`, and the root-attached
  policies (baseline, residency, readers, RCPs) reach every account of an entity at once. So:
  1. canary;
  2. the entity with the least customer impact (newest, or before go-live);
  3. all entities.

  Within an entity, OU-attached policies can be staged by attaching to the NonProd OU first, but
  root policies can't. That's why they're kept small, each statement has a test, and the canary must
  be representative.
- **Promotion needs evidence, not silence.** A release moves to the next ring by a PR that bumps
  `blueprint_version`, once the previous ring shows positive checks after at least 24h:
  - a clean nightly plan;
  - each SCP statement's expected deny confirmed with the policy simulator;
  - a synthetic event per alert type delivered end to end;
  - the weekly restore test passed.

  "No alert for 24h" alone proves nothing.
- **COMPLIANCE semantics are exercised too.** GOVERNANCE locks in the canary don't prove what
  COMPLIANCE mode does, so the canary also keeps one small COMPLIANCE-mode bucket and vault with a
  1-day retention (a production-readiness gate).
- **Guardrail changes are attached to the narrowest scope first** (one OU), then widened.
- **Breaking changes ship with `moved` / `import` blocks and migration notes.** Never destroy and
  recreate. The apply job enforces it: any destroy or replace needs an `Allow-Destroy` trailer that
  reviewers saw ([`plan_guard.py`](../../scripts/plan_guard.py)).

## Consequences

- Entities can run different blueprint versions for a while. The drift job reports the version per
  entity, and the goal is ≤ 2 versions in the fleet.
- The canary costs a little every month. That's the price of not testing guardrails in a regulated
  entity.
