#Requires -Version 7.0
<#
.SYNOPSIS
  Keeps GitHub Issues and Discussions only on novolis-governance.
  Disables both on every other Novolis-Platform repository and comments a pointer
  on still-open issues (then closes them). Pull requests and security advisories are untouched.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$Org = 'Novolis-Platform',
    [string]$KeepRepo = 'novolis-governance',
    [string]$Pointer = 'https://github.com/Novolis-Platform/novolis-governance/tree/main/work',
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib\Gpr.ps1')
Assert-NovolisGhQuota -MinimumRemaining 250
$issueBody = @"
Cross-repo Novolis work is tracked in the governance work ledger:

$Pointer

This repository no longer accepts Issues or Discussions. Prefer a work item under ``novolis-governance/work`` (via ``novolis-work open``). Pull requests for code remain welcome per contribution policy.
"@

Write-Host "Listing repositories for $Org…"
$repos = gh api "orgs/$Org/repos?per_page=100" --paginate |
    ConvertFrom-Json |
    Where-Object { $_.name -ne $KeepRepo -and -not $_.archived }

foreach ($repo in $repos) {
    $full = "$Org/$($repo.name)"
    Write-Host "=== $full ==="

    if ($DryRun -or -not $PSCmdlet.ShouldProcess($full, 'Disable issues and discussions')) {
        Write-Host "  (dry-run) would disable has_issues/has_discussions"
    } else {
        Assert-NovolisGhQuota -MinimumRemaining 250
        gh api -X PATCH "repos/$full" -f has_issues=false -f has_discussions=false | Out-Null
        Write-Host "  disabled issues + discussions"
    }

    $openIssues = @()
    try {
        Assert-NovolisGhQuota -MinimumRemaining 250
        $openIssues = gh api "repos/$full/issues?state=open&per_page=100" --paginate |
            ConvertFrom-Json |
            Where-Object { -not $_.pull_request }
    } catch {
        Write-Warning "  could not list issues: $($_.Exception.Message)"
        continue
    }

    foreach ($issue in $openIssues) {
        $num = $issue.number
        Write-Host "  issue #$num"
        if ($DryRun -or -not $PSCmdlet.ShouldProcess("$full#$num", 'Comment and close')) {
            Write-Host "    (dry-run) would comment pointer and close"
            continue
        }

        gh issue comment "$full#$num" --body $issueBody | Out-Null
        gh issue close "$full#$num" --reason "not planned" --comment "Closed: track cross-repo work in $Pointer" | Out-Null
        Write-Host "    commented + closed"
    }
}

Write-Host "Done. Kept issues/discussions on $Org/$KeepRepo."
