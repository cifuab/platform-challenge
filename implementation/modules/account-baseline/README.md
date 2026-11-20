# Module: account-baseline

Applied to **every account** of the entity, management included. One Terragrunt unit per account.

| Every account | Workload accounts (`staging`, `prod`) only |
|---|---|
| Account-level S3 Block Public Access (SCP-protected) | GitHub OIDC provider |
| EBS encryption by default in every approved region | `deploy-<repo>` role per product repository, trusted only for `repo:<org>/<repo>:environment:<entity>-<account>`. Gets `PowerUserAccess` + the `platform-workload-boundary` permissions boundary. It may manage only `app-*` roles and policies that keep the same boundary, and it can't create identity providers, users or keys. Who may assume `app-*` roles is decided by the role-trust RCP (same account or AWS services only, no federation). |
| AWS Config recorder + delivery channel in every approved region (global resources in the home region only), delivered to the WORM archive under the account's own prefix | Local backup vault `<entity>-local` (own CMK, the backup account may copy from it) and the `platform-backup` role the org backup policy uses |
| Forwarding rules (`platform-fwd-*`) for every catalog alert this account can raise, to the entity alert bus. Findings that Security Hub aggregates are forwarded from the home region only. The management account (outside SCPs) also forwards global alerts from `us-east-1`, and sign-in alerts from **every default region**, because sign-ins are recorded where they happen. | |

`platform-readonly` (the plan pipeline's role) is not created here. A StackSet in
`modules/organization` creates it, so it exists before this unit's first plan.

**This is the day-1 account contract with product teams.** It is the same in every entity:

- an account per stage;
- a deploy role per repo;
- a GitHub Environment named `<entity>-<stage>`;
- tags `backup-tier` and `data-classification` on data stores.

The minimum *product* contract on top of it (VPC, DNS, TLS, secrets, data-store modules) is listed in
[INITIATIVES.md](../../../INITIATIVES.md). Initiative B (the paved road) builds on it.

Tests (6 runs, against the **real alert catalog**):

- deploy roles bound to the right GitHub Environment, with the OIDC audience set;
- the boundary, its no-escalation rule and its ban on identity providers and long-lived credentials;
- `app-*` scoping;
- workload accounts forward only the alerts they can raise and never create rules outside the
  approved regions, not even for sign-in alerts;
- the security account forwards findings, Security Hub's only from the home region;
- the management account forwards global events from `us-east-1` and sign-ins from every default
  region;
- Config in every region, global resources once;
- EBS encryption;
- the backup vault, role and copy permission;
- input validation.
