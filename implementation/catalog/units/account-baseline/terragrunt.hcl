# Per-account baseline. The entity stack generates one copy per blueprint account and passes the
# account name in values.account (management, security, log-archive, backup, staging, prod).
include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

terraform {
  source = find_in_parent_folders("modules/account-baseline")
}

locals {
  account = values.account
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
    bucket_name          = "mock-audit-logs"
    kms_key_arn          = "arn:aws:kms:eu-west-1:000000000003:key/00000000-0000-0000-0000-000000000000"
    config_s3_key_prefix = "config"
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan"]
  mock_outputs_merge_strategy_with_state  = "shallow"
}

dependency "alerting" {
  config_path = "../alerting"
  mock_outputs = {
    bus_arn = "arn:aws:events:eu-west-1:000000000001:event-bus/mock-platform-alerts"
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan"]
  mock_outputs_merge_strategy_with_state  = "shallow"
}

inputs = {
  # The management account runs with the pipeline's own credentials; members are assumed into.
  tg_assume_role_arn = local.account == "management" ? null : "arn:${include.root.locals.partition}:iam::${dependency.organization.outputs.account_ids[local.account]}:role/${include.root.locals.member_role}"

  entity_id                = include.root.locals.id
  partition                = include.root.locals.partition
  account_name             = local.account
  account_id               = local.account == "management" ? include.root.locals.management_account_id : dependency.organization.outputs.account_ids[local.account]
  backup_account_id        = dependency.organization.outputs.account_ids["backup"]
  home_region              = include.root.locals.home_region
  allowed_regions          = include.root.locals.allowed_regions
  management_watch_regions = include.root.locals.catalog.management_watch_regions
  alert_bus_arn            = dependency.alerting.outputs.bus_arn
  alert_catalog            = include.root.locals.alert_catalog
  config_delivery = {
    bucket_name   = dependency.audit_trail.outputs.bucket_name
    s3_key_prefix = dependency.audit_trail.outputs.config_s3_key_prefix
    kms_key_arn   = dependency.audit_trail.outputs.kms_key_arn
  }
  github = {
    org           = include.root.locals.entity.github.org
    product_repos = include.root.locals.entity.github.product_repos
  }
  backup = {
    local_vault_name = include.root.locals.names.local_vault
    role_name        = include.root.locals.names.backup_role
  }
}
