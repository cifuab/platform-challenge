# ADR-0001: One AWS Organization per regulated entity

- **Status:** Proposed
- **Date:** 2026-11-20

## Context

Each country is a separate legal entity, with its own licence, regulator and customers. One entity
must never be able to read another entity's data. Each regulator scopes *its* entity, along with
everything that has administrative power over it. The business adds an entity every quarter.

## Options

1. **One shared "regulated" Organization, one OU per entity.** One management account, one
   CloudTrail, one Identity Center.
2. **One AWS Organization per entity.** Each entity gets its own management (payer) account, org
   trail, Identity Center, SCP and RCP set, KMS keys and Terraform state.
3. **Put the accounts in the existing business's Organization.**

## Decision

**Option 2.** Every entity is a dedicated AWS Organization, created from the same blueprint.

## Why

- **The legal boundary and the technical boundary are the same.** In options 1 and 3, the
  management account has power over every entity:
  - SCPs and RCPs do not apply to it;
  - it can detach guardrails;
  - it can assume `OrganizationAccountAccessRole` into every member.

  That makes it a single point of compromise across entities. It would also come into audit scope
  for *every* regulator, along with everyone who administers it.
- **Data perimeter in one condition.** `aws:PrincipalOrgID` *is* the entity boundary, so the RCP
  that blocks principals outside the org also blocks other entities. No per-entity allow-lists are
  needed.
- **Clean exit.** An entity that is sold, wound down or has its licence withdrawn can be handed over
  or closed as one unit.
- **Billing and evidence per entity come for free:** invoices, Cost Explorer, CloudTrail and
  Identity Center sign-in history.

## Consequences

- N management accounts, Identity Center instances and org trails to run. That's only acceptable
  because they're identical and created by code (ADR-0002, ADR-0008).
- There's no native cross-org aggregation for Security Hub or GuardDuty, so detection is routed per
  entity to the single on-call rotation (ADR-0007). A group-level posture or cost view needs an
  export, which is later work.
- One manual setup ceremony per entity remains, about 2 hours, covering what AWS offers no API for:
  - **sign up the management account:** root email on an entity-owned mailbox, hardware MFA,
    credentials sealed;
  - **enable the IAM Identity Center organization instance:** `CreateInstance` is rejected in a
    management account;
  - **connect the corporate IdP** (SAML + SCIM).

  See [runbooks/new-entity.md](../runbooks/new-entity.md).
- New organizations start with a low account quota and limits on concurrent account creation. Raising
  the quota is part of the bootstrap runbook.
- Shared tools (GitHub, IdP, PagerDuty) sit outside every org. They are recorded as ICT services in
  each entity's register of information, and access from them is per-entity and short-lived.

## Revisit when

- A regulator explicitly accepts a shared management plane with documented separation, *and* the
  number of entities makes per-org operations a measurable cost.
- AWS offers native multi-org governance that keeps the legal-entity boundary intact.
