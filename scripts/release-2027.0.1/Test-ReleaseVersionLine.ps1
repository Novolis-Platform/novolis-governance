#Requires -Version 7.0
[CmdletBinding()]
param([string]$WorkspaceRoot, [ValidateRange(0, 100)][int]$Wave, [switch]$Execute)
. (Join-Path $PSScriptRoot 'Rollout.Common.ps1')

$root = Resolve-Workspace $WorkspaceRoot
$plan = Get-RolloutPlan
$entries = @($plan.repositories | Where-Object kind -ne 'excluded')
if ($Wave -gt $plan.waves.Count) { throw "Wave $Wave does not exist." }
if ($Wave) { $entries = @($entries | Where-Object { $_.name -in $plan.waves[$Wave - 1] }) }
foreach ($entry in $entries) {
    $repo = Join-Path $root $entry.name
    if ($Execute) { Assert-ReleaseVersion $repo }
    else {
        $intent = Get-Content -LiteralPath (Join-Path $repo 'build/version.json') -Raw | ConvertFrom-Json
        Write-Host "$($entry.name): $($intent.year).$($intent.major).$($intent.minor) -> $script:ReleaseLine"
    }
}
if ($Execute) {
    & (Join-Path $script:Governance 'scripts/find-build-line-floats.ps1') -Root $root
    if ($LASTEXITCODE -ne 0) { throw 'Build-segment float check failed.' }
}
