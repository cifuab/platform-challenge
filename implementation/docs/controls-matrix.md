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

| # | Requirement | Control | Code | Evidence (where an auditor looks) | Checked automatically by |
|---|---|---|---|---|---|
| 1 | Art. 8: identify ICT assets | AWS Config records every supported resource in every account and approved region; org aggregator | `modules/account-baseline`, `modules/security-services` | Config aggregator (security account); configuration history in the WORM archive (`config/`) | `account-baseline` tests (recorders per region) |
| 2 | Art. 9(2)–(3): confidentiality and integrity of data at rest and in transit | CMKs with rotation (logs, backups, alerts, state); EBS encryption by default; TLS-only via RCP and bucket/topic policies | `modules/guardrails` (RCP), `audit-trail`, `backup`, `alerting`, `account-baseline` | Security Hub FSBP encryption controls; key policies in Git | `guardrails` tests (TLS statement); `audit-trail` tests; checkov |
| 3 | Art. 9(4)(c): access limited to legitimate functions | Identity Center only, with no IAM users (SCP). Developer write only in NonProd (SCP backstop in Prod). Read-only sets deny data-plane reads. Product deploy roles bound to a GitHub Environment, with a boundary. | `modules/identity`, `modules/guardrails`, `modules/account-baseline` | `assignment_matrix` output; Athena `80-identity-center-activity`; Access Analyzer unused-access findings (quarterly review) | `identity` tests (Developer never in Prod, data-plane deny); `guardrails` tests; pytest (no access keys or login profiles in IaC) |
| 4 | Art. 9(4)(c): privileged access controlled and reviewed | JIT PlatformAdmin (1h sessions, IdP approval by a second engineer); break-glass with hardware MFA that pages on use; centralized root access | `modules/identity`, `modules/organization`, alert catalog | IdP approval log; Athena `30-privileged-sessions`; SEV3 JIT notifications; quarterly break-glass test record | `identity` tests (PT1H, MFA condition); `guardrails` tests (root denied except `AssumeRoot`) |
| 5 | Art. 9(4)(d): strong authentication, protection of cryptographic keys | IdP MFA for humans; hardware MFA for break-glass; OIDC (no long-lived keys) for machines; SCP protects `alias/platform-*` keys; key deletion in Prod only via the pipeline | `modules/identity`, `bootstrap`, `modules/guardrails` | IdP configuration; `70-console-sign-ins` (MFA flag); key policies | `bootstrap` tests (exact OIDC subjects); `guardrails` tests |
| 6 | Art. 9(4)(e): ICT change management, recorded and approved | Every change is a PR: plan in CI, apply only from `main` through the `<entity>-apply` Environment with required reviewers; nightly drift detection; SEV1 alert on access-model changes made outside the pipeline | `.github/workflows/*`, `implementation/bootstrap`, alert catalog | Git history and PR reviews; GitHub deployment approvals; Athena `40-guardrail-changes`; drift issues | `bootstrap` tests (apply trust = protected environment only); `test_affected_entities` (canary-first rollout); actionlint |
| 7 | Art. 9(4)(b) + isolation: one entity can't read another's data | One AWS Organization per entity; RCP identity perimeter (`aws:PrincipalOrgID`) and confused-deputy protection (`aws:SourceOrgID`); Access Analyzer with the org as zone of trust | ADR-0001, `modules/guardrails`, `modules/security-services` | RCP content in Git; Access Analyzer findings (security account) | `guardrails` tests (perimeter, OIDC/SAML/SNS exclusions, mutation-checked); `security-services` tests |
| 8 | Data residency (regulator / GDPR) | Region SCP for every principal, with only global services exempt; AI services opt-out; no public AMI or snapshot sharing | `modules/guardrails`, `entities/approved-regions.yaml` | SCP content in Git; Athena `50-denied-by-guardrails` (attempts in other regions) | `guardrails` tests (exact regions, no exemptions, data services never exempt); pytest (regions approved by Compliance) |
| 9 | Logging "who accessed what and when", tamper-proof for years (Art. 9–10; RTS on logging, numbers to confirm) | Multi-region org CloudTrail with log file validation, into S3 Object Lock **COMPLIANCE** with the retention from `entity.yaml`; deletes denied for everyone; reads of the archive logged; delivery-gap alarm (SEV1) | `modules/audit-trail` | The archive itself; `aws cloudtrail validate-logs`; Athena `10`/`20`/`60`/`70` | `audit-trail` tests; pytest (production must be COMPLIANCE, 5–10 years) |
| 10 | Art. 10: detect anomalous activity | GuardDuty (all protection plans, all accounts, all approved regions); Security Hub FSBP + CIS 3.0 (central configuration); Access Analyzer | `modules/security-services` | Finding history in GuardDuty and Security Hub (security account) | `security-services` tests |
| 11 | Art. 11 and 17: response and incident management | Alert catalog with severities and one runbook per alert; one Platform rotation; DLQ + alarm for failed alert delivery; post-mortems | `implementation/alerts`, `modules/alerting`, `docs/oncall.md`, `docs/runbooks/` | PagerDuty incidents; incident tickets and post-mortems; monthly paging drill | `alerting` tests (real catalog); pytest (runbook per alert, page budget, on-call guide in sync) |
| 12 | Art. 18–19: classify and report major incidents | Classification step in every runbook; hand-off to the entity's compliance contact; a shared-cause incident is reported by every affected entity | `docs/oncall.md#dora-classification` | Incident tickets with classification and hand-off timestamps | Runbook section check (pytest) |
| 13 | Art. 12(1)–(2): backup policy by criticality, periodic restore testing | Org backup policy by tag (`backup-tier`); daily plus continuous backups for critical stores; weekly automated restore test | `modules/guardrails` (backup policy), `modules/backup`, `modules/account-baseline` | Backup Audit Manager restore-job and backup-job reports (reports bucket, backup account) | `guardrails` tests (plans, copy actions); `backup` tests |
| 14 | Art. 12(3): restore on systems segregated from the source | Copies in a separate backup account, with Vault Lock (COMPLIANCE) and an undeletable recovery-point policy; restore tests run there, from the copies | `modules/backup` | Restore-job reports (account = backup account) | `backup` tests (central vault, org-only copies, latest recovery point) |
| 15 | Art. 28: ICT third-party risk, register of information | Shared services (GitHub, IdP, PagerDuty, the intra-group Platform team) receive metadata only and are listed per entity | ADR-0001, ADR-0004, ADR-0007 | Register of information (Compliance) | Process; checked in the new-entity runbook |

## What isn't covered yet

These belong to later increments. See the "Cut on purpose" list in [../README.md](../README.md).

- **Network segmentation and isolation** (Art. 9(4)(b), "sever or segment"): designed in ADR-0009,
  not built.
- **Automated evidence packs and access reviews:** manual in v1. This is initiative C.
- **Resilience testing programme** (Art. 24–25): restore tests are automated. Scenario testing and
  TLPT belong to the testing programme, not the platform.
