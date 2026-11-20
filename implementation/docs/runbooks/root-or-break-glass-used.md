# Runbook: root user or break-glass used

Alerts: `root-activity`, `break-glass-sign-in` · Severity: **SEV1** · Paged: Platform on-call
(PagerDuty), escalation to Security.

## What it means

Someone used the most powerful identities of the entity:

- the root user of an account. Member accounts have no root credentials, so this is either a
  centralized `sts:AssumeRoot` session or the management account's root;
- a break-glass IAM user in the management account.

Legitimate use is rare and planned (quarterly break-glass test, a root-only task). Anything else is
treated as a compromise until proven otherwise.

Sign-ins are recorded in the region where they happen: a regional sign-in endpoint, or a fallback
region for the global one. The management account therefore forwards these alerts from every region
enabled by default, not only from `us-east-1`. The alert's `region` field tells you which one.

## Triage

Acknowledge within 15 minutes.

1. Open the alert: note `entity`, `account`, `time`, `event_id`.
2. Check the change calendar and `#platform-oncall`. Is there an announced break-glass test or root
   task with a ticket? If yes, confirm with the person named in the ticket **by phone**, record it
   in the incident, and close. Otherwise continue.
3. In the entity's log-archive account, run Athena query `30-privileged-sessions` for today. List
   every action taken in that session.

## Respond

- **Unplanned break-glass use:**
  1. Call the owners of both sealed credentials. If neither of them did it, treat it as a credential
     compromise.
  2. Rotate the password and MFA of the user via the second break-glass user or the management root.
  3. Review all actions from step 3 of Triage.
- **Unplanned root activity:**
  1. Check `aws:AssumedRoot` sessions: who in the management account called `sts:AssumeRoot`
     (CloudTrail, management account)?
  2. For management-account root, rotate the root password and MFA through the entity's root
     mailbox owner.
- Revert any change that wasn't made through the pipeline: open a PR or run the drift workflow to
  see the difference.
- Escalate to Security if anything is unexplained after 30 minutes.

## DORA

- Run the classification in [oncall.md](../oncall.md#dora-classification). Unauthorised privileged
  access to an entity's ICT systems is a candidate **major ICT-related incident**: hand off to
  Compliance immediately.
- Keep as evidence: the alert, the Athena results (export to the incident), the call log and the
  ticket.

## Planned use (break-glass test, every quarter)

1. Announce it in `#platform-oncall` with a ticket.
2. Two people retrieve the sealed credentials and sign in with hardware MFA.
3. Run one read-only action, sign out, rotate the password, and seal it again.
4. The SEV1 page **must** fire: acknowledge it, and attach the page and the query export to the
   ticket. A test that doesn't page is itself an incident.
