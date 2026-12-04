#Requires -Version 7.0
[CmdletBinding()]
param([string]$WorkspaceRoot, [switch]$Execute)
. (Join-Path $PSScriptRoot 'Rollout.Common.ps1')

$root = Resolve-Workspace $WorkspaceRoot
$plan = Get-RolloutPlan
$shared = Join-Path $root 'novolis-workflows'
$workflow = Get-Content -LiteralPath (Join-Path $shared '.github/workflows/dotnet-merge-publish.yml') -Raw
if (-not $workflow.Contains('- ''${{ inputs.version-file }}''')) { throw 'The shared Merge workflow does not publish on version intent.' }
$pack = Get-Content -LiteralPath (Join-Path $shared 'actions/dotnet-pack-versioned/action.yml') -Raw
if (-not $pack.Contains('-p:NovolisLibraryReferencePreferPackage=true')) { throw 'CI pack does not prefer package references.' }
$targets = @(
    'novolis-governance/build/libraryreference/Novolis.MSBuild.LibraryReference.targets'
    'novolis-msbuild/src/Novolis.MSBuild.LibraryReference/build/Novolis.MSBuild.LibraryReference.targets'
)
foreach ($target in $targets) {
    if (-not (Select-String -LiteralPath (Join-Path $root $target) -SimpleMatch 'NovolisLibraryReferencePreferPackage' -Quiet)) {
        throw "Package preference is missing from $target."
    }
}
if ((Get-FileHash (Join-Path $root $targets[0])).Hash -ne (Get-FileHash (Join-Path $root $targets[1])).Hash) {
    throw 'The governance and published LibraryReference target copies differ.'
}
Write-Host 'Shared workflow and package-reference checks passed.'
Assert-NoBlockers $plan
if (-not $Execute) { Write-Host 'Dry run. -Execute checks the live checkout state and records a local receipt.'; return }

Assert-RolloutRepo $shared 'novolis-workflows'
$sharedHead = Invoke-Git $shared @('rev-parse', 'HEAD')
if (@(Get-ChangedFiles $shared).Count -ne 0 -or $sharedHead -ne (Invoke-Git $shared @('rev-parse', 'refs/remotes/origin/main'))) {
    throw 'Publish the shared workflow change before executing release waves.'
}
& (Join-Path $PSScriptRoot 'New-PublishWaves.ps1') -WorkspaceRoot $root -Check
$baselines = @{}
foreach ($entry in $plan.repositories | Where-Object { $_.kind -ne 'excluded' }) {
    $repo = Join-Path $root $entry.name
    Assert-RolloutRepo $repo $entry.name
    if (@(Get-ChangedFiles $repo).Count -ne 0) { throw "Local changes in $($entry.name). Use a clean checkout." }
    $current = Invoke-Git $repo @('rev-parse', 'HEAD')
    if ($current -ne (Invoke-Git $repo @('rev-parse', 'refs/remotes/origin/main'))) {
        throw "$($entry.name) is not aligned with origin/main."
    }
    $baselines[$entry.name] = $current
}
Write-State (Get-StatePath $root 'preflight') @{ sharedWorkflow = $sharedHead; baselines = $baselines }
Write-Host 'Preflight passed.'
