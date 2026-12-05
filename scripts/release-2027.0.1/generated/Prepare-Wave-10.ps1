#Requires -Version 7.0
# Generated from waves.json; regenerate with New-PublishWaves.ps1.
[CmdletBinding()]
param([string]$WorkspaceRoot, [switch]$Execute)
& (Join-Path $PSScriptRoot '../Invoke-Wave.ps1') -Action Prepare -Wave 10 -ManifestHash 'B9007D3BBCA59237B0489C532CF778B6EE0ED5DA9DFAB9E143B26C50AB907FD8' -WorkspaceRoot $WorkspaceRoot -Execute:$Execute
