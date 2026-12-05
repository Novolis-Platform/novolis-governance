#Requires -Version 7.0
# Generated from waves.json; regenerate with New-PublishWaves.ps1.
[CmdletBinding()]
param([string]$WorkspaceRoot, [switch]$Execute)
& (Join-Path $PSScriptRoot '../Invoke-Wave.ps1') -Action Prepare -Wave 11 -ManifestHash '7A24A3E112C2DCEF4F60B22AF36D6B76C696FE33D4C65FC6536B105A07798B86' -WorkspaceRoot $WorkspaceRoot -Execute:$Execute
