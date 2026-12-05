#Requires -Version 7.0
# Generated from waves.json; regenerate with New-PublishWaves.ps1.
[CmdletBinding()]
param([string]$WorkspaceRoot, [switch]$Execute)
& (Join-Path $PSScriptRoot '../Invoke-Wave.ps1') -Action Prepare -Wave 10 -ManifestHash '7DBC79ADAE4B1E4470E70F6331C9DE8A3C5FB6251C3D67584F404950F8FA7EFD' -WorkspaceRoot $WorkspaceRoot -Execute:$Execute
