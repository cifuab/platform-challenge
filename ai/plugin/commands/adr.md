---
description: Draft an ADR for a decision in this repo, in the house format
argument-hint: "<decision title>"
---

Use the `adr` skill to draft an ADR titled "$ARGUMENTS".

1. Read `implementation/docs/adr/README.md` and any ADR this decision touches. If an existing ADR
   already answers it, say so and stop.
2. Draft the ADR with:
   - real alternatives, including what the team uses today;
   - honest consequences;
   - a "Revisit when" section.
3. Show the draft and wait for approval before writing the file and updating the index.
4. If it changes a control, list the rows of `docs/controls-matrix.md` to update and who must review:
   Security, Compliance (CODEOWNERS).
