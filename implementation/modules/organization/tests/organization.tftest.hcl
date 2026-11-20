mock_provider "aws" {
  override_during = plan

  mock_data "aws_organizations_organization" {
    defaults = {
      id = "o-exampleorg1"
    }
  }
}

# The organization is imported (the setup ceremony creates it), and imports can't be served by a mock
# provider: terraform test requires an override for the imported resource.
override_resource {
  target          = aws_organizations_organization.this
  override_during = plan
  values = {
    id                = "o-exampleorg1"
    arn               = "arn:aws:organizations::111111111111:organization/o-exampleorg1"
    master_account_id = "111111111111"
    roots = [{
      id           = "r-ab12"
      arn          = "arn:aws:organizations::111111111111:root/o-exampleorg1/r-ab12"
      name         = "Root"
      policy_types = []
    }]
  }
}

override_resource {
  target          = aws_organizations_organizational_unit.security
  override_during = plan
  values          = { id = "ou-ab12-secu0001" }
}

override_resource {
  target          = aws_organizations_organizational_unit.workloads
  override_during = plan
  values          = { id = "ou-ab12-work0001" }
}

override_resource {
  target          = aws_organizations_organizational_unit.nonprod
  override_during = plan
  values          = { id = "ou-ab12-nonp0001" }
}

override_resource {
  target          = aws_organizations_organizational_unit.prod
  override_during = plan
  values          = { id = "ou-ab12-prod0001" }
}

override_resource {
  target          = aws_organizations_organizational_unit.suspended
  override_during = plan
  values          = { id = "ou-ab12-susp0001" }
}

variables {
  entity_id             = "de"
  management_account_id = "111111111111"
  home_region           = "eu-central-1"
  allowed_regions       = ["eu-central-1", "eu-west-1"]
  accounts = {
    security      = { ou = "Security", email = "aws-root+de-security@de.example.com" }
    "log-archive" = { ou = "Security", email = "aws-root+de-log-archive@de.example.com" }
    backup        = { ou = "Security", email = "aws-root+de-backup@de.example.com" }
    staging       = { ou = "NonProd", email = "aws-root+de-staging@de.example.com" }
    prod          = { ou = "Prod", email = "aws-root+de-prod@de.example.com" }
  }
}

run "organization_enables_all_features_and_policy_types" {
  command = plan

  assert {
    condition     = aws_organizations_organization.this.feature_set == "ALL"
    error_message = "SCPs, RCPs and declarative policies need the ALL feature set."
  }

  assert {
    condition = length(setsubtract(
      ["SERVICE_CONTROL_POLICY", "RESOURCE_CONTROL_POLICY", "BACKUP_POLICY", "TAG_POLICY", "AISERVICES_OPT_OUT_POLICY", "DECLARATIVE_POLICY_EC2"],
      aws_organizations_organization.this.enabled_policy_types
    )) == 0
    error_message = "Every policy type used by modules/guardrails must be enabled."
  }

  assert {
    condition     = contains(aws_organizations_organization.this.aws_service_access_principals, "iam.amazonaws.com")
    error_message = "Centralized root access needs trusted access for IAM."
  }
}

run "accounts_land_in_their_blueprint_ou" {
  command = plan

  assert {
    condition     = aws_organizations_account.this["prod"].parent_id == "ou-ab12-prod0001"
    error_message = "prod must be in the Prod OU (Prod SCPs apply there)."
  }

  assert {
    condition     = aws_organizations_account.this["staging"].parent_id == "ou-ab12-nonp0001"
    error_message = "staging must be in the NonProd OU."
  }

  assert {
    condition = alltrue([
      for name in ["security", "log-archive", "backup"] :
      aws_organizations_account.this[name].parent_id == "ou-ab12-secu0001"
    ])
    error_message = "security, log-archive and backup must be in the Security OU."
  }

  assert {
    condition     = aws_organizations_account.this["log-archive"].name == "de-log-archive"
    error_message = "Account names follow <entity>-<account>."
  }

  assert {
    condition     = alltrue([for account in aws_organizations_account.this : account.role_name == "platform-org-admin" && account.iam_user_access_to_billing == "DENY"])
    error_message = "Every account gets the SCP-protected pipeline role and no IAM billing access."
  }

  assert {
    condition     = aws_organizations_organizational_unit.nonprod.parent_id == "ou-ab12-work0001" && aws_organizations_organizational_unit.prod.parent_id == "ou-ab12-work0001"
    error_message = "NonProd and Prod are children of Workloads (the backup policy attaches there)."
  }
}

run "security_services_are_delegated_to_the_security_account" {
  command = plan

  assert {
    condition     = toset(keys(aws_guardduty_organization_admin_account.this)) == toset(["eu-central-1", "eu-west-1"])
    error_message = "GuardDuty delegated admin must exist in every approved region."
  }

  assert {
    condition     = aws_securityhub_organization_admin_account.this.region == "eu-central-1"
    error_message = "Security Hub central configuration is driven from the home region."
  }

  assert {
    condition     = aws_organizations_delegated_administrator.this["backup.amazonaws.com"].service_principal == "backup.amazonaws.com"
    error_message = "AWS Backup is administered from the backup account."
  }

  assert {
    condition     = toset(aws_iam_organizations_features.this.enabled_features) == toset(["RootCredentialsManagement", "RootSessions"])
    error_message = "Centralized root access must be enabled (no root credentials in member accounts)."
  }

  assert {
    condition     = aws_backup_global_settings.this.global_settings["isCrossAccountBackupEnabled"] == "true"
    error_message = "Cross-account backup copies must be enabled for the central vault."
  }
}

run "plan_role_exists_in_every_account_before_member_plans" {
  command = plan

  assert {
    condition     = aws_cloudformation_stack_set.platform_readonly.permission_model == "SERVICE_MANAGED" && aws_cloudformation_stack_set.platform_readonly.auto_deployment[0].enabled
    error_message = "A service-managed StackSet creates platform-readonly in every account, including accounts added later."
  }

  assert {
    condition     = aws_cloudformation_stack_set_instance.platform_readonly.deployment_targets[0].organizational_unit_ids == toset(["r-ab12"])
    error_message = "The StackSet targets the whole organization (the root)."
  }

  assert {
    condition = jsondecode(aws_cloudformation_stack_set.platform_readonly.template_body).Resources.PlatformReadonly.Properties.AssumeRolePolicyDocument.Statement[0].Principal == {
      AWS = "arn:aws:iam::111111111111:role/platform-plan"
    }
    error_message = "platform-readonly trusts only this entity's plan pipeline."
  }

  assert {
    condition     = contains(jsondecode(aws_cloudformation_stack_set.platform_readonly.template_body).Resources.PlatformReadonly.Properties.Policies[0].PolicyDocument.Statement[0].Action, "dynamodb:PartiQLSelect")
    error_message = "platform-readonly can't read customer data, PartiQL included."
  }

  assert {
    condition     = contains(aws_organizations_organization.this.aws_service_access_principals, "member.org.stacksets.cloudformation.amazonaws.com")
    error_message = "Trusted access for StackSets (activated in the setup ceremony) must stay enabled."
  }
}

run "rejects_missing_security_accounts" {
  command = plan

  variables {
    accounts = {
      staging = { ou = "NonProd", email = "aws-root+de-staging@de.example.com" }
      prod    = { ou = "Prod", email = "aws-root+de-prod@de.example.com" }
    }
  }

  expect_failures = [var.accounts]
}

run "rejects_unknown_ou" {
  command = plan

  variables {
    accounts = {
      security      = { ou = "Security", email = "aws-root+de-security@de.example.com" }
      "log-archive" = { ou = "Security", email = "aws-root+de-log-archive@de.example.com" }
      backup        = { ou = "Security", email = "aws-root+de-backup@de.example.com" }
      sandbox       = { ou = "Sandbox", email = "aws-root+de-sandbox@de.example.com" }
    }
  }

  expect_failures = [var.accounts]
}

run "rejects_duplicate_and_overlong_emails" {
  command = plan

  variables {
    accounts = {
      security      = { ou = "Security", email = "aws-root+de-security@de.example.com" }
      "log-archive" = { ou = "Security", email = "aws-root+de-security@de.example.com" }
      backup        = { ou = "Security", email = "aws-root+de-backup-with-a-very-long-suffix@a-long-subdomain.de.example.com" }
    }
  }

  expect_failures = [var.accounts]
}

run "rejects_pipeline_role_outside_platform_namespace" {
  command = plan

  variables {
    platform_admin_role_name = "OrganizationAccountAccessRole"
  }

  expect_failures = [var.platform_admin_role_name]
}
