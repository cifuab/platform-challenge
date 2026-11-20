mock_provider "aws" {
  override_during = plan
}

override_resource {
  target          = aws_organizations_policy.scp
  override_during = plan
  values          = { id = "p-scp00001" }
}

override_resource {
  target          = aws_organizations_policy.other
  override_during = plan
  values          = { id = "p-oth00001" }
}

variables {
  entity_id       = "de"
  organization_id = "o-exampleorg1"
  root_id         = "r-ab12"
  ou_ids = {
    Security  = "ou-ab12-secu0001"
    Workloads = "ou-ab12-work0001"
    NonProd   = "ou-ab12-nonp0001"
    Prod      = "ou-ab12-prod0001"
    Suspended = "ou-ab12-susp0001"
  }
  home_region     = "eu-central-1"
  allowed_regions = ["eu-central-1", "eu-west-1"]
  backup = {
    backup_account_id  = "333333333333"
    local_vault_name   = "de-local"
    central_vault_name = "de-central"
    role_name          = "platform-backup"
    critical           = { local_days = 35, central_days = 90 }
    standard           = { local_days = 14, central_days = 35 }
  }
}

run "policies_fit_the_organizations_limits" {
  command = plan

  # Limits verified 2026-11-20: SCP 10,240 chars, RCP 5,120, declarative/backup/tag 10,000, AI opt-out 2,500.
  assert {
    condition     = alltrue([for policy in aws_organizations_policy.scp : length(policy.content) <= 10240])
    error_message = "Every SCP must be at most 10,240 characters."
  }

  assert {
    condition     = length(aws_organizations_policy.other["rcp-data-perimeter"].content) <= 5120
    error_message = "The RCP must be at most 5,120 characters."
  }

  assert {
    condition = alltrue([
      for name in ["ec2-baseline", "tags", "backup"] : length(aws_organizations_policy.other[name].content) <= 10000
    ])
    error_message = "Declarative, tag and backup policies must be at most 10,000 characters."
  }

  assert {
    condition     = length(aws_organizations_policy.other["ai-opt-out"].content) <= 2500
    error_message = "The AI services opt-out policy must be at most 2,500 characters."
  }

  # FullAWSAccess / RCPFullAWSAccess are always attached and count towards the per-target quota.
  assert {
    condition = alltrue([
      for target in ["r-ab12", "ou-ab12-secu0001", "ou-ab12-work0001", "ou-ab12-nonp0001", "ou-ab12-prod0001", "ou-ab12-susp0001"] :
      length([for attachment in aws_organizations_policy_attachment.scp : attachment if attachment.target_id == target]) + 1 <= 10
    ])
    error_message = "At most 10 SCPs per target, including FullAWSAccess."
  }

  assert {
    condition = length([
      for key, attachment in aws_organizations_policy_attachment.other : attachment if startswith(key, "rcp-") && attachment.target_id == "r-ab12"
    ]) + 1 <= 5
    error_message = "At most 5 RCPs per target, including RCPFullAWSAccess."
  }
}

run "residency_applies_to_every_principal" {
  command = plan

  assert {
    condition     = toset(jsondecode(aws_organizations_policy.scp["region-residency"].content).Statement[0].Condition.StringNotEquals["aws:RequestedRegion"]) == toset(["eu-central-1", "eu-west-1"])
    error_message = "The residency SCP must allow exactly the approved regions."
  }

  assert {
    condition     = keys(jsondecode(aws_organizations_policy.scp["region-residency"].content).Statement[0].Condition) == ["StringNotEquals"]
    error_message = "No principal (not even the pipeline) may be exempt from residency."
  }

  assert {
    condition = length(setintersection(
      toset(jsondecode(aws_organizations_policy.scp["region-residency"].content).Statement[0].NotAction),
      toset(["s3:*", "rds:*", "dynamodb:*", "sqs:*", "ec2:*", "lambda:*", "secretsmanager:*"])
    )) == 0
    error_message = "Data-plane services must never be exempt from the residency SCP."
  }

  assert {
    condition     = aws_organizations_policy_attachment.scp["region-residency/root"].target_id == "r-ab12"
    error_message = "Residency is attached at the root, so it covers every account."
  }
}

run "root_baseline_protects_the_platform" {
  command = plan

  assert {
    condition = contains(
      [for s in jsondecode(aws_organizations_policy.scp["root-baseline"].content).Statement : s.Sid],
      "DenyLeavingTheOrganization"
    )
    error_message = "Accounts must not be able to leave the organization."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_organizations_policy.scp["root-baseline"].content).Statement :
      s.Condition.BoolIfExists["aws:AssumedRoot"] if s.Sid == "DenyRootUserExceptCentralizedRootSessions"
    ]) == "false"
    error_message = "Root is denied unless the session comes from centralized root access (sts:AssumeRoot)."
  }

  assert {
    condition = length(setsubtract(
      ["iam:CreateUser", "iam:CreateAccessKey"],
      one([for s in jsondecode(aws_organizations_policy.scp["root-baseline"].content).Statement : s.Action if s.Sid == "DenyIamUsersAndLongLivedKeys"])
    )) == 0
    error_message = "IAM users and access keys are denied in member accounts."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_organizations_policy.scp["root-baseline"].content).Statement :
      s.Condition.ArnNotLike["aws:PrincipalArn"] == ["arn:aws:iam::*:role/platform-*"]
      if startswith(s.Sid, "Protect")
    ])
    error_message = "Only platform-* roles may change security tooling, platform roles, alerting and keys."
  }

  assert {
    condition = length(setsubtract(
      ["cloudtrail:StopLogging", "cloudtrail:DeleteTrail", "guardduty:DeleteDetector", "securityhub:DisableSecurityHub", "config:StopConfigurationRecorder", "access-analyzer:DeleteAnalyzer"],
      one([for s in jsondecode(aws_organizations_policy.scp["root-baseline"].content).Statement : s.Action if s.Sid == "ProtectSecurityTooling"])
    )) == 0
    error_message = "Disabling the trail, GuardDuty, Security Hub, Config or Access Analyzer must be denied."
  }
}

run "prod_has_no_human_write_path" {
  command = plan

  assert {
    condition = one([
      for s in jsondecode(aws_organizations_policy.scp["prod-change-control"].content).Statement :
      s.Condition.ArnLike["aws:PrincipalArn"] if s.Sid == "DenyDeveloperPermissionSetInProd"
    ]) == "arn:aws:iam::*:role/aws-reserved/sso.amazonaws.com/*AWSReservedSSO_Developer_*"
    error_message = "The Developer permission set must be useless in Prod even if mis-assigned."
  }

  assert {
    condition     = aws_organizations_policy_attachment.scp["prod-change-control/Prod"].target_id == "ou-ab12-prod0001"
    error_message = "Prod change control is attached to the Prod OU."
  }

  assert {
    condition     = jsondecode(aws_organizations_policy.scp["suspended"].content).Statement[0].Action == "*" && aws_organizations_policy_attachment.scp["suspended/Suspended"].target_id == "ou-ab12-susp0001"
    error_message = "Suspended accounts can't do anything."
  }
}

run "rcp_enforces_the_entity_perimeter_without_breaking_federation" {
  command = plan

  assert {
    condition     = jsondecode(aws_organizations_policy.other["rcp-data-perimeter"].content).Statement[0].Condition.StringNotEqualsIfExists["aws:PrincipalOrgID"] == "o-exampleorg1"
    error_message = "Resources must only accept principals of this entity's organization."
  }

  assert {
    condition     = jsondecode(aws_organizations_policy.other["rcp-data-perimeter"].content).Statement[1].Condition.StringNotEqualsIfExists["aws:SourceOrgID"] == "o-exampleorg1"
    error_message = "AWS services may only act on our resources on behalf of this entity (confused deputy)."
  }

  assert {
    condition = length(setintersection(
      toset(flatten([for s in jsondecode(aws_organizations_policy.other["rcp-data-perimeter"].content).Statement : s.Action if s.Sid != "EnforceSecureTransport"])),
      toset(["sts:AssumeRoleWithWebIdentity", "sts:AssumeRoleWithSAML", "sts:*", "sns:*"])
    )) == 0
    error_message = "The identity perimeter must not cover GitHub OIDC, Identity Center SAML or anonymous SNS subscription confirmation."
  }

  assert {
    condition     = contains(jsondecode(aws_organizations_policy.other["rcp-data-perimeter"].content).Statement[0].Action, "s3:*")
    error_message = "S3 must be inside the perimeter."
  }

  assert {
    condition     = jsondecode(aws_organizations_policy.other["rcp-data-perimeter"].content).Statement[2].Condition.BoolIfExists["aws:SecureTransport"] == "false"
    error_message = "Plain-HTTP requests are denied."
  }
}

run "backup_policy_copies_to_the_central_vault" {
  command = plan

  assert {
    condition     = jsondecode(aws_organizations_policy.other["backup"].content).plans["de-critical"].rules.daily.copy_actions["arn:aws:backup:eu-central-1:333333333333:backup-vault:de-central"].lifecycle.delete_after_days["@@assign"] == "90"
    error_message = "Critical recovery points are copied to the central vault and kept 90 days."
  }

  assert {
    condition     = jsondecode(aws_organizations_policy.other["backup"].content).plans["de-critical"].rules.daily.enable_continuous_backup["@@assign"] == true
    error_message = "Critical data stores get continuous backups (point-in-time restore)."
  }

  assert {
    condition     = !contains(keys(jsondecode(aws_organizations_policy.other["backup"].content).plans["de-standard"].rules.daily), "enable_continuous_backup")
    error_message = "Standard data stores use snapshots only."
  }

  assert {
    condition     = jsondecode(aws_organizations_policy.other["backup"].content).plans["de-standard"].selections.tags["backup-tier-standard"].iam_role_arn["@@assign"] == "arn:aws:iam::$account:role/platform-backup"
    error_message = "Backups run with the per-account platform-backup role."
  }

  assert {
    condition     = aws_organizations_policy_attachment.other["backup/Workloads"].target_id == "ou-ab12-work0001"
    error_message = "The backup policy applies to the Workloads OU (staging and prod)."
  }
}

run "ec2_and_ai_defaults" {
  command = plan

  assert {
    condition     = jsondecode(aws_organizations_policy.other["ec2-baseline"].content).ec2_attributes.instance_metadata_defaults.http_tokens["@@assign"] == "required"
    error_message = "IMDSv2 is required."
  }

  assert {
    condition     = jsondecode(aws_organizations_policy.other["ec2-baseline"].content).ec2_attributes.snapshot_block_public_access.state["@@assign"] == "block_all_sharing"
    error_message = "EBS snapshots can never be public."
  }

  assert {
    condition     = jsondecode(aws_organizations_policy.other["ai-opt-out"].content).services.default.opt_out_policy["@@assign"] == "optOut"
    error_message = "AWS AI services must not keep content for service improvement."
  }
}

run "rejects_bad_organization_id" {
  command = plan

  variables {
    organization_id = "o-*"
  }

  expect_failures = [var.organization_id]
}

run "rejects_empty_regions" {
  command = plan

  variables {
    allowed_regions = []
  }

  expect_failures = [var.allowed_regions]
}

run "rejects_central_copy_shorter_than_local" {
  command = plan

  variables {
    backup = {
      backup_account_id  = "333333333333"
      local_vault_name   = "de-local"
      central_vault_name = "de-central"
      role_name          = "platform-backup"
      critical           = { local_days = 35, central_days = 90 }
      standard           = { local_days = 30, central_days = 14 }
    }
  }

  expect_failures = [var.backup]
}

run "rejects_critical_retention_beyond_continuous_backup_limit" {
  command = plan

  variables {
    backup = {
      backup_account_id  = "333333333333"
      local_vault_name   = "de-local"
      central_vault_name = "de-central"
      role_name          = "platform-backup"
      critical           = { local_days = 60, central_days = 90 }
      standard           = { local_days = 14, central_days = 35 }
    }
  }

  expect_failures = [var.backup]
}

run "rejects_renaming_the_platform_namespace" {
  command = plan

  variables {
    platform_role_name_pattern = "*"
  }

  expect_failures = [var.platform_role_name_pattern]
}
