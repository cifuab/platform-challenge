---
description: Run the full offline validation of the Entity Factory and summarize the result
argument-hint: "[optional: module or entity to focus on]"
allowed-tools: Bash(make -C implementation validate), Bash(bash implementation/scripts/validate.sh), Bash(pwsh implementation/scripts/validate.ps1*), PowerShell(pwsh implementation/scripts/validate.ps1*)
---

Run the offline validation. It needs no AWS credentials and applies nothing:

- On Linux/macOS: `make -C implementation validate`
- On Windows: `pwsh implementation/scripts/validate.ps1`

Then:

1. Paste the `SUMMARY:` line.
2. For each failed step, show the relevant error lines (not the whole log). Name the file and line
   to fix, and say whether the failure is in code, test or wiring.
3. If $ARGUMENTS names a module or entity, also say whether its tests cover the change you just
   made. If they don't, propose the missing `run` block or pytest case. For guardrails, include a
   mutation check.

Never "fix" a failing guardrail test by loosening the guardrail. If the guardrail is wrong, say so and
propose an ADR.
