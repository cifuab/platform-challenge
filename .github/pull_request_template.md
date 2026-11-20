## What and why

<!-- One paragraph: the change and the reason (link the issue, ADR or incident). -->

## Entities affected

<!-- The plan workflow comments one plan per affected entity. Shared blueprint changes apply to the canary first (ADR-0008). -->

## Definition of done

- [ ] `make -C implementation validate` (or `implementation/scripts/validate.ps1`) is green
- [ ] New or changed decision → ADR in `implementation/docs/adr/`
- [ ] New alert → entry in `implementation/alerts/alert-catalog.yaml` **and** a runbook
- [ ] New or changed control → row in `implementation/docs/controls-matrix.md`
- [ ] No guardrail was weakened to make something pass (or an ADR explains why)
- [ ] If AI wrote part of this, I've reviewed every line and, where it was wrong, noted it in `ai/session-log.md`
