#Requires -Version 7.0
<#
.SYNOPSIS
  Shared helpers for Novolis GitHub Packages (GPR) NuGet maintenance scripts.
#>

# When this file is dot-sourced, $PSScriptRoot is .../scripts/lib.
$script:GprLibDir = $PSScriptRoot

function Assert-GhCli {
    if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
        throw 'GitHub CLI (gh) is required. Install from https://cli.github.com/'
    }
}

function Assert-NovolisGhQuota {
    param([int]$MinimumRemaining = 2000)

    $raw = & gh api rate_limit --jq '{remaining:.resources.core.remaining,reset:.resources.core.reset}' 2>&1
    $text = ($raw | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) {
        throw "Could not read GitHub quota before a spending call. $text"
    }
    $quota = $text | ConvertFrom-Json
    $remaining = [int]$quota.remaining
    if ($remaining -ge $MinimumRemaining) {
        return
    }
    $resetAt = [DateTimeOffset]::FromUnixTimeSeconds([int64]$quota.reset).UtcDateTime
    throw "GitHub REST quota remaining is $remaining, need $MinimumRemaining. Reset at $($resetAt.ToString('yyyy-MM-dd HH:mm:ss')) UTC. Do not retry until then."
}

function Invoke-NovolisGhApi {
    param(
        [Parameter(Mandatory)]
        [string]$Endpoint,
        [Parameter(Mandatory)]
        [string]$Action
    )

    Assert-NovolisGhQuota
    $output = & gh api --cache 30m $Endpoint 2>&1
    $text = ($output | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) {
        if ($text -match 'rate limit|HTTP 403|HTTP 429') {
            throw "GitHub API rate limit while trying to $Action. Stop GPR scans and wait for the reset. $text"
        }
        throw "Failed to ${Action}: $text"
    }
    return $text
}

function Get-NovolisGprPackages {
    param(
        [Parameter(Mandatory)]
        [string]$Org
    )

    Assert-GhCli
    Assert-NovolisGhQuota -MinimumRemaining 3500
    $all = [System.Collections.Generic.List[object]]::new()
    $page = 1
    do {
        $raw = Invoke-NovolisGhApi "orgs/$Org/packages?package_type=nuget&per_page=100&page=$page" "list packages for org $Org (page $page)"
        $packages = $raw | ConvertFrom-Json
        if (-not $packages -or @($packages).Count -eq 0) { break }
        foreach ($pkg in @($packages)) {
            $all.Add($pkg)
        }
        $page++
    } while (@($packages).Count -eq 100)

    return $all
}

function Get-NovolisGprPackageVersions {
    param(
        [Parameter(Mandatory)]
        [string]$Org,
        [Parameter(Mandatory)]
        [string]$PackageName
    )

    Assert-GhCli
    $all = [System.Collections.Generic.List[object]]::new()
    $page = 1
    do {
        $encoded = [uri]::EscapeDataString($PackageName)
        $raw = Invoke-NovolisGhApi "orgs/$Org/packages/nuget/$encoded/versions?per_page=100&page=$page" "list versions for $PackageName (page $page)"
        $versions = $raw | ConvertFrom-Json
        if (-not $versions -or @($versions).Count -eq 0) { break }
        foreach ($v in @($versions)) {
            $all.Add($v)
        }
        $page++
    } while (@($versions).Count -eq 100)

    return $all
}

function Test-NovolisJunkPackageVersion {
    <#
    .SYNOPSIS
      Returns $true when a NuGet version is a known throwaway that poisons 2027.0.* floats.
    .DESCRIPTION
      Real Novolis CI versions are YEAR.MAJOR.MINOR.BUILD (four segments), e.g. 2026.1.6.53.
      Junk like 2026.1.99 or 2026.1.100 is three segments and sorts above legitimate builds
      under a platform-line float (2027.0.*).
    #>
    param(
        [Parameter(Mandatory)]
        [string]$Version
    )

    if ($Version -eq '1.0.0') {
        return $true
    }

    # Explicit denylist for known throwaways.
    if ($Version -match '^2026\.1\.(99|100)(\.|$)') {
        return $true
    }

    # Three-segment 2026.1.N where N looks like a local/bootstrap stub (high "minor").
    if ($Version -match '^2026\.1\.(\d+)$') {
        $third = [int]$Matches[1]
        if ($third -ge 90) {
            return $true
        }
    }

    # Manual float-poison seeds (9000+) outrank real GITHUB_RUN_NUMBER builds.
    if ($Version -match '^2027\.0\.0\.(\d+)$') {
        $build = [int]$Matches[1]
        if ($build -ge 9000) {
            return $true
        }
    }

    return $false
}

function Get-NovolisRoot {
    if ($env:NOVOLIS_ROOT) {
        return $env:NOVOLIS_ROOT
    }
    # lib -> scripts -> governance -> org checkout root
    $scripts = Split-Path $script:GprLibDir -Parent
    $governance = Split-Path $scripts -Parent
    return (Split-Path $governance -Parent)
}
