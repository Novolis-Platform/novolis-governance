function Invoke-WithNuGetOnly([scriptblock]$Action) {
    $temp = [IO.Directory]::CreateTempSubdirectory('novolis-wave-restore-').FullName
    $previous = $env:NUGET_PACKAGES
    try {
        $env:NUGET_PACKAGES = Join-Path $temp 'packages'
        $config = Join-Path $temp 'NuGet.Config'
        [IO.File]::WriteAllText($config, @'
<configuration>
  <packageSources>
    <clear />
    <add key="nuget.org" value="https://api.nuget.org/v3/index.json" />
    <add key="github" value="https://nuget.pkg.github.com/Novolis-Platform/index.json" />
  </packageSources>
  <packageSourceMapping>
    <packageSource key="nuget.org"><package pattern="*" /></packageSource>
    <packageSource key="github"><package pattern="Novolis.*" /></packageSource>
  </packageSourceMapping>
</configuration>
'@)
        & $Action $temp $config
    } finally {
        $env:NUGET_PACKAGES = $previous
        Remove-Item -LiteralPath $temp -Recurse -Force
    }
}

function Invoke-NuGetRestore([string]$Path, [string]$Config, [string[]]$Additional = @()) {
    & dotnet restore $Path --configfile $Config --no-http-cache --force-evaluate `
        -p:NovolisUseProjectReferences=false -p:NovolisLibraryReferencePreferPackage=true `
        -p:NovolisUseMSBuildInfrastructureBridge=false -p:EnableWindowsTargeting=true `
        -p:NovolisOneTypePerFile=false -p:NovolisReadabilityComplexity=false -p:NovolisStackAnalyzers=false `
        -p:NovolisSafeLicenseCheck=false -p:RestoreFallbackFolders= -p:RestoreAdditionalProjectFallbackFolders= `
        -p:DisableImplicitNuGetFallbackFolder=true -p:DisableImplicitLibraryPacksFolder=true `
        -p:RestoreSources= -p:RestoreAdditionalProjectSources= -p:RestoreIgnoreFailedSources=false `
        -p:WarningsAsErrors=NU1603%3BNU1605%3BNU1701 @Additional
    if ($LASTEXITCODE -ne 0) { throw "NuGet-only restore failed for $Path." }
}

function Test-RegistryPackage([string]$Id, [string]$Version, [string]$ExpectedCommit) {
    if ($Version -notmatch '^2027\.0\.1\.[1-9]\d*$') {
        throw "$Id resolved to $Version, not a 2027.0.1 CI build."
    }
    $packageDir = Join-Path $env:NUGET_PACKAGES "$($Id.ToLowerInvariant())/$Version"
    $metadata = Get-Content -LiteralPath (Join-Path $packageDir '.nupkg.metadata') -Raw | ConvertFrom-Json
    if ($metadata.source -ne 'https://nuget.pkg.github.com/Novolis-Platform/index.json') {
        throw "$Id/$Version was not restored from Novolis GitHub Packages."
    }
    $specPath = Join-Path $packageDir "$($Id.ToLowerInvariant()).nuspec"
    $spec = [xml](Get-Content -LiteralPath $specPath -Raw)
    if ($ExpectedCommit) {
        $repository = $spec.SelectSingleNode("//*[local-name()='metadata']/*[local-name()='repository']")
        if (-not $repository -or $repository.GetAttribute('commit') -ne $ExpectedCommit) {
            throw "$Id/$Version does not identify the pushed commit $ExpectedCommit in its nuspec."
        }
    }
}

function Test-PublishedPackages($Entries, [hashtable]$Commits, [string]$Temporary, [string]$Config) {
    $probes = [Collections.Generic.List[object]]::new()
    $solution = [System.Xml.Linq.XElement]::new([System.Xml.Linq.XName]'Solution')
    foreach ($entry in $Entries) {
        foreach ($package in $entry.packages) {
            if ($package.tool) { continue }
            $id = [Security.SecurityElement]::Escape($package.id)
            $frameworks = [Security.SecurityElement]::Escape(($package.frameworks -join ';'))
            $directory = Join-Path $Temporary $package.id
            [void][IO.Directory]::CreateDirectory($directory)
            $project = @"
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFrameworks>$frameworks</TargetFrameworks>
  </PropertyGroup>
  <ItemGroup><PackageReference Include="$id" Version="2027.0.*" /></ItemGroup>
</Project>
"@
            $projectFile = "$($package.id).Probe.csproj"
            [IO.File]::WriteAllText((Join-Path $directory $projectFile), $project)
            $node = [System.Xml.Linq.XElement]::new([System.Xml.Linq.XName]'Project')
            $node.SetAttributeValue([System.Xml.Linq.XName]'Path', "$($package.id)/$projectFile")
            $solution.Add($node)
            $probes.Add(@{ Id = $package.id; Frameworks = $package.frameworks; Directory = $directory; Commit = $Commits[$entry.name] })
        }
    }
    if ($probes.Count -gt 0) {
        $solutionPath = Join-Path $Temporary 'Probes.slnx'
        $solution.Save($solutionPath)
        Invoke-NuGetRestore $solutionPath $Config
        foreach ($probe in $probes) {
            $assets = Get-Content -LiteralPath (Join-Path $probe.Directory 'obj/project.assets.json') -Raw | ConvertFrom-Json -AsHashtable
            $direct = @($assets.libraries.Keys | Where-Object { $_ -like "$($probe.Id)/*" })
            if ($direct.Count -ne 1 -or $assets.targets.Count -lt $probe.Frameworks.Count) {
                throw "Probe for $($probe.Id) did not resolve exactly one version across all expected frameworks."
            }
            foreach ($target in $assets.targets.Values) {
                if (-not $target.Contains($direct[0])) { throw "$($probe.Id) is absent from a requested target." }
            }
            Test-RegistryPackage $probe.Id ($direct[0] -split '/', 2)[1] $probe.Commit
        }
    }
    foreach ($entry in $Entries) {
        foreach ($package in $entry.packages | Where-Object tool) {
            $toolPath = Join-Path $Temporary "tools/$($package.id)"
            & dotnet tool install $package.id --tool-path $toolPath --version '2027.0.*' --configfile $Config --no-cache
            if ($LASTEXITCODE -ne 0) { throw "Tool package validation failed for $($package.id)." }
            $store = Join-Path $toolPath ".store/$($package.id.ToLowerInvariant())"
            $versions = @(Get-ChildItem -LiteralPath $store -Directory)
            if ($versions.Count -ne 1 -or $versions[0].Name -notmatch '^2027\.0\.1\.[1-9]\d*$') {
                throw "Tool $($package.id) did not resolve to the new line."
            }
            $specs = @(Get-ChildItem -LiteralPath $versions[0].FullName -Filter "$($package.id.ToLowerInvariant()).nuspec" -Recurse)
            if ($specs.Count -ne 1) { throw "Tool nuspec missing for $($package.id)." }
            $spec = [xml](Get-Content -LiteralPath $specs[0].FullName -Raw)
            $repository = $spec.SelectSingleNode("//*[local-name()='metadata']/*[local-name()='repository']")
            if (-not $repository -or $repository.GetAttribute('commit') -ne $Commits[$entry.name]) {
                throw "Tool $($package.id) does not identify the pushed commit in its nuspec."
            }
        }
    }
}
