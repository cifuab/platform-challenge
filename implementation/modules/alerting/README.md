# Module: alerting

Runs in the **security account**. It turns [`alerts/alert-catalog.yaml`](../../alerts/alert-catalog.yaml)
into the entity's alert pipeline (ADR-0007):

```text
any account, any approved region                security account (home region)
default bus --forwarding rule (account-baseline)--> <entity>-platform-alerts bus
                                                     |  rule platform-<alert-id>
                                                     v
                                           SNS <entity>-sev1 | sev2 | sev3 (KMS)
                                                     |
                         PagerDuty (SEV1, EU) + team mailbox (every severity)
```

- **The bus policy** accepts `PutEvents` only from this organization.
- **One rule per catalog alert**, routed to the topic of its severity. Rule names are `platform-*`,
  which the SCPs protect.
- **Messages are built from event metadata only**: alert id, severity, entity, summary, runbook
  URL, account, region, time, event id, source, detail-type, resource ARNs. The event `detail` never
  leaves the entity, so no customer data goes out through paging.
- **Failed deliveries** retry for an hour and then land in an encrypted dead-letter queue. A
  CloudWatch alarm on that queue publishes to SEV1, which reaches both PagerDuty and the mailbox.
  It shares the SNS topic and key with the alerts themselves; the end-to-end heartbeat that covers
  that is a production-readiness gate (ADR-0007).
- **Paging is part of the entity contract** (`entity.yaml` → `alerting`), so plan, drift and apply
  read the same flag:
  - `pagerduty: true` subscribes SEV1 to PagerDuty. The integration URL is a GitHub Environment
    secret, available to the apply job only.
  - Plans and drift checks run without it: the endpoint has `ignore_changes`, so they never plan to
    replace or destroy the subscription. Applies (`require_pagerduty_endpoint`) refuse to create it
    with the plan-time placeholder.
  - SEV1 paging can't disappear silently. Removing or replacing the subscription needs an
    `Allow-Destroy` trailer on the merge commit (the apply job's [`plan_guard.py`](../../scripts/plan_guard.py)),
    and the schema requires `pagerduty: true` for production entities.
  - `email` is a team mailbox subscribed to **every** severity: the only route for SEV2/SEV3, and a
    second path for SEV1. Email subscriptions must be confirmed once, during the entity's paging
    drill.
  - Rotating the PagerDuty URL is a reviewed PR: bump `alerting.pagerduty_rotation`, which replaces
    the subscription through `replace_triggered_by` ([runbook](../../docs/runbooks/alert-delivery-failures.md)).

Terragrunt passes each `event_pattern` JSON-encoded. Patterns have different shapes, so they can't
share one HCL object type.

Tests (7 runs, against the **real catalog**):

- one rule per alert, routed by severity;
- dead-letter queue on every target;
- no `detail` in messages;
- runbook links;
- a JSON-valid template;
- org-only bus policy;
- encrypted topics;
- every severity topic has a subscriber;
- PagerDuty on SEV1 only;
- plans without the secret keep the SEV1 subscription;
- applies refuse the placeholder;
- rejection of unknown severities.
