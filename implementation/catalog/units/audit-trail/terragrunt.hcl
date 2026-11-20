# log-archive account (archive, key, Athena) + management account (organization trail).
include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

terraform {
  source = find_in_parent_folders("modules/audit-trail")
}

dependency "organization" {
  config_path                             = "../organization"
  mock_outputs                            = include.root.locals.organization_mock_outputs
  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan"]
  mock_outputs_merge_strategy_with_state  = "shallow"
}

inputs = {
  tg_assume_role_arn = "arn:${include.root.locals.partition}:iam::${dependency.organization.outputs.account_ids["log-archive"]}:role/${include.root.locals.member_role}"

  entity_id              = include.root.locals.id
  partition              = include.root.locals.partition
  organization_id        = dependency.organization.outputs.organization_id
  home_region            = include.root.locals.home_region
  management_account_id  = include.root.locals.management_account_id
  log_archive_account_id = dependency.organization.outputs.account_ids["log-archive"]
  account_ids            = concat(values(dependency.organization.outputs.account_ids), [include.root.locals.management_account_id])
  state_bucket_name      = include.root.locals.state_bucket
  query_regions          = distinct(concat(include.root.locals.allowed_regions, ["us-east-1"]))
  object_lock_mode       = include.root.locals.entity.compliance.object_lock_mode
  retention_years        = include.root.locals.entity.compliance.log_retention_years
}
