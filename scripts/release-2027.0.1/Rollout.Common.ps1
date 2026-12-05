$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$script:ReleaseLine = '2027.0.1'
$script:ManifestPath = Join-Path $PSScriptRoot 'generated/waves.json'
$script:Governance = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent

function Resolve-Workspace([string]$Root) {
    if (-not $Root) { $Root = Split-Path $script:Governance -Parent }
    (Resolve-Path -LiteralPath $Root).Path
}

function Invoke-Git([string]$Repo, [string[]]$Arguments) {
    $result = & git -C $Repo @Arguments
    if ($LASTEXITCODE -ne 0) { throw "Git failed in $Repo ($($Arguments[0]), exit $LASTEXITCODE)." }
    $result
}

function Assert-RolloutRepo([string]$Repo, [string]$Name) {
    $origin = Invoke-Git $Repo @('remote', 'get-url', 'origin')
    if ($origin -notmatch ('^(https://github\.com/|git@github\.com:|ssh://git@github\.com/)Novolis-Platform/' +
            [regex]::Escape($Name) + '(\.git)?$')) { throw "$Name does not point to its Novolis-Platform origin." }
    if ((Invoke-Git $Repo @('branch', '--show-current')) -ne 'main') { throw "$Name is not on main." }
}

function Get-RolloutPlan([string]$ExpectedHash) {
    $actual = Get-ManifestHash
    if ($ExpectedHash -and $ExpectedHash -ne $actual) { throw 'Generated step does not match waves.json; regenerate the plan.' }
    $plan = Get-Content -LiteralPath $script:ManifestPath -Raw | ConvertFrom-Json
    if ($plan.line -ne $script:ReleaseLine) { throw 'Manifest version line mismatch.' }
    $plan
}

function Get-ManifestHash {
    $text = [IO.File]::ReadAllText($script:ManifestPath).Replace("`r`n", "`n")
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($text)))
}

function Assert-NoBlockers($Plan) {
    if ($Plan.blockers.Count -ne 0) {
        throw "Rollout is blocked:`n$($Plan.blockers -join "`n")"
    }
}

function Get-StatePath([string]$Root, [string]$Name, [string]$ManifestHash) {
    $repo = Join-Path $Root 'novolis-governance'
    $gitDir = Invoke-Git $repo @('rev-parse', '--absolute-git-dir')
    if (-not $ManifestHash) { $ManifestHash = Get-ManifestHash }
    Join-Path $gitDir "novolis-rollout/$manifestHash/$Name.json"
}

function Get-RolloutPrefix($Plan, [int]$ThroughWave) {
    if ($ThroughWave -lt 1 -or $ThroughWave -gt $Plan.waves.Count) {
        throw "Wave $ThroughWave does not exist in this manifest."
    }
    $names = @($Plan.waves[0..($ThroughWave - 1)] | ForEach-Object { $_ })
    [ordered]@{
        line = $Plan.line
        waves = @($Plan.waves[0..($ThroughWave - 1)])
        repositories = @($Plan.repositories | Where-Object { $_.name -in $names })
        edges = @($Plan.edges | Where-Object { $_.from -in $names })
    } | ConvertTo-Json -Depth 20 -Compress
}

function Import-VerifiedPrefix($Plan, [int]$ThroughWave, [string]$Root, [string]$PreviousCommit) {
    $repo = Join-Path $Root 'novolis-governance'
    $revision = Invoke-Git $repo @('rev-parse', '--verify', '--end-of-options', "$PreviousCommit^{commit}")
    $blob = "${revision}:scripts/release-2027.0.1/generated/waves.json"
    $oldText = ((Invoke-Git $repo @('show', $blob)) -join "`n") + "`n"
    $oldHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($oldText)))
    $old = ConvertFrom-Json -InputObject $oldText
    if ((Get-RolloutPrefix $old $ThroughWave) -cne (Get-RolloutPrefix $Plan $ThroughWave)) {
        throw "Previously verified waves 01–$ThroughWave changed; they cannot be imported."
    }
    $receipts = @{}
    for ($i = 1; $i -le $ThroughWave; $i++) {
        $key = "verified-wave-$i"
        $verified = Read-State (Get-StatePath $Root $key $oldHash)
        $receipts[$key] = $verified
        foreach ($name in $Plan.waves[$i - 1]) {
            $key = "pushed-$name"
            $pushed = Read-State (Get-StatePath $Root $key $oldHash)
            if ($pushed.commit -ne $verified.$name) { throw "Push and verification receipts disagree for $name." }
            $receipts[$key] = $pushed
        }
    }
    foreach ($key in $receipts.Keys) {
        $path = Get-StatePath $Root $key
        if ((Test-Path -LiteralPath $path) -and
            (ConvertTo-Json (Read-State $path) -Depth 20 -Compress) -cne
                (ConvertTo-Json $receipts[$key] -Depth 20 -Compress)) {
            throw "Existing receipt $key conflicts with the earlier manifest."
        }
    }
    foreach ($key in $receipts.Keys) { Write-State (Get-StatePath $Root $key) $receipts[$key] }
    Write-Host "Retained verification for unchanged waves 01–$ThroughWave."
}

function Write-State([string]$Path, $Value) {
    [void][IO.Directory]::CreateDirectory((Split-Path $Path -Parent))
    $temp = "$Path.$([Guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::WriteAllText($temp, ($Value | ConvertTo-Json -Depth 10))
        [IO.File]::Move($temp, $Path, $true)
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force }
    }
}

function Read-State([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { throw "Missing rollout receipt: $Path" }
    Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
}

function Assert-ReleaseVersion([string]$Repo) {
    & dotnet run --file (Join-Path $script:Governance 'scripts/verify-platform-version.cs') -- --repo $Repo --minor 1 --require-props
    if ($LASTEXITCODE -ne 0) { throw "Version verification failed in $Repo." }
}

function Get-ChangedFiles([string]$Repo) {
    @(Invoke-Git $Repo @('status', '--porcelain=v1', '-uall') | ForEach-Object {
        if ($_.Length -lt 4 -or $_.Contains(' -> ')) { throw "Unexpected Git status in ${Repo}: $_" }
        $_.Substring(3)
    } | Sort-Object -Unique)
}

function Get-ApprovedRolloutChangeHash([string]$Repo, $Entry, [string]$Path) {
    $packageProjects = @($Entry.packages | ForEach-Object { $_.project })
    $file = Join-Path $Repo $Path
    $exists = Test-Path -LiteralPath $file -PathType Leaf
    $rootPackaging = $Path -cmatch '^([A-Za-z0-9._-]+\.slnx|Directory\.Packages\.props|README\.md|\.novolis/packages\.json)$'
    $sourceOrTest = $Path -cmatch '^(src|tests)/(?:[A-Za-z0-9_-][A-Za-z0-9._-]*/)*[A-Za-z0-9_-][A-Za-z0-9._-]*\.(cs|csproj|md)$'
    $docs = $Path -cmatch '^docs/(?:[A-Za-z0-9_-][A-Za-z0-9._-]*/)*[A-Za-z0-9_-][A-Za-z0-9._-]*\.md$'
    if (-not ($rootPackaging -or $sourceOrTest -or $docs) -or
        ($exists -and $Path -clike 'src/*.csproj' -and "$($Entry.name)/$Path" -cnotin $packageProjects)) {
        throw "Only explicitly listed packaging files, manifest package projects, and related source, tests, and docs can accompany a wave: $Path"
    }
    if ($exists) {
        [void](Invoke-Git $Repo @('ls-files', '--error-unmatch', '--', $Path))
    } else {
        [void](Invoke-Git $Repo @('cat-file', '-e', "HEAD:$Path"))
    }
    Get-RolloutFileHash $file
}

function Get-RolloutFileHash([string]$Path) {
    if (Test-Path -LiteralPath $Path) {
        if ((Get-Item -LiteralPath $Path).Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "A rollout file cannot be a symbolic link: $Path"
        }
        return (Get-FileHash -LiteralPath $Path).Hash
    }
    return ''
}

function Get-PrepareContent($Entry, [string]$Repo) {
    $intent = Join-Path $Repo 'build/version.json'
    $doc = Get-Content -LiteralPath $intent -Raw | ConvertFrom-Json -AsHashtable
    if ($doc.year -ne 2027 -or $doc.major -ne 0 -or $doc.minor -notin @(0, 1)) {
        throw "Invalid starting platform version: $intent"
    }
    $doc.minor = 1
    $updates = [ordered]@{'build/version.json' = (($doc | ConvertTo-Json -Depth 20) + "`n")}
    if ($Entry.kind -in 'merge', 'release') {
        $relative = '.github/workflows/merge.yml'
        $workflow = [IO.File]::ReadAllText((Join-Path $Repo $relative))
        $updated = if ($Entry.kind -eq 'merge') {
            [regex]::Replace($workflow, "(?m)^      - 'build/version\.json'\r?\n", '')
        } else {
            # Keep version-only pushes quiet; only a published GitHub Release packs these repos.
            $releaseOnly = [regex]::Replace($workflow,
                '(?m)(^  workflow_dispatch:\r?\n)    inputs:\r?\n      skip_publish:\r?\n        type: boolean\r?\n        default: false\r?\n', '$1')
            [regex]::Replace($releaseOnly, '(?m)^      skip_publish: \$\{\{ inputs\.skip_publish == true \}\}', '      skip_publish: true')
        }
        if ($updated -cne $workflow) { $updates[$relative] = $updated }
    }
    $updates
}

function Prepare-RolloutRepo($Entry, [string]$Root, [string]$ExpectedBase, [string]$Checkout, $ApprovedChanges) {
    $name = $Entry.name
    $repo = if ($Checkout) { $Checkout } else { Join-Path $Root $name }
    Assert-RolloutRepo $repo $name
    $pushed = Get-StatePath $Root "pushed-$name"
    if (Test-Path -LiteralPath $pushed) {
        $pushedHead = (Read-State $pushed).commit
        if ((Invoke-Git $repo @('rev-parse', 'HEAD')) -eq $pushedHead -and @(Get-ChangedFiles $repo).Count -eq 0) {
            Write-Host "$name is already published at $pushedHead."
            return
        }
    }
    $receipt = Get-StatePath $Root "prepared-$name"
    if (Test-Path -LiteralPath $receipt) {
        $record = Read-State $receipt
        if ((Invoke-Git $repo @('rev-parse', 'HEAD')) -eq $record.base) {
            Complete-Prepare $repo $record
        } else {
            Write-Host "$name has advanced past its prepare receipt; use the push step to resume."
        }
        return
    }
    $existingFiles = @(Get-ChangedFiles $repo)
    if ($ApprovedChanges -and $ApprovedChanges.Count -ne $existingFiles.Count) {
        throw "$name no longer has the exact packaging changes approved during preflight."
    }
    if (@($existingFiles | Where-Object { -not $ApprovedChanges -or -not $ApprovedChanges.Contains($_) }).Count -ne 0) {
        throw "$name has unapproved local changes; leave them intact and use a clean checkout."
    }
    $head = Invoke-Git $repo @('rev-parse', 'HEAD')
    if ($ExpectedBase -and $head -ne $ExpectedBase) {
        throw "$name changed since preflight; re-evaluate the release graph before proceeding."
    }
    if ($head -ne (Invoke-Git $repo @('rev-parse', 'refs/remotes/origin/main'))) {
        throw "$name has local commits or is behind origin/main."
    }
    $updates = Get-PrepareContent $Entry $repo
    foreach ($file in $existingFiles) {
        $path = Join-Path $repo $file
        if ($updates.Contains($file) -or (Get-RolloutFileHash $path) -ne $ApprovedChanges[$file]) {
            throw "$name/$file has changed since preflight or overlaps a generated version change."
        }
        $updates[$file] = if (Test-Path -LiteralPath $path) { [IO.File]::ReadAllText($path) } else { $null }
    }
    $temp = [IO.Directory]::CreateTempSubdirectory('novolis-version-').FullName
    try {
        [void][IO.Directory]::CreateDirectory((Join-Path $temp 'build'))
        [IO.File]::WriteAllText((Join-Path $temp 'build/version.json'), $updates['build/version.json'])
        & dotnet run --file (Join-Path $script:Governance 'scripts/sync-version-props.cs') -- --repo $temp
        if ($LASTEXITCODE -ne 0) { throw "Could not generate version.props for $name." }
        Assert-ReleaseVersion $temp
        $updates['build/version.props'] = [IO.File]::ReadAllText((Join-Path $temp 'build/version.props'))
        $files = @($updates.Keys | Where-Object {
            $path = Join-Path $repo $_
            $_ -in $existingFiles -or -not (Test-Path -LiteralPath $path) -or [IO.File]::ReadAllText($path) -cne $updates[$_]
        })
        if ($files.Count -eq 0) { throw "$name is already on this line without a rollout receipt; inspect before publishing." }
        # Journal the expected content before editing so an interrupted prepare can be recovered.
        $items = [ordered]@{}
        foreach ($file in $files) {
            $path = Join-Path $repo $file
            $original = Get-RolloutFileHash $path
            $hash = if ($null -eq $updates[$file]) { '' } else {
                [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($updates[$file])))
            }
            $items[$file] = @{ original = $original; hash = $hash; content = $updates[$file] }
        }
        Write-State $receipt @{ base = $head; files = $items }
        Complete-Prepare $repo (Read-State $receipt)
    } finally {
        Remove-Item -LiteralPath $temp -Recurse -Force
    }
}

function Complete-Prepare([string]$Repo, $Record) {
    $files = @($Record.files.PSObject.Properties.Name)
    if (@(Get-ChangedFiles $Repo | Where-Object { $_ -notin $files }).Count -ne 0) {
        throw "Unrelated local changes in $Repo."
    }
    foreach ($file in $files) {
        $path = Join-Path $Repo $file
        $current = Get-RolloutFileHash $path
        $expected = $Record.files.$file
        if ($current -notin @($expected.original, $expected.hash)) { throw "$path changed since prepare started." }
    }
    foreach ($file in $files) {
        if ($null -ne $Record.files.$file.content) {
            [IO.File]::WriteAllText((Join-Path $Repo $file), $Record.files.$file.content)
        }
    }
    Assert-ReleaseVersion $Repo
}

function Push-RolloutRepo($Entry, [string]$Root, [string]$Checkout) {
    $name = $Entry.name
    $repo = if ($Checkout) { $Checkout } else { Join-Path $Root $name }
    Assert-RolloutRepo $repo $name
    $pushedPath = Get-StatePath $Root "pushed-$name"
    if (Test-Path -LiteralPath $pushedPath) {
        $pushedHead = (Read-State $pushedPath).commit
        if ((Invoke-Git $repo @('rev-parse', 'HEAD')) -eq $pushedHead -and @(Get-ChangedFiles $repo).Count -eq 0) {
            Write-Host "$name is already pushed at $pushedHead."
            return
        }
    }
    $prepared = Read-State (Get-StatePath $Root "prepared-$name")
    $files = @($prepared.files.PSObject.Properties.Name | Sort-Object)
    $head = Invoke-Git $repo @('rev-parse', 'HEAD')
    if ($head -eq $prepared.base) {
        if (((Get-ChangedFiles $repo) -join "`n") -cne ($files -join "`n")) {
            throw "$name working changes do not match its prepare receipt."
        }
        foreach ($file in $files) {
            if ((Get-RolloutFileHash (Join-Path $repo $file)) -ne $prepared.files.$file.hash) {
                throw "$name/$file changed since prepare."
            }
        }
        Assert-ReleaseVersion $repo
        $present = @($files | Where-Object { $prepared.files.$_.hash })
        if ($present.Count) { Invoke-Git $repo (@('add', '--') + $present) }
        Invoke-Git $repo (@('commit', '--only', '-m', "Release platform line $script:ReleaseLine", '--') + $files)
        $head = Invoke-Git $repo @('rev-parse', 'HEAD')
    } else {
        if (@(Get-ChangedFiles $repo).Count -ne 0 -or
            (Invoke-Git $repo @('rev-parse', 'HEAD^')) -ne $prepared.base -or
            (Invoke-Git $repo @('show', '-s', '--format=%s', 'HEAD')) -ne "Release platform line $script:ReleaseLine" -or
            ((Invoke-Git $repo @('diff-tree', '--no-commit-id', '--name-only', '-r', 'HEAD') | Sort-Object) -join "`n") -cne ($files -join "`n")) {
            throw "$name has moved away from its prepare receipt."
        }
        foreach ($file in $files) {
            if ((Get-RolloutFileHash (Join-Path $repo $file)) -ne $prepared.files.$file.hash) {
                throw "$name/$file does not match the prepare receipt."
            }
        }
    }
    $upstream = Invoke-Git $repo @('rev-parse', 'refs/remotes/origin/main')
    if ($upstream -ne $head) {
        if ($upstream -ne $prepared.base) { throw "$name origin/main moved; no push attempted." }
        Invoke-Git $repo @('push', 'origin', 'main')
    }
    $receipt = Get-StatePath $Root "pushed-$name"
    if (Test-Path -LiteralPath $receipt) {
        if ((Read-State $receipt).commit -ne $head) { throw "Conflicting push receipt for $name." }
        return
    }
    if ($Entry.kind -eq 'release') {
        $tag = "v$script:ReleaseLine"
        $tagRef = "refs/tags/$tag"
        $tagged = @(Invoke-Git $repo @('ls-remote', '--tags', 'origin', $tagRef, "$tagRef^{}"))
        if ($tagged.Count -eq 0) {
            & gh release create $tag --repo "Novolis-Platform/$name" --target $head --title $tag --notes "Publish the $script:ReleaseLine platform package line."
            if ($LASTEXITCODE -ne 0) { throw "Release creation failed for $name. Check the printed error before retrying." }
        } else {
            if (($tagged[-1] -split "`t")[0] -ne $head) { throw "$name already has $tag at another commit." }
            $existing = & gh release view $tag --repo "Novolis-Platform/$name" --json isDraft --jq '.isDraft'
            if ($LASTEXITCODE -ne 0 -or $existing -ne 'false') { throw "$name/$tag exists but no published release was confirmed." }
        }
    }
    Write-State $receipt @{ commit = $head }
}
