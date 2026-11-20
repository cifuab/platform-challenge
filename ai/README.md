# AI artifacts

Everything I used to work with AI on this challenge, packaged so the team can reuse it. The
narrative is in [AI_WORKFLOW.md](../AI_WORKFLOW.md); the raw evidence is the
[session log](session-log.md).

| Artifact | Where | What it does |
|---|---|---|
| Agent instructions (single source of truth) | [`/AGENTS.md`](../AGENTS.md) | Ground rules (no apply, no secrets, never weaken a guardrail, verify facts, validate before "done", log AI mistakes), repo map, Terraform/Terragrunt/security conventions, definition of done |
| Tool adapters | [`/CLAUDE.md`](../CLAUDE.md), [`/.github/copilot-instructions.md`](../.github/copilot-instructions.md) | Point Claude Code and Copilot to `AGENTS.md` instead of forking the rules |
| MCP servers | [`/.mcp.json`](../.mcp.json) (Claude Code), [`/.vscode/mcp.json`](../.vscode/mcp.json) (VS Code/Copilot) | AWS Knowledge MCP (official AWS docs, regional availability) and Terraform MCP (registry docs at the pinned provider version), for the "verify, don't remember" rule. No credentials needed. |
| Claude Code plugin | [`plugin/`](plugin/), listed by [`.claude-plugin/marketplace.json`](.claude-plugin/marketplace.json) | Skills, sub-agents, commands and a guard hook (below) |
| Skills | [`plugin/skills/`](plugin/skills/) | `aws-guardrails` (verify, invariants, mutation check, canary rollout), `new-entity` (ask-don't-assume table, scaffold, PR), `dora-evidence` (auditor question → controls matrix row → saved query), `adr` (house ADR format; adapted from ECC, MIT) |
| Sub-agents | [`plugin/agents/`](plugin/agents/) | `aws-security-reviewer`, `pipeline-runtime-reviewer`, `compliance-reviewer`, `product-team-proxy`: read-only reviewers with a persona and a bounded output. The lessons from past reviews are written into them as standing checks. |
| Commands | [`plugin/commands/`](plugin/commands/) | `/validate`, `/new-entity <id>`, `/adr <title>`, `/red-team <path>` (four reviewers in parallel, merged triage) |
| Guard hook | [`plugin/hooks/`](plugin/hooks/) | `PreToolUse` hook that denies `apply`/`destroy`/`import`/state surgery and mutating AWS CLI calls. Tested in `implementation/tests/test_ai_guard_hook.py` (28 cases). A seatbelt, not the security boundary. |
| Prompts | [`prompts/`](prompts/) | The kick-off, the verification pattern, the mutation-check pattern and the three review prompts actually used |
| Session log | [`session-log.md`](session-log.md) | Append-only: decisions, verifications, every time the AI was wrong and how it was caught |

## Install (Claude Code)

```text
/plugin marketplace add ./ai
/plugin install entity-factory@entity-factory-local
```

GitHub Copilot uses `AGENTS.md`, `.github/copilot-instructions.md` and `.vscode/mcp.json` directly.

## Making it the team's, not mine

- **Where it lives:** a `platform-ai` repository acting as the team's plugin marketplace. This `ai/`
  folder is its first version. Every Platform repository adds it once.
- **Who owns it:** Platform, through CODEOWNERS. Changes are PRs like any other code.
- **How it stays true:**
  - The guard hook and the conventions are **tested** (pytest), so a rule that drifts breaks CI.
  - Facts with an expiry date (limits, versions) live in tests with a source link, not only in prose.
  - A skill or agent that gives a wrong answer gets a regression case: a golden prompt plus the
    expected behaviour.
  - The session log's `[wrong]` entries are reviewed at the monthly Platform retro, and each lesson
    becomes a rule, a test or a skill change.

## Attribution

[`plugin/skills/adr/SKILL.md`](plugin/skills/adr/SKILL.md) is adapted from the
`architecture-decision-records` skill of *Everything Claude Code (ECC)*, MIT License, Copyright (c)
2026 Affaan Mustafa. The other artifacts were written for this repository.
