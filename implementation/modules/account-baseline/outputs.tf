output "deploy_role_arns" {
  description = "Product repository => deploy role ARN (empty outside workload accounts). The day-1 contract with product teams."
  value       = { for repo, role in aws_iam_role.deploy : repo => role.arn }
}

output "forwarding_rules" {
  description = "<alert>/<region> keys of the forwarding rules created in this account."
  value       = sort(keys(aws_cloudwatch_event_rule.forward))
}

output "local_backup_vault" {
  description = "Local backup vault name (workload accounts only)."
  value       = one([for vault in aws_backup_vault.local : vault.name])
}

output "platform_readonly_role_arn" {
  description = "Role the platform plan pipeline assumes in this account."
  value       = aws_iam_role.platform_readonly.arn
}
