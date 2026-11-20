# Prompt: critique of the initiatives and ADRs (rubber-duck sub-agent)

Context: a candidate for a Senior Platform Engineer role at a regulated fintech answered a take-home
challenge. The full challenge text was pasted here:

- a new regulated entity per country on AWS;
- the first country in 6 months, then one per quarter;
- DORA-style evidence, data residency, 5 engineers;
- three standalone initiatives, choose one, implement it with AI;
- the panel will challenge from the product teams' and Compliance's point of view.

Read INITIATIVES.md, all ADRs, docs/oncall.md, docs/controls-matrix.md and implementation/README.md.

Your job: act as three hostile-but-fair reviewers and find the weakest points BEFORE the live
interview.

1. **A national financial supervisor / compliance officer (DORA):**
   - overclaims;
   - missing controls;
   - evidence that wouldn't convince an auditor;
   - wrong or risky regulatory statements;
   - unrealistic incident-reporting assumptions.
2. **A product engineering lead** whose teams must ship the product to every country: friction,
   missing day-1 needs, adoption risks, places where the platform blocks them or is unclear.
3. **The platform team lead with 5 people:**
   - operability and on-call load;
   - hidden toil;
   - the maintenance cost of owning guardrails;
   - the risks of org-per-entity;
   - what won't scale to about 9 entities.

Also check internal consistency: numbers, claims, and contradictions between INITIATIVES.md, the ADRs
and the implementation README. Check whether the three initiatives are genuinely standalone bets, as
the challenge requires.

Do NOT edit files. Return at most 15 findings, ordered by impact, each with: the reviewer persona, the
exact claim and its location, why it's weak, and a concrete improvement (wording or design). Also
list the 3 toughest questions the panel is likely to ask, with a one-paragraph suggested answer for
each.
