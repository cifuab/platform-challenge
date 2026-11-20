# CLAUDE.md

@AGENTS.md

## Claude Code specifics

- The team plugin lives in [`ai/plugin/`](ai/plugin/): skills, sub-agents and slash commands for this repo.
  Install it with `/plugin marketplace add ./ai` and then `/plugin install entity-factory@entity-factory-local`.
- Before finishing any change under `implementation/modules/{guardrails,identity,audit-trail,backup}`,
  run the `aws-security-reviewer` sub-agent. For changes to `INITIATIVES.md` or the controls matrix,
  run `compliance-reviewer`.
- `/validate` runs the full offline validation. `/new-entity <id>` scaffolds a new entity.
  `/adr <title>` drafts an ADR. `/red-team <path>` asks the reviewers to attack a change.
- MCP servers for this repo are in [`.mcp.json`](.mcp.json): AWS Knowledge (docs) and Terraform (registry).
  Use them for the "verify, don't remember" rule.
