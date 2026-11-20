locals {
  p          = var.partition
  bus_name   = "${var.entity_id}-platform-alerts"
  severities = toset(["SEV1", "SEV2", "SEV3"])

  # Stands in for the secret when plans run without it; ignore_changes keeps it out of real topics.
  pagerduty_placeholder = "https://events.pagerduty.com/integration/plan-without-secret/enqueue"

  rule_arn_pattern = "arn:${local.p}:events:${var.home_region}:${var.security_account_id}:rule/${local.bus_name}/platform-*"

  # The message is built from event metadata only. No detail payload, so no customer data leaves the
  # entity through paging (ADR-0007).
  input_paths = {
    id         = "$.id"
    time       = "$.time"
    account    = "$.account"
    region     = "$.region"
    detailType = "$.detail-type"
    source     = "$.source"
    resources  = "$.resources"
  }
}

resource "aws_kms_key" "alerts" {
  description             = "${var.entity_id} alert topics and dead-letter queue"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "SecurityAccountAdministersTheKeyThroughIam"
        Effect    = "Allow"
        Principal = { AWS = "arn:${local.p}:iam::${var.security_account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "EventBridgeAndCloudWatchPublishEncryptedAlerts"
        Effect    = "Allow"
        Principal = { Service = ["events.amazonaws.com", "cloudwatch.amazonaws.com"] }
        Action    = ["kms:Decrypt", "kms:GenerateDataKey*"]
        Resource  = "*"
        Condition = { StringEquals = { "aws:SourceAccount" = var.security_account_id } }
      },
    ]
  })
}

resource "aws_kms_alias" "alerts" {
  name          = "alias/platform-alerts"
  target_key_id = aws_kms_key.alerts.key_id
}

# ---------------------------------------------------------------------------------------------------
# Entity alert bus: every account forwards catalog events here (modules/account-baseline)
# ---------------------------------------------------------------------------------------------------
resource "aws_cloudwatch_event_bus" "alerts" {
  name = local.bus_name
}

resource "aws_cloudwatch_event_bus_policy" "alerts" {
  event_bus_name = aws_cloudwatch_event_bus.alerts.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AcceptEventsFromThisEntityOnly"
      Effect    = "Allow"
      Principal = "*"
      Action    = "events:PutEvents"
      Resource  = aws_cloudwatch_event_bus.alerts.arn
      Condition = { StringEquals = { "aws:PrincipalOrgID" = var.organization_id } }
    }]
  })
}

# ---------------------------------------------------------------------------------------------------
# One encrypted topic per severity
# ---------------------------------------------------------------------------------------------------
resource "aws_sns_topic" "severity" {
  for_each = local.severities

  name              = "${var.entity_id}-${lower(each.key)}"
  kms_master_key_id = aws_kms_key.alerts.arn
}

resource "aws_sns_topic_policy" "severity" {
  for_each = local.severities

  arn = aws_sns_topic.severity[each.key].arn
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "PlatformRulesAndAlarmsPublish"
        Effect    = "Allow"
        Principal = { Service = ["events.amazonaws.com", "cloudwatch.amazonaws.com"] }
        Action    = "sns:Publish"
        Resource  = aws_sns_topic.severity[each.key].arn
        Condition = { StringEquals = { "aws:SourceAccount" = var.security_account_id } }
      },
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = ["sns:Publish", "sns:Subscribe"]
        Resource  = aws_sns_topic.severity[each.key].arn
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      },
    ]
  })
}

resource "aws_sns_topic_subscription" "pagerduty" {
  for_each = var.pagerduty_enabled ? toset(["SEV1"]) : toset([])

  topic_arn              = aws_sns_topic.severity[each.key].arn
  protocol               = "https"
  endpoint               = coalesce(var.pagerduty_endpoint, local.pagerduty_placeholder)
  endpoint_auto_confirms = true

  lifecycle {
    # Plans and drift checks run without the secret. The real endpoint is set by an apply and
    # rotated on purpose (alerting.pagerduty_rotation), never replaced by a plan-time value.
    ignore_changes       = [endpoint]
    replace_triggered_by = [terraform_data.pagerduty_rotation]

    precondition {
      condition     = !var.require_pagerduty_endpoint || try(length(var.pagerduty_endpoint) > 0, false)
      error_message = "Applies need the PagerDuty endpoint (GitHub Environment secret PAGERDUTY_ENDPOINT): refusing to create SEV1 paging with a placeholder."
    }
  }
}

# Bumping alerting.pagerduty_rotation in entity.yaml (after updating the secret) replaces the
# subscription with the new endpoint. Removing or replacing it needs an Allow-Destroy trailer
# (scripts/plan_guard.py), so SEV1 paging can't disappear silently.
resource "terraform_data" "pagerduty_rotation" {
  input = var.pagerduty_rotation
}

# A team mailbox on every severity: the only route for SEV2/SEV3, and a second path for SEV1 if the
# paging integration fails.
resource "aws_sns_topic_subscription" "email" {
  for_each = local.severities

  topic_arn = aws_sns_topic.severity[each.key].arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# ---------------------------------------------------------------------------------------------------
# One rule per catalog alert, routed by severity, with a dead-letter queue for failed deliveries
# ---------------------------------------------------------------------------------------------------
resource "aws_cloudwatch_event_rule" "alert" {
  for_each = var.alert_catalog

  name           = "platform-${each.key}"
  description    = substr("${each.value.severity}: ${each.value.summary}", 0, 512)
  event_bus_name = aws_cloudwatch_event_bus.alerts.name
  event_pattern  = each.value.event_pattern
}

resource "aws_cloudwatch_event_target" "alert" {
  for_each = var.alert_catalog

  rule           = aws_cloudwatch_event_rule.alert[each.key].name
  event_bus_name = aws_cloudwatch_event_bus.alerts.name
  target_id      = "sns-${lower(each.value.severity)}"
  arn            = aws_sns_topic.severity[each.value.severity].arn

  input_transformer {
    input_paths = local.input_paths
    input_template = format(
      "{\"alert\":%s,\"severity\":%s,\"entity\":%s,\"summary\":%s,\"runbook\":%s,\"account\":<account>,\"region\":<region>,\"time\":<time>,\"event_id\":<id>,\"source\":<source>,\"detail_type\":<detailType>,\"resources\":<resources>}",
      jsonencode(each.key),
      jsonencode(each.value.severity),
      jsonencode(var.entity_id),
      jsonencode(each.value.summary),
      jsonencode("${var.runbook_base_url}/${each.value.runbook}"),
    )
  }

  retry_policy {
    maximum_event_age_in_seconds = 3600
    maximum_retry_attempts       = 10
  }

  dead_letter_config {
    arn = aws_sqs_queue.dead_letter.arn
  }
}

resource "aws_sqs_queue" "dead_letter" {
  name                      = "${var.entity_id}-alert-delivery-failures"
  message_retention_seconds = 1209600
  kms_master_key_id         = aws_kms_key.alerts.arn
}

resource "aws_sqs_queue_policy" "dead_letter" {
  queue_url = aws_sqs_queue.dead_letter.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AlertRulesParkUndeliveredAlerts"
      Effect    = "Allow"
      Principal = { Service = "events.amazonaws.com" }
      Action    = "sqs:SendMessage"
      Resource  = aws_sqs_queue.dead_letter.arn
      Condition = { ArnLike = { "aws:SourceArn" = local.rule_arn_pattern } }
    }]
  })
}

# Who watches the watchers: if alerts can't be delivered, page through the alarm path directly.
resource "aws_cloudwatch_metric_alarm" "undelivered_alerts" {
  alarm_name          = "platform-alert-delivery-failures"
  alarm_description   = "Alerts of ${var.entity_id} could not be delivered to SNS. Runbook: ${var.runbook_base_url}/alert-delivery-failures.md"
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.severity["SEV1"].arn]

  dimensions = {
    QueueName = aws_sqs_queue.dead_letter.name
  }
}
