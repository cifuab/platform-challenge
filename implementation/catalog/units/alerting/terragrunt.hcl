# Security account: entity alert bus, severity topics and one rule per catalog alert.
# The PagerDuty endpoint is never an input: the apply job exports TF_VAR_pagerduty_endpoint from the
# GitHub Environment secret, so it doesn't appear in Terragrunt output or rendered config. Whether an
# entity pages through PagerDuty is not secret and lives in entity.yaml, so plan, drift and apply agree.
include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

terraform {
  source = find_in_parent_folders("modules/alerting")
}

dependency "organization" {
  config_path                             = "../organization"
  mock_outputs                            = include.root.locals.organization_mock_outputs
  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan"]
  mock_outputs_merge_strategy_with_state  = "shallow"
}

inputs = {
  tg_assume_role_arn = "arn:${include.root.locals.partition}:iam::${dependency.organization.outputs.account_ids["security"]}:role/${include.root.locals.member_role}"

  entity_id                  = include.root.locals.id
  partition                  = include.root.locals.partition
  organization_id            = dependency.organization.outputs.organization_id
  home_region                = include.root.locals.home_region
  security_account_id        = dependency.organization.outputs.account_ids["security"]
  alert_catalog              = include.root.locals.alert_catalog
  pagerduty_enabled          = include.root.locals.entity.alerting.pagerduty
  pagerduty_rotation         = try(include.root.locals.entity.alerting.pagerduty_rotation, 0)
  require_pagerduty_endpoint = include.root.locals.mode == "apply"
  alert_email                = include.root.locals.entity.alerting.email
}
