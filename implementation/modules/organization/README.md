# Module: organization

Runs in the **management account**. Creates the entity's AWS Organization (ADR-0001) with:

- feature set `ALL`, trusted access for the security services, and every policy type the guardrails use;
- OUs `Security`, `Workloads/NonProd`, `Workloads/Prod` and `Suspended`;
- the blueprint accounts from [`catalog/blueprint.yaml`](../../catalog/blueprint.yaml). Each one is
  created with the SCP-protected `platform-org-admin` role and `prevent_destroy`;
- delegated administration of GuardDuty (in every approved region), Security Hub (home region),
  Config and Access Analyzer to the `security` account, and of AWS Backup to the `backup` account;
- centralized root access (no root credentials in member accounts) and cross-account backup.

| Input | Description |
|---|---|
| `entity_id`, `home_region`, `allowed_regions` | From `entity.yaml` |
| `accounts` | `name => { ou, email }`, built by Terragrunt from the blueprint and `entity.yaml` |
| `platform_admin_role_name` | Default `platform-org-admin`; must stay in the `platform-*` namespace |

Outputs: `organization_id`, `root_id`, `ou_ids`, `account_ids`, `accounts`, `management_account_id`.

Tests (`terraform test`, mock provider, plan only because of `prevent_destroy`):

- policy types and trusted access;
- account → OU placement and naming;
- delegated admins per region;
- centralized root access;
- rejection of missing accounts, unknown OUs, duplicate or over-long emails, and a pipeline role
  outside `platform-*`.
