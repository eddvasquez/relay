# Diagnoses and optionally cleans up orphaned or expired Relay background processes (-Apply to terminate).
[CmdletBinding()]
param([string]$ProjectPath=(Get-Location).Path,[int]$MaxAgeMinutes=30,[switch]$Apply)
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'ProcessHygiene.psm1') -Force
$r=Stop-AgentOpsStaleProcesses -ProjectPath $ProjectPath -MaxAgeMinutes $MaxAgeMinutes -Apply:$Apply
$r|ConvertTo-Json -Depth 5
exit $r.Code
