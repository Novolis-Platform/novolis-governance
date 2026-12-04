#Requires -Version 7.0
[CmdletBinding()]
param([string]$WorkspaceRoot, [switch]$Execute, [switch]$Check)

$ErrorActionPreference = 'Stop'
if ($Execute -and $Check) { throw 'Choose either -Execute or -Check.' }
if (-not $WorkspaceRoot) { $WorkspaceRoot = Join-Path $PSScriptRoot '../../..' }
$WorkspaceRoot = (Resolve-Path -LiteralPath $WorkspaceRoot).Path
$destination = Join-Path $PSScriptRoot 'generated'
$temporary = [IO.Directory]::CreateTempSubdirectory('novolis-wave-plan-').FullName
try {
    & dotnet run --file (Join-Path $PSScriptRoot 'Get-PlatformPublishWaves.cs') -- $WorkspaceRoot $PSScriptRoot $temporary
    $result = $LASTEXITCODE
    if ($result -gt 1 -or -not (Test-Path -LiteralPath (Join-Path $temporary 'waves.json'))) {
        throw "Wave evaluation failed (exit $result)."
    }

    $generated = @(Get-ChildItem -LiteralPath $temporary -File)
    if ($Check) {
        $existing = @(Get-ChildItem -LiteralPath $destination -File)
        if (Compare-Object @($generated.Name | Sort-Object) @($existing.Name | Sort-Object)) {
            throw 'Generated file list is stale.'
        }
        foreach ($file in $generated) {
            $expected = [IO.File]::ReadAllText($file.FullName).Replace("`r`n", "`n")
            $actual = [IO.File]::ReadAllText((Join-Path $destination $file.Name)).Replace("`r`n", "`n")
            if ($expected -cne $actual) {
                throw "Generated file is stale: $($file.Name)"
            }
        }
        Write-Host 'Generated artifacts match the evaluated graph.'
    } elseif ($Execute) {
        [void][IO.Directory]::CreateDirectory($destination)
        foreach ($file in $generated) { Copy-Item -LiteralPath $file.FullName -Destination $destination -Force }
        Get-ChildItem -LiteralPath $destination -File | Where-Object {
            $_.Name -match '^(Prepare|Push|Verify)-Wave-\d+\.ps1$' -and $_.Name -notin $generated.Name
        } | Remove-Item -Force
    } else {
        Get-Content -LiteralPath (Join-Path $temporary 'waves.md')
    }
    if ($result -ne 0) { throw 'The evaluated rollout has blockers. See the wave report.' }
} finally {
    Remove-Item -LiteralPath $temporary -Recurse -Force
}
