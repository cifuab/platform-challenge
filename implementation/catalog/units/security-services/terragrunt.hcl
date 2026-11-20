# Security account (delegated admin): GuardDuty, Security Hub, Config aggregator, Access Analyzer.
include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

terraform {
  source = find_in_parent_folders("modules/security-services")
}

dependency "organization" {
  config_path                             = "../organization"
  mock_outputs                            = include.root.locals.organization_mock_outputs
  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan"]
  mock_outputs_merge_strategy_with_state  = "shallow"
}

inputs = {
  tg_assume_role_arn = "arn:${include.root.locals.partition}:iam::${dependency.organization.outputs.account_ids["security"]}:role/${include.root.locals.member_role}"

  entity_id            = include.root.locals.id
  partition            = include.root.locals.partition
  allowed_regions      = include.root.locals.allowed_regions
  home_region          = include.root.locals.home_region
  organization_root_id = dependency.organization.outputs.root_id
}
