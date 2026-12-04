# Shared launcher for novolis-work from Cursor hooks (PowerShell glue only).
$ErrorActionPreference = 'Stop'

function Get-NovolisCheckoutRoot {
    $dir = $PSScriptRoot
    while ($dir) {
        if ((Test-Path (Join-Path $dir 'Novolis.Platform.slnx')) -or (Test-Path (Join-Path $dir 'novolis-governance'))) {
            if (Test-Path (Join-Path $dir 'novolis-governance')) {
                return $dir
            }
        }
        $parent = Split-Path -Parent $dir
        if ($parent -eq $dir) { break }
        $dir = $parent
    }
    if ($env:NOVOLIS_ROOT -and (Test-Path $env:NOVOLIS_ROOT)) {
        return (Resolve-Path $env:NOVOLIS_ROOT).Path
    }
    throw 'Could not resolve Novolis checkout root.'
}

function Invoke-NovolisWork {
    param(
        [Parameter(Mandatory)]
        [string[]]$WorkArgs
    )
    $root = Get-NovolisCheckoutRoot
    $project = Join-Path $root 'novolis-tools\src\Novolis.Work.Tool\Novolis.Work.Tool.csproj'
    $dotnetArgs = @(
        'run',
        '--project', $project,
        '-p:NovolisUseProjectReferences=true',
        '--no-launch-profile',
        '--'
    ) + $WorkArgs
    & dotnet @dotnetArgs
    return $LASTEXITCODE
}
