locals {
  p              = var.partition
  regions        = toset(var.allowed_regions)
  linked_regions = sort([for region in var.allowed_regions : region if region != var.home_region])

  securityhub_standards = [
    "arn:${local.p}:securityhub:${var.home_region}::standards/aws-foundational-security-best-practices/v/1.0.0",
    "arn:${local.p}:securityhub:${var.home_region}::standards/cis-aws-foundations-benchmark/v/3.0.0",
  ]

  # GuardDuty protection plans enabled for every account (feature name => additional configurations).
  guardduty_features = {
    S3_DATA_EVENTS         = []
    EKS_AUDIT_LOGS         = []
    EBS_MALWARE_PROTECTION = []
    RDS_LOGIN_EVENTS       = []
    LAMBDA_NETWORK_LOGS    = []
    RUNTIME_MONITORING     = ["EKS_ADDON_MANAGEMENT", "ECS_FARGATE_AGENT_MANAGEMENT", "EC2_AGENT_MANAGEMENT"]
  }

  guardduty_feature_matrix = {
    for pair in setproduct(var.allowed_regions, keys(local.guardduty_features)) :
    "${pair[0]}/${pair[1]}" => { region = pair[0], name = pair[1] }
  }
}

# ---------------------------------------------------------------------------------------------------
# GuardDuty: threat detection in every approved region, auto-enabled for every account
# ---------------------------------------------------------------------------------------------------
# Designating the delegated administrator (modules/organization) turns GuardDuty on in the security
# account in that region, so a detector already exists here. The blueprint adopts it instead of
# calling CreateDetector, which would fail ("a detector already exists").
data "aws_guardduty_detector" "auto_enabled" {
  for_each = local.regions

  region = each.key
}

import {
  for_each = local.regions

  to = aws_guardduty_detector.this[each.key]
  id = "${data.aws_guardduty_detector.auto_enabled[each.key].id}@${each.key}"
}

resource "aws_guardduty_detector" "this" {
  for_each = local.regions

  region                       = each.key
  enable                       = true
  finding_publishing_frequency = "FIFTEEN_MINUTES"
}

resource "aws_guardduty_organization_configuration" "this" {
  for_each = local.regions

  region                           = each.key
  detector_id                      = aws_guardduty_detector.this[each.key].id
  auto_enable_organization_members = "ALL"
}

resource "aws_guardduty_organization_configuration_feature" "this" {
  for_each = local.guardduty_feature_matrix

  region      = each.value.region
  detector_id = aws_guardduty_detector.this[each.value.region].id
  name        = each.value.name
  auto_enable = "ALL"

  dynamic "additional_configuration" {
    for_each = local.guardduty_features[each.value.name]

    content {
      name        = additional_configuration.value
      auto_enable = "ALL"
    }
  }

  depends_on = [aws_guardduty_organization_configuration.this]
}

# ---------------------------------------------------------------------------------------------------
# Security Hub (CSPM): central configuration from the home region, one policy for the whole org
# ---------------------------------------------------------------------------------------------------
resource "aws_securityhub_finding_aggregator" "this" {
  region            = var.home_region
  linking_mode      = length(local.linked_regions) == 0 ? "NO_REGIONS" : "SPECIFIED_REGIONS"
  specified_regions = length(local.linked_regions) == 0 ? null : local.linked_regions
}

resource "aws_securityhub_organization_configuration" "this" {
  region                = var.home_region
  auto_enable           = false
  auto_enable_standards = "NONE"

  organization_configuration {
    configuration_type = "CENTRAL"
  }

  depends_on = [aws_securityhub_finding_aggregator.this]
}

resource "aws_securityhub_configuration_policy" "baseline" {
  region      = var.home_region
  name        = "${var.entity_id}-baseline"
  description = "AWS Foundational Security Best Practices + CIS 3.0 for every account of the entity"

  configuration_policy {
    service_enabled       = true
    enabled_standard_arns = local.securityhub_standards

    security_controls_configuration {
      disabled_control_identifiers = var.securityhub_disabled_controls
    }
  }

  depends_on = [aws_securityhub_organization_configuration.this]
}

resource "aws_securityhub_configuration_policy_association" "root" {
  region    = var.home_region
  target_id = var.organization_root_id
  policy_id = aws_securityhub_configuration_policy.baseline.id
}

# ---------------------------------------------------------------------------------------------------
# AWS Config: organization aggregator (recorders live in each account, modules/account-baseline)
# ---------------------------------------------------------------------------------------------------
resource "aws_iam_role" "config_aggregator" {
  name = "platform-config-aggregator"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "config.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "config_aggregator" {
  role       = aws_iam_role.config_aggregator.name
  policy_arn = "arn:${local.p}:iam::aws:policy/service-role/AWSConfigRoleForOrganizations"
}

resource "aws_config_configuration_aggregator" "organization" {
  region = var.home_region
  name   = "${var.entity_id}-organization"

  organization_aggregation_source {
    all_regions = false
    regions     = sort(var.allowed_regions)
    role_arn    = aws_iam_role.config_aggregator.arn
  }

  depends_on = [aws_iam_role_policy_attachment.config_aggregator]
}

# ---------------------------------------------------------------------------------------------------
# IAM Access Analyzer: the organization is the zone of trust (ADR-0005), plus unused access findings
# ---------------------------------------------------------------------------------------------------
resource "aws_accessanalyzer_analyzer" "external_access" {
  for_each = local.regions

  region        = each.key
  analyzer_name = "${var.entity_id}-external-access"
  type          = "ORGANIZATION"
}

resource "aws_accessanalyzer_analyzer" "unused_access" {
  region        = var.home_region
  analyzer_name = "${var.entity_id}-unused-access"
  type          = "ORGANIZATION_UNUSED_ACCESS"

  configuration {
    unused_access {
      unused_access_age = var.unused_access_age_days
    }
  }
}
