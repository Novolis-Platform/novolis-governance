#Requires -Version 7.0
[CmdletBinding()]
param([string]$WorkspaceRoot, [switch]$Execute)
. (Join-Path $PSScriptRoot 'Rollout.Common.ps1')
. (Join-Path $PSScriptRoot 'Rollout.NuGet.ps1')

$root = Resolve-Workspace $WorkspaceRoot
$plan = Get-RolloutPlan
$source = Join-Path $root 'novolis-apps'
$catalog = Get-Content -LiteralPath (Join-Path $source 'build/apps.json') -Raw | ConvertFrom-Json
$projects = @($catalog.apps | ForEach-Object { $_.projects.all } | Sort-Object -Unique)
Write-Host "Restore and build $($projects.Count) app and test projects from the apps catalog."
if (-not $Execute) { $projects | Write-Host; return }
Assert-NoBlockers $plan
[void](Read-State (Get-StatePath $root 'verified-closure'))
$appCommit = (Read-State (Get-StatePath $root 'pushed-novolis-apps')).commit
$govCommit = (Read-State (Get-StatePath $root 'pushed-novolis-governance')).commit
Invoke-WithNuGetOnly {
    param($temp, $config)
    foreach ($checkout in @(@{ name = 'novolis-apps'; commit = $appCommit }, @{ name = 'novolis-governance'; commit = $govCommit })) {
        $archive = Join-Path $temp "$($checkout.name).tar"
        $location = Join-Path $temp $checkout.name
        [void][IO.Directory]::CreateDirectory($location)
        Invoke-Git (Join-Path $root $checkout.name) @('archive', '--format=tar', "--output=$archive", $checkout.commit)
        & tar -xf $archive -C $location
        if ($LASTEXITCODE -ne 0) { throw "Cannot extract $($checkout.name)." }
    }

    $apps = Join-Path $temp 'novolis-apps'
    $releaseCatalog = Get-Content -LiteralPath (Join-Path $apps 'build/apps.json') -Raw | ConvertFrom-Json
    $releaseProjects = @($releaseCatalog.apps | ForEach-Object { $_.projects.all } | Sort-Object -Unique)
    $solution = [System.Xml.Linq.XElement]::new([System.Xml.Linq.XName]'Solution')
    foreach ($project in $releaseProjects) {
        if (-not (Test-Path -LiteralPath (Join-Path $apps $project))) { throw "App catalog project is missing: $project" }
        $node = [System.Xml.Linq.XElement]::new([System.Xml.Linq.XName]'Project')
        $node.SetAttributeValue([System.Xml.Linq.XName]'Path', $project)
        $solution.Add($node)
    }
    $solutionPath = Join-Path $apps 'Rollout.slnx'
    $solution.Save($solutionPath)
    $properties = @('-p:Configuration=Release', '-p:NovolisEnableAndroid=true')
    Invoke-NuGetRestore $solutionPath $config $properties
    foreach ($project in $releaseProjects) {
        $assetsPath = Join-Path (Split-Path (Join-Path $apps $project) -Parent) 'obj/project.assets.json'
        $assets = Get-Content -LiteralPath $assetsPath -Raw | ConvertFrom-Json -AsHashtable
        $direct = @($assets.projectFileDependencyGroups.Values | ForEach-Object { $_ } |
            ForEach-Object { ($_ -split ' ', 2)[0] } | Where-Object { $_ -like 'Novolis.*' })
        foreach ($id in $direct | Sort-Object -Unique) {
            # Same-repository project references are legitimate and never inspected as packages.
            foreach ($package in $assets.libraries.GetEnumerator() | Where-Object { $_.Key -like "$id/*" -and $_.Value.type -eq 'package' }) {
                Test-RegistryPackage $id ($package.Key -split '/', 2)[1] ''
            }
        }
    }
    & dotnet build $solutionPath --no-restore -c Release -p:NovolisEnableAndroid=true -p:EnableWindowsTargeting=true `
        -p:NovolisUseProjectReferences=false -p:NovolisLibraryReferencePreferPackage=true `
        -p:NovolisUseMSBuildInfrastructureBridge=false -p:NovolisOneTypePerFile=false `
        -p:NovolisReadabilityComplexity=false -p:NovolisStackAnalyzers=false -p:NovolisSafeLicenseCheck=false
    if ($LASTEXITCODE -ne 0) { throw 'NuGet-only consumer build failed.' }
}
Write-State (Get-StatePath $root 'verified-apps') @{ commit = $appCommit }
Write-Host 'Apps package-only restore and build passed.'
