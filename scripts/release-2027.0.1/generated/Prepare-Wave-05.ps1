#Requires -Version 7.0
# Generated from waves.json; regenerate with New-PublishWaves.ps1.
[CmdletBinding()]
param([string]$WorkspaceRoot, [switch]$Execute)
& (Join-Path $PSScriptRoot '../Invoke-Wave.ps1') -Action Prepare -Wave 5 -ManifestHash 'DC76C9D0C832CE3399AF2CB91E4728FB11F08EF6BAC44A7943EF281F05367B98' -WorkspaceRoot $WorkspaceRoot -Execute:$Execute
