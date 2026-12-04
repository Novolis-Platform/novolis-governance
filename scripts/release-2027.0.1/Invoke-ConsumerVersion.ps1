#Requires -Version 7.0
[CmdletBinding()]
param([string]$WorkspaceRoot, [ValidateSet('Prepare', 'Push')][string]$Action = 'Prepare', [switch]$Execute)
. (Join-Path $PSScriptRoot 'Rollout.Common.ps1')

$root = Resolve-Workspace $WorkspaceRoot
$plan = Get-RolloutPlan
$entries = @($plan.repositories | Where-Object kind -eq 'consumer')
Write-Host "$Action consumer version intent: $($entries.name -join ', ')."
if (-not $Execute) { return }
Assert-NoBlockers $plan
[void](Read-State (Get-StatePath $root 'verified-closure'))
if ($Action -eq 'Prepare') {
    $preflight = Read-State (Get-StatePath $root 'preflight')
    foreach ($entry in $entries) { Prepare-RolloutRepo $entry $root $preflight.baselines.($entry.name) }
} else {
    foreach ($entry in $entries) { [void](Read-State (Get-StatePath $root "prepared-$($entry.name)")) }
    foreach ($entry in $entries) { Push-RolloutRepo $entry $root }
}
