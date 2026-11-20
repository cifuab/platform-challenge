---
name: new-entity
description: Onboard a new regulated entity (country) with the Entity Factory, from the business checklist and setup ceremony to the entity.yaml PR and the post-apply checks. Use when someone asks to add a country, create an entity, or scaffold entity.yaml.
---

# New regulated entity

The full checklist is [`implementation/docs/runbooks/new-entity.md`](../../../../implementation/docs/runbooks/new-entity.md).
Follow it. Your job as an agent is to make the PR correct and to leave the decisions to the humans
who own them.

## Ask, don't assume

Before scaffolding, get these from a human and write them in the PR description:

| Value | Owner | Why it matters |
|---|---|---|
| Approved regions (home, others, DR) | Compliance | Enforced by SCP for every principal. Must be a subset of `entities/approved-regions.yaml` |
| Log retention years | Compliance | **Object Lock COMPLIANCE can't be shortened later** |
| Backup retention per tier | Compliance + business (RPO/RTO) | Must fit the Vault Lock bounds |
| Management account id | Platform (setup ceremony) | The state bucket and pipeline roles are derived from it |
| Email domain + root mailbox | Entity IT | Root emails are account recovery; plus-addressing must work |
| Supernet | Platform | Must not overlap other entities (checked) |
| Product repositories | Product teams | One deploy role per repo per workload account |

If any of them is unknown, stop and ask. Never invent regions, retention or account ids.

## Scaffold

```bash
python implementation/scripts/entity_factory.py new --id <id> --country <CC> \
  --legal-name "<legal name>" --home-region <region> [--allowed <r1,r2> --dr <r2>] \
  --regulator "<regulator>" --management-account-id <12 digits> \
  --email-domain <domain> --supernet 10.<n>.0.0/14
```

The script validates the whole fleet before writing: schema, approved regions, 64-character
account emails, unique payers, emails and supernets. Then run `/validate`.

## In the PR

- Link the setup-ceremony ticket. The ceremony covers what AWS has no API for: sign-up and root MFA,
  the Identity Center organization instance, and the IdP connection.
- Paste the plan summary per affected entity. CI comments it.
- Ask Compliance to review `entity.yaml`. It is the file's only code owner, so the PR can't merge
  without that approval.

## After apply

Remind the humans of the "After" section of the runbook:

- the break-glass ceremony;
- the paging drill;
- the first restore test;
- evidence pack v0;
- the hand-over to product teams;
- recording lead time and engineer-days in the scoreboard.
