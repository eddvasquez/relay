# Forces an immediate background Relay update check and clean migration check for a single project (R-006).
[CmdletBinding()]
param([string]$ProjectPath=(Get-Location).Path,
      [string]$StateDir=(Join-Path $env:LOCALAPPDATA 'AgentOps'),
      [string]$SessionId='manual-refresh')
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'SessionStart.psm1') -Force
$r=Invoke-AgentOpsConversationRefresh -StateDir $StateDir -SessionId $SessionId -ProjectPath $ProjectPath -Force
$r|ConvertTo-Json -Depth 5
exit 0
