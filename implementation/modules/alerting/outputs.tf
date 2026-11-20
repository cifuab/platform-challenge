output "bus_arn" {
  description = "ARN of the entity alert bus (forwarding target for every account)."
  value       = aws_cloudwatch_event_bus.alerts.arn
}

output "bus_name" {
  description = "Name of the entity alert bus."
  value       = aws_cloudwatch_event_bus.alerts.name
}

output "topic_arns" {
  description = "Severity => SNS topic ARN."
  value       = { for severity, topic in aws_sns_topic.severity : severity => topic.arn }
}

output "rules" {
  description = "Alert id => { rule name, severity }, for the on-call documentation."
  value       = { for id, alert in var.alert_catalog : id => { rule = aws_cloudwatch_event_rule.alert[id].name, severity = alert.severity } }
}
