output "guardduty_detector_ids" {
  description = "Region => GuardDuty detector id (delegated administrator)."
  value       = { for region, detector in aws_guardduty_detector.this : region => detector.id }
}

output "securityhub_configuration_policy_id" {
  description = "Security Hub central configuration policy applied to the whole organization."
  value       = aws_securityhub_configuration_policy.baseline.id
}

output "config_aggregator_arn" {
  description = "Organization-wide AWS Config aggregator."
  value       = aws_config_configuration_aggregator.organization.arn
}

output "access_analyzer_arns" {
  description = "Region => organization access analyzer ARN."
  value       = { for region, analyzer in aws_accessanalyzer_analyzer.external_access : region => analyzer.arn }
}
