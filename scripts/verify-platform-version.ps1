#Requires -Version 7.0
param(
    [Parameter(Mandatory = $true)][string]$RepoPath,
    [int]$ExpectedYear = 2027,
    [int]$ExpectedMajor = 0,
    [int]$ExpectedMinor = 0,
    [switch]$RequireProps
)
$ErrorActionPreference = 'Stop'
$cs = Join-Path $PSScriptRoot 'verify-platform-version.cs'
$forward = @('--repo', $RepoPath, '--year', $ExpectedYear, '--major', $ExpectedMajor, '--minor', $ExpectedMinor)
if ($RequireProps) { $forward += '--require-props' }
& dotnet run --file $cs -- @forward
exit $LASTEXITCODE
