#Requires -Version 7.0
# Generated from waves.json; regenerate with New-PublishWaves.ps1.
[CmdletBinding()]
param([string]$WorkspaceRoot, [switch]$Execute)
& (Join-Path $PSScriptRoot '../Invoke-Wave.ps1') -Action Prepare -Wave 15 -ManifestHash '3922DCF7F574D7180955FFD7B42D50BFF728E39A2AF210A82F939975CA04CA49' -WorkspaceRoot $WorkspaceRoot -Execute:$Execute
