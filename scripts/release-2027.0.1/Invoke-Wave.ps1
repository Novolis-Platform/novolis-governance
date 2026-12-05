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
    if ($plan.blockers.Count -gt 0) {
        Write-Host "Full rollout is blocked by $($plan.blockers.Count) issue(s); see generated/waves.md."
        Write-Host "Wave $Wave requires its own prefix preflight while the full rollout is blocked."
    }
    return
}

$preflightPath = Get-StatePath $root 'preflight'
$scopedPath = Get-StatePath $root "preflight-wave-$Wave"
if ($Wave -eq 1 -and -not (Test-Path -LiteralPath $scopedPath)) {
    $scopedPath = Get-StatePath $root 'preflight-wave-one'
}
if ((Test-Path -LiteralPath $scopedPath) -and
    ($plan.blockers.Count -gt 0 -or -not (Test-Path -LiteralPath $preflightPath))) {
    $preflightPath = $scopedPath
} else {
    Assert-NoBlockers $plan
}
$preflight = Get-Content -LiteralPath $preflightPath -Raw | ConvertFrom-Json -AsHashtable
if (-not $preflight.Contains('approved')) { $preflight.approved = @{} }
if ($Wave -gt 1) { [void](Read-State (Get-StatePath $root "verified-wave-$($Wave - 1)")) }

switch ($Action) {
    Prepare {
        foreach ($entry in $entries) {
            Prepare-RolloutRepo $entry $root $preflight.baselines[$entry.name] $preflight.checkouts[$entry.name] $preflight.approved[$entry.name]
        }
    }
    Push {
        foreach ($entry in $entries) {
            $pushed = Get-StatePath $root "pushed-$($entry.name)"
            if (Test-Path -LiteralPath $pushed) { continue }
            [void](Read-State (Get-StatePath $root "prepared-$($entry.name)"))
        }
        # Release-only repositories add a GitHub Release step. Push the ordinary library commits first.
        foreach ($entry in $entries | Sort-Object kind, name) { Push-RolloutRepo $entry $root $preflight.checkouts[$entry.name] }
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
