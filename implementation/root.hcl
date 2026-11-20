# Root Terragrunt configuration, shared by every unit of every entity.
#
# Units live in catalog/units and are stamped out per entity by catalog/stacks/entity. Each unit finds
# its entity by walking up to the nearest entity.yaml, so the generated tree
#   entities/<id>/.terragrunt-stack/entity/.terragrunt-stack/<unit>/
# needs no per-entity configuration besides entities/<id>/entity.yaml.

locals {
  entity    = yamldecode(file(find_in_parent_folders("entity.yaml")))
  blueprint = yamldecode(file(find_in_parent_folders("catalog/blueprint.yaml")))
  catalog   = yamldecode(file(find_in_parent_folders("alerts/alert-catalog.yaml")))

  id                    = local.entity.id
  partition             = local.entity.partition
  home_region           = local.entity.regions.home
  allowed_regions       = local.entity.regions.allowed
  management_account_id = local.entity.management_account_id
  state_bucket          = "${local.entity.id}-tfstate-${local.entity.management_account_id}"

  # CI sets ENTITY_FACTORY_MODE=apply only on main, behind the <entity>-apply GitHub Environment.
  # Everything else (PR plans, drift checks, local runs) is read-only.
  mode        = get_env("ENTITY_FACTORY_MODE", "plan")
  member_role = local.mode == "apply" ? "platform-org-admin" : "platform-readonly"

  account_emails = {
    for name, account in local.blueprint.accounts :
    name => "${local.entity.contacts.root_email_local_part}+${local.id}-${name}@${local.entity.contacts.email_domain}"
  }

  names = {
    local_vault   = "${local.id}-local"
    central_vault = "${local.id}-central"
    backup_role   = "platform-backup"
  }

  group_names = {
    readonly        = "aws-${local.id}-readonly"
    developers      = "aws-${local.id}-developers"
    platform_admins = "aws-${local.id}-platform-admins-jit"
    security        = "aws-${local.id}-security"
    auditors        = "aws-${local.id}-auditors"
  }

  # Event patterns have different shapes, so they travel as JSON strings (modules/alerting README).
  alert_catalog = {
    for id, alert in local.catalog.alerts : id => merge(alert, { event_pattern = jsonencode(alert.event_pattern) })
  }

  default_tags = {
    entity            = local.id
    managed-by        = "entity-factory"
    blueprint-version = local.entity.blueprint_version
  }

  # Placeholder outputs so that validate/plan work before the organization exists (first PR of a
  # new entity) and offline. Real values replace them as soon as the organization unit has state.
  organization_mock_outputs = {
    organization_id       = "o-mockmock00"
    root_id               = "r-mock"
    management_account_id = local.management_account_id
    ou_ids = {
      Security  = "ou-mock-secu0000"
      Workloads = "ou-mock-work0000"
      NonProd   = "ou-mock-nonp0000"
      Prod      = "ou-mock-prod0000"
      Suspended = "ou-mock-susp0000"
    }
    account_ids = { for index, name in keys(local.blueprint.accounts) : name => format("0000000000%02d", index + 1) }
    accounts    = { for index, name in keys(local.blueprint.accounts) : name => { id = format("0000000000%02d", index + 1), ou = local.blueprint.accounts[name].ou, email = local.account_emails[name] } }
  }
}

remote_state {
  backend = "s3"

  generate = {
    path      = "backend.generated.tf"
    if_exists = "overwrite_terragrunt"
  }

  # Created once per entity by implementation/bootstrap. S3-native locking, no DynamoDB.
  config = {
    bucket       = local.state_bucket
    key          = "units/${basename(get_terragrunt_dir())}/terraform.tfstate"
    region       = local.home_region
    encrypt      = true
    use_lockfile = true
  }
}

# Every unit gets the same two providers:
#   aws             -> the unit's target account (tg_assume_role_arn), or the management account
#   aws.management  -> the management account (where the pipeline's OIDC role lives)
generate "provider" {
  path      = "provider.generated.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<-EOF
    variable "tg_assume_role_arn" {
      description = "Role in the unit's target account; null runs with the management-account pipeline role."
      type        = string
      default     = null
    }

    provider "aws" {
      region = "${local.home_region}"

      dynamic "assume_role" {
        for_each = var.tg_assume_role_arn == null ? [] : [var.tg_assume_role_arn]
        content {
          role_arn     = assume_role.value
          session_name = "entity-factory"
        }
      }

      default_tags {
        tags = ${jsonencode(local.default_tags)}
      }
    }

    provider "aws" {
      alias               = "management"
      region              = "${local.home_region}"
      allowed_account_ids = ["${local.management_account_id}"]

      default_tags {
        tags = ${jsonencode(local.default_tags)}
      }
    }
  EOF
}
