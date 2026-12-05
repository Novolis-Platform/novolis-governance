#Requires -Version 7.0
# Generated from waves.json; regenerate with New-PublishWaves.ps1.
[CmdletBinding()]
param([string]$WorkspaceRoot, [switch]$Execute)
& (Join-Path $PSScriptRoot '../Invoke-Wave.ps1') -Action Prepare -Wave 16 -ManifestHash '80209B544A479A17E4FB9EFEB7D3C6DF21A026B0B6D4D78932DB5A3723132BD7' -WorkspaceRoot $WorkspaceRoot -Execute:$Execute
