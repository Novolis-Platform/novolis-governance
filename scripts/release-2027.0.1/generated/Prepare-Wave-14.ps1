#Requires -Version 7.0
# Generated from waves.json; regenerate with New-PublishWaves.ps1.
[CmdletBinding()]
param([string]$WorkspaceRoot, [switch]$Execute)
& (Join-Path $PSScriptRoot '../Invoke-Wave.ps1') -Action Prepare -Wave 14 -ManifestHash '662A3416ACFDDB2507BC075A28F17C44DD08705A709EFCE98E7ED7056FF8BD36' -WorkspaceRoot $WorkspaceRoot -Execute:$Execute
