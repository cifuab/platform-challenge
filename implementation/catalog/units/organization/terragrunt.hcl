# Management account: the organization, OUs, blueprint accounts and delegated admins.
include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

terraform {
  source = find_in_parent_folders("modules/organization")
}

inputs = {
  entity_id             = include.root.locals.id
  partition             = include.root.locals.partition
  management_account_id = include.root.locals.management_account_id
  home_region           = include.root.locals.home_region
  allowed_regions       = include.root.locals.allowed_regions
  accounts = {
    for name, account in include.root.locals.blueprint.accounts :
    name => { ou = account.ou, email = include.root.locals.account_emails[name] }
  }
}
