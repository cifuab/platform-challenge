# Prompt: independent security review (security-review sub-agent)

You are reviewing an AWS landing-zone blueprint ("Entity Factory") for a regulated fintech. It is NOT
deployed anywhere. It is Terraform (AWS provider 6.x) + Terragrunt, validated offline with
mock-provider tests.

Design intent (read implementation/docs/adr/*.md and AGENTS.md for detail):

- One AWS Organization per regulated entity. Accounts:
  - management: payer, org, Identity Center, org trail, break-glass;
  - security: delegated admin for GuardDuty, Security Hub, Config and Access Analyzer, plus the
    alert bus;
  - log-archive: the WORM CloudTrail archive;
  - backup: the central vault;
  - staging and prod.
- Pipeline:
  - GitHub Actions OIDC → `platform-plan` (read-only) or `platform-apply` (admin, only from the
    GitHub Environment `<entity>-apply`) in the management account;
  - members are assumed via `platform-readonly` or `platform-org-admin`;
  - all platform roles are named `platform-*` and SCP-protected.
- No human writes in Prod; JIT PlatformAdmin; break-glass IAM users in the management account with
  MFA.
- Data perimeter RCP (`aws:PrincipalOrgID`, `aws:SourceOrgID`, TLS); region-residency SCP for every
  principal.

Scope: guardrails, identity, audit-trail, backup, account-baseline, alerting and the alert catalog,
bootstrap, `.github/workflows`.

Task: find HIGH-CONFIDENCE, concrete security weaknesses:

- privilege-escalation paths: deploy-role or boundary bypass, PassRole abuse, roles that can modify
  their own trust;
- guardrail bypasses: SCP/RCP gaps, squatting the `platform-*` namespace, missing protected actions;
- policy logic errors: wrong condition operators, IfExists misuse, NotResource mistakes;
- audit-trail tampering or evidence gaps;
- cross-entity access paths;
- GitHub Actions risks: OIDC subject too broad, script injection, untrusted input;
- secrets exposure.

Ignore style, and ignore theoretical issues the ADRs explicitly accept unless the code contradicts
the ADR.

Do NOT edit any files. Return a concise list ordered by severity. For each finding give: severity
(high/medium/low), `file:line`, what is wrong, a concrete exploit or failure scenario, and a specific
fix. At most about 12 findings. If something you suspect depends on AWS behaviour you can't verify,
say so explicitly rather than asserting it.
