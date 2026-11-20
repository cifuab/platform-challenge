# seQura: Senior Platform Engineer challenge

**Opportunity:** *How should the Platform team stand up the first regulated entity, so that every
next country is faster, cheaper and safer than the one before?*

**My answer in one line:** treat the regulated landing zone as a product, the **Entity Factory**.

- Each new country needs a ~2-hour setup ceremony for the few steps AWS has no API for, then one
  `entity.yaml` and one pull request.
- Together they produce a dedicated AWS Organization with every baseline switched on from day 0:
  residency, identity, a tamper-proof audit trail, security monitoring, backups, restore tests and
  paging.
- Everything after the ceremony is a reviewed PR. The blueprint reaches a synthetic canary entity
  before any real one.

| Step | Where |
|---|---|
| 1–2. Three initiatives, the choice and its defence | [INITIATIVES.md](INITIATIVES.md) |
| 3. Implementation of the chosen initiative, and how to check it | [implementation/](implementation/README.md) |
| 4. AI workflow note | [AI_WORKFLOW.md](AI_WORKFLOW.md) |
| 4. AI artifacts (instructions, plugin with skills, sub-agents, commands and a guard hook, MCP, prompts, session log) | [ai/](ai/README.md), [AGENTS.md](AGENTS.md), [CLAUDE.md](CLAUDE.md) |

Good places to start a review:

- [the choice and why](INITIATIVES.md#2-the-choice-entity-factory-first);
- [the architecture](implementation/docs/architecture.md);
- [the controls matrix](implementation/docs/controls-matrix.md), which maps DORA requirements to
  code and evidence;
- [what is not done yet](INITIATIVES.md#production-readiness-gates-before-customer-data).

## Check it without an AWS account

Nothing here is applied, and nothing needs AWS credentials.

```powershell
pwsh implementation/scripts/validate.ps1   # Windows: downloads the pinned tools first
```

```bash
bash implementation/scripts/bootstrap-tools.sh && make -C implementation validate   # Linux / macOS / CI
```

The 27 steps cover:

- formatting and validation of the 9 Terraform roots;
- **68 `terraform test` runs** with mock providers: every guardrail statement, the perimeters,
  Object Lock, Vault Lock, the access model and alert routing;
- tflint and Checkov (0 failures, every suppression justified inline);
- **178 pytest tests**: the entity contract, the alert catalog, the IaC conventions, the rollout
  rules, the destroy guard and the AI guard hook;
- Terragrunt input wiring for each of the 3 entities;
- actionlint.

[implementation/README.md](implementation/README.md) explains what each step proves, and what only a
real (canary) account can prove.

## How it was checked

- **Independent AI reviewers with fresh context** challenged the finished work before delivery: an
  attacker, a first-apply and CI reviewer, and a supervisor, product lead and platform lead.
- They returned **35 findings**:
  - the 18 unique code findings are fixed, each with a test;
  - the rest are written into the documents, or listed as
    [production-readiness gates](INITIATIVES.md#production-readiness-gates-before-customer-data)
    with an owner.
- The [session log](ai/session-log.md) records each finding, including **where the AI was wrong**.
- The git history is incremental and was never squashed, so it shows how the work was built and
  corrected.

## What's next

1. The production-readiness gates, which block customer data in entity #1:
   - networking with the outbound perimeter;
   - application access logs;
   - restoring RDS and a business workflow;
   - backup coverage;
   - immutable findings and approvals;
   - the alert heartbeat;
   - the incident-reporting tabletop;
   - canary drills.
2. Then the [cut list](implementation/README.md#cut-on-purpose-and-the-order-id-do-it-next), in
   order: bank file exchange, DR copies, initiative C's automated evidence, SIEM streaming.

## Time spent

_To be filled in by me before submitting._
