# The entity blueprint: every regulated entity gets exactly these units (ADR-0008 versions them).
# Each unit finds its entity.yaml by walking up the generated tree, so nothing here is per-entity.

unit "organization" {
  source = find_in_parent_folders("catalog/units/organization")
  path   = "organization"
}

unit "guardrails" {
  source = find_in_parent_folders("catalog/units/guardrails")
  path   = "guardrails"
}

unit "audit-trail" {
  source = find_in_parent_folders("catalog/units/audit-trail")
  path   = "audit-trail"
}

unit "identity" {
  source = find_in_parent_folders("catalog/units/identity")
  path   = "identity"
}

unit "security-services" {
  source = find_in_parent_folders("catalog/units/security-services")
  path   = "security-services"
}

unit "alerting" {
  source = find_in_parent_folders("catalog/units/alerting")
  path   = "alerting"
}

unit "backup" {
  source = find_in_parent_folders("catalog/units/backup")
  path   = "backup"
}

unit "baseline-management" {
  source = find_in_parent_folders("catalog/units/account-baseline")
  path   = "baseline-management"
  values = { account = "management" }
}

unit "baseline-security" {
  source = find_in_parent_folders("catalog/units/account-baseline")
  path   = "baseline-security"
  values = { account = "security" }
}

unit "baseline-log-archive" {
  source = find_in_parent_folders("catalog/units/account-baseline")
  path   = "baseline-log-archive"
  values = { account = "log-archive" }
}

unit "baseline-backup" {
  source = find_in_parent_folders("catalog/units/account-baseline")
  path   = "baseline-backup"
  values = { account = "backup" }
}

unit "baseline-staging" {
  source = find_in_parent_folders("catalog/units/account-baseline")
  path   = "baseline-staging"
  values = { account = "staging" }
}

unit "baseline-prod" {
  source = find_in_parent_folders("catalog/units/account-baseline")
  path   = "baseline-prod"
  values = { account = "prod" }
}
