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

variable "account_name" {
  description = "Blueprint name of the account this baseline is applied to."
  type        = string

  validation {
    condition     = contains(["management", "security", "log-archive", "backup", "staging", "prod"], var.account_name)
    error_message = "account_name must be one of management, security, log-archive, backup, staging or prod."
  }
}

variable "account_id" {
  description = "Id of the account this baseline is applied to."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "account_id must be a 12-digit account id."
  }
}

variable "backup_account_id" {
  description = "Backup account id: it may read local recovery points to copy them into the central vault."
  type        = string
}

variable "home_region" {
  description = "Home region of the entity."
  type        = string
}

variable "allowed_regions" {
  description = "Approved regions: Config recording, EBS encryption and event forwarding run in each of them."
  type        = list(string)

  validation {
    condition     = length(var.allowed_regions) > 0 && contains(var.allowed_regions, var.home_region)
    error_message = "allowed_regions must be non-empty and contain home_region."
  }
}

variable "global_events_region" {
  description = "Region where global-service and sign-in events are delivered; only the management account forwards from it."
  type        = string
  default     = "us-east-1"
}

variable "management_watch_regions" {
  description = "Regions enabled by default in every AWS account. The management account (outside SCPs) forwards alerts marked every_region from all of them, because sign-ins are recorded in the region where they happen."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for region in var.management_watch_regions : can(regex("^[a-z]{2}-[a-z]+-[0-9]$", region))])
    error_message = "management_watch_regions must be region codes."
  }
}

variable "alert_bus_arn" {
  description = "ARN of the entity alert bus (modules/alerting)."
  type        = string
}

variable "alert_catalog" {
  description = "The alerts map of alerts/alert-catalog.yaml, with event_pattern JSON-encoded (same input as modules/alerting)."
  type = map(object({
    severity      = string
    summary       = string
    runbook       = string
    event_pattern = string
    forward = object({
      accounts         = list(string)
      global           = bool
      every_region     = optional(bool, false)
      home_region_only = optional(bool, false)
    })
  }))
}

variable "config_delivery" {
  description = "Where AWS Config delivers snapshots and history (modules/audit-trail)."
  type = object({
    bucket_name   = string
    s3_key_prefix = string
    kms_key_arn   = string
  })
}

variable "github" {
  description = "GitHub org and product repositories allowed to deploy (workload accounts only)."
  type = object({
    org           = string
    product_repos = list(string)
  })
}

variable "backup" {
  description = "Local vault and role referenced by the org backup policy (workload accounts only)."
  type = object({
    local_vault_name = string
    role_name        = string
  })
}
