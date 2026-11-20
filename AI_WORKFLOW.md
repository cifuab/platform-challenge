# How I worked with AI on this challenge

**Setup.** GitHub Copilot's agent (a Claude model) in VS Code, with:

- web fetch for AWS, Terraform and Terragrunt docs;
- sub-agents for independent review;
- a structured question form for decisions.

**The rule I worked by:** the AI drafts, I decide, the tests prove it, and nothing is ever applied.
The evidence for everything below is in the append-only [session log](ai/session-log.md).

## How I split the work

- **What I kept.** I made the one-way-door decisions myself, from a single form where the AI
  proposed options with a recommendation and a reason:
  - which initiative;
  - one AWS Organization per entity;
  - the toolchain;
  - how deep to go (networking designed, not built).

  I also kept the review gates between phases, and every commit.
- **What the AI drafted, one thin slice at a time, each with its own definition of done:**
  1. the initiatives and ADRs;
  2. the entity contract (schema and fleet tests);
  3. one Terraform module at a time, each with mock-provider tests and a README;
  4. the Terragrunt composition;
  5. CI;
  6. on-call, runbooks and the controls matrix.
- **The rules lived in [AGENTS.md](AGENTS.md)**, not in my head:
  - no `apply` and no AWS calls, enforced by a tested hook;
  - verify facts against a primary source;
  - a test for every guardrail;
  - never weaken a control without an ADR;
  - log every AI mistake.

## How I checked it

1. **Verify before generating.** Before writing a module, the AI fetched the current docs for every
   limit, syntax and API it was about to use. Where no primary source was reachable, it wrote
   "to confirm" instead of guessing. The DORA reporting timetable and the RTS article numbers are
   marked that way on purpose.
2. **Tests that can fail.** For each important guardrail I had the AI inject a realistic regression,
   such as a pipeline exemption from residency or PartiQL reads allowed again. The test written for
   it had to fail, then the AI reverted.
3. **Independent reviewers with fresh context**, each given a persona with something at stake:
   - an attacker;
   - a first-apply and CI reviewer;
   - a supervisor, a product lead and a platform lead.

   They returned 35 findings. The 18 unique code findings were fixed, each checked against AWS or
   GitHub docs first. Everything that needs a live account or another team became a
   [production-readiness gate](INITIATIVES.md#production-readiness-gates-before-customer-data).
4. **One offline command** runs it all: 27 steps, including 68 Terraform test runs, 178 pytest
   tests, Checkov, tflint, actionlint, and Terragrunt input wiring checked for every entity.

## Where the AI was wrong

**The one that taught me the most: everything was green, and the pipeline could never have run.**

After about 35 commits, every offline check passed. Then the independent reviewers read the
*runtime path* rather than the code:

- The deploy jobs ran a bootstrap script that calls `tflint`, which only the validate job installs.
  So no plan, apply or drift run could ever have started.
- Worse, PR plans ran unreviewed code with a role that could write Terraform state. A PR could plant
  a resource that the next auto-approved apply would destroy.

Green tests prove what they test and nothing else. I fixed both:

- the plan role now writes only lock files;
- every apply re-plans and refuses destroys that no reviewed `Allow-Destroy` trailer approved.

I also turned "read the runtime path adversarially" into a standing reviewer:
`pipeline-runtime-reviewer`, which runs in every `/red-team`.

Other real catches, all in the log:

- **Stale knowledge.** The AI's prior for SCP limits and for RCP service coverage was out of date.
  Checking the docs fixed both before any code used them.
- **An overclaim.** "One manual step per country" was false: Identity Center's `CreateInstance` is
  rejected in a management account. It became an honest ~2-hour ceremony.
- **Silent breakage avoided.** Putting SNS inside the RCP identity perimeter would have stopped
  PagerDuty subscriptions from ever confirming.
- **My own wording.** I wrote that CODEOWNERS "requires Platform and Compliance". GitHub accepts any
  one owner on a line, so Compliance is now the only owner of the material settings files.
- **The guard hook.** It missed `aws --profile de s3api put-bucket-policy`. Its own tests caught it,
  and the hook now parses tokens instead of using a regex.
- **A reviewer that was right.** One reviewer suggested `concurrency.queue: max`, which actionlint
  rejected. GitHub's docs confirmed the key exists, so it got one scoped, documented ignore.

## Making it reusable for the team

Everything is packaged in [`ai/`](ai/README.md):

- **Instructions:** one set of rules in `AGENTS.md`, with thin adapters for Claude Code and Copilot.
- **A plugin** with:
  - skills for guardrail changes, new entities, DORA evidence and ADRs;
  - read-only reviewer agents;
  - `/validate`, `/new-entity`, `/adr` and `/red-team` commands;
  - the no-apply guard hook;
  - MCP config for the AWS and Terraform docs.
- **The prompts that worked.**

To make it the team's, not mine:

- **Where it lives:** a `platform-ai` repository used as the team's plugin marketplace, owned by
  Platform through CODEOWNERS and changed by PR.
- **How it stays true:**
  - the hook and the conventions are tested, so a drifting rule breaks CI;
  - facts that expire (limits, versions) live in tests with their source;
  - every wrong answer from a skill becomes a golden regression prompt;
  - the log's `[wrong]` entries are reviewed at the monthly retro, and each lesson becomes a rule,
    a test or a skill change.

**What I wouldn't delegate, even with all of this:**

- the one-way doors;
- any claim we make to a regulator;
- the approval of an apply.
