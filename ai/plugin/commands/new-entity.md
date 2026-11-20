---
description: Scaffold a new regulated entity (entity.yaml + stack file) after collecting the values its owners must decide
argument-hint: "<entity-id>"
---

Use the `new-entity` skill to onboard entity `$ARGUMENTS`.

1. Ask for every value in the skill's "Ask, don't assume" table that you don't have, in one
   question:
   - regions and DR;
   - log and backup retention;
   - management account id;
   - email domain;
   - supernet;
   - product repositories.

   Never invent them.
2. Run `python implementation/scripts/entity_factory.py new --dry-run ...` with the answers, and show
   the resulting `entity.yaml`.
3. After the human confirms, run it without `--dry-run`, then run `/validate`.
4. Draft the PR description:
   - the ceremony ticket;
   - who owns each value (Compliance: regions and retention);
   - the plan summary placeholder;
   - the post-apply checklist from `docs/runbooks/new-entity.md`.
