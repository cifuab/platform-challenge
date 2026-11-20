# Backup account: locked central vault, weekly restore tests, evidence reports.
include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

terraform {
  source = find_in_parent_folders("modules/backup")
}

dependency "organization" {
  config_path                             = "../organization"
  mock_outputs                            = include.root.locals.organization_mock_outputs
  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan"]
  mock_outputs_merge_strategy_with_state  = "shallow"
}

inputs = {
  tg_assume_role_arn = "arn:${include.root.locals.partition}:iam::${dependency.organization.outputs.account_ids["backup"]}:role/${include.root.locals.member_role}"

  entity_id                = include.root.locals.id
  partition                = include.root.locals.partition
  organization_id          = dependency.organization.outputs.organization_id
  allowed_regions          = include.root.locals.allowed_regions
  backup_account_id        = dependency.organization.outputs.account_ids["backup"]
  workloads_ou_id          = dependency.organization.outputs.ou_ids["Workloads"]
  central_vault_name       = include.root.locals.names.central_vault
  lock_mode                = include.root.locals.entity.compliance.object_lock_mode
  evidence_retention_years = include.root.locals.entity.compliance.log_retention_years
  central_retention_days = {
    for tier, retention in include.root.locals.entity.compliance.backup : tier => retention.central_days
  }
}
