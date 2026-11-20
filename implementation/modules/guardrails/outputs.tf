output "scp_ids" {
  description = "SCP name => policy id."
  value       = { for name, policy in aws_organizations_policy.scp : name => policy.id }
}

output "policy_ids" {
  description = "Non-SCP policy name => policy id (RCP, declarative, AI opt-out, tag, backup)."
  value       = { for name, policy in aws_organizations_policy.other : name => policy.id }
}

output "policy_sizes" {
  description = "Policy name => minified size in characters, for the PR summary (limits: SCP 10,240; RCP 5,120)."
  value = merge(
    { for name, policy in aws_organizations_policy.scp : "scp-${name}" => length(policy.content) },
    { for name, policy in aws_organizations_policy.other : name => length(policy.content) },
  )
}
