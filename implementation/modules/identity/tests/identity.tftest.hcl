mock_provider "aws" {
  override_during = plan

  mock_data "aws_ssoadmin_instances" {
    defaults = {
      arns               = ["arn:aws:sso:::instance/ssoins-1234567890abcdef"]
      identity_store_ids = ["d-1234567890"]
    }
  }

  mock_data "aws_identitystore_group" {
    defaults = {
      group_id = "11111111-2222-3333-4444-555555555555"
    }
  }
}

override_resource {
  target          = aws_ssoadmin_permission_set.this
  override_during = plan
  values = {
    arn = "arn:aws:sso:::permissionSet/ssoins-1234567890abcdef/ps-1234567890abcdef"
  }
}

variables {
  accounts = {
    management    = { id = "111111111111", ou = "Management" }
    security      = { id = "222222222222", ou = "Security" }
    "log-archive" = { id = "333333333333", ou = "Security" }
    backup        = { id = "444444444444", ou = "Security" }
    staging       = { id = "555555555555", ou = "NonProd" }
    prod          = { id = "666666666666", ou = "Prod" }
  }
  group_names = {
    readonly        = "aws-de-readonly"
    developers      = "aws-de-developers"
    platform_admins = "aws-de-platform-admins-jit"
    security        = "aws-de-security"
    auditors        = "aws-de-auditors"
  }
  audit = {
    account_id          = "333333333333"
    region              = "eu-central-1"
    bucket_name         = "de-audit-logs-333333333333"
    results_bucket_name = "de-audit-queries-333333333333"
    kms_key_arn         = "arn:aws:kms:eu-central-1:333333333333:key/11111111-2222-3333-4444-555555555555"
    athena_workgroup    = "de-audit"
    glue_database       = "de_audit"
  }
}

run "developers_can_write_only_in_non_prod" {
  command = plan

  assert {
    condition = toset([
      for key, assignment in aws_ssoadmin_account_assignment.this : assignment.target_id if startswith(key, "developers/Developer/")
    ]) == toset(["555555555555"])
    error_message = "The Developer permission set may only be assigned to NonProd accounts."
  }

  assert {
    condition     = contains(keys(aws_ssoadmin_account_assignment.this), "developers/ReadOnly/prod")
    error_message = "Developers get read-only access to Prod for debugging."
  }

  assert {
    condition = length([
      for key in keys(aws_ssoadmin_account_assignment.this) : key
      if endswith(key, "/prod") && !contains(["ReadOnly", "PlatformAdmin", "SecurityAudit"], split("/", key)[1])
    ]) == 0
    error_message = "In Prod, only ReadOnly, SecurityAudit and just-in-time PlatformAdmin exist."
  }

  assert {
    condition     = toset([for key, assignment in aws_ssoadmin_account_assignment.this : assignment.target_id if startswith(key, "auditors/")]) == toset(["333333333333"])
    error_message = "Auditors work only in the log-archive account."
  }
}

run "sessions_are_short_and_privilege_is_shortest" {
  command = plan

  assert {
    condition     = aws_ssoadmin_permission_set.this["PlatformAdmin"].session_duration == "PT1H"
    error_message = "Just-in-time admin sessions last at most one hour."
  }

  assert {
    condition     = alltrue([for set in aws_ssoadmin_permission_set.this : contains(["PT1H", "PT4H", "PT8H"], set.session_duration)])
    error_message = "No session may exceed 8 hours."
  }
}

run "read_only_never_means_customer_data" {
  command = plan

  assert {
    condition = alltrue([
      for name in ["ReadOnly", "SecurityAudit"] :
      contains(jsondecode(aws_ssoadmin_permission_set_inline_policy.this[name].inline_policy).Statement[0].Action, "s3:GetObject") &&
      contains(jsondecode(aws_ssoadmin_permission_set_inline_policy.this[name].inline_policy).Statement[0].Action, "secretsmanager:GetSecretValue") &&
      jsondecode(aws_ssoadmin_permission_set_inline_policy.this[name].inline_policy).Statement[0].Effect == "Deny"
    ])
    error_message = "ReadOnly and SecurityAudit must explicitly deny data-plane reads."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_ssoadmin_permission_set_inline_policy.this["Auditor"].inline_policy).Statement :
      s.Resource != "*"
    ])
    error_message = "Auditor permissions are scoped to the audit trail resources only."
  }

  assert {
    condition     = aws_ssoadmin_managed_policy_attachment.this["SecurityAudit/job-function/ViewOnlyAccess"].managed_policy_arn == "arn:aws:iam::aws:policy/job-function/ViewOnlyAccess"
    error_message = "AWS job-function policies live under the job-function/ path."
  }

  assert {
    condition = length(setsubtract(
      ["dynamodb:PartiQLSelect", "dynamodb:GetRecords", "kinesis:GetRecords", "logs:FilterLogEvents", "logs:StartQuery", "cognito-idp:ListUsers"],
      jsondecode(aws_ssoadmin_permission_set_inline_policy.this["ReadOnly"].inline_policy).Statement[0].Action
    )) == 0
    error_message = "ReadOnlyAccess also grants PartiQL, stream, log and user-pool reads; they are denied too."
  }
}

run "jit_admin_cannot_change_what_watches_it" {
  command = plan

  assert {
    condition = one([
      for s in jsondecode(aws_ssoadmin_permission_set_inline_policy.this["PlatformAdmin"].inline_policy).Statement : s.Resource
      if s.Sid == "CannotBecomeOrChangeThePipelineOrBreakGlass"
    ]) == ["arn:aws:iam::*:role/platform-*", "arn:aws:iam::*:role/stacksets-exec-*", "arn:aws:iam::*:user/break-glass/*", "arn:aws:iam::*:group/break-glass/*"]
    error_message = "A JIT session can't assume, pass or modify pipeline roles or break-glass users (this also holds in the management account, outside SCPs)."
  }

  assert {
    condition = length(setsubtract(
      ["cloudtrail:Stop*", "cloudtrail:Delete*", "cloudtrail:Put*", "guardduty:Create*", "securityhub:Create*", "config:Put*", "access-analyzer:Create*"],
      one([for s in jsondecode(aws_ssoadmin_permission_set_inline_policy.this["PlatformAdmin"].inline_policy).Statement : s.Action if s.Sid == "NoAuditOrDetectionTampering"])
    )) == 0
    error_message = "A JIT session can't stop, filter or blind the trail and the detectors."
  }

  assert {
    condition = length(setsubtract(
      ["organizations:Detach*", "organizations:Update*", "sso:Put*", "sso:Create*", "cloudformation:CreateStackSet", "cloudformation:UpdateStackSet"],
      one([for s in jsondecode(aws_ssoadmin_permission_set_inline_policy.this["PlatformAdmin"].inline_policy).Statement : s.Action if s.Sid == "NoGuardrailOrAccessModelChanges"])
    )) == 0
    error_message = "Guardrails, accounts, Identity Center access and StackSets change only through the pipeline."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_ssoadmin_permission_set_inline_policy.this["PlatformAdmin"].inline_policy).Statement : s.Resource
      if s.Sid == "NoWritesToTerraformState"
    ]) == ["arn:aws:s3:::*-tfstate-*", "arn:aws:s3:::*-tfstate-*/*"]
    error_message = "A JIT session can't rewrite Terraform state (state poisoning would execute on the next apply)."
  }
}

run "break_glass_requires_mfa_and_has_no_credentials_in_code" {
  command = plan

  assert {
    condition     = jsondecode(aws_iam_group_policy.break_glass.policy).Statement[0].Condition.Bool["aws:MultiFactorAuthPresent"] == "true"
    error_message = "Break-glass users can do nothing without MFA."
  }

  assert {
    condition     = toset(keys(aws_iam_user.break_glass)) == toset(["break-glass-1", "break-glass-2"])
    error_message = "Two break-glass users exist."
  }

  assert {
    condition     = aws_iam_account_password_policy.this.minimum_password_length >= 32
    error_message = "Break-glass passwords are long."
  }
}

run "rejects_unknown_ou" {
  command = plan

  variables {
    accounts = {
      "log-archive" = { id = "333333333333", ou = "Security" }
      sandbox       = { id = "777777777777", ou = "Sandbox" }
    }
  }

  expect_failures = [var.accounts]
}

run "rejects_badly_named_break_glass_users" {
  command = plan

  variables {
    break_glass_users = ["admin"]
  }

  expect_failures = [var.break_glass_users]
}
