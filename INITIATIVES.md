# Initiatives

> **Opportunity:** How should the Platform team stand up the first regulated entity, so that
> every next country is faster, cheaper and safer than the one before?

## 0. How I read the opportunity

The constraints, in numbers:

- **Pace.** Entity #1 is live in month 6, then one more per quarter. That makes about 5 entities by
  month 18 and about 9 by month 30.
- **Team.** 5 engineers who also run the existing business. I assume about 2 of them can work on
  this at any time.
- **Regulation.** It must produce *evidence*, not intentions:
  - who accessed what, and when;
  - logs that can't be tampered with, kept for years;
  - privileged access that is controlled and reviewed;
  - recovery that has been proven.
- **Isolation.** Customer data stays inside its entity and its approved region. No entity can read
  another entity's data.

What "faster, cheaper, safer" means here (the scoreboard for each new entity):

| | Metric | Entity #1 | Entity #2 onwards |
|---|---|---|---|
| Faster | Lead time from "go" to a compliant, empty landing zone that product teams can deploy to | ≤ 10 weeks | **≤ 2 weeks** elapsed |
| Cheaper | Platform engineer-days to create the entity | build cost | **≤ 3 days** |
| Cheaper | Platform pages per entity per week | baseline | **flat or falling** as entities grow |
| Safer | Baseline controls live, with evidence, on day 0 | 100% | 100% |
| Safer | Manual steps to create an entity | 1 ceremony + fixes | **1 setup ceremony (~2 h)**, then everything is a PR |
| Safer | Drift between entities (nightly plan) | 0 | 0 |

Two observations drive everything below:

1. **We pay for whatever we hand-craft for entity #1 N times**: in build effort, in every audit
   and in on-call. The real product is the *second* entity.
2. **Some decisions are one-way doors.** Account topology, approved regions, the identity model and
   log immutability are cheap to get right now and expensive per entity later. Moving a live
   regulated entity to another AWS Organization is a project with the regulator watching. Audit
   logs also can't be backfilled: the evidence starts on the day the first account exists.

## 1. Three initiatives

The three initiatives are independent bets. Each can be delivered and measured without the other
two. A works on its own. B can run on hand-built accounts, at the cost of debt. C can report on
hand-built controls.

### A. Entity Factory: the regulated landing zone as a product

- **Problem.** Nothing exists yet. Every entity needs the same governed AWS estate:
  - accounts and guardrails;
  - identity;
  - tamper-proof logs;
  - security monitoring;
  - backups;
  - paging.

  Built by hand, that takes weeks per country and creates snowflakes. The regulator, the auditors
  and on-call then pay for every one of them.
- **Bet.** A versioned blueprint. Each entity is declared in one `entity.yaml` (regions, retention,
  repositories). One PR then provisions a **dedicated AWS Organization** with:
  - every baseline control switched on;
  - its evidence wired up;
  - alerts routed to the single Platform on-call.

  Blueprint releases reach a synthetic **canary entity** first.
- **Outcome.** Country N needs one documented setup ceremony of about 2 hours, covering the steps AWS
  offers no API for:
  - management-account sign-up and root MFA;
  - enabling the IAM Identity Center organization instance;
  - connecting the IdP.

  After that, one PR does the rest. Every entity is identical by construction. DORA-style evidence
  exists from day 0.
- **Effort.** Medium to large: about 2 engineers × 6 weeks to v1, including the canary entity and
  entity #1 non-prod. After that, 1–3 engineer-days per new entity.
- **Unblocks.**
  - Product teams get a compliant place to deploy (B needs this).
  - Compliance gets its evidence sources (C needs this).
  - The licence application gets a concrete description of the ICT controls.
  - Security gets detection from day 0.
- **Risks and trade-offs.**
  - One org per entity multiplies org-level things: management accounts, Identity Center
    instances, trails. That is only viable because all of it is code and identical. Cross-org
    views (posture, cost) need extra work later.
  - A blueprint is rigid on purpose. A country with special needs gets an `entity.yaml` setting or
    an ADR, never a fork.
  - Building the platform before its users exist risks over-building. v1 is the regulatory baseline
    plus a minimal contract for product teams (account IDs, deploy roles), nothing more.
  - A bad blueprint change has a blast radius that grows with N. The canary entity, rollout rings
    and a test on every guardrail limit it.
- **How we know it worked.**
  - *Platform:*
    - entity #2 takes ≤ 2 weeks and ≤ 3 engineer-days;
    - one setup ceremony (~2 h), then only PRs;
    - zero drift in the nightly plans;
    - 100% of baseline controls have an evidence link on day 0;
    - weekly restore tests pass.
  - *People:*
    - **Compliance runs a mock audit of entity #1** (10 typical auditor questions) using only links
      and saved queries: no screenshots and no Platform engineer in the room.
    - **The pilot product team deploys to entity #2 without opening a Platform ticket.**
    - The country launch lead reports that Platform was never on the critical path.

### B. Multi-country paved road for product teams

- **Problem.** Product teams have to build, ship and run the same product in every country on their
  own. Without a golden path, each team wires CI/CD, runtime, secrets and telemetry per country.
  That means N countries × M services of glue code, drift between countries, and "just give me prod
  access" as the shortcut.
- **Bet.** A golden path made of:
  - a service template;
  - a reusable CI workflow with OIDC, signed images and an SBOM;
  - one deployment definition with an overlay per country, shipped through GitOps in rings
    (staging → canary country → all countries);
  - a runtime per entity: EKS Auto Mode, with ECS as the fallback;
  - telemetry and SLO alerts by default;
  - managed database and queue modules.
- **Outcome.** A product change reaches every country through one PR, with no human access to prod.
  Adding a country to a service means adding an overlay.
- **Effort.** Large: about 3 engineers × 8–10 weeks to v1, then continuous ownership.
- **Unblocks.** Autonomy for product teams, consistent releases across countries, and a lower
  change-failure rate.
- **Risks and trade-offs.**
  - It needs a compliant landing zone underneath: either A, or hand-built accounts that become debt.
  - An opinionated runtime can clash with what teams already use in the existing business. Reuse
    their Helm charts and CI where possible.
  - Clusters per entity add fixed cost and an upgrade per country.
  - It risks building for imagined needs before the product exists in a second country.
- **How we know it worked.**
  - *Platform:* the DORA four key metrics per country, and the time from "new service" to "in prod
    in every country".
  - *People:*
    - the share of services that use the paved road (it is voluntary at first);
    - a quarterly 3-question survey of product teams;
    - Platform tickets per deployment, trending to 0;
    - requests for human prod access, trending to 0.

### C. Audit-ready by default: compliance evidence as a product

- **Problem.** Each regulator asks for evidence per entity: access logs, privileged-access reviews,
  change records, incident records and restore tests. Collected by hand (screenshots, spreadsheets,
  digging through Slack), the cost grows with entities × audits. It lands on the same 5 engineers
  and on Compliance, and gaps are found *during* the audit.
- **Bet.** A product with these parts:
  - a controls catalog as code, mapping requirements (DORA and its RTS) to controls, automated
    checks and evidence locations;
  - continuous control monitoring;
  - scheduled, immutable evidence bundles per entity;
  - automated quarterly access reviews: export assignments and last use, record each manager's
    decision;
  - restore-drill reports;
  - read-only self-service for auditors.
- **Outcome.** Any auditor question for any entity is answered with a link, not a project. A failing
  control raises an alert before an audit finds it.
- **Effort.** Medium: about 2 engineers × 5 weeks to v1, *if* the controls and logs underneath
  already exist.
- **Unblocks.** Faster regulator conversations for each licence, autonomy for Compliance, and a lower
  audit cost per entity.
- **Risks and trade-offs.**
  - On its own, today, it would report on controls that don't exist yet: a dashboard of red.
  - Mapping regulation to controls needs Compliance time, which is scarce.
  - Compliance theatre: green dashboards on top of weak controls.
- **How we know it worked.**
  - *Platform:* the share of controls with automated evidence, and the time to produce an entity's
    evidence pack (< 1 day).
  - *People:* Compliance hours per audit, the number of auditor follow-up requests, and access
    reviews completed on time by managers.

### Considered, not chosen as one of the three

- **Shared observability and on-call across entities.** Folded into A (alert routing, one rotation)
  and B (service telemetry).
- **Cost baseline per entity (FinOps).** Each entity is its own payer, so cost is measurable per
  entity from day 1. The tooling can wait.
- **Bank file exchange as a platform service** (SFTP, PGP, malware scan). Every country needs it,
  but it's one module, not an initiative. It's next after networking.
- **Running the new entities inside the existing business's AWS Organization.** Rejected. It's a
  different legal entity, licence and regulator. The existing management account would come into
  scope for every new regulator and become a single point of compromise across entities.

### Side by side

| | A. Entity Factory | B. Paved road | C. Audit-ready |
|---|---|---|---|
| Makes the next country faster | ●●● one PR | ●● country overlays | ● reuse of evidence |
| Makes the next country cheaper | ●●● | ●● | ●● (audits) |
| Makes the next country safer | ●●● controls by construction | ●● no human prod access | ●● gaps detected early |
| Effort to v1 | M–L | L | M |
| Depends on | nothing | A (or debt) | controls and logs (A) |
| First value | month 2: canary + entity #1 non-prod | month 4–5 | month 6+ |

## 2. The choice: Entity Factory first

### Why this one

1. **It's the critical path.** The product, a paved road and evidence all need somewhere compliant
   to run, and that doesn't exist until accounts, identity, logging and guardrails do. With six months
   to go-live, product teams need a landing zone by about month 3 to build and test on. The licence
   process will ask how ICT risk is controlled well before go-live.
2. **It settles the one-way doors while they're cheap.** Org topology, approved regions, the identity
   model and log immutability are expensive to change once customer data and auditors exist.
   Immutable audit logs can't be retrofitted: the evidence window opens on the day the first account
   exists.
3. **It's the only initiative whose cost per country falls to almost zero.** B scales per service
   and C per audit. A scales per entity, the same dimension the business plan grows in.
4. **It makes the other two smaller.** Every entity emits the same logs, findings, backups and change
   records by construction, so C becomes reporting on top of A. Every entity also has the same
   contract (account names, roles, regions), so B targets one shape instead of N.
5. **It fits a team of five.** On-call is designed in from day 0:
   - one Platform rotation for all entities;
   - a fixed catalog of about 10 alerts worth a page;
   - one runbook per alert.

   A fix is made once in the blueprint and every entity gets it.

### Why not the other two now

- **B (paved road)** needs somewhere compliant to run, and its multi-country value only appears with
  country #2, around month 9. For entity #1, product teams can deploy with the per-account deploy
  roles that A provides. I'd start B's *design* with the pilot team in months 2–3, so it's ready when
  country #2 comes.
- **C (audit-ready)** would report on controls that don't exist yet. A ships the evidence hooks
  instead, so C becomes the natural next initiative once entity #1 has met its regulator and we know
  what auditors *actually* ask. The hooks are:
  - the immutable trail;
  - saved "who did what" queries;
  - restore-test reports;
  - change records as PRs;
  - the controls matrix.

### What would change my mind

- **The group already has a landing zone approved for regulated entities, with hard separation
  between entities.** Reuse it, and start with B or C.
- **A regulator requires a sovereign partition** (for example the AWS European Sovereign Cloud).
  A stays first, but the design changes; `partition` is already a field in `entity.yaml`.
- **The six-month risk is the product, not the infrastructure.** Pull B forward and accept a thinner A.
- **Compliance says the licence application is blocked on a documented ICT control framework.**
  Write C's controls matrix first, since it's mostly documentation, and keep building A.

### Timeline sketch for entity #1 (6 months)

| Month | Platform work | Who is involved |
|---|---|---|
| 1 | Stakeholder interviews, ADRs, blueprint v0, canary entity | Compliance, Security, pilot team |
| 2 | Entity #1 non-prod; pilot team deploys hello-world through its deploy role | Pilot team |
| 3 | Entity #1 prod accounts; Compliance mock audit; B design starts | Compliance, product teams |
| 4–5 | Networking baseline, bank file exchange, restore drill, then B | Security, bank partner |
| 6 | Go-live with on-call in place | Everyone |
| 7–9 | Entity #2 through the factory, measured; C starts | Compliance |

### Assumptions: questions I'd ask the business, and the answer I assumed

| # | Question (to whom) | Assumed answer | If the answer is different |
|---|---|---|---|
| 1 | Which AWS regions are approved per country? (Compliance, DPO, regulator) | The country's own region if one exists, otherwise an EU region the regulator approves. Nothing outside the EU. | Change `regions` in `entity.yaml`; the SCP follows. No code change. |
| 2 | How long must audit and security logs be kept? (Compliance) | 7 years | Change `log_retention_years`. Object Lock in COMPLIANCE mode **can't be shortened later**, so confirm before entity #1 prod. |
| 3 | Is each entity its own AWS customer and payer? (Finance, Legal) | Yes: its own management account and invoice | Org per entity still holds; only the billing setup changes. |
| 4 | Can group Platform engineers operate the entity's infrastructure? (Compliance, Legal) | Yes, as an intra-group ICT service recorded in each entity's register of information. Privileged access is just-in-time and logged. | Per-entity operators: a much bigger change, so ask this first. |
| 5 | Which IdP, and does it support time-bound group membership? (IT) | The existing corporate IdP, with SCIM and access requests | Just-in-time access falls back to a short-lived assignment made by the pipeline. |
| 6 | What are the RTO and RPO per critical function? (Business, Compliance) | RPO ≤ 15 min, RTO ≤ 4 h; at launch one approved region across several AZs | Set `regions.dr` in `entity.yaml` (cross-region backup copies are the next increment). |
| 7 | Are there cross-entity data flows (group reporting, risk models)? (Data, DPO) | Only aggregated or anonymised exports, designed separately | A new ADR for an export pattern, with explicit perimeter exceptions. |
| 8 | Which paging tool? (Platform) | PagerDuty, in its EU service region, as in the existing business | Replace one SNS subscription. |
| 9 | Who approves changes to controls? (Security, Compliance) | Platform and Security approve. Compliance hears about changes through the changelog and reviews material ones. | CODEOWNERS changes. |
| 10 | Can the bank partner exchange files over SFTP with an endpoint per entity? (Business, bank) | Yes, and the data stays in the entity's region | A bank-specific integration module. |

### Who I'd talk to, before and during the build

| Who | What I'd ask | Why |
|---|---|---|
| Compliance / ICT-risk officer, DPO | What will the regulator and auditors ask for, and in what format? Retention? Approved regions? When does the licence application need our ICT description? | They are the customers of the evidence. Their sign-off is part of the definition of done. |
| Security | The threat model, SOC/SIEM expectations, break-glass procedure, key management | They shape the guardrails and the alert catalog. |
| Pilot product team (public API) | What do you need on day 1 (accounts, deploy role, DNS, secrets)? What would make you work around the platform? | They prove the contract, and they are B's first users later. |
| Operations (back-office users) | How will ops staff in the new country sign in? Which devices, SSO, working hours? | Identity, and on-call expectations. |
| Country launch lead | The real dates: licence, bank onboarding, first customer | I plan backwards from them. |
| Finance | Payer, invoicing, cost allocation per entity | Org per entity has billing consequences. |
| Platform teammates | Who is on call, what can we reuse, what hurts today? | Five people have to be able to run it. |

### Rollout

1. **Canary entity.** It's synthetic: no customer data, and locks in GOVERNANCE mode. It proves the
   blueprint end to end and stays as ring 0 for every blueprint release.
2. **Entity #1 non-prod.** The pilot team deploys a hello-world API through its deploy role. Then a
   30-minute feedback session, with every friction point logged as an issue.
3. **Compliance walkthrough.** The officer runs a mock audit on the canary and on entity #1, using
   only the controls matrix, the saved queries and the runbooks. Gaps go to the backlog.
4. **Entity #1 prod.** Only after steps 2 and 3.
5. **Entity #2: the real test of the opportunity.** Measure lead time, engineer-days and manual
   steps, then hold a retro. Blueprint fixes go out through the canary.

Feedback reaches the team through:

- weekly office hours during the pilot;
- a "friction report" issue template;
- a shared channel;
- the scoreboard metrics, reviewed at quarterly planning;
- a retro after every entity.

### If the people it's built for don't adopt it

I'd separate the two halves of the product:

- **The guardrails aren't optional** (SCPs, RCPs, Object Lock). Teams can't opt out, so "adoption"
  means they never feel the need to route around them.
- **The experience is negotiable** (deploy roles, the account contract, docs). If teams ask for admin
  access, build resources by hand in staging, or use break-glass for routine work, that's a product
  bug.

So I'd measure the workarounds:

- JIT elevations per week;
- access requests;
- writes in CloudTrail that didn't come from a pipeline;
- break-glass uses.

I'd treat each one as a signal. Talk to the team, then either fix the paved path or, if the need is
legitimate, add a setting to `entity.yaml`. If Compliance doesn't adopt the evidence and keeps asking
for screenshots, we co-design the evidence pack with them. That's the trigger to bring initiative C
forward.
