#Requires -Version 7.0
[CmdletBinding()]
param(
    [string]$WorkspaceRoot,
    [switch]$Execute,
    [switch]$IndependentWaveOne,
    [ValidateRange(1, 100)][int]$ThroughWave,
    [string]$PreviousManifestCommit,
    [hashtable]$IncludeChange = @{}
)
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
if ($IndependentWaveOne) {
    if ($ThroughWave -and $ThroughWave -ne 1) { throw 'IndependentWaveOne and ThroughWave disagree.' }
    $ThroughWave = 1
}
if (-not $ThroughWave) {
    if ($PreviousManifestCommit -or $IncludeChange.Count) { throw 'Use -ThroughWave for a scoped preflight.' }
    Assert-NoBlockers $plan
}
if (-not $Execute -and -not $ThroughWave) {
    Write-Host 'Dry run. -Execute checks the live checkout state and records a local receipt.'
    return
}

Assert-RolloutRepo $shared 'novolis-workflows'
$sharedHead = Invoke-Git $shared @('rev-parse', 'HEAD')
if (@(Get-ChangedFiles $shared).Count -ne 0 -or $sharedHead -ne (Invoke-Git $shared @('rev-parse', 'refs/remotes/origin/main'))) {
    throw 'Publish the shared workflow change before executing release waves.'
}
$entries = @($plan.repositories | Where-Object { $_.kind -ne 'excluded' })
$receiptName = 'preflight'
if ($ThroughWave) {
    $expectedPrefix = Get-RolloutPrefix $plan $ThroughWave
    $receiptName = "preflight-wave-$ThroughWave"
    $wave = @($plan.waves[$ThroughWave - 1])
    $prefix = @($plan.waves[0..($ThroughWave - 1)] | ForEach-Object { $_ })
    $entries = @($entries | Where-Object { $_.name -in $wave })
    $temp = [IO.Directory]::CreateTempSubdirectory('novolis-wave-prefix-').FullName
    try {
        & dotnet run --file (Join-Path $PSScriptRoot 'Get-PlatformPublishWaves.cs') -- $root $PSScriptRoot $temp --only @prefix
        if ($LASTEXITCODE -ne 0) { throw "The prefix through Wave $ThroughWave is not independently publishable." }
        $evaluated = Get-Content -LiteralPath (Join-Path $temp 'waves.json') -Raw | ConvertFrom-Json
        if ($evaluated.waves.Count -ne $ThroughWave -or (Get-RolloutPrefix $evaluated $ThroughWave) -cne $expectedPrefix) {
            throw "The prefix through Wave $ThroughWave differs from the checked-in manifest."
        }
    } finally { Remove-Item -LiteralPath $temp -Recurse -Force }
    Write-Host "Waves 01–$ThroughWave match the manifest and have no Novolis package dependencies outside the prefix."
    if (-not $Execute) { return }
    if ($ThroughWave -gt 1) {
        if ($PreviousManifestCommit) { Import-VerifiedPrefix $plan ($ThroughWave - 1) $root $PreviousManifestCommit }
        [void](Read-State (Get-StatePath $root "verified-wave-$($ThroughWave - 1)"))
    }
} else {
    & (Join-Path $PSScriptRoot 'New-PublishWaves.ps1') -WorkspaceRoot $root -Check
}
$baselines = @{}
$checkouts = @{}
$approved = @{}
foreach ($name in $IncludeChange.Keys) {
    if ($name -notin $entries.name) { throw "$name is not in this preflight's target wave." }
}
foreach ($entry in $entries) {
    $repo = Join-Path $root $entry.name
    Assert-RolloutRepo $repo $entry.name
    $changes = @(Get-ChangedFiles $repo)
    if ($IncludeChange.ContainsKey($entry.name)) {
        $paths = @($IncludeChange[$entry.name] | Sort-Object -Unique)
        if (-not $paths.Count -or (Compare-Object $changes $paths)) {
            throw "$($entry.name) has changes other than the explicitly included paths."
        }
        $approved[$entry.name] = @{}
        foreach ($path in $paths) {
            if ($path -notmatch '^[A-Za-z0-9._-]+\.slnx$') { throw "Only tracked root solution fixes can accompany a wave: $path" }
            [void](Invoke-Git $repo @('ls-files', '--error-unmatch', '--', $path))
            $approved[$entry.name][$path] = (Get-FileHash -LiteralPath (Join-Path $repo $path)).Hash
        }
    }
    if ($changes.Count -gt 0 -and
        -not $approved.ContainsKey($entry.name) -and
        (-not $ThroughWave -or @($changes | Where-Object { $_ -notmatch '(^|/)packages\.lock\.json$' }).Count -gt 0)) {
        throw "Local changes in $($entry.name) could affect the evaluated graph. Use a clean checkout."
    }
    $current = Invoke-Git $repo @('rev-parse', 'HEAD')
    if ($current -ne (Invoke-Git $repo @('rev-parse', 'refs/remotes/origin/main'))) {
        throw "$($entry.name) is not aligned with origin/main."
    }
    $baselines[$entry.name] = $current
    if ($changes.Count -gt 0 -and -not $approved.ContainsKey($entry.name)) {
        # Lock files do not affect the evaluation-only graph. Use clean committed files for the push.
        $isolatedRoot = Join-Path $root ('.tmp/rollout-2027.0.1-wave{0:00}' -f $ThroughWave)
        [void][IO.Directory]::CreateDirectory($isolatedRoot)
        $clone = Join-Path $isolatedRoot $entry.name
        if (-not (Test-Path -LiteralPath $clone)) {
            $origin = Invoke-Git $repo @('remote', 'get-url', 'origin')
            Invoke-Git $root @('clone', '--no-hardlinks', '--single-branch', '--no-tags', '-b', 'main', '--', $repo, $clone)
            Invoke-Git $clone @('remote', 'set-url', 'origin', $origin)
        }
        Assert-RolloutRepo $clone $entry.name
        if ((Invoke-Git $clone @('rev-parse', 'HEAD')) -ne $current -or @(Get-ChangedFiles $clone).Count -ne 0) {
            throw "Existing isolated checkout $clone does not match the clean baseline."
        }
        $checkouts[$entry.name] = $clone
        Write-Host "Using clean isolated checkout for $($entry.name); local lock files are unchanged."
    }
}
Write-State (Get-StatePath $root $receiptName) @{
    sharedWorkflow = $sharedHead; baselines = $baselines; checkouts = $checkouts; approved = $approved
}
Write-Host 'Preflight passed.'
