# The entity's only other file is entity.yaml. The blueprint lives in catalog/stacks/entity.
# Production pins the blueprint by git tag (ADR-0008):
#   source = "git::https://github.com/<org>/<platform_repo>.git//implementation/catalog/stacks/entity?ref=<blueprint_version>"
stack "entity" {
  source = find_in_parent_folders("catalog/stacks/entity")
  path   = "entity"
}
