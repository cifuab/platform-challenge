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
                              PagerDuty (SEV1, EU)  /  team mailboxes / chat (SEV2, SEV3)
```

- **The bus policy** accepts `PutEvents` only from this organization.
- **One rule per catalog alert**, routed to the topic of its severity. Rule names are `platform-*`,
  which the SCPs protect.
- **Messages are built from event metadata only**: alert id, severity, entity, summary, runbook
  URL, account, region, time, event id, source, detail-type, resource ARNs. The event `detail` never
  leaves the entity, so no customer data goes out through paging.
- **Failed deliveries** retry for an hour and then land in an encrypted dead-letter queue. A
  CloudWatch alarm on that queue pages SEV1 directly, so a broken alert path doesn't fail silently.
- **PagerDuty** (`pagerduty_enabled` + the sensitive `pagerduty_endpoint`) is subscribed only to
  SEV1. The endpoint comes from a GitHub Environment secret at apply time; `for_each` depends only on
  the non-sensitive flag.

Terragrunt passes each `event_pattern` JSON-encoded. Patterns have different shapes, so they can't
share one HCL object type.

Tests (5 runs, against the **real catalog**):

- one rule per alert, routed by severity;
- dead-letter queue on every target;
- no `detail` in messages;
- runbook links;
- a JSON-valid template;
- org-only bus policy;
- encrypted topics;
- PagerDuty on SEV1 only;
- rejection of unknown severities.
