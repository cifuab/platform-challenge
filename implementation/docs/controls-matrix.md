# Controls matrix: requirement → control → code → evidence

The controls matrix is what Compliance and auditors use to see where each requirement is met. Each
row says:

- which control meets the requirement;
- where the control lives in code;
- **where the evidence is**;
- what checks the control automatically before it's deployed.

DORA references are to Regulation (EU) 2022/2554. They were checked against the text of the
regulation (article titles and paragraphs) on 2026-11-20. **The mapping to article numbers of the
RTS on the ICT risk management framework, (EU) 2024/1774, is still to be confirmed with Compliance:**
it couldn't be verified offline, so this matrix doesn't guess it. Every control is per entity:
each entity has its own organization, so its evidence is scoped to it.

**How far each control has got:**

- **designed:** an ADR;
- **implemented:** code plus offline tests;
- **exercised:** proven in a live account, by a drill, a restore or an auditor.

Every row below is *implemented*; nothing is *exercised* until the canary entity runs. Gaps are
listed after the table, with the production-readiness gate that closes each one.

| # | Requirement | Control | Code | Evidence (where an auditor looks) | Checked automatically by |
|---|---|---|---|---|---|
| 1 | Art. 8: identify ICT assets | AWS Config records every supported resource in every account and approved region; org aggregator | `modules/account-baseline`, `modules/security-services` | Config aggregator (security account); configuration history in the WORM archive (`config/`), each account under its own prefix | `account-baseline` tests (recorders per region); `audit-trail` tests (per-account prefix) |
| 2 | Art. 9(2)–(3): confidentiality and integrity of data at rest and in transit | CMKs with rotation (logs, backups, alerts, state); EBS encryption by default; TLS-only via RCP and bucket/topic policies | `modules/guardrails` (RCP), `audit-trail`, `backup`, `alerting`, `account-baseline` | Security Hub FSBP encryption controls; key policies in Git | `guardrails` tests (TLS statement); `audit-trail` tests; checkov |
| 3 | Art. 9(4)(c): access limited to legitimate functions | Identity Center only, with no IAM users (SCP). Developer write only in NonProd (SCP backstop in Prod), and no role chaining in Prod. **Read-only never reads data**: the permission sets and the `readers-no-data` SCP deny data-plane reads, PartiQL, streams and logs included. Product deploy roles bound to a GitHub Environment, with a boundary; `app-*` roles assumable only from their own account or by AWS services (role-trust RCP). | `modules/identity`, `modules/guardrails`, `modules/account-baseline` | `assignment_matrix` output; Athena `80-identity-center-activity`, `90-human-data-access`; Access Analyzer unused-access findings (quarterly review) | `identity` tests; `guardrails` tests (readers, role trust, mutation-checked); pytest (no access keys or login profiles in IaC) |
| 4 | Art. 9(4)(c): privileged access controlled and reviewed | JIT PlatformAdmin (1h sessions, IdP approval by a second engineer) that **can't change what watches it**, also in the management account; break-glass with hardware MFA that pages on use, in every region; centralized root access; only the apply pipeline and break-glass can assume `platform-org-admin` (role-trust RCP) | `modules/identity`, `modules/organization`, `modules/guardrails`, alert catalog | IdP approval log; Athena `30-privileged-sessions`; SEV3 JIT notifications (SCIM `PatchGroup`); quarterly break-glass test record | `identity` tests (PT1H, MFA, JIT denies); `guardrails` tests (root denied except `AssumeRoot`; org-admin trust) |
| 5 | Art. 9(4)(d): strong authentication, protection of cryptographic keys | IdP MFA for humans; hardware MFA for break-glass; OIDC (no long-lived keys) for machines; platform keys **and their aliases** changeable only by the pipeline; evidence keys can't be disabled or deleted by anyone; no KMS lockout bypass | `modules/identity`, `bootstrap`, `modules/guardrails` | IdP configuration; `70-console-sign-ins` (MFA flag); key policies; SCP content | `bootstrap` tests (exact OIDC subjects); `guardrails` tests (mutation-checked) |
| 6 | Art. 9(4)(e): ICT change management, recorded and approved | Every change is a PR: plan in CI, apply only from `main` through the `<entity>-apply` Environment with required reviewers. PR plans can't write state. The apply re-plans and **refuses destroys nobody approved** (`Allow-Destroy` trailer). No merged change is lost: applies are measured from each entity's last successful deployment. Nightly drift detection. SEV1 on access-model changes and on state writes outside the pipeline. | `.github/workflows/*`, `implementation/bootstrap`, `scripts/plan_guard.py`, `scripts/affected_entities.py`, alert catalog | Git history and PR reviews; GitHub deployment approvals; Athena `40-guardrail-changes`; drift issues | `bootstrap` tests (apply trust; lock-only writes); `test_plan_guard`; `test_affected_entities`; actionlint |
| 7 | Art. 9(4)(b) + isolation: one entity can't read another's data | One AWS Organization per entity; RCP identity perimeter (`aws:PrincipalOrgID`) and confused-deputy protection (`aws:SourceOrgID`), so each entity's resources refuse every other entity; role-trust RCP; Access Analyzer with the org as zone of trust | ADR-0001, `modules/guardrails`, `modules/security-services` | RCP content in Git; Access Analyzer findings (security account) | `guardrails` tests (perimeter, OIDC/SAML/SNS exclusions, mutation-checked); `security-services` tests |
| 8 | Data residency (regulator / GDPR) | Region SCP for every principal, at the API endpoint: only global services exempt, no `config:*`, direct KMS calls outside approved regions denied; AI services opt-out; no public AMI or snapshot sharing. **Not yet:** the outbound resource perimeter (gate) | `modules/guardrails`, `entities/approved-regions.yaml` | SCP content in Git; Athena `50-denied-by-guardrails` (attempts in other regions) | `guardrails` tests (exact regions, no exemptions, data services never exempt, KMS); pytest (regions approved by Compliance) |
| 9 | Logging "who accessed what and when", tamper-proof for years (Art. 9–10; RTS on logging, numbers to confirm) | Multi-region org CloudTrail with log file validation, into S3 Object Lock **COMPLIANCE** with the retention from `entity.yaml`; deletes denied for everyone; the key undeletable; reads of the archive, writes to the Terraform state and **human access to S3 objects and DynamoDB items** logged as data events; delivery-gap alarm (SEV1) | `modules/audit-trail`, `modules/guardrails` | The archive itself; `aws cloudtrail validate-logs`; Athena `10`/`20`/`60`/`70`/`90` | `audit-trail` tests; pytest (production must be COMPLIANCE, 5–10 years) |
| 10 | Art. 10: detect anomalous activity | GuardDuty (all protection plans, all accounts, all approved regions); Security Hub FSBP + CIS 3.0 (central configuration); Access Analyzer. **Blinding** them (suppression and archive rules, IP sets, automation rules, redirected Config delivery) is denied and pages SEV1 | `modules/security-services`, `modules/guardrails`, alert catalog | Finding history in GuardDuty and Security Hub (security account) | `security-services` tests; `guardrails` tests; pytest (catalog covers blinding) |
| 11 | Art. 11 and 17: response and incident management | Alert catalog with severities and one runbook per alert; one Platform rotation; every severity reaches a team mailbox, SEV1 also PagerDuty; DLQ + alarm for failed alert delivery; post-mortems | `implementation/alerts`, `modules/alerting`, `docs/oncall.md`, `docs/runbooks/` | PagerDuty incidents; incident tickets and post-mortems; monthly paging drill | `alerting` tests (real catalog; every topic has a subscriber); pytest (runbook per alert, page budget, on-call guide in sync) |
| 12 | Art. 18–19: classify and report major incidents | Classification step in every runbook; hand-off to the entity's compliance contact or deputy, reachable out of hours; awareness time recorded from the first page; each affected entity classifies against its own criteria | `docs/oncall.md#dora-classification` | Incident tickets with classification and hand-off timestamps; tabletop records | Runbook section check (pytest) |
| 13 | Art. 12(1)–(2): backup policy by criticality, periodic restore testing | Org backup policy by tag (`backup-tier`); daily plus continuous backups for critical stores; weekly automated restore test | `modules/guardrails` (backup policy), `modules/backup`, `modules/account-baseline` | Backup Audit Manager restore-job and backup-job reports, in an Object-Locked bucket (backup account) | `guardrails` tests (plans, copy actions); `backup` tests (WORM reports) |
| 14 | Art. 12(3): restore on systems segregated from the source | Copies in a separate backup account (logical segregation: own account, key and lock), with Vault Lock (COMPLIANCE) and an undeletable recovery-point policy; restore tests run there, from the copies. Physical segregation within one region rests on AWS's AZ design; a different site means `regions.dr` (Compliance to decide) | `modules/backup` | Restore-job reports (account = backup account) | `backup` tests (central vault, org-only copies, latest recovery point) |
| 15 | Art. 28: ICT third-party risk, register of information | Shared services (GitHub, IdP, PagerDuty, the mailbox provider, the intra-group Platform team) receive metadata only and are listed per entity | ADR-0001, ADR-0004, ADR-0007 | Register of information (Compliance) | Process; checked in the new-entity runbook |

## What isn't covered yet

Each gap has a production-readiness gate in [INITIATIVES.md](../../INITIATIVES.md#production-readiness-gates-before-customer-data).
See also the "Cut on purpose" list in [../README.md](../README.md).

- **Network segmentation and isolation** (Art. 9(4)(b), "sever or segment"): designed in ADR-0009,
  not built. The **outbound resource perimeter** comes with it (ADR-0005).
- **Application-level access logs** ("which back-office user opened which customer"): the platform
  logs human access to S3 objects and DynamoDB items; access through the application is the
  product's part of the contract.
- **Immutable storage for findings, approvals and incident records:** they live in GuardDuty,
  Security Hub, GitHub and the ticketing tool today; an export into the archive is a gate.
- **Backup coverage:** backups are opt-in by tag, so an untagged data store isn't protected; the
  coverage check is a gate.
- **Recovery of the business:** restore tests cover S3; RDS and one business workflow, with a
  measured RTO, are a gate.
- **A silent alert pipeline:** the end-to-end heartbeat is a gate.
- **Automated evidence packs and access reviews:** manual in v1. This is initiative C.
- **Resilience testing programme** (Art. 24–25): restore tests are automated. Scenario testing and
  TLPT belong to the testing programme, not the platform.
