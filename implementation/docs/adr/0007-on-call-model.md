# ADR-0007: On-call model

- **Status:** Proposed
- **Date:** 2026-11-20

## Context

Five engineers run the existing business too. **The work of owning on-call must not grow linearly
with the number of countries**, and the fleet's total pages must stay within a budget. DORA also
requires an incident-management process (Art. 17), classification (Art. 18) and reporting of major
ICT incidents (Art. 19). Those clocks start when we detect an incident.

## Decision

- **One Platform rotation covers all entities.** It is not one rotation per country, and the
  existing business's rotation is extended rather than duplicated.
- **The catalog is code.** [`alerts/alert-catalog.yaml`](../../alerts/alert-catalog.yaml) defines
  every alert:
  - id;
  - severity;
  - EventBridge pattern;
  - which accounts forward it;
  - its runbook.

  Tests fail if an alert has no runbook. All entities get the same catalog.
- **Severities:**

  | Severity | Meaning | Route | Response |
  |---|---|---|---|
  | SEV1 | A control is under attack or broken: root or break-glass use, guardrail tampering, high GuardDuty finding, audit-log gap | PagerDuty (EU service region), 24/7 page | Acknowledge in 15 min, follow the runbook, classify under DORA |
  | SEV2 | Needs action today: backup or restore failure, critical Security Hub finding, external access found | Slack channel + ticket | Same business day |
  | SEV3 | Visibility: JIT sessions in prod, medium findings | Slack digest / weekly review | Reviewed weekly |

- **Pipeline:**
  1. In each account, rules on the default EventBridge bus match catalog patterns and forward to the
     **entity alert bus** in the security account.
  2. Rules on that bus route by severity to KMS-encrypted SNS topics.
  3. SNS delivers SEV1 to PagerDuty, and every severity to the team mailbox (`entity.yaml` →
     `alerting`). The mailbox is the only route for SEV2/SEV3 and a second path for SEV1. A chat
     integration can replace or add to it.
- **Alerts carry IDs, ARNs, account, region and time, never event payloads.** No customer data
  leaves the entity through paging. The runbook link is in the message.
- **Who gets paged:**
  - Platform for platform and security signals.
  - Product teams own their *service* alerts on their own rotation (initiative B).
  - Security is the escalation for SEV1 security alerts.
  - Compliance is informed as soon as an incident may be major under DORA. The runbook has a
    classification step and a hand-off.

## What stays sub-linear, and what doesn't

- **The work to own alerts stays flat.** Entities are identical, so an alert type has one pattern,
  one runbook and one fix. The fix lands in the blueprint and every entity gets it. The catalog has
  11 alert types; 6 page (budget: 8). Everything else is a ticket or digest.
- **Pages don't.** Every entity can raise the same alert, so pages grow with the number of
  entities. So:
  - the budget that matters is **total pages per week across the fleet**, reviewed at planning, with
    a target of flat or falling as entities are added;
  - the paging tool groups the same alert type firing in several entities within 30 minutes into
    one incident, because a blueprint bug hits all entities at once;
  - every blueprint change reaches the canary first, so the canary absorbs blueprint-caused pages.

  A rising fleet trend is a product bug in the platform.
- **Silence isn't health.** The dead-letter alarm catches deliveries that fail, but not a path that
  stops producing events. It shares the SNS topic and KMS key with the alerts, so a broken topic or
  key would also silence it.

  An **end-to-end heartbeat** is a production-readiness gate: a scheduled synthetic event enters the
  pipeline every 5 minutes in every entity and reaches the paging tool's heartbeat check, which pages
  through a separate path when it stops.

## Consequences

- One person can be paged for 9 entities at once. That's why the runbooks are identical and
  entity-agnostic, and why alerts are grouped by alert type in PagerDuty.
- **Regulatory reporting doesn't wait for business hours.** Compliance names a deputy and an
  out-of-hours phone path per entity. The DORA reporting timetable runs from classification and from
  awareness, and it is written into on-call (the timetable is to be confirmed with Compliance,
  [oncall.md](../oncall.md#dora-classification)). Each affected entity classifies against **its own**
  criteria and reports to its own authority, even when one blueprint bug hits several.
- PagerDuty and the mailbox provider are third-party ICT services. They receive metadata only, and
  are recorded in the register of information.
- The PagerDuty endpoint is a secret. It's injected from a GitHub Environment secret at apply time
  and kept in the encrypted state, never committed. The plan role can read state, so treat the
  endpoint as a routing key that can be rotated (alerting README), not as an AWS credential.
