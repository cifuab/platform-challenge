# Module: account-baseline

Applied to **every account** of the entity, management included. One Terragrunt unit per account.

| Every account | Workload accounts (`staging`, `prod`) only |
|---|---|
| Account-level S3 Block Public Access (SCP-protected) | GitHub OIDC provider |
| EBS encryption by default in every approved region | `deploy-<repo>` role per product repository, trusted only for `repo:<org>/<repo>:environment:<entity>-<account>`. Gets `PowerUserAccess` + the `platform-workload-boundary` permissions boundary, and may manage only `app-*` roles and policies that keep the same boundary. |
| AWS Config recorder + delivery channel in every approved region (global resources in the home region only), delivered to the WORM archive | Local backup vault `<entity>-local` (own CMK, the backup account may copy from it) and the `platform-backup` role the org backup policy uses |
| Forwarding rules (`platform-fwd-*`) for every catalog alert this account can raise, to the entity alert bus. The management account also forwards global alerts from `us-east-1`. | |
| `platform-readonly`: assumed by the pipeline's `platform-plan` role; `ReadOnlyAccess` with an explicit deny on data-plane reads | |

**This is the day-1 contract with product teams.** It is the same in every entity:

- an account per stage;
- a deploy role per repo;
- a GitHub Environment named `<entity>-<stage>`;
- tags `backup-tier` and `data-classification` on data stores.

Initiative B (the paved road) builds on it.

Tests (6 runs, against the **real alert catalog**):

- deploy roles bound to the right GitHub Environment, with the OIDC audience set;
- the boundary and its no-escalation rule;
- `app-*` scoping;
- workload accounts forward only the alerts they can raise and never create rules outside the
  approved regions;
- the security account forwards findings;
- the management account forwards global events from `us-east-1`;
- Config in every region, global resources once;
- EBS encryption;
- the backup vault, role and copy permission;
- the plan role can't read data;
- input validation.
