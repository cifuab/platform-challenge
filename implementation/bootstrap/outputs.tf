output "state_bucket" {
  description = "Terraform state bucket of the entity (root.hcl derives the same name)."
  value       = aws_s3_bucket.state.id
}

output "plan_role_arn" {
  description = "Role assumed by pull-request plans and drift checks (GitHub secret/variable AWS_PLAN_ROLE_ARN)."
  value       = aws_iam_role.plan.arn
}

output "apply_role_arn" {
  description = "Role assumed by applies from the <entity>-apply environment (AWS_APPLY_ROLE_ARN)."
  value       = aws_iam_role.apply.arn
}
