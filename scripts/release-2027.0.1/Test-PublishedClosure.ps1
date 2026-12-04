#Requires -Version 7.0
[CmdletBinding()]
param([string]$WorkspaceRoot, [switch]$Execute)
. (Join-Path $PSScriptRoot 'Rollout.Common.ps1')
. (Join-Path $PSScriptRoot 'Rollout.NuGet.ps1')

$root = Resolve-Workspace $WorkspaceRoot
$plan = Get-RolloutPlan
$entries = @($plan.repositories | Where-Object { $_.kind -in 'merge', 'release' })
Write-Host "Validate package closure for $($entries.Count) publishers against GitHub Packages."
if (-not $Execute) { return }
Assert-NoBlockers $plan
[void](Read-State (Get-StatePath $root "verified-wave-$($plan.waves.Count)"))
$commits = @{}
foreach ($entry in $entries) {
    $commits[$entry.name] = (Read-State (Get-StatePath $root "pushed-$($entry.name)")).commit
}
Invoke-WithNuGetOnly { param($temp, $config) Test-PublishedPackages $entries $commits $temp $config }
Write-State (Get-StatePath $root 'verified-closure') $commits
Write-Host 'Published package closure passed.'
