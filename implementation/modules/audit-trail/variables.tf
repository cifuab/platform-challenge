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

variable "organization_id" {
  description = "Organization id; only this org's CloudTrail and Config may write to the archive."
  type        = string

  validation {
    condition     = can(regex("^o-[a-z0-9]{10,32}$", var.organization_id))
    error_message = "organization_id must look like o-xxxxxxxxxx."
  }
}

variable "home_region" {
  description = "Home region: the org trail and the archive live here."
  type        = string
}

variable "management_account_id" {
  description = "Management account id (owner of the organization trail)."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.management_account_id))
    error_message = "management_account_id must be a 12-digit account id."
  }
}

variable "log_archive_account_id" {
  description = "Account that owns the archive bucket and its KMS key."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.log_archive_account_id))
    error_message = "log_archive_account_id must be a 12-digit account id."
  }
}

variable "account_ids" {
  description = "Every account id of the entity (management included), used for Athena partition projection and to recognise human sessions in data events."
  type        = list(string)

  validation {
    condition     = length(var.account_ids) > 0 && alltrue([for id in var.account_ids : can(regex("^[0-9]{12}$", id))])
    error_message = "account_ids must be a non-empty list of 12-digit account ids."
  }
}

variable "state_bucket_name" {
  description = "Terraform state bucket of the entity (implementation/bootstrap). Every write to it is logged as a data event."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.state_bucket_name))
    error_message = "state_bucket_name must be a valid S3 bucket name."
  }
}

variable "query_regions" {
  description = "Regions exposed to Athena (approved regions + us-east-1 for global events). Add others to investigate attempts in denied regions."
  type        = list(string)
}

variable "object_lock_mode" {
  description = "COMPLIANCE for every real entity; GOVERNANCE only for the synthetic canary (enforced by the entity schema)."
  type        = string

  validation {
    condition     = contains(["COMPLIANCE", "GOVERNANCE"], var.object_lock_mode)
    error_message = "object_lock_mode must be COMPLIANCE or GOVERNANCE."
  }
}

variable "retention_years" {
  description = "Default Object Lock retention. In COMPLIANCE mode it can never be shortened (ADR-0003)."
  type        = number

  validation {
    condition     = var.retention_years >= 1 && var.retention_years <= 10 && floor(var.retention_years) == var.retention_years
    error_message = "retention_years must be a whole number between 1 and 10."
  }
}

variable "delivery_gap_minutes" {
  description = "Page (SEV1) when no log object has been delivered for this long."
  type        = number
  default     = 60
}

variable "athena_projection_start" {
  description = "First day exposed by Athena partition projection (yyyy/MM/dd)."
  type        = string
  default     = "2026/01/01"
}
