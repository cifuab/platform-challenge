# Management account: Identity Center permission sets, assignments and break-glass.
include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

terraform {
  source = find_in_parent_folders("modules/identity")
}

dependency "organization" {
  config_path                             = "../organization"
  mock_outputs                            = include.root.locals.organization_mock_outputs
  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan"]
  mock_outputs_merge_strategy_with_state  = "shallow"
}

dependency "audit_trail" {
  config_path = "../audit-trail"
  mock_outputs = {
    bucket_name               = "mock-audit-logs"
    query_results_bucket_name = "mock-audit-queries"
    kms_key_arn               = "arn:aws:kms:eu-west-1:000000000003:key/00000000-0000-0000-0000-000000000000"
    athena_workgroup          = "mock-audit"
    glue_database             = "mock_audit"
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan"]
  mock_outputs_merge_strategy_with_state  = "shallow"
}

inputs = {
  partition = include.root.locals.partition
  accounts = merge(
    { for name, account in dependency.organization.outputs.accounts : name => { id = account.id, ou = account.ou } },
    { management = { id = include.root.locals.management_account_id, ou = "Management" } },
  )
  group_names = include.root.locals.group_names
  audit = {
    account_id          = dependency.organization.outputs.account_ids["log-archive"]
    region              = include.root.locals.home_region
    bucket_name         = dependency.audit_trail.outputs.bucket_name
    results_bucket_name = dependency.audit_trail.outputs.query_results_bucket_name
    kms_key_arn         = dependency.audit_trail.outputs.kms_key_arn
    athena_workgroup    = dependency.audit_trail.outputs.athena_workgroup
    glue_database       = dependency.audit_trail.outputs.glue_database
  }
}
