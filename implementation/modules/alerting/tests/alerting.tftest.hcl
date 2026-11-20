mock_provider "aws" {
  override_during = plan
}

override_resource {
  target          = aws_kms_key.alerts
  override_during = plan
  values = {
    arn    = "arn:aws:kms:eu-central-1:222222222222:key/11111111-2222-3333-4444-555555555555"
    key_id = "11111111-2222-3333-4444-555555555555"
  }
}

override_resource {
  target          = aws_sns_topic.severity
  override_during = plan
  values          = { arn = "arn:aws:sns:eu-central-1:222222222222:de-sev" }
}

override_resource {
  target          = aws_sqs_queue.dead_letter
  override_during = plan
  values = {
    arn  = "arn:aws:sqs:eu-central-1:222222222222:de-alert-delivery-failures"
    name = "de-alert-delivery-failures"
  }
}

override_resource {
  target          = aws_cloudwatch_event_bus.alerts
  override_during = plan
  values = {
    arn  = "arn:aws:events:eu-central-1:222222222222:event-bus/de-platform-alerts"
    name = "de-platform-alerts"
  }
}

variables {
  entity_id           = "de"
  organization_id     = "o-exampleorg1"
  home_region         = "eu-central-1"
  security_account_id = "222222222222"
  alert_email         = "platform-alerts@de.example.com"
  # The real catalog, encoded exactly as root.hcl does it.
  alert_catalog = {
    for id, alert in yamldecode(file("../../alerts/alert-catalog.yaml")).alerts :
    id => merge(alert, { event_pattern = jsonencode(alert.event_pattern) })
  }
}

run "every_catalog_alert_becomes_a_routed_rule" {
  command = plan

  assert {
    condition     = length(aws_cloudwatch_event_rule.alert) == length(var.alert_catalog)
    error_message = "Every alert in the catalog must have a rule."
  }

  assert {
    condition     = alltrue([for id, rule in aws_cloudwatch_event_rule.alert : rule.name == "platform-${id}" && rule.event_bus_name == "de-platform-alerts"])
    error_message = "Rules live on the entity alert bus, in the SCP-protected platform-* namespace."
  }

  assert {
    condition     = alltrue([for id, target in aws_cloudwatch_event_target.alert : target.target_id == "sns-${lower(var.alert_catalog[id].severity)}"])
    error_message = "Each alert is routed to the topic of its severity."
  }

  assert {
    condition     = alltrue([for target in aws_cloudwatch_event_target.alert : target.dead_letter_config[0].arn == "arn:aws:sqs:eu-central-1:222222222222:de-alert-delivery-failures"])
    error_message = "Undeliverable alerts land in the dead-letter queue instead of disappearing."
  }
}

run "alerts_carry_metadata_and_a_runbook_never_the_payload" {
  command = plan

  assert {
    condition     = alltrue([for target in aws_cloudwatch_event_target.alert : !contains(keys(target.input_transformer[0].input_paths), "detail") && !strcontains(target.input_transformer[0].input_template, "$.detail")])
    error_message = "Alert messages must not include the event detail (it may contain customer data)."
  }

  assert {
    condition     = strcontains(aws_cloudwatch_event_target.alert["guardduty-high"].input_transformer[0].input_template, "\"runbook\":\"https://github.com/example-org/entity-factory/blob/main/implementation/docs/runbooks/guardduty-high-finding.md\"")
    error_message = "Every alert links its runbook."
  }

  assert {
    condition     = can(jsondecode(replace(replace(aws_cloudwatch_event_target.alert["root-activity"].input_transformer[0].input_template, "/<[a-zA-Z]+>/", "\"x\""), "\\n", "")))
    error_message = "The input template must be valid JSON once placeholders are filled."
  }
}

run "bus_and_topics_only_trust_this_entity" {
  command = plan

  assert {
    condition     = jsondecode(aws_cloudwatch_event_bus_policy.alerts.policy).Statement[0].Condition.StringEquals["aws:PrincipalOrgID"] == "o-exampleorg1"
    error_message = "Only accounts of this entity may put events on the alert bus."
  }

  assert {
    condition     = alltrue([for topic in aws_sns_topic.severity : topic.kms_master_key_id != null])
    error_message = "Alert topics are encrypted."
  }

  assert {
    condition     = toset(keys(aws_sns_topic.severity)) == toset(["SEV1", "SEV2", "SEV3"])
    error_message = "One topic per severity."
  }

  assert {
    condition     = length(aws_sns_topic_subscription.pagerduty) == 0
    error_message = "PagerDuty is only subscribed when enabled in entity.yaml."
  }

  assert {
    condition     = toset([for sub in aws_sns_topic_subscription.email : sub.topic_arn]) == toset(["arn:aws:sns:eu-central-1:222222222222:de-sev"]) && length(aws_sns_topic_subscription.email) == 3
    error_message = "Every severity topic has a subscriber: SEV2 and SEV3 must reach a human, and SEV1 gets a second path."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.undelivered_alerts.alarm_actions == toset(["arn:aws:sns:eu-central-1:222222222222:de-sev"])
    error_message = "Delivery failures page through the alarm path, bypassing the broken rule path."
  }
}

run "pagerduty_pages_sev1_only" {
  command = plan

  variables {
    pagerduty_enabled          = true
    pagerduty_endpoint         = "https://events.eu.pagerduty.com/integration/0000000000000000/enqueue"
    require_pagerduty_endpoint = true
  }

  assert {
    condition     = toset(keys(aws_sns_topic_subscription.pagerduty)) == toset(["SEV1"])
    error_message = "Only SEV1 pages."
  }
}

run "plans_without_the_secret_keep_paging" {
  command = plan

  # PR plans and the nightly drift check have no access to the secret.
  variables {
    pagerduty_enabled = true
  }

  assert {
    condition     = toset(keys(aws_sns_topic_subscription.pagerduty)) == toset(["SEV1"])
    error_message = "Without the secret, plans must still keep the SEV1 subscription (the flag comes from entity.yaml, not from the secret)."
  }
}

run "applies_refuse_to_page_into_a_placeholder" {
  command = plan

  variables {
    pagerduty_enabled          = true
    require_pagerduty_endpoint = true
  }

  expect_failures = [aws_sns_topic_subscription.pagerduty]
}

run "rejects_unknown_severity" {
  command = plan

  variables {
    alert_catalog = {
      bogus = {
        severity      = "SEV0"
        summary       = "x"
        runbook       = "x.md"
        event_pattern = "{\"source\":[\"aws.guardduty\"]}"
        forward       = { accounts = ["security"], global = false }
      }
    }
  }

  expect_failures = [var.alert_catalog]
}
