#!/usr/bin/env bash
# Downloads the toolchain into gitignored repo folders (.tools/, .venv*/).
# Linux/macOS counterpart of bootstrap-tools.ps1. Terraform (and, for --all, tflint) are expected on
# PATH: CI installs them with hashicorp/setup-terraform and terraform-linters/setup-tflint.
#
#   bootstrap-tools.sh            everything the offline validation needs (validate workflow, laptops)
#   bootstrap-tools.sh --runtime  only what plan, apply and drift jobs need: Terragrunt and .venv
set -euo pipefail

profile="all"
if [[ "${1:-}" == "--runtime" ]]; then
  profile="runtime"
fi

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
tools="${repo}/.tools"
terragrunt_version="${TERRAGRUNT_VERSION:-1.2.2}"
mkdir -p "${tools}"

os="$(uname -s | tr '[:upper:]' '[:lower:]')"
arch="$(uname -m)"
case "${arch}" in
  x86_64) arch=amd64 ;;
  aarch64 | arm64) arch=arm64 ;;
esac
asset="terragrunt_${os}_${arch}"

if ! "${tools}/terragrunt" --version 2>/dev/null | grep -q "${terragrunt_version}"; then
  base="https://github.com/gruntwork-io/terragrunt/releases/download/v${terragrunt_version}"
  curl -fsSL -o "${tools}/${asset}" "${base}/${asset}"
  curl -fsSL -o "${tools}/SHA256SUMS" "${base}/SHA256SUMS"
  (cd "${tools}" && grep " ${asset}\$" SHA256SUMS | sha256sum -c -)
  mv "${tools}/${asset}" "${tools}/terragrunt"
  chmod +x "${tools}/terragrunt"
  rm -f "${tools}/SHA256SUMS"
fi

python3 -m venv "${repo}/.venv"
"${repo}/.venv/bin/pip" install --quiet --disable-pip-version-check -r "${repo}/implementation/requirements-dev.txt"

if [[ "${profile}" == "all" ]]; then
  python3 -m venv "${repo}/.venv-checkov"
  "${repo}/.venv-checkov/bin/pip" install --quiet --disable-pip-version-check -r "${repo}/implementation/requirements-checkov.txt"

  export TFLINT_PLUGIN_DIR="${TFLINT_PLUGIN_DIR:-${tools}/tflint-plugins}"
  (cd "${repo}/implementation" && tflint --init --config "${repo}/implementation/.tflint.hcl")
fi

"${tools}/terragrunt" --version
