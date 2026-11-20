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

variable "allowed_regions" {
  description = "Approved regions. Detection runs in each of them; other regions are denied by SCP, so there is nothing to detect there."
  type        = list(string)

  validation {
    condition     = length(var.allowed_regions) > 0 && length(distinct(var.allowed_regions)) == length(var.allowed_regions)
    error_message = "allowed_regions must be a non-empty list without duplicates."
  }
}

variable "home_region" {
  description = "Home region: Security Hub aggregation and central configuration, Config aggregator."
  type        = string

  validation {
    condition     = contains(var.allowed_regions, var.home_region)
    error_message = "home_region must be one of allowed_regions."
  }
}

variable "organization_root_id" {
  description = "Root id; the Security Hub configuration policy is associated here so every account inherits it."
  type        = string

  validation {
    condition     = can(regex("^r-[0-9a-z]{4,32}$", var.organization_root_id))
    error_message = "organization_root_id must look like r-xxxx."
  }
}

variable "securityhub_disabled_controls" {
  description = "Security Hub controls disabled on purpose. Each one needs a justification in the PR (and ideally an ADR)."
  type        = list(string)
  default     = []
}

variable "unused_access_age_days" {
  description = "IAM Access Analyzer reports roles, keys and permissions unused for this many days (input to the quarterly access review)."
  type        = number
  default     = 90

  validation {
    condition     = var.unused_access_age_days >= 1 && var.unused_access_age_days <= 365
    error_message = "unused_access_age_days must be between 1 and 365."
  }
}
