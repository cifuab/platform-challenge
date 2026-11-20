variable "entity_id" {
  description = "Short, stable entity id from entity.yaml."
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

variable "accounts" {
  description = "Every account of the entity, management included: name => { id, ou }. ou is Management, Security, NonProd or Prod."
  type = map(object({
    id = string
    ou = string
  }))

  validation {
    condition     = alltrue([for account in values(var.accounts) : contains(["Management", "Security", "NonProd", "Prod"], account.ou)])
    error_message = "Every account's ou must be Management, Security, NonProd or Prod."
  }

  validation {
    condition     = alltrue([for account in values(var.accounts) : can(regex("^[0-9]{12}$", account.id))])
    error_message = "Account ids must be 12 digits."
  }

  validation {
    condition     = contains(keys(var.accounts), "log-archive")
    error_message = "The log-archive account is required (auditors work there)."
  }
}

variable "group_names" {
  description = "Display names of the IdP groups synced to Identity Center through SCIM."
  type = object({
    readonly        = string
    developers      = string
    platform_admins = string
    security        = string
    auditors        = string
  })
}

variable "audit" {
  description = "Audit trail resources the Auditor permission set may use (outputs of modules/audit-trail)."
  type = object({
    account_id          = string
    region              = string
    bucket_name         = string
    results_bucket_name = string
    kms_key_arn         = string
    athena_workgroup    = string
    glue_database       = string
  })
}

variable "break_glass_users" {
  description = "Break-glass IAM users in the management account. Passwords and hardware MFA are set in a recorded ceremony, never by Terraform."
  type        = list(string)
  default     = ["break-glass-1", "break-glass-2"]

  validation {
    condition     = length(var.break_glass_users) >= 2 && length(var.break_glass_users) <= 3 && alltrue([for name in var.break_glass_users : startswith(name, "break-glass-")])
    error_message = "Keep 2 or 3 break-glass users, named break-glass-* (alerts and queries match that prefix)."
  }
}
