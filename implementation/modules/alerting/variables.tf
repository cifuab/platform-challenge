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
  description = "Only accounts of this organization may put events on the entity alert bus."
  type        = string

  validation {
    condition     = can(regex("^o-[a-z0-9]{10,32}$", var.organization_id))
    error_message = "organization_id must look like o-xxxxxxxxxx."
  }
}

variable "home_region" {
  description = "Home region (the alert bus lives here)."
  type        = string
}

variable "security_account_id" {
  description = "Account where this module runs (the security account)."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.security_account_id))
    error_message = "security_account_id must be a 12-digit account id."
  }
}

variable "alert_catalog" {
  description = "The alerts map of alerts/alert-catalog.yaml, with each event_pattern JSON-encoded by Terragrunt (patterns have different shapes, so they can't share one HCL type)."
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

  validation {
    condition     = alltrue([for alert in values(var.alert_catalog) : contains(["SEV1", "SEV2", "SEV3"], alert.severity)])
    error_message = "Every alert severity must be SEV1, SEV2 or SEV3."
  }

  validation {
    condition     = alltrue([for id in keys(var.alert_catalog) : can(regex("^[a-z][a-z0-9-]{2,54}$", id))])
    error_message = "Alert ids must be kebab-case and short enough for the rule name platform-<id> (64 characters)."
  }

  validation {
    condition     = alltrue([for alert in values(var.alert_catalog) : can(jsondecode(alert.event_pattern))])
    error_message = "Every event_pattern must be valid JSON."
  }
}

variable "runbook_base_url" {
  description = "Base URL of the runbooks; every alert message links to <base>/<runbook>."
  type        = string
  default     = "https://github.com/example-org/entity-factory/blob/main/implementation/docs/runbooks"
}

variable "pagerduty_enabled" {
  description = "Subscribe the SEV1 topic to PagerDuty (entity.yaml alerting.pagerduty, identical in plan, drift and apply). Kept separate from the sensitive endpoint so for_each never depends on a secret."
  type        = bool
  default     = false
}

variable "pagerduty_endpoint" {
  description = "PagerDuty integration URL (EU service region) for the shared Platform on-call. Injected from a CI secret at apply time only; never committed."
  type        = string
  default     = null
  sensitive   = true
}

variable "require_pagerduty_endpoint" {
  description = "True in apply mode: creating SEV1 paging without the real endpoint fails instead of using the plan-time placeholder."
  type        = bool
  default     = false
}

variable "pagerduty_rotation" {
  description = "Bump (entity.yaml alerting.pagerduty_rotation) after updating the PagerDuty secret, to replace the SEV1 subscription with the new endpoint."
  type        = number
  default     = 0
}

variable "alert_email" {
  description = "Team mailbox (entity.yaml alerting.email) subscribed to every severity: SEV2/SEV3 route and SEV1 second path."
  type        = string

  validation {
    condition     = can(regex("^[^@\\s]+@([a-z0-9-]+\\.)+[a-z]{2,}$", var.alert_email))
    error_message = "alert_email must be an email address."
  }
}
