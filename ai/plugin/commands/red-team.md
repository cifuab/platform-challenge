---
description: Ask the four reviewer sub-agents to attack a change before a human reviews it
argument-hint: "<path, PR or topic>"
---

Red-team "$ARGUMENTS" with independent reviewers. They must not share your context or your
conclusions.

1. Run these sub-agents **in parallel**, giving each only the paths in scope and the question:
   - `aws-security-reviewer`: privilege escalation, guardrail bypass, cross-entity paths, evidence
     integrity, CI risks.
   - `pipeline-runtime-reviewer`: what happens when it actually runs: CI jobs step by step, a new
     entity's first apply, AWS-side behaviour and events the offline tests can't see.
   - `compliance-reviewer`: overclaims, evidence gaps, regulatory statements, multi-entity incident
     reality.
   - `product-team-proxy`: day-1 gaps, friction, workarounds, per-country repetition.
2. Merge their findings into one table: severity, finding, `file:line`, proposed fix, and which
   reviewers raised it. Mark duplicates.
3. For each finding, propose **accept and fix**, **accept and record** (ADR or backlog) or
   **reject**, with a one-line reason. Rejections need a reason a reviewer would accept.
4. Don't apply fixes yet. Wait for the human to choose. Afterwards, append the real corrections to
   `ai/session-log.md` with a `[review]` tag.
