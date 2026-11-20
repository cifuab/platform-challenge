locals {
  # Trusted access for the services the blueprint uses org-wide. The list is authoritative: anything
  # enabled outside it (for example during the setup ceremony) would be disabled on the next apply.
  service_access_principals = sort([
    "access-analyzer.amazonaws.com",
    "backup.amazonaws.com",
    "cloudtrail.amazonaws.com",
    "config-multiaccountsetup.amazonaws.com",
    "config.amazonaws.com",
    "guardduty.amazonaws.com",
    "iam.amazonaws.com",
    "malware-protection.guardduty.amazonaws.com",
    "member.org.stacksets.cloudformation.amazonaws.com",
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

  # platform-readonly must exist before the first plan of any member unit, so it can't be created by
  # those units (modules/account-baseline). A service-managed StackSet creates it in every account
  # of the organization, including accounts added later. "Read-only" never means customer data: the
  # readers-no-data SCP (modules/guardrails) denies data reads on top of this inline deny.
  readonly_role_template = {
    AWSTemplateFormatVersion = "2010-09-09"
    Description              = "platform-readonly: plans and drift checks of the ${var.entity_id} platform pipeline (no customer data)"
    Resources = {
      PlatformReadonly = {
        Type = "AWS::IAM::Role"
        Properties = {
          RoleName           = "platform-readonly"
          MaxSessionDuration = 3600
          AssumeRolePolicyDocument = {
            Version = "2012-10-17"
            Statement = [{
              Effect    = "Allow"
              Principal = { AWS = "arn:${var.partition}:iam::${var.management_account_id}:role/platform-plan" }
              Action    = "sts:AssumeRole"
            }]
          }
          ManagedPolicyArns = ["arn:${var.partition}:iam::aws:policy/ReadOnlyAccess"]
          Policies = [{
            PolicyName = "no-customer-data"
            PolicyDocument = {
              Version = "2012-10-17"
              Statement = [{
                Sid    = "PlanningIsNotDataAccess"
                Effect = "Deny"
                Action = [
                  "dynamodb:BatchGetItem", "dynamodb:GetItem", "dynamodb:GetRecords", "dynamodb:PartiQLSelect",
                  "dynamodb:Query", "dynamodb:Scan", "kinesis:GetRecords", "kms:Decrypt", "logs:FilterLogEvents",
                  "logs:GetLogEvents", "logs:StartQuery", "rds-data:ExecuteStatement", "s3:GetObject",
                  "s3:GetObjectVersion", "secretsmanager:GetSecretValue", "sqs:ReceiveMessage", "ssm:GetParameter",
                  "ssm:GetParameters", "ssm:GetParametersByPath",
                ]
                Resource = "*"
              }]
            }
          }]
        }
      }
    }
  }
}

# The setup ceremony enables the IAM Identity Center organization instance, which creates the
# organization (runbooks/new-entity.md). The blueprint adopts that organization instead of trying to
# create a second one.
data "aws_organizations_organization" "existing" {}

import {
  to = aws_organizations_organization.this
  id = data.aws_organizations_organization.existing.id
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

# ---------------------------------------------------------------------------------------------------
# platform-readonly in every member account, before any member unit is planned (first-apply order)
# ---------------------------------------------------------------------------------------------------
resource "aws_cloudformation_stack_set" "platform_readonly" {
  name             = "platform-readonly"
  description      = "Read-only role for the platform pipeline's plans in every member account"
  permission_model = "SERVICE_MANAGED"
  call_as          = "SELF"
  capabilities     = ["CAPABILITY_NAMED_IAM"]
  template_body    = jsonencode(local.readonly_role_template)

  auto_deployment {
    enabled                          = true
    retain_stacks_on_account_removal = false
  }

  operation_preferences {
    failure_tolerance_count = 0
    max_concurrent_count    = 10
  }

  lifecycle {
    # Set by AWS for service-managed StackSets.
    ignore_changes = [administration_role_arn]
  }

  depends_on = [aws_organizations_organization.this]
}

resource "aws_cloudformation_stack_set_instance" "platform_readonly" {
  stack_set_name            = aws_cloudformation_stack_set.platform_readonly.name
  call_as                   = "SELF"
  stack_set_instance_region = var.home_region

  # IAM is global: one stack per account, deployed from the home region to every OU under the root.
  deployment_targets {
    organizational_unit_ids = [local.root_id]
  }

  depends_on = [aws_organizations_account.this]
}
