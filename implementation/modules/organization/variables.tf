variable "entity_id" {
  description = "Short, stable entity id from entity.yaml (used in account names)."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,7}$", var.entity_id))
    error_message = "entity_id must be 2-8 lowercase letters or digits, starting with a letter."
  }
}

variable "partition" {
  description = "AWS partition used to build ARNs."
  type        = string
  default     = "aws"
}

variable "management_account_id" {
  description = "Management account (home of platform-plan, the only principal platform-readonly trusts)."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.management_account_id))
    error_message = "management_account_id must be a 12-digit account id."
  }
}

variable "home_region" {
  description = "Home region of the entity (Identity Center, Security Hub aggregation, alert bus)."
  type        = string
}

variable "allowed_regions" {
  description = "Regions approved for this entity. GuardDuty delegated administration is set up in each of them."
  type        = list(string)

  validation {
    condition     = length(var.allowed_regions) > 0 && length(distinct(var.allowed_regions)) == length(var.allowed_regions)
    error_message = "allowed_regions must be a non-empty list without duplicates."
  }
}

variable "accounts" {
  description = "Member accounts from catalog/blueprint.yaml: name => { ou, email }. Emails are computed by Terragrunt from entity.yaml."
  type = map(object({
    ou    = string
    email = string
  }))

  validation {
    condition     = alltrue([for account in values(var.accounts) : contains(["Security", "NonProd", "Prod"], account.ou)])
    error_message = "Every account's ou must be one of Security, NonProd or Prod."
  }

  validation {
    condition     = length(setsubtract(["security", "log-archive", "backup"], keys(var.accounts))) == 0
    error_message = "The blueprint requires the security, log-archive and backup accounts."
  }

  validation {
    condition     = length(distinct([for account in values(var.accounts) : lower(account.email)])) == length(var.accounts)
    error_message = "Account emails must be unique: an email can only ever belong to one AWS account."
  }

  validation {
    condition = alltrue([
      for account in values(var.accounts) :
      length(account.email) <= 64 && can(regex("^[^@\\s]+@([a-z0-9-]+\\.)+[a-z]{2,}$", account.email))
    ])
    error_message = "Account emails must be valid addresses of at most 64 characters (AWS Organizations limit)."
  }
}

variable "platform_admin_role_name" {
  description = "Role that Organizations creates in every new account. Only the platform pipeline and break-glass may assume it (SCP-protected)."
  type        = string
  default     = "platform-org-admin"

  validation {
    condition     = startswith(var.platform_admin_role_name, "platform-")
    error_message = "The pipeline role must be in the SCP-protected platform-* namespace."
  }
}
