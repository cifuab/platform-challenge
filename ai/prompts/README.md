# Prompts that shaped the work

These are the prompts I actually used, cleaned only of local paths. They're kept because they're
reusable: each one encodes a technique, not just a task.

## 1. Kick-off (my words, unedited)

> Hi add for these position sequra. Senior Platform Engineer [job ad link]. The challenge is these
> [challenge link]. Create a plan for resolve challenge, as rock start and aws specialist

What the agent did with it:

1. Read both pages.
2. Asked me **one structured form** with the one-way-door choices (initiative, isolation model,
   toolchain, depth, repo location), each with a recommendation and a reason.
3. Wrote the plan.

It also pointed out that the job ad says "collaborators over rock stars". The technique: **turn a
vague ask into a few explicit, recommended decisions, and let the human choose.**

## 2. Verification before generation (used throughout)

> Before writing <module>, fetch the current docs for every resource, limit and syntax you're about
> to use (AWS docs, provider docs at the pinned version, Terragrunt docs). Quote what changed from
> what you expected. If a primary source isn't reachable, say so and mark the claim "to confirm"
> instead of guessing.

This caught the SCP limit change, the Identity Center `CreateInstance` restriction, and Terragrunt
1.x syntax. Details are in [session-log.md](../session-log.md).

## 3. Mutation check (proving tests can fail)

> Inject these realistic regressions one at a time into <file>, run the suite after each, and report
> which test failed. Revert with git after each. A regression that no test catches is a missing test:
> write it.

Used on the guardrails (3 regressions, each caught by its own test) and on the Terragrunt
`--inputs --strict` wiring check (a bogus input, caught).

## 4. Independent reviewers (fresh context, no access to my reasoning)

The exact prompts are in [review-security.md](review-security.md),
[review-initiatives.md](review-initiatives.md) and [review-wiring.md](review-wiring.md). They became
the reusable sub-agents in [`../plugin/agents/`](../plugin/agents/) and the
[`/red-team`](../plugin/commands/red-team.md) command.

The technique:

- give each reviewer a **persona with something at stake** (supervisor, product lead, platform lead,
  attacker);
- give it a **bounded output** (at most N findings, each with location, scenario and fix);
- tell it explicitly to **flag what it can't verify** instead of asserting it.
