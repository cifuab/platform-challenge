#!/usr/bin/env bash
# Runs Terragrunt for one entity, the same way in the plan, drift and apply jobs.
#
#   run_entity.sh <entity> plan    read-only plan of every unit (PR review)
#   run_entity.sh <entity> drift   read-only plan with -detailed-exitcode (exit 2 = drift)
#   run_entity.sh <entity> apply   plan, refuse unapproved destroys (plan_guard.py), then apply
#
# First apply of a new entity: until the organization unit has state, only that unit runs. Member
# accounts (and platform-readonly, created by its StackSet) don't exist yet, so nothing else can be
# planned for review. The second run plans every unit with real account ids (runbooks/new-entity.md).
#
# ALLOW_FILE (optional) holds Allow-Destroy trailers: the merge commit message or the rollout input.
set -euo pipefail

entity="${1:?usage: run_entity.sh <entity> plan|drift|apply}"
action="${2:?usage: run_entity.sh <entity> plan|drift|apply}"

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
tg="${repo}/.tools/terragrunt"
python="${repo}/.venv/bin/python"
entity_dir="${repo}/implementation/entities/${entity}"
plans="${RUNNER_TEMP:-/tmp}/plans-${entity}"

[[ "${entity}" =~ ^[a-z][a-z0-9]{1,7}$ ]] || { echo "invalid entity id '${entity}'"; exit 1; }
[[ -f "${entity_dir}/entity.yaml" ]] || { echo "unknown entity '${entity}'"; exit 1; }

management_account_id="$("${python}" -c 'import sys, yaml; print(yaml.safe_load(open(sys.argv[1]))["management_account_id"])' "${entity_dir}/entity.yaml")"
state_bucket="${entity}-tfstate-${management_account_id}"

cd "${entity_dir}"
"${tg}" stack generate --non-interactive

scope="${entity_dir}"
if ! aws s3api head-object --bucket "${state_bucket}" --key "units/organization/terraform.tfstate" >/dev/null 2>&1; then
  echo "::notice::First apply of ${entity}: only the organization unit runs until it has state (runbooks/new-entity.md)."
  scope="${entity_dir}/.terragrunt-stack/entity/.terragrunt-stack/organization"
fi
cd "${scope}"

run_all() {
  "${tg}" run --all --non-interactive --tf-path terraform "$@"
}

case "${action}" in
  plan)
    run_all -- plan -no-color
    ;;
  drift)
    run_all -- plan -detailed-exitcode -no-color
    ;;
  apply)
    rm -rf "${plans}"
    run_all --json-out-dir "${plans}" -- plan -no-color
    "${python}" "${repo}/implementation/scripts/plan_guard.py" --plans "${plans}" --allow-file "${ALLOW_FILE:-/dev/null}"
    run_all -- apply -no-color
    ;;
  *)
    echo "unknown action '${action}'"
    exit 1
    ;;
esac
