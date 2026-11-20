# ADR-0007: On-call model

- **Status:** Proposed
- **Date:** 2026-11-20

## Context

Five engineers run the existing business too. **On-call load must not grow linearly with the
number of countries.** DORA also requires an incident-management process (Art. 17), classification
(Art. 18) and reporting of major ICT incidents (Art. 19). Those clocks start when we detect an
incident.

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
  3. SNS delivers to PagerDuty, Slack or email.
- **Alerts carry IDs, ARNs, account, region and time, never event payloads.** No customer data
  leaves the entity through paging. The runbook link is in the message.
- **Who gets paged:**
  - Platform for platform and security signals.
  - Product teams own their *service* alerts on their own rotation (initiative B).
  - Security is the escalation for SEV1 security alerts.
  - Compliance is informed as soon as an incident may be major under DORA. The runbook has a
    classification step and a hand-off.

## Why it stays sub-linear

- Entities are identical, so an alert type has one runbook and one fix. The fix lands in the
  blueprint and every entity gets it.
- Only about 10 alert types page. Everything else is a ticket or digest.
- We measure **pages per entity per week** and review it at planning. A rising trend is a product bug
  in the platform.

## Consequences

- One person can be paged for 9 entities at once. That's why the runbooks are identical and
  entity-agnostic, and why alerts are grouped by alert type in PagerDuty.
- PagerDuty and Slack are third-party ICT services. They receive metadata only, and are recorded in
  the register of information.
- The PagerDuty endpoint is a secret. It's injected from a GitHub Environment secret at apply time
  and stored in the encrypted state. It's never committed.
