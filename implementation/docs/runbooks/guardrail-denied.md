# Runbook: my request was denied by a guardrail

For product engineers. Not an alert.

## What happened

Your call was blocked by an organization guardrail. The error says `explicit deny in a service
control policy`, `resource control policy`, or shows the EC2 declarative-policy message that links
here. Guardrails are the same in every entity and exist for regulatory reasons, so they can't be
switched off for one team. They can be **changed**, though, when there's a better way to meet the
same control.

## Triage

Common causes:

| You tried to… | Why it's blocked | What to do instead |
|---|---|---|
| Use a region outside the entity's approved list | Data residency (ADR-0005) | Use the home region. If the product really needs another region, ask Compliance (it's an `entity.yaml` change). |
| Create an IAM user or access key | No long-lived credentials (ADR-0004) | Use your deploy role (GitHub OIDC) or an `app-*` role for workloads |
| Write in Prod with the Developer permission set | No human writes in Prod (ADR-0004) | Ship the change through your pipeline; for incidents, ask Platform on-call for JIT |
| Delete a database, table, bucket or key in Prod | Customer-data destruction is reserved to the platform pipeline | Open a ticket with Platform; it goes through a reviewed PR |
| Launch EC2 with IMDSv1, or share an AMI/snapshot publicly | EC2 declarative policy | Use IMDSv2 (`http_tokens = required`); share with accounts of the same entity only |
| Access a resource from outside the entity | RCP data perimeter | Cross-entity access needs an ADR and an explicit exception |

## Respond

If the guardrail is blocking something legitimate, open a "friction report" issue with:

- what you tried;
- the error, with the request id;
- why you need it.

Platform answers within 2 business days, either with a paved-road way to do it or with a proposal to
change the guardrail (an ADR reviewed by Security and Compliance). Every friction report is input to
the platform's roadmap.

## DORA

Not an incident. Denied calls are logged, and the weekly `50-denied-by-guardrails` review uses them
to find paved-road gaps.
