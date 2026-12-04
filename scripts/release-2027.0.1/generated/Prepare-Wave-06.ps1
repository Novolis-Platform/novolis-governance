#Requires -Version 7.0
# Generated from waves.json; regenerate with New-PublishWaves.ps1.
[CmdletBinding()]
param([string]$WorkspaceRoot, [switch]$Execute)
& (Join-Path $PSScriptRoot '../Invoke-Wave.ps1') -Action Prepare -Wave 6 -ManifestHash 'E35B5BDACA834AC00DFDF6012D0DDA0E977D4230E1288B6383F0A2E124A5C3AA' -WorkspaceRoot $WorkspaceRoot -Execute:$Execute
