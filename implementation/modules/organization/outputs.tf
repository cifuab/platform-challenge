output "organization_id" {
  description = "Organization id (o-...). This is the entity boundary used by RCPs and bucket policies."
  value       = aws_organizations_organization.this.id
}

output "organization_arn" {
  description = "Organization ARN."
  value       = aws_organizations_organization.this.arn
}

output "management_account_id" {
  description = "Management (payer) account id."
  value       = aws_organizations_organization.this.master_account_id
}

output "root_id" {
  description = "Root id (r-...), the attachment point for org-wide policies."
  value       = local.root_id
}

output "ou_ids" {
  description = "OU name => OU id."
  value       = local.ou_ids
}

output "account_ids" {
  description = "Blueprint account name => account id."
  value       = { for name, account in aws_organizations_account.this : name => account.id }
}

output "accounts" {
  description = "Blueprint account name => { id, ou, email }."
  value = {
    for name, account in aws_organizations_account.this : name => {
      id    = account.id
      ou    = var.accounts[name].ou
      email = account.email
    }
  }
}
