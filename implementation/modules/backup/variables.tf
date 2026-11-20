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
  description = "Only accounts of this organization may copy recovery points into the central vault."
  type        = string

  validation {
    condition     = can(regex("^o-[a-z0-9]{10,32}$", var.organization_id))
    error_message = "organization_id must look like o-xxxxxxxxxx."
  }
}

variable "allowed_regions" {
  description = "Approved regions covered by the backup job report."
  type        = list(string)
}

variable "backup_account_id" {
  description = "Account id of the backup account (where this module runs)."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.backup_account_id))
    error_message = "backup_account_id must be a 12-digit account id."
  }
}

variable "workloads_ou_id" {
  description = "Workloads OU: the backup job report covers every account under it."
  type        = string

  validation {
    condition     = can(regex("^ou-[0-9a-z]{4,32}-[a-z0-9]{8,32}$", var.workloads_ou_id))
    error_message = "workloads_ou_id must look like ou-xxxx-xxxxxxxx."
  }
}

variable "central_vault_name" {
  description = "Name of the central vault; must match the copy target of the org backup policy (modules/guardrails)."
  type        = string
}

variable "lock_mode" {
  description = "COMPLIANCE for every real entity (Vault Lock can't be removed after the grace period); GOVERNANCE for the canary. Also the Object Lock mode of the evidence reports."
  type        = string

  validation {
    condition     = contains(["COMPLIANCE", "GOVERNANCE"], var.lock_mode)
    error_message = "lock_mode must be COMPLIANCE or GOVERNANCE."
  }
}

variable "evidence_retention_years" {
  description = "Object Lock retention of the restore and backup reports: the same as the audit trail (entity.yaml log_retention_years)."
  type        = number

  validation {
    condition     = var.evidence_retention_years >= 1 && var.evidence_retention_years <= 10 && floor(var.evidence_retention_years) == var.evidence_retention_years
    error_message = "evidence_retention_years must be a whole number between 1 and 10."
  }
}

variable "lock" {
  description = "Vault Lock bounds. Every central copy retention from entity.yaml must be within them."
  type = object({
    min_retention_days = number
    max_retention_days = number
  })
  default = {
    min_retention_days = 7
    max_retention_days = 3650
  }

  validation {
    condition     = var.lock.min_retention_days >= 1 && var.lock.min_retention_days <= var.lock.max_retention_days
    error_message = "lock.min_retention_days must be at least 1 and not above lock.max_retention_days."
  }
}

variable "central_retention_days" {
  description = "Retention of the central copies per backup tier (from entity.yaml compliance.backup.*.central_days). Checked against the Vault Lock bounds."
  type        = map(number)
}

variable "restore_test_resource_types" {
  description = "Resource types restored every week. S3 needs no networking; RDS/Aurora join when the networking baseline exists (ADR-0006)."
  type        = list(string)
  default     = ["S3"]

  validation {
    condition     = length(var.restore_test_resource_types) > 0 && alltrue([for type in var.restore_test_resource_types : contains(["Aurora", "DocumentDB", "DynamoDB", "EBS", "EC2", "EFS", "FSx", "Neptune", "RDS", "S3"], type)])
    error_message = "restore_test_resource_types must be a non-empty list of AWS Backup restore-testing resource types."
  }
}

variable "restore_test_schedule" {
  description = "When restore tests run (UTC)."
  type        = string
  default     = "cron(0 4 ? * SUN *)"
}
