# Module: organization

Runs in the **management account**. It adopts the entity's AWS Organization (ADR-0001). The setup
ceremony's IAM Identity Center organization instance creates the organization, so the module
**imports** it (an `import` block fed by a data source) rather than calling `CreateOrganization`. It
then configures:

- feature set `ALL`, trusted access for the security services and StackSets (the list is
  authoritative: anything enabled outside it would be disabled), and every policy type the
  guardrails use;
- OUs `Security`, `Workloads/NonProd`, `Workloads/Prod` and `Suspended`;
- the blueprint accounts from [`catalog/blueprint.yaml`](../../catalog/blueprint.yaml). Each one is
  created with the `platform-org-admin` role and `prevent_destroy`. Only `platform-apply` and
  break-glass may assume that role (role-trust RCP, `modules/guardrails`);
- **`platform-readonly` in every member account**, through a service-managed StackSet with
  auto-deployment. It exists before any member unit is first planned, so even a new entity's member
  plans are made with the read-only role (wiring review #9). It trusts only `platform-plan`, and
  denies data reads on top of the `readers-no-data` SCP;
- delegated administration of GuardDuty (in every approved region), Security Hub (home region),
  Config and Access Analyzer to the `security` account, and of AWS Backup to the `backup` account;
- centralized root access (no root credentials in member accounts) and cross-account backup.

| Input | Description |
|---|---|
| `entity_id`, `home_region`, `allowed_regions`, `management_account_id` | From `entity.yaml` |
| `accounts` | `name => { ou, email }`, built by Terragrunt from the blueprint and `entity.yaml` |
| `platform_admin_role_name` | Default `platform-org-admin`; must stay in the `platform-*` namespace |

Outputs: `organization_id`, `root_id`, `ou_ids`, `account_ids`, `accounts`, `management_account_id`.

Tests (8 runs; mock provider, plan only because of `prevent_destroy`; the imported organization uses
an `override_resource`, because terraform test can't import through a mock):

- policy types and trusted access, StackSets included;
- account → OU placement and naming;
- delegated admins per region;
- centralized root access;
- the StackSet: service-managed, targets the root, trusts only `platform-plan`, no data reads;
- rejection of missing accounts, unknown OUs, duplicate or over-long emails, and a pipeline role
  outside `platform-*`.

Prerequisite (setup ceremony, [runbook](../../docs/runbooks/new-entity.md)): activate StackSets
trusted access with `aws cloudformation activate-organizations-access`. The provider has no
resource for it.
