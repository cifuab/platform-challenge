variable "entity_id" {
  description = "Short, stable entity id from entity.yaml (used in policy names)."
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

variable "organization_id" {
  description = "Organization id of this entity. It is the data perimeter boundary for the RCP."
  type        = string

  validation {
    condition     = can(regex("^o-[a-z0-9]{10,32}$", var.organization_id))
    error_message = "organization_id must look like o-xxxxxxxxxx."
  }
}

variable "management_account_id" {
  description = "Management account of this entity: home of platform-plan, platform-apply and the break-glass users, the only principals the role-trust RCP lets into platform roles."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.management_account_id))
    error_message = "management_account_id must be a 12-digit account id."
  }
}

variable "platform_admin_role_name" {
  description = "Role that Organizations creates in every account (modules/organization) and the apply pipeline assumes."
  type        = string
  default     = "platform-org-admin"

  validation {
    condition     = startswith(var.platform_admin_role_name, "platform-")
    error_message = "The admin role must live in the SCP-protected platform-* namespace."
  }
}

variable "root_id" {
  description = "Root id (r-...) where org-wide policies are attached."
  type        = string

  validation {
    condition     = can(regex("^r-[0-9a-z]{4,32}$", var.root_id))
    error_message = "root_id must look like r-xxxx."
  }
}

variable "ou_ids" {
  description = "OU ids from modules/organization."
  type = object({
    Security  = string
    Workloads = string
    NonProd   = string
    Prod      = string
    Suspended = string
  })
}

variable "home_region" {
  description = "Home region of the entity."
  type        = string
}

variable "allowed_regions" {
  description = "Regions approved by Compliance. The residency SCP denies everything else, for every principal."
  type        = list(string)

  validation {
    condition     = length(var.allowed_regions) > 0 && alltrue([for region in var.allowed_regions : can(regex("^[a-z]{2}-[a-z]+-[0-9]$", region))])
    error_message = "allowed_regions must be a non-empty list of region codes."
  }
}

variable "platform_role_name_pattern" {
  description = "Name pattern of the platform roles that may change security tooling and other platform roles."
  type        = string
  default     = "platform-*"

  validation {
    condition     = var.platform_role_name_pattern == "platform-*"
    error_message = "The platform role namespace is part of the contract with modules/account-baseline and the alert catalog; change it with an ADR."
  }
}

variable "backup" {
  description = "Org backup policy settings: vault and role names created by modules/backup and modules/account-baseline, and retention from entity.yaml."
  type = object({
    backup_account_id  = string
    local_vault_name   = string
    central_vault_name = string
    role_name          = string
    critical = object({
      local_days   = number
      central_days = number
    })
    standard = object({
      local_days   = number
      central_days = number
    })
  })

  validation {
    condition     = can(regex("^[0-9]{12}$", var.backup.backup_account_id))
    error_message = "backup.backup_account_id must be a 12-digit account id."
  }

  validation {
    condition = alltrue([
      for tier in [var.backup.critical, var.backup.standard] : tier.central_days >= tier.local_days
    ])
    error_message = "The central copy must be kept at least as long as the local one (it is the last line of defence)."
  }

  validation {
    condition     = var.backup.critical.local_days <= 35
    error_message = "Critical backups use continuous backups, whose recovery points are limited to 35 days."
  }
}

variable "guardrail_help_url" {
  description = "Link shown in EC2 declarative policy errors so engineers know where to go."
  type        = string
  default     = "https://github.com/example-org/entity-factory/blob/main/implementation/docs/runbooks/guardrail-denied.md"
}
