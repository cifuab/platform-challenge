output "instance_arn" {
  description = "Identity Center instance ARN."
  value       = local.instance_arn
}

output "permission_set_arns" {
  description = "Permission set name => ARN."
  value       = { for name, set in aws_ssoadmin_permission_set.this : name => set.arn }
}

output "assignment_matrix" {
  description = "Who gets which permission set in which account (for the quarterly access review)."
  value       = { for key, assignment in local.assignments : key => { group = var.group_names[assignment.group], permission_set = assignment.permission_set, account = assignment.account } }
}

output "break_glass_user_arns" {
  description = "Break-glass users (alerting matches their sign-ins)."
  value       = [for user in aws_iam_user.break_glass : user.arn]
}
