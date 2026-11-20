---
name: dora-evidence
description: Answer auditor or Compliance questions with evidence from the Entity Factory, and keep the controls matrix true when a change touches a control. Use when asked "how do we prove X", "who accessed Y", "show privileged access", "prove recovery", or when a PR changes logging, access, backup, alerting or residency.
---

# DORA evidence

Auditors want **evidence, not intentions**. This repo answers with links and saved queries instead of
screenshots. The map is [`implementation/docs/controls-matrix.md`](../../../../implementation/docs/controls-matrix.md).

## Answering a question

1. **Find the row in the controls matrix** that the question maps to. If there's none, say so. That
   is a gap; don't improvise a control.
2. **Point to the evidence location in that row**, and where possible give the exact Athena query
   (workgroup `<entity>-audit`, log-archive account):

   | Question | Query |
   |---|---|
   | Who did what in account X between dates | `10-activity-in-account` |
   | Everything person or role P did | `20-activity-by-principal` |
   | Privileged access: root, break-glass, JIT admin, pipeline | `30-privileged-sessions` |
   | Changes to guardrails and accounts | `40-guardrail-changes` (+ PR and deployment approvals in GitHub) |
   | Attempts blocked by guardrails | `50-denied-by-guardrails` |
   | Who read the audit logs | `60-audit-log-reads` |
   | Sign-ins with MFA | `70-console-sign-ins` |
   | Access-model changes and JIT grants | `80-identity-center-activity` |

3. **For recovery**, use the Backup Audit Manager restore-job reports in the backup account's reports
   bucket (weekly, from the segregated copies).
4. **For log integrity**, run `aws cloudtrail validate-logs` over the requested window. The archive
   is Object Lock COMPLIANCE.
5. **Never paste customer data** into a chat, ticket or prompt. Give the query and its location, and
   the auditor runs it with the Auditor permission set.

## When a PR touches a control

- Update the matching row of `docs/controls-matrix.md`, covering control, code, evidence and the
  check that runs automatically.
- If the change weakens or removes a control, it needs an ADR and Compliance review (CODEOWNERS).
- If it adds an alert, it also needs a catalog entry and a runbook with `## Triage`, `## Respond`
  and `## DORA` sections (pytest enforces this).
- **Article numbers:** DORA articles in the matrix were checked against the regulation text.
  **Don't add RTS article numbers from memory.** Mark them "to confirm with Compliance".
