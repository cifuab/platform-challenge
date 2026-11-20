# Management account: SCPs, RCP, declarative EC2, AI opt-out, tag and backup policies.
include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

terraform {
  source = find_in_parent_folders("modules/guardrails")
}

dependency "organization" {
  config_path                             = "../organization"
  mock_outputs                            = include.root.locals.organization_mock_outputs
  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan"]
  mock_outputs_merge_strategy_with_state  = "shallow"
}

inputs = {
  entity_id             = include.root.locals.id
  partition             = include.root.locals.partition
  organization_id       = dependency.organization.outputs.organization_id
  management_account_id = include.root.locals.management_account_id
  root_id               = dependency.organization.outputs.root_id
  ou_ids                = dependency.organization.outputs.ou_ids
  home_region           = include.root.locals.home_region
  allowed_regions       = include.root.locals.allowed_regions
  backup = {
    backup_account_id  = dependency.organization.outputs.account_ids["backup"]
    local_vault_name   = include.root.locals.names.local_vault
    central_vault_name = include.root.locals.names.central_vault
    role_name          = include.root.locals.names.backup_role
    critical           = include.root.locals.entity.compliance.backup.critical
    standard           = include.root.locals.entity.compliance.backup.standard
  }
}
