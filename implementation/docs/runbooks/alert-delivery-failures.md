# Runbook: alerts could not be delivered

Alarm: `platform-alert-delivery-failures` (CloudWatch alarm on the alert dead-letter queue, security
account) · Severity: **SEV1** · Sent by the alarm to the SEV1 topic, bypassing the rule path. It
reaches PagerDuty and the team mailbox (`alerting.email`).

Known limit: the alarm shares the SNS topic and KMS key with the alerts. A broken topic or key would
silence it too. The SCPs and the PlatformAdmin denies make both hard to break outside the pipeline,
and the end-to-end heartbeat that would catch it is a production-readiness gate (ADR-0007).

## What it means

At least one alert matched a rule on the entity alert bus but couldn't be published to its SNS
topic after an hour of retries. The alert pipeline is degraded: other alerts may be failing too.

## Triage

1. In the security account, open the SQS queue `<entity>-alert-delivery-failures` and read the
   messages. The error attributes show why the delivery failed, for example KMS `AccessDenied` or
   a missing topic.
2. Read the parked alerts themselves. Each one is an alert that nobody saw: handle it as if it had
   just paged.

## Respond

1. Fix the cause through the pipeline. Usually a topic or key policy drifted, or the topic was
   removed: re-apply the entity.
2. Send a test event to prove delivery works again. Put an event on the entity bus matching
   `guardduty-medium` (SEV3), and confirm it arrives in the channel.
3. Purge the queue only after every parked alert has been handled.

## Rotating the PagerDuty integration URL

The subscription endpoint has `ignore_changes`, so plans made without the secret never replace it.
A new URL is therefore a deliberate, reviewed replace, through the pipeline like everything else:

1. Update the `PAGERDUTY_ENDPOINT` secret of `<id>-apply`.
2. In a PR, bump `alerting.pagerduty_rotation` in the entity's `entity.yaml`. The plan shows the SEV1
   subscription being replaced.
3. Merge with the trailer
   `Allow-Destroy: alerting:aws_sns_topic_subscription.pagerduty["SEV1"]`. Without it, the apply's
   guard refuses the replace.
4. Run the paging drill ([new-entity.md](new-entity.md#after)).

## DORA

- A blind spot in detection (Art. 10). Record the window, and check whether any parked alert was
  itself an incident; classify those with [oncall.md](../oncall.md#dora-classification).
