#Requires -Version 7
<#
.SYNOPSIS
  Offline validation of the Entity Factory. No AWS account or credentials needed; nothing is applied.
.DESCRIPTION
  Same steps as scripts/validate.sh (CI). Tools come from .tools/ and .venv*/ (bootstrap-tools.ps1).
#>
[CmdletBinding()]
param(
    [switch]$SkipToolBootstrap
)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$impl = Join-Path $repo 'implementation'
$tools = Join-Path $repo '.tools'

if (-not $SkipToolBootstrap) {
    & (Join-Path $PSScriptRoot 'bootstrap-tools.ps1') *> $null
}

# One provider install shared by every module: on Windows the plugin cache copies the ~800 MB AWS
# provider into every .terraform otherwise.
$env:TF_DATA_DIR = Join-Path $tools 'tf-data'
$env:TF_PLUGIN_CACHE_DIR = Join-Path $tools 'tf-plugin-cache'
$env:TFLINT_PLUGIN_DIR = Join-Path $tools 'tflint-plugins'
$env:TF_IN_AUTOMATION = '1'
New-Item -ItemType Directory -Force -Path $env:TF_PLUGIN_CACHE_DIR | Out-Null

$terragrunt = Join-Path $tools 'terragrunt.exe'
$python = Join-Path $repo '.venv\Scripts\python.exe'
$checkov = Join-Path $repo '.venv-checkov\Scripts\python.exe'
$actionlint = Join-Path $repo '.venv\Scripts\actionlint.exe'

$results = [System.Collections.Generic.List[object]]::new()

function Invoke-Step {
    param([string]$Name, [scriptblock]$Body)
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $global:LASTEXITCODE = 0
    $failed = $false
    try {
        $output = & $Body 2>&1 | Out-String
        if ($LASTEXITCODE -ne 0) { $failed = $true }
    } catch {
        $output = $_ | Out-String
        $failed = $true
    }
    $status = if ($failed) { 'FAIL' } else { 'PASS' }
    $results.Add([pscustomobject]@{ Step = $Name; Status = $status; Seconds = [math]::Round($timer.Elapsed.TotalSeconds) })
    Write-Host ("[{0}] {1} ({2}s)" -f $status, $Name, [math]::Round($timer.Elapsed.TotalSeconds))
    if ($failed) { Write-Host $output }
}

function Invoke-Native {
    param([string]$Exe, [string[]]$Arguments)
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Exe $($Arguments -join ' ') exited with $LASTEXITCODE" }
}

$modules = @(Get-ChildItem (Join-Path $impl 'modules') -Directory | ForEach-Object FullName) + (Join-Path $impl 'bootstrap')

Push-Location $impl
try {
    Invoke-Step 'terraform fmt -check' { Invoke-Native terraform @('fmt', '-check', '-recursive', 'modules', 'bootstrap') }

    foreach ($module in $modules) {
        $name = Split-Path $module -Leaf
        $usesAliases = Select-String -Path (Join-Path $module '*.tf') -Pattern 'configuration_aliases' -Quiet
        Invoke-Step "terraform init/validate/test: $name" {
            Invoke-Native terraform @("-chdir=$module", 'init', '-backend=false', '-input=false', '-no-color')
            # A module with configuration_aliases can't be validated as a root module; `terraform test`
            # (mock providers for every alias) validates and plans it instead.
            if (-not $usesAliases) { Invoke-Native terraform @("-chdir=$module", 'validate', '-no-color') }
            Invoke-Native terraform @("-chdir=$module", 'test', '-no-color')
        }
        Invoke-Step "tflint: $name" { Invoke-Native tflint @("--chdir=$module", "--config=$impl\.tflint.hcl", '--no-color') }
    }

    Invoke-Step 'pytest (entity contract, alert catalog, IaC conventions)' { Invoke-Native $python @('-m', 'pytest') }
    Invoke-Step 'entity fleet invariants' { Invoke-Native $python @('scripts/entity_factory.py', 'validate') }
    Invoke-Step 'checkov (inline, justified skips only)' { Invoke-Native $checkov @('-m', 'checkov.main', '--config-file', '.checkov.yaml', '-d', 'modules', '-d', 'bootstrap') }
    Invoke-Step 'terragrunt hcl fmt --check' { Invoke-Native $terragrunt @('hcl', 'fmt', '--check', '--non-interactive', '--log-level', 'error') }

    foreach ($entity in Get-ChildItem (Join-Path $impl 'entities') -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'terragrunt.stack.hcl') }) {
        Invoke-Step "terragrunt stack generate + hcl validate --inputs --strict: $($entity.Name)" {
            Push-Location $entity.FullName
            try {
                Invoke-Native $terragrunt @('stack', 'clean', '--non-interactive', '--log-level', 'error')
                Invoke-Native $terragrunt @('stack', 'generate', '--non-interactive', '--log-level', 'error')
                Invoke-Native $terragrunt @('hcl', 'validate', '--inputs', '--strict', '--tf-path', 'terraform', '--non-interactive', '--log-level', 'error')
            } finally { Pop-Location }
        }
    }

    Invoke-Step 'actionlint (.github/workflows)' {
        Push-Location $repo
        try { Invoke-Native $actionlint @('-color=false') } finally { Pop-Location }
    }
} finally {
    Pop-Location
}

$failedSteps = @($results | Where-Object Status -EQ 'FAIL')
Write-Host ''
$results | Format-Table -AutoSize | Out-String | Write-Host
Write-Host ("SUMMARY: {0} steps, {1} passed, {2} failed" -f $results.Count, ($results.Count - $failedSteps.Count), $failedSteps.Count)
if ($failedSteps.Count -gt 0) { exit 1 }
