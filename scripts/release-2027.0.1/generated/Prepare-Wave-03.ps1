#Requires -Version 7.0
# Generated from waves.json; regenerate with New-PublishWaves.ps1.
[CmdletBinding()]
param([string]$WorkspaceRoot, [switch]$Execute)
& (Join-Path $PSScriptRoot '../Invoke-Wave.ps1') -Action Prepare -Wave 3 -ManifestHash 'C3F36FCBCE5C2AABCB4DE98CF6C5451D975BA060382EAC5DD29A451FD9FB2487' -WorkspaceRoot $WorkspaceRoot -Execute:$Execute
