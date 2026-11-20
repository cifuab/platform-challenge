# seQura: Senior Platform Engineer challenge

**Opportunity:** *How should the Platform team stand up the first regulated entity, so that every
next country is faster, cheaper and safer than the one before?*

**My answer in one line:** treat the regulated landing zone as a product, the **Entity Factory**.
Each new country is a ~2-hour setup ceremony (for the few steps AWS has no API for) plus one
`entity.yaml` and one pull request. Together they produce a dedicated AWS Organization with
residency, identity, a tamper-proof audit trail, security monitoring, backups, restore tests and
paging switched on from day 0.

| Step | Where |
|---|---|
| 1–2. Three initiatives, the choice and its defence | [INITIATIVES.md](INITIATIVES.md) |
| 3. Implementation of the chosen initiative, and how to check it | [implementation/](implementation/README.md) |
| 4. AI workflow note | [AI_WORKFLOW.md](AI_WORKFLOW.md) |
| 4. AI artifacts (instructions, skills, sub-agents, commands, MCP, session log) | [ai/](ai/README.md), [AGENTS.md](AGENTS.md), [CLAUDE.md](CLAUDE.md) |

## Check it without an AWS account

Nothing here is applied, and nothing needs AWS credentials.

```powershell
pwsh implementation/scripts/validate.ps1   # Windows
```

```bash
make -C implementation validate            # Linux / macOS / CI
```

See [implementation/README.md](implementation/README.md) for what each check proves.

_Work in progress: this README is completed at the end, with time spent and what is left._
