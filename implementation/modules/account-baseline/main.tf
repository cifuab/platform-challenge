locals {
  p           = var.partition
  is_workload = contains(["staging", "prod"], var.account_name)
  regions     = toset(var.allowed_regions)

  # --------------------------------------------------------------------------------------------------
  # Event forwarding: catalog alerts that this account must forward, in every approved region, plus
  # the global-events region for the management account.
  # --------------------------------------------------------------------------------------------------
  forwarded_alerts = {
    for id, alert in var.alert_catalog : id => alert
    if contains(alert.forward.accounts, "all") || contains(alert.forward.accounts, var.account_name)
  }

  forwarding_rules = merge(
    {
      for pair in setproduct(keys(local.forwarded_alerts), var.allowed_regions) :
      "${pair[0]}/${pair[1]}" => { alert = pair[0], region = pair[1] }
    },
    {
      for id, alert in local.forwarded_alerts : "${id}/${var.global_events_region}" => { alert = id, region = var.global_events_region }
      if var.account_name == "management" && alert.forward.global && !contains(var.allowed_regions, var.global_events_region)
    },
  )

  deny_data_plane_reads = {
    Sid    = "PlanningIsNotDataAccess"
    Effect = "Deny"
    Action = [
      "dynamodb:BatchGetItem", "dynamodb:GetItem", "dynamodb:Query", "dynamodb:Scan", "kms:Decrypt",
      "rds-data:ExecuteStatement", "s3:GetObject", "s3:GetObjectVersion", "secretsmanager:GetSecretValue",
      "sqs:ReceiveMessage", "ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath",
    ]
    Resource = "*"
  }

  boundary_arn = "arn:${local.p}:iam::${var.account_id}:policy/platform-workload-boundary"
  app_roles    = "arn:${local.p}:iam::${var.account_id}:role/app-*"
  app_policies = "arn:${local.p}:iam::${var.account_id}:policy/app-*"

  deploy_repos = local.is_workload ? toset(var.github.product_repos) : toset([])
}

# ---------------------------------------------------------------------------------------------------
# Account-level protections
# ---------------------------------------------------------------------------------------------------
resource "aws_s3_account_public_access_block" "this" {
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_ebs_encryption_by_default" "this" {
  for_each = local.regions

  region  = each.key
  enabled = true
}

# ---------------------------------------------------------------------------------------------------
# AWS Config recording in every approved region, delivered to the WORM archive
# ---------------------------------------------------------------------------------------------------
resource "aws_iam_role" "config_recorder" {
  name = "platform-config-recorder"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "config.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = { StringEquals = { "aws:SourceAccount" = var.account_id } }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "config_recorder" {
  role       = aws_iam_role.config_recorder.name
  policy_arn = "arn:${local.p}:iam::aws:policy/service-role/AWS_ConfigRole"
}

resource "aws_iam_role_policy" "config_delivery" {
  name = "deliver-to-audit-archive"
  role = aws_iam_role.config_recorder.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "WriteSnapshots"
        Effect   = "Allow"
        Action   = ["s3:PutObject"]
        Resource = "arn:${local.p}:s3:::${var.config_delivery.bucket_name}/${var.config_delivery.s3_key_prefix}/AWSLogs/${var.account_id}/*"
      },
      {
        Sid      = "CheckBucket"
        Effect   = "Allow"
        Action   = ["s3:GetBucketAcl", "s3:ListBucket"]
        Resource = "arn:${local.p}:s3:::${var.config_delivery.bucket_name}"
      },
      {
        Sid      = "EncryptSnapshots"
        Effect   = "Allow"
        Action   = ["kms:Decrypt", "kms:GenerateDataKey"]
        Resource = var.config_delivery.kms_key_arn
      },
    ]
  })
}

resource "aws_config_configuration_recorder" "this" {
  # checkov:skip=CKV2_AWS_48:All supported resources are recorded; global resources only in the home region to avoid duplicate configuration items
  for_each = local.regions

  region   = each.key
  name     = "platform-recorder"
  role_arn = aws_iam_role.config_recorder.arn

  recording_group {
    all_supported                 = true
    include_global_resource_types = each.key == var.home_region
  }

  recording_mode {
    recording_frequency = "CONTINUOUS"
  }
}

resource "aws_config_delivery_channel" "this" {
  for_each = local.regions

  region         = each.key
  name           = "platform-delivery"
  s3_bucket_name = var.config_delivery.bucket_name
  s3_key_prefix  = var.config_delivery.s3_key_prefix
  s3_kms_key_arn = var.config_delivery.kms_key_arn

  snapshot_delivery_properties {
    delivery_frequency = "TwentyFour_Hours"
  }

  depends_on = [aws_config_configuration_recorder.this]
}

resource "aws_config_configuration_recorder_status" "this" {
  for_each = local.regions

  region     = each.key
  name       = aws_config_configuration_recorder.this[each.key].name
  is_enabled = true

  depends_on = [aws_config_delivery_channel.this]
}

# ---------------------------------------------------------------------------------------------------
# Forward catalog events to the entity alert bus (modules/alerting)
# ---------------------------------------------------------------------------------------------------
resource "aws_iam_role" "event_forwarder" {
  name = "platform-event-forwarder"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "events.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = { StringEquals = { "aws:SourceAccount" = var.account_id } }
    }]
  })
}

resource "aws_iam_role_policy" "event_forwarder" {
  name = "put-events-on-alert-bus"
  role = aws_iam_role.event_forwarder.id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "events:PutEvents", Resource = var.alert_bus_arn }]
  })
}

resource "aws_cloudwatch_event_rule" "forward" {
  for_each = local.forwarding_rules

  region        = each.value.region
  name          = "platform-fwd-${each.value.alert}"
  description   = "Forward '${each.value.alert}' events to the ${var.entity_id} alert bus"
  event_pattern = var.alert_catalog[each.value.alert].event_pattern
}

resource "aws_cloudwatch_event_target" "forward" {
  for_each = local.forwarding_rules

  region    = each.value.region
  rule      = aws_cloudwatch_event_rule.forward[each.key].name
  target_id = "entity-alert-bus"
  arn       = var.alert_bus_arn
  role_arn  = aws_iam_role.event_forwarder.arn
}

# ---------------------------------------------------------------------------------------------------
# Platform pipeline: read-only role for plans (no customer data)
# ---------------------------------------------------------------------------------------------------
resource "aws_iam_role" "platform_readonly" {
  name                 = "platform-readonly"
  max_session_duration = 3600
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = "arn:${local.p}:iam::${var.management_account_id}:role/platform-plan" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "platform_readonly" {
  role       = aws_iam_role.platform_readonly.name
  policy_arn = "arn:${local.p}:iam::aws:policy/ReadOnlyAccess"
}

resource "aws_iam_role_policy" "platform_readonly_no_data" {
  name   = "no-customer-data"
  role   = aws_iam_role.platform_readonly.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [local.deny_data_plane_reads] })
}

# ---------------------------------------------------------------------------------------------------
# Product teams: GitHub OIDC deploy roles, bounded (workload accounts only) — the day-1 contract
# ---------------------------------------------------------------------------------------------------
resource "aws_iam_openid_connect_provider" "github" {
  for_each = local.is_workload ? toset(["github"]) : toset([])

  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

resource "aws_iam_policy" "workload_boundary" {
  # checkov:skip=CKV_AWS_62:A permissions boundary is a ceiling, not a grant; Allow * plus explicit denies is the documented pattern (SCPs still apply)
  # checkov:skip=CKV_AWS_63:Permissions boundary ceiling (see CKV_AWS_62)
  # checkov:skip=CKV_AWS_286:Escalation is prevented by the RolesMustKeepThisBoundary and BoundaryCannotBeRemoved statements
  # checkov:skip=CKV_AWS_287:Permissions boundary ceiling (see CKV_AWS_62)
  # checkov:skip=CKV_AWS_288:Permissions boundary ceiling; the RCP data perimeter prevents exfiltration outside the entity
  # checkov:skip=CKV_AWS_289:Permissions boundary ceiling (see CKV_AWS_62)
  # checkov:skip=CKV_AWS_290:Permissions boundary ceiling (see CKV_AWS_62)
  # checkov:skip=CKV_AWS_355:Permissions boundary ceiling (see CKV_AWS_62)
  # checkov:skip=CKV2_AWS_40:Permissions boundary ceiling; platform roles and the boundary itself are explicitly denied
  for_each = local.is_workload ? toset(["boundary"]) : toset([])

  name        = "platform-workload-boundary"
  description = "Ceiling for deploy roles and every role they create (SCPs still apply on top)"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "AllowWhatTheGuardrailsAllow"
        Effect   = "Allow"
        Action   = "*"
        Resource = "*"
      },
      {
        Sid      = "NoChangesToPlatformRolesOrThisBoundary"
        Effect   = "Deny"
        Action   = ["iam:*"]
        Resource = ["arn:${local.p}:iam::${var.account_id}:role/platform-*", local.boundary_arn]
      },
      {
        Sid      = "RolesMustKeepThisBoundary"
        Effect   = "Deny"
        Action   = ["iam:CreateRole", "iam:PutRolePermissionsBoundary"]
        Resource = "*"
        Condition = {
          StringNotEquals = { "iam:PermissionsBoundary" = local.boundary_arn }
        }
      },
      {
        Sid      = "BoundaryCannotBeRemoved"
        Effect   = "Deny"
        Action   = ["iam:DeleteRolePermissionsBoundary"]
        Resource = "*"
      },
    ]
  })
}

resource "aws_iam_role" "deploy" {
  for_each = local.deploy_repos

  name                 = "deploy-${each.key}"
  description          = "GitHub Actions deploy role for ${var.github.org}/${each.key} in ${var.entity_id}-${var.account_name}"
  max_session_duration = 3600
  permissions_boundary = aws_iam_policy.workload_boundary["boundary"].arn
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = aws_iam_openid_connect_provider.github["github"].arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          # Only jobs bound to this entity's GitHub Environment (prod environments have required reviewers).
          "token.actions.githubusercontent.com:sub" = "repo:${var.github.org}/${each.key}:environment:${var.entity_id}-${var.account_name}"
        }
      }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "deploy_power_user" {
  for_each = local.deploy_repos

  role       = aws_iam_role.deploy[each.key].name
  policy_arn = "arn:${local.p}:iam::aws:policy/PowerUserAccess"
}

resource "aws_iam_role_policy" "deploy_app_roles" {
  for_each = local.deploy_repos

  name = "manage-bounded-app-roles"
  role = aws_iam_role.deploy[each.key].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ManageAppRoles"
        Effect = "Allow"
        Action = [
          "iam:AttachRolePolicy", "iam:CreateRole", "iam:DeleteRole", "iam:DeleteRolePolicy", "iam:DetachRolePolicy",
          "iam:GetRole", "iam:GetRolePolicy", "iam:ListAttachedRolePolicies", "iam:ListRolePolicies", "iam:PassRole",
          "iam:PutRolePermissionsBoundary", "iam:PutRolePolicy", "iam:TagRole", "iam:UntagRole", "iam:UpdateAssumeRolePolicy",
        ]
        Resource = local.app_roles
      },
      {
        Sid      = "ManageAppPolicies"
        Effect   = "Allow"
        Action   = ["iam:CreatePolicy", "iam:CreatePolicyVersion", "iam:DeletePolicy", "iam:DeletePolicyVersion", "iam:GetPolicy", "iam:GetPolicyVersion", "iam:ListPolicyVersions"]
        Resource = local.app_policies
      },
    ]
  })
}

# ---------------------------------------------------------------------------------------------------
# Backups: local vault and role used by the org backup policy (workload accounts only)
# ---------------------------------------------------------------------------------------------------
resource "aws_kms_key" "local_backup" {
  for_each = local.is_workload ? toset(["local"]) : toset([])

  description             = "${var.entity_id}-${var.account_name} local backup vault"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AccountAdministersTheKeyThroughIam"
        Effect    = "Allow"
        Principal = { AWS = "arn:${local.p}:iam::${var.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "BackupAccountCopiesRecoveryPoints"
        Effect    = "Allow"
        Principal = { AWS = "arn:${local.p}:iam::${var.backup_account_id}:root" }
        Action    = ["kms:CreateGrant", "kms:Decrypt", "kms:DescribeKey", "kms:GenerateDataKey*", "kms:ReEncrypt*"]
        Resource  = "*"
      },
    ]
  })
}

resource "aws_kms_alias" "local_backup" {
  for_each = aws_kms_key.local_backup

  name          = "alias/platform-backup-local"
  target_key_id = each.value.key_id
}

resource "aws_backup_vault" "local" {
  for_each = aws_kms_key.local_backup

  name        = var.backup.local_vault_name
  kms_key_arn = each.value.arn
}

resource "aws_backup_vault_policy" "local" {
  for_each = aws_backup_vault.local

  backup_vault_name = each.value.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "OnlyThePlatformDeletesLocalRecoveryPoints"
      Effect    = "Deny"
      Principal = "*"
      Action    = ["backup:DeleteRecoveryPoint", "backup:UpdateRecoveryPointLifecycle"]
      Resource  = "*"
      Condition = { ArnNotLike = { "aws:PrincipalArn" = "arn:${local.p}:iam::*:role/platform-*" } }
    }]
  })
}

resource "aws_iam_role" "backup" {
  for_each = local.is_workload ? toset(["backup"]) : toset([])

  name = var.backup.role_name
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "backup.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "backup" {
  for_each = local.is_workload ? toset([
    "service-role/AWSBackupServiceRolePolicyForBackup",
    "service-role/AWSBackupServiceRolePolicyForRestores",
    "AWSBackupServiceRolePolicyForS3Backup",
    "AWSBackupServiceRolePolicyForS3Restore",
  ]) : toset([])

  role       = aws_iam_role.backup["backup"].name
  policy_arn = "arn:${local.p}:iam::aws:policy/${each.key}"
}
