# On-call: who gets paged, and what they do

The model is decided in [ADR-0007](adr/0007-on-call-model.md). **One Platform rotation covers every
entity.** The alerts and runbooks are identical across entities, so a fix made once in the blueprint
reaches all of them, and the work of *owning* alerts grows with alert types, not with countries.
Pages still grow with the number of entities, which is why the budget below is for the whole fleet.

## Rotation

| Role | Who | Hours | Notes |
|---|---|---|---|
| Primary | 1 Platform engineer, weekly rotation (with 5 people, 1 week in 5) | **24/7 for SEV1**, business hours for SEV2/SEV3 | Shared with the existing business; the alerts are tagged by entity |
| Secondary | The previous week's primary | 24/7 for SEV1 escalations | Paged if the primary doesn't acknowledge within 15 min |
| Security on-call | Security team | 24/7 | Escalation for every confirmed security SEV1 |
| Compliance contact | Each entity's compliance officer, **plus a named deputy** | 24/7 reachable for potentially major incidents (phone tree), business hours otherwise | Owns classification and regulator notification (DORA Art. 18–19). Reporting deadlines don't stop at weekends. |
| Product team on-call | Each product team | Their own rotation | Pages only for *their* services (initiative B); joins platform incidents that touch their workloads |

## Severities

| Severity | Meaning | Route | Acknowledge | Act |
|---|---|---|---|---|
| **SEV1** | A control is under attack or broken | PagerDuty (EU service region) → primary, plus the team mailbox | 15 min | Now; follow the runbook, then classify under DORA |
| **SEV2** | Needs action today | Team mailbox (`entity.yaml` → `alerting.email`), which feeds the Platform channel and the ticket queue | Same business day | Fix by the end of the next business day |
| **SEV3** | Visibility | Team mailbox / weekly digest | Weekly review | Trends, tuning |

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
  pipeline itself fails. See [runbook](runbooks/alert-delivery-failures.md). It can't detect a
  pipeline that silently stops producing events; the end-to-end heartbeat that can is a
  production-readiness gate.
- Nightly drift issues: [drift-detected](runbooks/drift-detected.md).

**Page budget:** at most 8 SEV1 alert types (today: 6 of 11 alert types). Adding a page means
removing one, or raising the budget in an ADR. A page that's usually ignorable belongs in SEV2.

**Fleet budget:** total pages per week across all entities, reviewed monthly, with a target of flat
or falling as entities are added. The same alert type firing in several entities within 30 minutes
is one incident (paging-tool grouping), because a blueprint bug hits every entity at once.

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
   entities at once. **Each affected entity classifies against its own criteria and, if major,
   notifies its own regulator**, so name every entity in the incident. One shared root cause can be
   major for one entity and not for another.
3. **Is it potentially major?** Check the Art. 18 classification criteria:
   - clients and counterparts affected;
   - duration and service downtime;
   - geographic spread;
   - data losses;
   - criticality of the services affected;
   - economic impact.

   The thresholds are defined in the classification RTS. Compliance owns the final call.
4. **If it may be major, hand off to the entity's compliance contact (or deputy) immediately.** Give
   them the timeline so far. Compliance prepares the initial notification, intermediate report and
   final report (Art. 19). Platform supplies facts and evidence on request. The timetable as I
   understand the reporting RTS (Delegated Regulation (EU) 2025/301), **to be confirmed with
   Compliance**, because the primary text couldn't be fetched while writing this:

   | Report | Deadline |
   |---|---|
   | Initial notification | within 4 h of classifying the incident as major, and no later than 24 h after becoming aware of it |
   | Intermediate report | within 72 h of the initial notification |
   | Final report | within 1 month of the latest intermediate report |

   On-call records the *awareness* time in the incident from the first page: that's when the 24-hour
   clock starts.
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
| Alert review: total pages per week across the fleet and per entity, false positives, MTTA | Monthly, at Platform planning | Dashboard; noisy alerts get tuned or demoted |
| Incident-reporting tabletop with Compliance (a multi-entity incident, out of hours) | Before each go-live, then yearly | Tabletop record, timetable confirmed |
| Access review (assignments, unused access, JIT log) | Quarterly | Assignment matrix + Access Analyzer + Athena exports |
