#Requires -Version 7.0
[CmdletBinding()]
param([string]$WorkspaceRoot)
. (Join-Path $PSScriptRoot 'Rollout.Common.ps1')
. (Join-Path $PSScriptRoot 'Rollout.NuGet.ps1')

$root = Resolve-Workspace $WorkspaceRoot
$plan = Get-RolloutPlan
Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.ps1' -Recurse | ForEach-Object {
    $tokens = $errors = $null
    [void][Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$tokens, [ref]$errors)
    if ($errors.Count -ne 0) { throw "$($_.Name): $($errors -join '; ')" }
}
& dotnet run --file (Join-Path $PSScriptRoot 'Get-PlatformPublishWaves.cs') -- --self-test
if ($LASTEXITCODE -ne 0) { throw 'Graph self-tests failed.' }

foreach ($wrapper in Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'generated') -Filter '*-Wave-*.ps1') {
    & $wrapper.FullName -WorkspaceRoot $root
}
& (Join-Path $PSScriptRoot 'Test-ReleaseVersionLine.ps1') -WorkspaceRoot $root
& (Join-Path $PSScriptRoot 'Invoke-ConsumerVersion.ps1') -WorkspaceRoot $root
& (Join-Path $PSScriptRoot 'Test-PublishedClosure.ps1') -WorkspaceRoot $root
& (Join-Path $PSScriptRoot 'Test-ConsumerRestore.ps1') -WorkspaceRoot $root
foreach ($entry in $plan.repositories | Where-Object kind -eq 'release') {
    $changes = Get-PrepareContent $entry (Join-Path $root $entry.name)
    if ($changes.Contains('.github/workflows/merge.yml')) {
        $merge = $changes['.github/workflows/merge.yml']
        if ($merge -notmatch '(?m)^      skip_publish: true\r?$' -or
            $merge -match 'inputs\.skip_publish|^      skip_publish:\s*$') {
            throw "$($entry.name): Merge could still publish a release-only package."
        }
    }
}

$temp = [IO.Directory]::CreateTempSubdirectory('novolis-rollout-tests-').FullName
$priorEnvironment = @{}
$envVars = @('EVENT_NAME', 'SKIP_PUBLISH', 'PUBLISH_FILES', 'CHANGED_FILES', 'FILTER_CI', 'VERSION_FILE', 'GITHUB_OUTPUT')
foreach ($name in $envVars) { $priorEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process') }
try {
    $workflow = Get-Content -LiteralPath (Join-Path $root 'novolis-workflows/.github/workflows/dotnet-merge-publish.yml') -Raw
    $text = [regex]::Match($workflow, '(?ms)^      - id: gate\r?\n.*?^        run: \|\r?\n(.*?)^\s{2}ci:').Groups[1].Value
    if (-not $text) { throw 'Shared Merge gate script could not be located.' }
    $gate = [scriptblock]::Create($text)
    $env:VERSION_FILE = 'build/version.json'
    $env:GITHUB_OUTPUT = Join-Path $temp 'gate.txt'
    $cases = @(
        @{ Name = 'intent-and-caller'; Files = @('build/version.json','build/version.props','.github/workflows/merge.yml'); Publish = @('build/version.json'); Ci = $true; Expected = 'true,true,false' }
        @{ Name = 'props-only'; Files = @('build/version.props'); Publish = @(); Ci = $true; Expected = 'true,false,true' }
        @{ Name = 'tests-only'; Files = @('tests/Foo.cs'); Publish = @('tests/Foo.cs'); Ci = $true; Expected = 'true,false,true' }
        @{ Name = 'source-and-tests'; Files = @('tests/Foo.cs','src/Foo.cs'); Publish = @('tests/Foo.cs','src/Foo.cs'); Ci = $true; Expected = 'true,true,true' }
        @{ Name = 'release-only-call'; Files = @('src/Foo.cs'); Publish = @('src/Foo.cs'); Ci = $true; Skip = $true; Expected = 'true,false,true' }
        @{ Name = 'dispatch'; Files = @(); Publish = @(); Ci = $false; Dispatch = $true; Expected = 'true,true,true' }
        @{ Name = 'docs-only'; Files = @('docs/Example.md'); Publish = @(); Ci = $false; Expected = 'false,false,true' }
    )
    foreach ($case in $cases) {
        $env:EVENT_NAME = if ($case.ContainsKey('Dispatch')) { 'workflow_dispatch' } else { 'push' }
        $env:SKIP_PUBLISH = if ($case.ContainsKey('Skip')) { 'true' } else { 'false' }
        $env:FILTER_CI = $case.Ci.ToString().ToLowerInvariant()
        $env:PUBLISH_FILES = ConvertTo-Json -InputObject $case.Publish -Compress
        $env:CHANGED_FILES = ConvertTo-Json -InputObject $case.Files -Compress
        [IO.File]::WriteAllText($env:GITHUB_OUTPUT, '')
        & $gate
        $result = (Get-Content -LiteralPath $env:GITHUB_OUTPUT | ForEach-Object { ($_ -split '=', 2)[1] }) -join ','
        if ($result -cne $case.Expected) { throw "Workflow gate $($case.Name): expected $($case.Expected), got $result." }
    }

    Invoke-WithNuGetOnly {
        param($restoreTemp, $config)
        $project = Join-Path $restoreTemp 'Empty.csproj'
        [IO.File]::WriteAllText($project, '<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net11.0</TargetFramework></PropertyGroup></Project>')
        Invoke-NuGetRestore $project $config
        $assets = Get-Content -LiteralPath (Join-Path $restoreTemp 'obj/project.assets.json') -Raw | ConvertFrom-Json -AsHashtable
        $sources = @($assets.project.restore.sources.Keys | Sort-Object)
        $allowed = @('https://api.nuget.org/v3/index.json', 'https://nuget.pkg.github.com/Novolis-Platform/index.json')
        if (Compare-Object $allowed $sources) { throw "Unexpected restore sources: $($sources -join ', ')" }
        if ($assets.packageFolders.Count -ne 1 -or
            @($assets.packageFolders.Keys)[0].TrimEnd('/', '\') -ne $env:NUGET_PACKAGES) {
            throw 'The restore did not use only its isolated package cache.'
        }
    }

    & {
        function Invoke-NuGetRestore([string]$Path, [string]$Config) {
            # Parse the generated solution without contacting either feed.
            $projects = @(dotnet sln $Path list | Where-Object { $_ -like '*.csproj' })
            if ($LASTEXITCODE -ne 0 -or $projects.Count -ne 2) { throw 'The two-package probe solution did not load.' }
            throw [OperationCanceledException]::new('Fixture stops after parsing the solution.')
        }
        $entry = @{
            name = 'fixture'
            packages = @(
                @{ id = 'Novolis.Fixture.One'; frameworks = @('net11.0'); tool = $false }
                @{ id = 'Novolis.Fixture.Two'; frameworks = @('net11.0'); tool = $false }
            )
        }
        try {
            Test-PublishedPackages @($entry) @{} $temp ''
            throw 'The package probe fixture did not reach restore.'
        } catch [OperationCanceledException] {
            if ($_.Exception.Message -ne 'Fixture stops after parsing the solution.') { throw }
        }
    }

    # Local-only Git integration test; this fixture's origin is a temporary bare repository.
    $repository = Join-Path $temp 'fixture'
    $remote = Join-Path $temp 'remote.git'
    $fakeGov = Join-Path $temp 'novolis-governance'
    foreach ($directory in @($repository, $remote, $fakeGov)) { [void][IO.Directory]::CreateDirectory($directory) }
    Invoke-Git $remote @('init', '--bare', '-b', 'main')
    Invoke-Git $fakeGov @('init', '-b', 'main')
    if ($plan.blockers.Count -gt 0 -and $plan.waves.Count -gt 1) {
        $blocked = $false
        try { & (Join-Path $PSScriptRoot 'generated/Push-Wave-02.ps1') -WorkspaceRoot $temp -Execute }
        catch {
            if ($_.Exception.Message -notlike 'Rollout is blocked:*') { throw }
            $blocked = $true
        }
        if (-not $blocked) { throw 'Push did not enforce graph blockers without scoped preflight.' }
    }
    Invoke-Git $repository @('init', '-b', 'main')
    Invoke-Git $repository @('config', 'user.name', 'Rollout fixture')
    Invoke-Git $repository @('config', 'user.email', 'rollout-fixture@example.invalid')
    Invoke-Git $repository @('config', 'core.autocrlf', 'false')
    Invoke-Git $repository @('config', 'commit.gpgsign', 'false')
    Invoke-Git $repository @('remote', 'add', 'origin', $remote)
    [void][IO.Directory]::CreateDirectory((Join-Path $repository 'build'))
    [void][IO.Directory]::CreateDirectory((Join-Path $repository '.github/workflows'))
    [IO.File]::WriteAllText((Join-Path $repository 'build/version.json'), '{"year":2027,"major":0,"minor":0,"publicPackage":true}')
    $fixtureMerge = Join-Path $repository '.github/workflows/merge.yml'
    [IO.File]::WriteAllText($fixtureMerge, "    paths-ignore:`n      - 'build/version.json'`n      - 'build/version.props'`n")
    $solution = Join-Path $repository 'Fixture.slnx'
    [IO.File]::WriteAllText($solution, '<Solution />')
    $projectRelative = 'src/Fixture/Fixture.csproj'
    $project = Join-Path $repository $projectRelative
    [void][IO.Directory]::CreateDirectory((Split-Path $project -Parent))
    [IO.File]::WriteAllText($project, '<Project />')
    $retiredPath = 'src/Fixture/Retired.cs'
    [IO.File]::WriteAllText((Join-Path $repository $retiredPath), 'internal class Retired {}')
    Invoke-Git $repository @('add', '.')
    Invoke-Git $repository @('commit', '-m', 'Fixture baseline')
    Invoke-Git $repository @('push', '-u', 'origin', 'main')

    & {
        function Assert-RolloutRepo([string]$Repo, [string]$Name) {
            if ($Repo -ne $repository -or $Name -ne 'fixture' -or
                (Invoke-Git $Repo @('remote', 'get-url', 'origin')) -ne $remote) { throw 'Invalid fixture remote.' }
        }
        $entry = @{ name = 'fixture'; kind = 'merge'; packages = @(@{ project = "fixture/$projectRelative" }) }
        [IO.File]::WriteAllText($solution, "<Solution><Project Path=`"$projectRelative`" /></Solution>")
        $projectContent = '<Project><ItemGroup><ProjectReference Include="../Other/Other.csproj" /></ItemGroup></Project>'
        [IO.File]::WriteAllText($project, $projectContent)
        $addedPath = 'src/Fixture/Replacement.cs'
        [IO.File]::WriteAllText((Join-Path $repository $addedPath), 'internal class Replacement {}')
        Invoke-Git $repository @('add', '--', $addedPath)
        Invoke-Git $repository @('rm', '--', $retiredPath)
        $approved = @{
            'Fixture.slnx' = Get-ApprovedRolloutChangeHash $repository $entry 'Fixture.slnx'
            $projectRelative = Get-ApprovedRolloutChangeHash $repository $entry $projectRelative
            $addedPath = Get-ApprovedRolloutChangeHash $repository $entry $addedPath
            $retiredPath = Get-ApprovedRolloutChangeHash $repository $entry $retiredPath
        }
        $rejected = $false
        try { Get-ApprovedRolloutChangeHash $repository @{ name = 'fixture'; packages = @() } $projectRelative } catch {
            if ($_.Exception.Message -notlike '*manifest package projects*') { throw }
            $rejected = $true
        }
        if (-not $rejected) { throw 'Preflight approved a project absent from the manifest.' }
        [IO.File]::AppendAllText($project, '<!-- edit after preflight -->')
        $rejected = $false
        try { Prepare-RolloutRepo $entry $temp '' '' $approved } catch {
            if ($_.Exception.Message -notlike '*has changed since preflight*') { throw }
            $rejected = $true
        }
        if (-not $rejected) { throw 'Prepare accepted a changed project after preflight.' }
        [IO.File]::WriteAllText($project, $projectContent)
        Prepare-RolloutRepo $entry $temp '' '' $approved
        if ((Get-Content -LiteralPath $fixtureMerge -Raw).Contains('build/version.json') -or
            -not (Get-Content -LiteralPath $fixtureMerge -Raw).Contains('build/version.props')) { throw 'Version intent is still ignored.' }
        Remove-Item -LiteralPath (Join-Path $repository 'build/version.props')
        Prepare-RolloutRepo $entry $temp
        [IO.File]::WriteAllText((Join-Path $repository 'unrelated.txt'), 'do not commit')
        $rejected = $false
        try { Push-RolloutRepo $entry $temp } catch {
            if ($_.Exception.Message -notlike '*do not match its prepare receipt*') { throw }
            $rejected = $true
        }
        if (-not $rejected) { throw 'Push accepted an unrelated edit.' }
        Remove-Item -LiteralPath (Join-Path $repository 'unrelated.txt')
        Push-RolloutRepo $entry $temp
        Push-RolloutRepo $entry $temp
        if ((Invoke-Git $repository @('rev-list', '--count', 'HEAD')) -ne '2') { throw 'Retry made an extra commit.' }
        if ((Invoke-Git $repository @('show', 'HEAD:Fixture.slnx')) -notlike '*Fixture.csproj*') {
            throw 'The approved solution change was not included in the release commit.'
        }
        if ((Invoke-Git $repository @('show', "HEAD:$projectRelative")) -cne $projectContent) {
            throw 'The approved package project change was not included in the release commit.'
        }
        $contents = @(Invoke-Git $repository @('ls-tree', '-r', '--name-only', 'HEAD'))
        if ($addedPath -notin $contents -or $retiredPath -in $contents) {
            throw 'The approved source migration was not included in the release commit.'
        }
    }
    Write-Host 'PowerShell syntax, dry runs, blocked execution, Merge gate cases, isolated NuGet configuration, probe solution parsing, and local prepare/push retries passed.'
} finally {
    foreach ($name in $envVars) { [Environment]::SetEnvironmentVariable($name, $priorEnvironment[$name], 'Process') }
    Remove-Item -LiteralPath $temp -Recurse -Force
}
