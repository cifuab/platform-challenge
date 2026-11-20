#!/usr/bin/env bash
# Offline validation of the Entity Factory (CI and Linux/macOS). Same steps as validate.ps1.
# No AWS account or credentials needed; nothing is applied.
# Tools: terraform, tflint, terragrunt, python3 (pytest, jsonschema, pyyaml), checkov, actionlint on PATH,
# or installed into .tools/ and .venv*/ by bootstrap-tools.sh.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
impl="${repo}/implementation"
tools="${repo}/.tools"
export PATH="${tools}:${repo}/.venv/bin:${repo}/.venv-checkov/bin:${PATH}"
export TF_PLUGIN_CACHE_DIR="${TF_PLUGIN_CACHE_DIR:-${tools}/tf-plugin-cache}"
export TFLINT_PLUGIN_DIR="${TFLINT_PLUGIN_DIR:-${tools}/tflint-plugins}"
export TF_IN_AUTOMATION=1
mkdir -p "${TF_PLUGIN_CACHE_DIR}"

passed=0
failed=0
failures=()

step() {
  local name="$1"
  shift
  local log
  log="$(mktemp)"
  if "$@" >"${log}" 2>&1; then
    echo "[PASS] ${name}"
    passed=$((passed + 1))
  else
    echo "[FAIL] ${name}"
    cat "${log}"
    failed=$((failed + 1))
    failures+=("${name}")
  fi
  rm -f "${log}"
}

module_checks() {
  local module="$1"
  terraform -chdir="${module}" init -backend=false -input=false -no-color
  # A module with configuration_aliases can't be validated as a root module; `terraform test`
  # (mock providers for every alias) validates and plans it instead.
  if ! grep -q configuration_aliases "${module}"/*.tf; then
    terraform -chdir="${module}" validate -no-color
  fi
  terraform -chdir="${module}" test -no-color
}

entity_checks() {
  local entity="$1"
  (
    cd "${entity}"
    terragrunt stack clean --non-interactive --log-level error
    terragrunt stack generate --non-interactive --log-level error
    terragrunt hcl validate --inputs --strict --tf-path terraform --non-interactive --log-level error
  )
}

cd "${impl}"
step "terraform fmt -check" terraform fmt -check -recursive modules bootstrap

for module in "${impl}"/modules/*/ "${impl}/bootstrap/"; do
  module="${module%/}"
  name="$(basename "${module}")"
  step "terraform init/validate/test: ${name}" module_checks "${module}"
  step "tflint: ${name}" tflint --chdir="${module}" --config="${impl}/.tflint.hcl" --no-color
done

step "pytest (entity contract, alert catalog, IaC conventions)" python3 -m pytest
step "entity fleet invariants" python3 scripts/entity_factory.py validate
step "checkov (inline, justified skips only)" checkov --config-file .checkov.yaml -d modules -d bootstrap
step "terragrunt hcl fmt --check" terragrunt hcl fmt --check --non-interactive --log-level error

for entity in "${impl}"/entities/*/; do
  [[ -f "${entity}terragrunt.stack.hcl" ]] || continue
  step "terragrunt stack generate + hcl validate --inputs --strict: $(basename "${entity}")" entity_checks "${entity%/}"
done

step "actionlint (.github/workflows)" bash -c "cd '${repo}' && actionlint -color=false"

echo
echo "SUMMARY: $((passed + failed)) steps, ${passed} passed, ${failed} failed"
if ((failed > 0)); then
  printf '  failed: %s\n' "${failures[@]}"
  exit 1
fi
