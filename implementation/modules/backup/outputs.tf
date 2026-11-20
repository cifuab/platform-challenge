output "central_vault_arn" {
  description = "ARN of the locked central vault (copy target of the org backup policy)."
  value       = aws_backup_vault.central.arn
}

output "central_vault_name" {
  description = "Name of the central vault."
  value       = aws_backup_vault.central.name
}

output "restore_testing_plan" {
  description = "Name of the weekly restore testing plan."
  value       = aws_backup_restore_testing_plan.weekly.name
}

output "reports_bucket" {
  description = "Bucket receiving restore and backup job reports (evidence)."
  value       = aws_s3_bucket.reports.id
}
