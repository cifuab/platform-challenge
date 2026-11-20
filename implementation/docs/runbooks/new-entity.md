# Runbook: create a new regulated entity

**Goal:** a new country goes from "approved" to "compliant, empty landing zone that product teams can
deploy to" in **≤ 2 weeks elapsed and ≤ 3 engineer-days**. The only manual part is the setup
ceremony (~2 hours), covering the steps AWS offers no API for. Everything else is a PR.

## Before (with the business)

- [ ] Compliance has approved the regions, log retention and backup retention for the entity
      (`approved-regions.yaml`, `entity.yaml`). **Object Lock COMPLIANCE retention can't be
      shortened later.**
- [ ] Finance has confirmed the entity is the payer (its own invoice).
- [ ] The entity owns a mailbox for account root emails (plus-addressing enabled) and a security
      contact.
- [ ] IT has created the IdP application for the entity's Identity Center, and the five groups
      `aws-<id>-{readonly,developers,platform-admins-jit,security,auditors}`.
- [ ] The register of information lists the intra-group ICT services used: Platform team, GitHub,
      IdP, PagerDuty.

## Setup ceremony (~2 hours, two people, recorded in the ticket)

1. **Sign up the management account** with the entity's root mailbox:
   - enable hardware MFA on root;
   - seal the root credentials (split knowledge);
   - note the account id.
2. **Enable IAM Identity Center** (organization instance) in the entity's home region. Console only:
   `CreateInstance` is rejected in a management account.
3. **Connect the IdP:**
   - SAML metadata exchange;
   - enable SCIM and paste the token into the IdP;
   - sync the five groups.
4. **Bootstrap** with temporary admin credentials of the management account:
   `implementation/bootstrap` (see its README). Migrate its state into the new bucket.
5. In GitHub, create the Environment `<id>-apply`:
   - required reviewers: 2 Platform engineers, plus Security for the first apply;
   - deployment branch: `main` only;
   - secret `PAGERDUTY_ENDPOINT` and variable `PAGERDUTY_ENABLED=true`.
6. Also in GitHub, create the Environments `<id>-staging` and `<id>-prod` for product deploy roles.
   `<id>-prod` gets required reviewers from the product team.
7. Request the Organizations account quota increase if needed.
8. Remove the temporary admin credentials. From now on, only the pipeline and break-glass act.

## The PR

```bash
python implementation/scripts/entity_factory.py new --id pt --country PT \
  --legal-name "Example Payments Portugal, S.A." --home-region eu-south-2 \
  --regulator "Banco de Portugal" --management-account-id <id from step 1> \
  --email-domain pt.example.com --supernet 10.24.0.0/14
```

- CI validates the entity (schema, approved regions, unique emails and supernet), generates the
  stack and plans it.
- Compliance reviews `entity.yaml` (CODEOWNERS).
- After merge, the `apply` workflow (approved in `<id>-apply`) creates, in dependency order:
  1. the organization and accounts;
  2. guardrails, the audit trail, security services, alerting and backup;
  3. identity;
  4. the six account baselines.
- **First run:** member-account plans need `platform-readonly`, which the baseline creates. Plans of
  member units show mock values until the first apply.

## After

- [ ] **Break-glass ceremony:**
  1. Set the passwords and hardware MFA of `break-glass-1` and `break-glass-2`, and seal them.
  2. Run the quarterly test once (it must page SEV1).
- [ ] **Paging drill:** trigger a test SEV1 (for example `aws events put-events` on the alert bus
      with a GuardDuty-shaped test event) and check that PagerDuty pages the Platform rotation.
- [ ] **Restore test:** wait for the first weekly restore test, or start it on demand. Attach the
      report.
- [ ] **Evidence pack v0:** run the `00-create-cloudtrail-table` query, then run the evidence queries
      once. Send Compliance the links (see [controls-matrix.md](../controls-matrix.md)).
- [ ] **Hand over to product teams:**
  - account ids;
  - deploy role ARNs (output of `baseline-staging` / `baseline-prod`);
  - GitHub Environments;
  - tagging contract (`backup-tier`, `data-classification`).
- [ ] **Measure:** lead time, engineer-days and manual steps go into the scoreboard
      (INITIATIVES.md §0), plus a retro note for the blueprint.
