mock_provider "aws" {
  override_during = plan
}

override_resource {
  target          = aws_iam_openid_connect_provider.github
  override_during = plan
  values          = { arn = "arn:aws:iam::666666666666:oidc-provider/token.actions.githubusercontent.com" }
}

override_resource {
  target          = aws_iam_policy.workload_boundary
  override_during = plan
  values          = { arn = "arn:aws:iam::666666666666:policy/platform-workload-boundary" }
}

override_resource {
  target          = aws_iam_role.event_forwarder
  override_during = plan
  values          = { arn = "arn:aws:iam::666666666666:role/platform-event-forwarder" }
}

override_resource {
  target          = aws_iam_role.config_recorder
  override_during = plan
  values          = { arn = "arn:aws:iam::666666666666:role/platform-config-recorder" }
}

override_resource {
  target          = aws_kms_key.local_backup
  override_during = plan
  values = {
    arn    = "arn:aws:kms:eu-central-1:666666666666:key/11111111-2222-3333-4444-555555555555"
    key_id = "11111111-2222-3333-4444-555555555555"
  }
}

variables {
  entity_id         = "nl"
  account_name      = "prod"
  account_id        = "666666666666"
  backup_account_id = "444444444444"
  home_region       = "eu-central-1"
  allowed_regions   = ["eu-central-1", "eu-west-1"]
  alert_bus_arn     = "arn:aws:events:eu-central-1:222222222222:event-bus/nl-platform-alerts"
  alert_catalog = {
    for id, alert in yamldecode(file("../../alerts/alert-catalog.yaml")).alerts :
    id => merge(alert, { event_pattern = jsonencode(alert.event_pattern) })
  }
  management_watch_regions = yamldecode(file("../../alerts/alert-catalog.yaml")).management_watch_regions
  config_delivery = {
    bucket_name   = "nl-audit-logs-333333333333"
    s3_key_prefix = "config"
    kms_key_arn   = "arn:aws:kms:eu-central-1:333333333333:key/11111111-2222-3333-4444-555555555555"
  }
  github = {
    org           = "example-org"
    product_repos = ["payments-api", "backoffice"]
  }
  backup = {
    local_vault_name = "nl-local"
    role_name        = "platform-backup"
  }
}

run "prod_gets_bounded_deploy_roles_for_its_github_environment" {
  command = plan

  assert {
    condition     = toset(keys(aws_iam_role.deploy)) == toset(["payments-api", "backoffice"])
    error_message = "Each product repository gets one deploy role per workload account."
  }

  assert {
    condition     = jsondecode(aws_iam_role.deploy["payments-api"].assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == "repo:example-org/payments-api:environment:nl-prod"
    error_message = "Only jobs bound to the nl-prod GitHub Environment (required reviewers) can assume the prod deploy role."
  }

  assert {
    condition     = jsondecode(aws_iam_role.deploy["payments-api"].assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com"
    error_message = "The OIDC audience must be STS."
  }

  assert {
    condition     = alltrue([for role in aws_iam_role.deploy : role.permissions_boundary == "arn:aws:iam::666666666666:policy/platform-workload-boundary"])
    error_message = "Deploy roles carry the workload boundary."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_iam_policy.workload_boundary["boundary"].policy).Statement :
      s.Condition.StringNotEquals["iam:PermissionsBoundary"] if s.Sid == "RolesMustKeepThisBoundary"
    ]) == "arn:aws:iam::666666666666:policy/platform-workload-boundary"
    error_message = "Roles created by deploy roles must carry the same boundary (no privilege escalation)."
  }

  assert {
    condition     = jsondecode(aws_iam_role_policy.deploy_app_roles["payments-api"].policy).Statement[0].Resource == "arn:aws:iam::666666666666:role/app-*"
    error_message = "Product teams manage only app-* roles."
  }

  assert {
    condition = length(setsubtract(
      ["iam:*OpenIDConnectProvider*", "iam:*SAMLProvider*", "iam:CreateUser", "iam:CreateAccessKey"],
      one([for s in jsondecode(aws_iam_policy.workload_boundary["boundary"].policy).Statement : s.Action if s.Sid == "NoIdentityProvidersUsersOrKeys"])
    )) == 0
    error_message = "Deploy roles can't add identity providers (outside federation into app roles) or long-lived credentials."
  }
}

run "prod_forwards_only_alerts_it_can_raise" {
  command = plan

  assert {
    condition     = contains(keys(aws_cloudwatch_event_rule.forward), "root-activity/eu-west-1") && contains(keys(aws_cloudwatch_event_rule.forward), "backup-or-restore-failed/eu-central-1")
    error_message = "Alerts for all accounts are forwarded from every approved region."
  }

  assert {
    condition     = !contains(keys(aws_cloudwatch_event_rule.forward), "guardduty-high/eu-central-1")
    error_message = "Findings are forwarded only by the security account (no duplicates)."
  }

  assert {
    condition     = alltrue([for rule in values(aws_cloudwatch_event_rule.forward) : contains(["eu-central-1", "eu-west-1"], rule.region)])
    error_message = "Workload accounts never create rules outside the approved regions (residency SCP), not even for sign-in alerts."
  }

  assert {
    condition     = alltrue([for target in aws_cloudwatch_event_target.forward : target.arn == "arn:aws:events:eu-central-1:222222222222:event-bus/nl-platform-alerts" && target.role_arn == "arn:aws:iam::666666666666:role/platform-event-forwarder"])
    error_message = "Every forwarding rule targets the entity alert bus with the forwarder role."
  }
}

run "recording_encryption_and_backups_are_on" {
  command = plan

  assert {
    condition     = toset(keys(aws_config_configuration_recorder.this)) == toset(["eu-central-1", "eu-west-1"])
    error_message = "Config records in every approved region."
  }

  assert {
    condition     = aws_config_configuration_recorder.this["eu-central-1"].recording_group[0].include_global_resource_types && !aws_config_configuration_recorder.this["eu-west-1"].recording_group[0].include_global_resource_types
    error_message = "Global resources (IAM) are recorded once, in the home region."
  }

  assert {
    condition     = alltrue([for setting in aws_ebs_encryption_by_default.this : setting.enabled])
    error_message = "EBS encryption by default is on in every approved region."
  }

  assert {
    condition     = aws_backup_vault.local["local"].name == "nl-local" && aws_iam_role.backup["backup"].name == "platform-backup"
    error_message = "The local vault and role referenced by the org backup policy exist."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_kms_key.local_backup["local"].policy).Statement :
      s.Principal.AWS if s.Sid == "BackupAccountCopiesRecoveryPoints"
    ]) == "arn:aws:iam::444444444444:root"
    error_message = "The backup account can read local recovery points to copy them."
  }
}

run "security_account_forwards_findings_and_has_no_deploy_roles" {
  command = plan

  variables {
    account_name = "security"
    account_id   = "222222222222"
  }

  assert {
    condition     = length(aws_iam_role.deploy) == 0 && length(aws_iam_openid_connect_provider.github) == 0 && length(aws_backup_vault.local) == 0
    error_message = "Only workload accounts get deploy roles and local vaults."
  }

  assert {
    condition     = contains(keys(aws_cloudwatch_event_rule.forward), "guardduty-high/eu-west-1") && contains(keys(aws_cloudwatch_event_rule.forward), "securityhub-critical/eu-central-1")
    error_message = "The delegated-admin security account forwards findings for the whole entity."
  }

  assert {
    condition     = !contains(keys(aws_cloudwatch_event_rule.forward), "securityhub-critical/eu-west-1")
    error_message = "Security Hub aggregates linked regions into the home region; forwarding from both would page twice."
  }
}

run "management_forwards_global_events_from_us_east_1" {
  command = plan

  variables {
    account_name = "management"
    account_id   = "111111111111"
  }

  assert {
    condition = alltrue([
      for alert in ["root-activity", "break-glass-sign-in", "access-model-change-outside-pipeline"] :
      contains(keys(aws_cloudwatch_event_rule.forward), "${alert}/us-east-1")
    ])
    error_message = "Global-service events are delivered in us-east-1 and must be forwarded from there."
  }

  assert {
    condition = alltrue([
      for pair in setproduct(["root-activity", "break-glass-sign-in"], ["us-west-2", "us-east-2", "eu-north-1", "ap-southeast-2"]) :
      contains(keys(aws_cloudwatch_event_rule.forward), "${pair[0]}/${pair[1]}")
    ])
    error_message = "Sign-ins are recorded where they happen (regional sign-in endpoints): the management account watches every default region."
  }

  assert {
    condition     = !contains(keys(aws_cloudwatch_event_rule.forward), "guardrail-tampering/us-east-1") && !contains(keys(aws_cloudwatch_event_rule.forward), "access-model-change-outside-pipeline/us-west-2")
    error_message = "Only alerts marked global (us-east-1) or every_region (all default regions) leave the approved regions."
  }
}

run "rejects_unknown_account_name" {
  command = plan

  variables {
    account_name = "sandbox"
  }

  expect_failures = [var.account_name]
}
