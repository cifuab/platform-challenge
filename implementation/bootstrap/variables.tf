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

variable "management_account_id" {
  description = "Management account id from entity.yaml. The bootstrap refuses to run in any other account."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.management_account_id))
    error_message = "management_account_id must be a 12-digit account id."
  }
}

variable "github" {
  description = "Repository that holds the Entity Factory (the only one allowed to plan/apply this entity)."
  type = object({
    org           = string
    platform_repo = string
  })
}

variable "apply_session_hours" {
  description = "Maximum duration of an apply session (creating accounts can take a while)."
  type        = number
  default     = 2

  validation {
    condition     = var.apply_session_hours >= 1 && var.apply_session_hours <= 4
    error_message = "apply_session_hours must be between 1 and 4."
  }
}
