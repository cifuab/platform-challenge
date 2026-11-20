output "bucket_name" {
  description = "WORM archive bucket for the org trail and Config."
  value       = aws_s3_bucket.audit.id
}

output "bucket_arn" {
  description = "ARN of the archive bucket."
  value       = aws_s3_bucket.audit.arn
}

output "kms_key_arn" {
  description = "KMS key encrypting the archive (Config delivery channels use it too)."
  value       = aws_kms_key.audit.arn
}

output "trail_arn" {
  description = "Organization trail ARN."
  value       = aws_cloudtrail.org.arn
}

output "athena_workgroup" {
  description = "Athena workgroup for auditors."
  value       = aws_athena_workgroup.audit.name
}

output "config_s3_key_prefix" {
  description = "Prefix that account-baseline uses for Config delivery."
  value       = "config"
}
