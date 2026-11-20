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
4. **Activate trusted access for CloudFormation StackSets** (it creates `platform-readonly` in every
   account): `aws cloudformation activate-organizations-access`. The provider has no resource for
   it; `modules/organization` keeps it enabled afterwards.
5. **Bootstrap** with temporary admin credentials of the management account:
   `implementation/bootstrap` (see its README). Migrate its state into the new bucket.
6. In GitHub, create the Environment `<id>-apply`:
   - required reviewers: 2 Platform engineers, plus Security for the first apply;
   - deployment branch: `main` only;
   - secret `PAGERDUTY_ENDPOINT`. Whether the entity pages is not secret: `alerting.pagerduty` in
     `entity.yaml`.
7. Also in GitHub, create the Environments `<id>-staging` and `<id>-prod` for product deploy roles.
   `<id>-prod` gets required reviewers from the product team.
8. Request the Organizations account quota increase if needed.
9. **Close the evidence gap before day 0:** export the management account's CloudTrail event history
   for the ceremony window (`aws cloudtrail lookup-events`, 90 days are kept). Attach it, with the
   signed checklist, to the ticket. After the first apply, copy both into the archive's
   `ceremony/` prefix. The ceremony happens before the org trail exists.
10. Remove the temporary admin credentials. From now on, only the pipeline and break-glass act.

## The PR

```bash
python implementation/scripts/entity_factory.py new --id pt --country PT \
  --legal-name "Example Payments Portugal, S.A." --home-region eu-south-2 \
  --regulator "Banco de Portugal" --management-account-id <id from step 1> \
  --email-domain pt.example.com --supernet 10.24.0.0/14
```

- CI validates the entity (schema, approved regions, unique emails and supernet), generates the
  stack and plans it.
- Compliance reviews `entity.yaml`: it is the only code owner of entity files, so its approval is
  required.
- **Two applies, each from a reviewed plan** (`scripts/run_entity.sh`):
  1. **First merge, organization only.** Nothing else can be planned yet: the member accounts don't
     exist. The PR plan and the apply cover only the `organization` unit, which creates the OUs and
     accounts. It also creates the StackSet that puts `platform-readonly` into every account.
  2. **Second run, everything.** Re-run the plan (an empty commit or `workflow_dispatch`). Every
     unit now plans with real account ids through `platform-readonly`. Review it, then apply in
     dependency order:
     - guardrails, the audit trail, security services, alerting and backup;
     - identity;
     - the six account baselines.

     This is the first apply that creates COMPLIANCE-mode locks, so this plan is the one Security
     and Compliance review.
- Every apply refuses destroys that no `Allow-Destroy:` trailer approved
  ([`plan_guard.py`](../../scripts/plan_guard.py)). A new entity has none.

## After

- [ ] **Break-glass ceremony:**
  1. Set the passwords and hardware MFA of `break-glass-1` and `break-glass-2`, and seal them.
  2. Run the quarterly test once (it must page SEV1).
- [ ] **Paging drill:**
  1. Confirm the `alerting.email` subscription links (one per severity).
  2. Trigger a test SEV1 (for example `aws events put-events` on the alert bus with a
     GuardDuty-shaped test event).
  3. Check that PagerDuty pages the Platform rotation *and* the mailbox receives it.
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
