---
name: adr
description: Draft an Architecture Decision Record for the Entity Factory in implementation/docs/adr/ using this repo's format. Use when a change makes or reverses a decision (org topology, toolchain, logging, access, residency, recovery, on-call, rollout, networking) or when a guardrail must change.
---

<!-- Adapted from the "architecture-decision-records" skill of Everything Claude Code (ECC),
     MIT License, Copyright (c) 2026 Affaan Mustafa. Changes: this repo's ADR format and location,
     the "Revisit when" section, and the review rules for regulated controls. -->

# ADRs in the Entity Factory

Decisions live next to the code in [`implementation/docs/adr/`](../../../../implementation/docs/adr/README.md).
Read the existing ADRs first: many questions ("why one org per entity?", "why not Control Tower?")
are already answered.

## When to write one

- A choice between real alternatives, with consequences for every entity.
- **Any change that weakens, removes or exempts a guardrail or control.** This is never done without
  an ADR.
- Reversing or superseding an earlier ADR. Mark the old one `Superseded by ADR-xxxx`.

Don't write ADRs for naming, formatting or other reversible details.

## Format (keep it readable in 2 minutes)

```markdown
# ADR-NNNN: <Decision title>

- **Status:** Proposed
- **Date:** YYYY-MM-DD

## Context
<the forces: regulation, business pace, team size, what exists. ≤ 10 lines>

## Options
<2–4 real alternatives; a table is fine>

## Decision
<one or two sentences, present tense>

## Why
<the reasons that beat the alternatives>

## Consequences
<what gets easier, what gets harder, what we now have to operate>

## Revisit when
<the facts that would change this decision>
```

## Workflow

1. Take the next number from the index in `implementation/docs/adr/README.md`.
2. Draft the ADR and **show it to the human before writing it**. Decisions belong to people. Record
   alternatives honestly, including the ones the team uses today.
3. On approval, write `NNNN-kebab-title.md` and add a row to the index.
4. If the decision changes a control, update `docs/controls-matrix.md` in the same PR, and request
   Compliance and Security review.
