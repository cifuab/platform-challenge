# On-call: who gets paged, and what they do

The model is decided in [ADR-0007](adr/0007-on-call-model.md). **One Platform rotation covers every
entity.** The alerts and runbooks are identical across entities, so a fix made once in the blueprint
reaches all of them, and the load grows with alert *types*, not with the number of countries.

## Rotation

| Role | Who | Hours | Notes |
|---|---|---|---|
| Primary | 1 Platform engineer, weekly rotation (with 5 people, 1 week in 5) | **24/7 for SEV1**, business hours for SEV2/SEV3 | Shared with the existing business; the alerts are tagged by entity |
| Secondary | The previous week's primary | 24/7 for SEV1 escalations | Paged if the primary doesn't acknowledge within 15 min |
| Security on-call | Security team | 24/7 | Escalation for every confirmed security SEV1 |
| Compliance contact | Each entity's compliance officer | Business hours, plus a phone number for major incidents | Owns regulator notification (DORA Art. 19) |
| Product team on-call | Each product team | Their own rotation | Pages only for *their* services (initiative B); joins platform incidents that touch their workloads |

## Severities

| Severity | Meaning | Route | Acknowledge | Act |
|---|---|---|---|---|
| **SEV1** | A control is under attack or broken | PagerDuty (EU service region) → primary | 15 min | Now; follow the runbook, then classify under DORA |
| **SEV2** | Needs action today | Platform channel + ticket | Same business day | Fix by the end of the next business day |
| **SEV3** | Visibility | Channel / weekly digest | Weekly review | Trends, tuning |

## Alert catalog

The source of truth is [`alerts/alert-catalog.yaml`](../alerts/alert-catalog.yaml). Tests check
that every alert has a runbook, that the page budget holds, and that this table lists every alert.

| Alert | Severity | Runbook |
|---|---|---|
| `root-activity` | SEV1 | [root-or-break-glass-used](runbooks/root-or-break-glass-used.md) |
| `break-glass-sign-in` | SEV1 | [root-or-break-glass-used](runbooks/root-or-break-glass-used.md) |
| `guardrail-tampering` | SEV1 | [guardrail-tampering](runbooks/guardrail-tampering.md) |
| `access-model-change-outside-pipeline` | SEV1 | [access-model-change-outside-pipeline](runbooks/access-model-change-outside-pipeline.md) |
| `guardduty-high` | SEV1 | [guardduty-high-finding](runbooks/guardduty-high-finding.md) |
| `audit-log-delivery-gap` | SEV1 | [audit-log-delivery-gap](runbooks/audit-log-delivery-gap.md) |
| `securityhub-critical` | SEV2 | [securityhub-critical-finding](runbooks/securityhub-critical-finding.md) |
| `external-access-found` | SEV2 | [external-access-found](runbooks/external-access-found.md) |
| `backup-or-restore-failed` | SEV2 | [backup-or-restore-failed](runbooks/backup-or-restore-failed.md) |
| `jit-or-group-membership-change` | SEV3 | [jit-elevation](runbooks/jit-elevation.md) |
| `guardduty-medium` | SEV3 | [guardduty-high-finding](runbooks/guardduty-high-finding.md) |

Outside the catalog:

- `platform-alert-delivery-failures` (SEV1): a CloudWatch alarm that pages directly when the alert
  pipeline itself fails. See [runbook](runbooks/alert-delivery-failures.md).
- Nightly drift issues: [drift-detected](runbooks/drift-detected.md).

**Page budget:** at most 8 SEV1 alert types (today: 6). Adding a page means removing one, or
raising the budget in an ADR. A page that's usually ignorable belongs in SEV2.

## What on-call does

1. **Acknowledge** within the target, and open an incident channel or ticket named
   `<entity>-<date>-<alert>`.
2. **Follow the runbook** linked in the alert. The page carries only metadata (ids, ARNs, time), and
   the runbook tells you where to look, using the SecurityAudit or Auditor permission sets and the
   saved Athena queries.
3. **Classify under DORA** (below) as soon as the impact is understood. Don't wait for the fix.
4. **Fix through code** (PR → plan → approval → apply). Use JIT PlatformAdmin only when the
   pipeline can't fix it in time, and break-glass only when Identity Center itself is broken.
5. **Close** with a timeline. A **blameless post-mortem** is due within 5 business days for every
   SEV1 (DORA Art. 13, learning and evolving). The resulting blueprint change goes out through the
   canary.

## DORA classification

Every SEV1, and every SEV2 that touches customer data or critical services, gets this check. It is
written into each runbook's `## DORA` section.

1. **Is it an ICT-related incident?** Did it compromise the availability, authenticity, integrity
   or confidentiality of data, or the services of the entity? (DORA Art. 17–18.)
2. **Which entities are affected?** A blueprint bug or shared-tool outage can affect several
   entities at once. **Each affected entity notifies its own regulator**, so name every entity in
   the incident.
3. **Is it potentially major?** Check the Art. 18 classification criteria:
   - clients and counterparts affected;
   - duration and service downtime;
   - geographic spread;
   - data losses;
   - criticality of the services affected;
   - economic impact.

   The thresholds are defined in the classification RTS. Compliance owns the final call.
4. **If it may be major, hand off to the entity's compliance contact immediately.** Give them the
   timeline so far. Compliance prepares the initial notification, intermediate report and final
   report (Art. 19), within the deadlines of the reporting RTS/ITS, which run from classification
   and from awareness. Platform supplies facts and evidence on request.
5. **Personal data** involved? Also inform the DPO: the GDPR 72-hour breach clock may apply.

Evidence for every incident:

- the alert;
- the query exports from the audit trail;
- the PRs and approvals of the fix;
- the timeline;
- the post-mortem.

All of it is stored with the incident and linked from it. Audit-trail data itself stays in the
WORM archive.

## Keeping it healthy

| Practice | Cadence | Evidence |
|---|---|---|
| Paging drill (synthetic SEV1 per entity) | Monthly, plus on every new entity | PagerDuty incident + ticket |
| Break-glass test | Quarterly | Page + query export ([runbook](runbooks/root-or-break-glass-used.md#planned-use-break-glass-test-every-quarter)) |
| Restore test | Weekly, automated | Backup Audit Manager restore-job report |
| Alert review: pages per entity per week, false positives, MTTA | Monthly, at Platform planning | Dashboard; noisy alerts get tuned or demoted |
| Access review (assignments, unused access, JIT log) | Quarterly | Assignment matrix + Access Analyzer + Athena exports |
