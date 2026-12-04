#Requires -Version 7.0
# Generated from waves.json; regenerate with New-PublishWaves.ps1.
[CmdletBinding()]
param([string]$WorkspaceRoot, [switch]$Execute)
& (Join-Path $PSScriptRoot '../Invoke-Wave.ps1') -Action Prepare -Wave 14 -ManifestHash 'F1034FFD0A02062D3A6ED4D0EFCC853707C81BE5DF8A70F08F27A7CD5F76ABA8' -WorkspaceRoot $WorkspaceRoot -Execute:$Execute
