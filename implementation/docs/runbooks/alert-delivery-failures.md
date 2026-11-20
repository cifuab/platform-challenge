# Runbook: alerts could not be delivered

Alarm: `platform-alert-delivery-failures` (CloudWatch alarm on the alert dead-letter queue, security
account) · Severity: **SEV1** · Paged directly by the alarm, bypassing the rule path.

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

## DORA

- A blind spot in detection (Art. 10). Record the window, and check whether any parked alert was
  itself an incident; classify those with [oncall.md](../oncall.md#dora-classification).
