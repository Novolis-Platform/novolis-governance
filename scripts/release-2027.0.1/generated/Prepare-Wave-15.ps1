#Requires -Version 7.0
# Generated from waves.json; regenerate with New-PublishWaves.ps1.
[CmdletBinding()]
param([string]$WorkspaceRoot, [switch]$Execute)
& (Join-Path $PSScriptRoot '../Invoke-Wave.ps1') -Action Prepare -Wave 15 -ManifestHash '0F6148AED18B01E92A705F32AD1509CAB63BE156A38CAE4069307E0E601DEEBE' -WorkspaceRoot $WorkspaceRoot -Execute:$Execute
