mock_provider "aws" {
  override_during = plan

  mock_data "aws_guardduty_detector" {
    defaults = { id = "12abc34d567e8fa901bc2d34e56789f0" }
  }
}

# The detectors are imported (AWS creates them when the delegated admin is designated); terraform test
# requires an override for imported resources.
override_resource {
  target          = aws_guardduty_detector.this
  override_during = plan
  values          = { id = "12abc34d567e8fa901bc2d34e56789f0" }
}

variables {
  entity_id            = "nl"
  allowed_regions      = ["eu-central-1", "eu-west-1"]
  home_region          = "eu-central-1"
  organization_root_id = "r-ab12"
}

run "guardduty_covers_every_account_in_every_approved_region" {
  command = plan

  assert {
    condition     = toset(keys(aws_guardduty_detector.this)) == toset(["eu-central-1", "eu-west-1"])
    error_message = "A delegated-admin detector must exist in each approved region."
  }

  assert {
    condition     = alltrue([for config in aws_guardduty_organization_configuration.this : config.auto_enable_organization_members == "ALL"])
    error_message = "GuardDuty must be enabled for all existing and new accounts."
  }

  assert {
    condition = alltrue([
      for name in ["S3_DATA_EVENTS", "EBS_MALWARE_PROTECTION", "RUNTIME_MONITORING", "RDS_LOGIN_EVENTS"] :
      aws_guardduty_organization_configuration_feature.this["eu-west-1/${name}"].auto_enable == "ALL"
    ])
    error_message = "Protection plans must be auto-enabled for every account in every region."
  }
}

run "security_hub_is_centrally_configured" {
  command = plan

  assert {
    condition     = aws_securityhub_organization_configuration.this.organization_configuration[0].configuration_type == "CENTRAL" && aws_securityhub_organization_configuration.this.auto_enable == false
    error_message = "Security Hub must use central configuration (one policy, no local drift)."
  }

  assert {
    condition = toset(aws_securityhub_configuration_policy.baseline.configuration_policy[0].enabled_standard_arns) == toset([
      "arn:aws:securityhub:eu-central-1::standards/aws-foundational-security-best-practices/v/1.0.0",
      "arn:aws:securityhub:eu-central-1::standards/cis-aws-foundations-benchmark/v/3.0.0",
    ])
    error_message = "FSBP and CIS 3.0 are enabled for the whole organization."
  }

  assert {
    condition     = aws_securityhub_configuration_policy_association.root.target_id == "r-ab12"
    error_message = "The configuration policy is associated with the root, so new accounts inherit it."
  }

  assert {
    condition     = aws_securityhub_finding_aggregator.this.linking_mode == "SPECIFIED_REGIONS" && toset(aws_securityhub_finding_aggregator.this.specified_regions) == toset(["eu-west-1"])
    error_message = "Findings from the other approved regions are aggregated in the home region."
  }
}

run "single_region_entity_links_no_regions" {
  command = plan

  variables {
    allowed_regions = ["eu-central-1"]
  }

  assert {
    condition     = aws_securityhub_finding_aggregator.this.linking_mode == "NO_REGIONS"
    error_message = "With one approved region there is nothing to link."
  }
}

run "config_and_access_analyzer_cover_the_entity_only" {
  command = plan

  assert {
    condition     = toset(aws_config_configuration_aggregator.organization.organization_aggregation_source[0].regions) == toset(["eu-central-1", "eu-west-1"]) && aws_config_configuration_aggregator.organization.organization_aggregation_source[0].all_regions == false
    error_message = "The Config aggregator covers exactly the approved regions."
  }

  assert {
    condition     = alltrue([for analyzer in aws_accessanalyzer_analyzer.external_access : analyzer.type == "ORGANIZATION"])
    error_message = "The organization is the zone of trust: sharing outside the entity is a finding."
  }

  assert {
    condition     = aws_accessanalyzer_analyzer.unused_access.configuration[0].unused_access[0].unused_access_age == 90
    error_message = "Unused access older than 90 days feeds the quarterly access review."
  }

  assert {
    condition     = startswith(aws_iam_role.config_aggregator.name, "platform-")
    error_message = "The aggregator role is in the SCP-protected platform namespace."
  }
}

run "rejects_home_region_outside_allowed_regions" {
  command = plan

  variables {
    home_region = "eu-south-2"
  }

  expect_failures = [var.home_region]
}
