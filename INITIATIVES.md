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

**Day 0** for an entity is the moment its organization trail starts delivering to the WORM archive.
That happens in the same first pipeline run that creates its empty accounts, and before any product
team, operator or customer data is let in. What comes before it (the setup ceremony and account
creation) is evidenced by the signed ceremony checklist and by the management account's CloudTrail
event history (90 days by default), which the ceremony's last step exports to the archive.

Every control is labelled by how far it has got:

- **designed:** an ADR;
- **implemented:** code plus offline tests;
- **exercised:** proven in a live account, by a drill, a restore or an auditor.

Nothing in this repository is *exercised* yet. That starts with the canary entity.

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

Whichever bet is chosen, entity #1 still needs the same regulatory minimum:

- separate accounts with guardrails;
- SSO with controlled privileged access;
- an immutable trail;
- detection, backups and paging.

Under B or C, that minimum is hand-built once, for one country. Under A, it *is* the product. So the
real choice is where the two available engineers go first, not whether the baseline exists.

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
- **Run cost.** People are the dominant cost, and they are what the scoreboard measures.
  - The AWS cost of an empty entity is small: mostly Config, Security Hub, GuardDuty, KMS keys and
    log storage. It then grows with workload volume.
  - Each entity is its own payer, so its real cost is visible from its first invoice. The canary's
    invoice gives the number before entity #1. I'd quote it from there, not from a guess.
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
  - Building the platform before its users exist risks over-building. Handing over empty accounts
    risks the opposite: Platform stays on the critical path. v1 is therefore the regulatory baseline
    plus the **minimum product contract**: what a team needs to build a real service. It is agreed
    with the pilot team in month 1 and delivered by month 2–3:
    - account ids and deploy roles;
    - a VPC per workload account (ADR-0009);
    - a DNS zone and TLS certificates;
    - secrets in Secrets Manager under the entity's keys;
    - data-store modules (RDS/Aurora, SQS, S3) with encryption, a backup tier and audit logging on
      by default.

    CI templates, runtime and GitOps are B. In this repository, the accounts and roles are
    implemented, networking is designed, and the rest is the next increment.
  - The IdP and GitHub are shared by all entities, so they are the one administrative failure
    domain across entities. Mitigations:
    - per-entity GitHub Environments and OIDC roles, with required reviewers;
    - per-entity IdP groups;
    - phishing-resistant MFA for the admins of both;
    - break-glass that depends on neither.

    If a regulator asks for full separation, splitting them per entity is a known, contained change.
  - A bad blueprint change has a blast radius that grows with N. The canary entity, rollout rings
    and a test on every guardrail limit it.
- **How we know it worked.**
  - *Platform:*
    - entity #2 takes ≤ 2 weeks and ≤ 3 engineer-days;
    - one setup ceremony (~2 h), then only PRs;
    - zero drift in the nightly plans;
    - 100% of baseline controls have an evidence link on day 0;
    - weekly restore tests pass: S3 in v1, then RDS/Aurora and one business workflow before
      go-live.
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
  but it's one module, not an initiative. The module comes after networking. The bank partner's
  onboarding (connectivity, key exchange, test cycles) has the longest external lead time in the
  plan, so that conversation starts in month 1.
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
3. **It's the only initiative whose marginal cost per country falls to a few engineer-days.** B
   scales per service and C per audit. A scales per entity, the same dimension the business plan
   grows in.
4. **It makes the other two smaller.** Every entity emits the same logs, findings, backups and change
   records by construction, so C becomes reporting on top of A. Every entity also has the same
   contract (account names, roles, regions), so B targets one shape instead of N.
5. **It fits a team of five.** On-call is designed in from day 0:
   - one Platform rotation for all entities;
   - a fixed catalog of 11 alert types, of which only 6 page (budget: 8);
   - one runbook per alert.

   A fix is made once in the blueprint and every entity gets it. Pages still grow with the number of
   entities, so the budget that matters is **total pages per week across the fleet**
   ([on-call](implementation/docs/oncall.md)).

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

About 2 Platform engineers work on this at any time. The other 3 run the existing business and carry
most of its on-call.

| Month | Platform work (≈ 2 engineers) | Who else is involved |
|---|---|---|
| 1 | Stakeholder interviews, ADRs, blueprint v0, canary entity. Agree the minimum product contract with the pilot team. **Start bank-partner onboarding.** | Compliance, Security, pilot team, bank partner |
| 2 | Entity #1 non-prod. Product contract v0: VPC, DNS, TLS, secrets. Pilot team deploys hello-world through its deploy role. | Pilot team |
| 3 | Entity #1 prod accounts. Data-store modules. Compliance mock audit. B design starts. | Compliance, product teams |
| 4–5 | Bank file exchange. Restore drills: S3, RDS, one business workflow. Incident-reporting tabletop. Then B. | Security, Compliance, bank partner |
| 6 | Production-readiness gates pass. Go-live with on-call in place. | Everyone |
| 7–9 | Entity #2 through the factory, measured. C starts. | Compliance |

### Assumptions: questions I'd ask the business, and the answer I assumed

| # | Question (to whom) | Assumed answer | If the answer is different |
|---|---|---|---|
| 1 | Which AWS regions are approved per country? (Compliance, DPO, regulator) | The country's own region if one exists, otherwise an EU region the regulator approves. Nothing outside the EU. | Change `regions` in `entity.yaml`; the SCP follows. No code change. |
| 2 | How long must audit and security logs be kept? (Compliance) | 7 years | Change `log_retention_years`. Object Lock in COMPLIANCE mode **can't be shortened later**, so confirm before entity #1 prod. |
| 3 | Is each entity its own AWS customer and payer? (Finance, Legal) | Yes: its own management account and invoice | Org per entity still holds; only the billing setup changes. |
| 4 | Can group Platform engineers operate the entity's infrastructure? (Compliance, Legal) | Yes, as an intra-group ICT service recorded in each entity's register of information. Privileged access is just-in-time and logged. | Per-entity operators: a much bigger change, so ask this first. |
| 5 | Which IdP, and does it support time-bound group membership? (IT) | The existing corporate IdP, with SCIM and access requests | Just-in-time access falls back to a short-lived assignment made by the pipeline. |
| 6 | What are the RTO and RPO per critical function, and per scenario? (Business, Compliance) | RPO ≤ 15 min and RTO ≤ 4 h for an AZ or data failure, met by point-in-time restore from the local vault. If a whole workload account is lost, the RPO is up to 24 h, because the isolated copy in the backup account is a daily snapshot. At launch: one approved region across several AZs. | Copy more often (hourly rules) or set `regions.dr` in `entity.yaml` for cross-region copies (the next increment). Both are restore-tested before they count. |
| 7 | Are there cross-entity data flows (group reporting, risk models)? (Data, DPO) | Only aggregated or anonymised exports, designed separately | A new ADR for an export pattern, with explicit perimeter exceptions. |
| 8 | Which paging tool? (Platform) | PagerDuty, in its EU service region, as in the existing business | Replace one SNS subscription. |
| 9 | Who approves changes to controls? (Security, Compliance) | Platform and Security approve every control change. **Material settings need an explicit Compliance approval**, enforced by making Compliance the only code owner of those files (GitHub accepts any one owner of a line): approved regions, entity settings (regions, retention, lock mode, backup retention, paging) and the controls matrix. Silence is not acceptance. Changes to evidence-producing code (audit trail, backup) also need an ADR that Compliance signs; that part is process, not enforced by the tooling. Everything else is announced in the changelog. | CODEOWNERS changes, or a required check that demands approvals from two teams on the same path. |
| 10 | Can the bank partner exchange files over SFTP with an endpoint per entity? (Business, bank) | Yes, and the data stays in the entity's region | A bank-specific integration module. |

### Who I'd talk to, before and during the build

| Who | What I'd ask | Why |
|---|---|---|
| Compliance / ICT-risk officer, DPO | What will the regulator and auditors ask for, and in what format? Retention? Approved regions? When does the licence application need our ICT description? | They are the customers of the evidence. Their sign-off is part of the definition of done. |
| Security | The threat model, SOC/SIEM expectations, break-glass procedure, key management | They shape the guardrails and the alert catalog. |
| Pilot product team (public API) | What do you need on day 1 (accounts, deploy role, DNS, secrets)? What would make you work around the platform? | They prove the contract, and they are B's first users later. |
| Operations (back-office users) | How will ops staff in the new country sign in? Which devices, SSO, working hours? | Identity, and on-call expectations. |
| Country launch lead | The real dates: licence, bank onboarding, first customer | I plan backwards from them. |
| Bank partner (technical contact) | Connectivity (SFTP or API), key exchange, test cycles, lead times | It's the longest external dependency, so the conversation starts in month 1. |
| Finance | Payer, invoicing, cost allocation per entity | Org per entity has billing consequences. |
| Platform teammates | Who is on call, what can we reuse, what hurts today? | Five people have to be able to run it. |

### Rollout

1. **Canary entity.** It's synthetic: no customer data, and locks in GOVERNANCE mode, plus one small
   COMPLIANCE-mode bucket and vault so that COMPLIANCE behaviour is exercised too. It proves the
   blueprint end to end and stays as ring 0 for every blueprint release.
2. **Entity #1 non-prod.** The pilot team deploys a hello-world API through its deploy role. Then a
   30-minute feedback session, with every friction point logged as an issue.
3. **Compliance walkthrough.** The officer runs a mock audit on the canary and on entity #1, using
   only the controls matrix, the saved queries and the runbooks. Gaps go to the backlog.
4. **Entity #1 prod.** Only after steps 2 and 3 **and the production-readiness gates below**.
5. **Entity #2: the real test of the opportunity.** Measure lead time, engineer-days and manual
   steps, then hold a retro. Blueprint fixes go out through the canary.

### Production-readiness gates (before customer data)

The repository implements the regulatory baseline. These items are known, owned and scheduled, and
they block customer data in entity #1. Each comes from an independent review of this work
([session log](ai/session-log.md)).

| # | Gate | Why | Owner | Evidence |
|---|---|---|---|---|
| 1 | Networking baseline built, with the **outbound resource perimeter** (`aws:ResourceOrgID` SCP + VPC endpoint policies) | Residency and isolation are enforced at the API endpoint and inbound today; nothing yet stops writes to buckets outside the org (ADR-0005, ADR-0009) | Platform + Security | Canary probes: expected denies, plus AWS-owned resources still reachable |
| 2 | **Application access logs** for customer records, to immutable storage in the entity | "Who viewed this customer" is answered at the AWS level (query 90), not yet inside the product | Pilot product team + Platform | A saved query answering it for a test customer |
| 3 | **Restore of RDS and of one business workflow** from the central vault, with measured RTO and RPO | Restoring a bucket doesn't prove the business recovers; the isolated RPO is up to 24 h (ADR-0006) | Platform + pilot team | Restore report, and the business sign-off on RTO/RPO per scenario |
| 4 | **Backup coverage check**: every prod data store has a `backup-tier`, and `none` has a recorded exception (SEV2 on a gap) | Backups are opt-in by tag; an untagged store is silently unprotected | Platform | Coverage report at 100% |
| 5 | **Immutable store for findings, approvals and incidents** (exports into the archive) | Today they live in GuardDuty, Security Hub, GitHub and the ticketing tool (ADR-0003) | Platform + Compliance | Archive prefixes with Object Lock |
| 6 | **End-to-end alert heartbeat** to the paging tool | The dead-letter alarm can't see a pipeline that goes quiet (ADR-0007) | Platform | A heartbeat outage drill that pages |
| 7 | **Incident reporting ready**: Compliance deputy, out-of-hours path, timetable confirmed, tabletop done | Reporting clocks run from awareness, including nights and weekends | Compliance | Tabletop record |
| 8 | **Retention confirmed** before COMPLIANCE-mode locks (Assumption #2) | COMPLIANCE retention can't be shortened | Compliance | Signed decision in the ADR |
| 9 | **Canary exercised**: paging drill, break-glass test, guardrail probes, COMPLIANCE-mode test resources | Offline tests prove intent, not AWS behaviour | Platform | Drill and probe records |
| 10 | **Mock audit passed** (10 auditor questions, links only) | The evidence must convince someone other than us | Compliance | Mock audit notes |
| 11 | **Register of information** updated (AWS, GitHub, IdP, PagerDuty, intra-group Platform services) | DORA Art. 28 | Compliance | Register entry |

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
