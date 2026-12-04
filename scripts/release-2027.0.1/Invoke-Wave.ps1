#Requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Prepare', 'Push', 'Verify')][string]$Action,
    [Parameter(Mandatory)][int]$Wave,
    [Parameter(Mandatory)][string]$ManifestHash,
    [string]$WorkspaceRoot,
    [switch]$Execute
)
. (Join-Path $PSScriptRoot 'Rollout.Common.ps1')
. (Join-Path $PSScriptRoot 'Rollout.NuGet.ps1')

$root = Resolve-Workspace $WorkspaceRoot
$plan = Get-RolloutPlan $ManifestHash
if ($Wave -lt 1 -or $Wave -gt $plan.waves.Count) { throw "Wave $Wave does not exist." }
$names = $plan.waves[$Wave - 1]
$entries = @($plan.repositories | Where-Object { $_.name -in $names })
Write-Host "$Action wave $('{0:00}' -f $Wave): $($entries.name -join ', ')"
if (-not $Execute) {
    foreach ($entry in $entries) {
        switch ($Action) {
            Prepare {
                $changes = Get-PrepareContent $entry (Join-Path $root $entry.name)
                Write-Host "  $($entry.name): $((@($changes.Keys) + 'build/version.props') -join ', ')"
            }
            Push {
                $suffix = if ($entry.kind -eq 'release') { " and publish GitHub Release v$script:ReleaseLine" } else { '' }
                Write-Host "  $($entry.name): commit prepared files, push main$suffix"
            }
            Verify { Write-Host "  $($entry.name): restore $($entry.packages.Count) package(s) for their evaluated frameworks" }
        }
    }
    if ($plan.blockers.Count -gt 0) { Write-Host "Execute is disabled by $($plan.blockers.Count) blocker(s); see generated/waves.md." }
    return
}

Assert-NoBlockers $plan
$preflight = Read-State (Get-StatePath $root 'preflight')
if ($Wave -gt 1) { [void](Read-State (Get-StatePath $root "verified-wave-$($Wave - 1)")) }

switch ($Action) {
    Prepare { foreach ($entry in $entries) { Prepare-RolloutRepo $entry $root $preflight.baselines.($entry.name) } }
    Push {
        foreach ($entry in $entries) { [void](Read-State (Get-StatePath $root "prepared-$($entry.name)")) }
        foreach ($entry in $entries) { Push-RolloutRepo $entry $root }
        Write-Host 'Wait for CI separately. Run the Verify script once after CI completes.'
    }
    Verify {
        $commits = @{}
        foreach ($entry in $entries) {
            $commits[$entry.name] = (Read-State (Get-StatePath $root "pushed-$($entry.name)")).commit
        }
        Invoke-WithNuGetOnly { param($temp, $config) Test-PublishedPackages $entries $commits $temp $config }
        Write-State (Get-StatePath $root "verified-wave-$Wave") $commits
        Write-Host "Wave $Wave package gates passed."
    }
}
