locals {
  # Trusted access for the services the blueprint uses org-wide.
  service_access_principals = sort([
    "access-analyzer.amazonaws.com",
    "backup.amazonaws.com",
    "cloudtrail.amazonaws.com",
    "config-multiaccountsetup.amazonaws.com",
    "config.amazonaws.com",
    "guardduty.amazonaws.com",
    "iam.amazonaws.com",
    "malware-protection.guardduty.amazonaws.com",
    "securityhub.amazonaws.com",
    "sso.amazonaws.com",
  ])

  policy_types = sort([
    "AISERVICES_OPT_OUT_POLICY",
    "BACKUP_POLICY",
    "DECLARATIVE_POLICY_EC2",
    "RESOURCE_CONTROL_POLICY",
    "SERVICE_CONTROL_POLICY",
    "TAG_POLICY",
  ])

  # Service principal => blueprint account that administers it. GuardDuty and Security Hub use their
  # own admin-account APIs below.
  delegated_admins = {
    "access-analyzer.amazonaws.com"          = "security"
    "config.amazonaws.com"                   = "security"
    "config-multiaccountsetup.amazonaws.com" = "security"
    "backup.amazonaws.com"                   = "backup"
  }

  root_id = aws_organizations_organization.this.roots[0].id

  ou_ids = {
    Security  = aws_organizations_organizational_unit.security.id
    Workloads = aws_organizations_organizational_unit.workloads.id
    NonProd   = aws_organizations_organizational_unit.nonprod.id
    Prod      = aws_organizations_organizational_unit.prod.id
    Suspended = aws_organizations_organizational_unit.suspended.id
  }
}

resource "aws_organizations_organization" "this" {
  feature_set                   = "ALL"
  aws_service_access_principals = local.service_access_principals
  enabled_policy_types          = local.policy_types

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_organizations_organizational_unit" "security" {
  name      = "Security"
  parent_id = local.root_id
}

resource "aws_organizations_organizational_unit" "workloads" {
  name      = "Workloads"
  parent_id = local.root_id
}

resource "aws_organizations_organizational_unit" "nonprod" {
  name      = "NonProd"
  parent_id = aws_organizations_organizational_unit.workloads.id
}

resource "aws_organizations_organizational_unit" "prod" {
  name      = "Prod"
  parent_id = aws_organizations_organizational_unit.workloads.id
}

# Accounts to be closed are moved here first; an SCP denies everything in this OU.
resource "aws_organizations_organizational_unit" "suspended" {
  name      = "Suspended"
  parent_id = local.root_id
}

resource "aws_organizations_account" "this" {
  for_each = var.accounts

  name                       = "${var.entity_id}-${each.key}"
  email                      = each.value.email
  parent_id                  = local.ou_ids[each.value.ou]
  role_name                  = var.platform_admin_role_name
  iam_user_access_to_billing = "DENY"
  close_on_deletion          = false

  lifecycle {
    prevent_destroy = true
    # Organizations can't read these back after creation (provider docs).
    ignore_changes = [role_name, iam_user_access_to_billing]
  }
}

resource "aws_organizations_delegated_administrator" "this" {
  for_each = local.delegated_admins

  account_id        = aws_organizations_account.this[each.value].id
  service_principal = each.key
}

# GuardDuty delegated administration is regional: one per approved region.
resource "aws_guardduty_organization_admin_account" "this" {
  for_each = toset(var.allowed_regions)

  region           = each.key
  admin_account_id = aws_organizations_account.this["security"].id

  depends_on = [aws_organizations_organization.this]
}

# Security Hub central configuration is driven from the home region (modules/security-services).
resource "aws_securityhub_organization_admin_account" "this" {
  region           = var.home_region
  admin_account_id = aws_organizations_account.this["security"].id

  depends_on = [aws_organizations_organization.this]
}

# Centralized root access: no root credentials in member accounts; privileged root tasks use
# short sts:AssumeRoot sessions from the management account (ADR-0004).
resource "aws_iam_organizations_features" "this" {
  enabled_features = ["RootCredentialsManagement", "RootSessions"]

  depends_on = [aws_organizations_organization.this]
}

# Lets the org backup policy copy recovery points into the central vault of the backup account.
resource "aws_backup_global_settings" "this" {
  global_settings = {
    isCrossAccountBackupEnabled = "true"
  }

  depends_on = [aws_organizations_organization.this]
}
