#Requires -Version 5.1
<#
.SYNOPSIS
  Downloads the offline validation toolchain into gitignored repo folders (.tools/, .venv/).
  Nothing is installed system-wide and no AWS call is made.
#>
[CmdletBinding()]
param(
    [string]$TerragruntVersion = '1.2.2'
)
$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$tools = Join-Path $repoRoot '.tools'
New-Item -ItemType Directory -Force -Path $tools | Out-Null

# Terragrunt: download the release binary and verify it against the published SHA256SUMS.
$tgExe = Join-Path $tools 'terragrunt.exe'
$haveTg = (Test-Path $tgExe) -and ((& $tgExe --version 2>$null) -match [regex]::Escape($TerragruntVersion))
if (-not $haveTg) {
    $asset = 'terragrunt_windows_amd64.exe'
    $base = "https://github.com/gruntwork-io/terragrunt/releases/download/v$TerragruntVersion"
    Write-Host "Downloading Terragrunt v$TerragruntVersion ..."
    Invoke-WebRequest -Uri "$base/$asset" -OutFile "$tgExe.download" -UseBasicParsing
    # GitHub serves SHA256SUMS as application/octet-stream, so .Content is a byte[].
    $raw = (Invoke-WebRequest -Uri "$base/SHA256SUMS" -UseBasicParsing).Content
    $text = if ($raw -is [byte[]]) { [System.Text.Encoding]::UTF8.GetString($raw) } else { $raw }
    $expected = ($text -split "`r?`n" | Where-Object { $_ -match "\s$([regex]::Escape($asset))$" }) -replace '\s.*$', ''
    $actual = (Get-FileHash "$tgExe.download" -Algorithm SHA256).Hash.ToLower()
    if (-not $expected -or $actual -ne $expected.Trim().ToLower()) {
        Remove-Item "$tgExe.download" -Force
        throw "Terragrunt checksum mismatch (expected '$expected', got '$actual')"
    }
    Move-Item "$tgExe.download" $tgExe -Force
    Write-Host "Terragrunt checksum OK ($actual)"
}

# Python tools in repo-local venvs. Checkov is isolated because it pins packaging<24.
function New-RepoVenv([string]$Name, [string]$Requirements) {
    $dir = Join-Path $repoRoot $Name
    $python = Join-Path $dir 'Scripts\python.exe'
    if (-not (Test-Path $python)) {
        Write-Host "Creating $Name ..."
        python -m venv $dir | Out-Host
    }
    & $python -m pip install --quiet --disable-pip-version-check -r (Join-Path $repoRoot "implementation\$Requirements") | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "pip install failed for $Requirements" }
    return $dir
}
$venv = New-RepoVenv '.venv' 'requirements-dev.txt'
$checkovVenv = New-RepoVenv '.venv-checkov' 'requirements-checkov.txt'
$py = Join-Path $venv 'Scripts\python.exe'

# tflint AWS ruleset plugin, kept inside .tools/ instead of ~/.tflint.d.
$env:TFLINT_PLUGIN_DIR = Join-Path $tools 'tflint-plugins'
Push-Location (Join-Path $repoRoot 'implementation')
try {
    tflint --init --config (Join-Path $repoRoot 'implementation\.tflint.hcl')
    if ($LASTEXITCODE -ne 0) { throw 'tflint --init failed' }
} finally { Pop-Location }

Write-Host 'Tools ready:'
& $tgExe --version
& $py -m pytest --version
& (Join-Path $checkovVenv 'Scripts\python.exe') -m checkov.main --version
& (Join-Path $venv 'Scripts\actionlint.exe') --version
