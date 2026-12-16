# Credential guard adapter (before each tool action). Claude Code: ask; Codex: deny with explanation;
# Antigravity: ask / allow. Any error lets the action through: the pre-commit review still scans for keys.
[CmdletBinding()]
param([Parameter(Mandatory=$true)][ValidateSet('claude','codex','antigravity')][string]$Harness)
$ErrorActionPreference='Stop'
# SecretGuard imports HookIO with -Force inside its own scope: load it first, then HookIO for this script.
Import-Module (Join-Path $PSScriptRoot 'SecretGuard.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'HookIO.psm1') -Force
$allow=$(if($Harness -eq 'antigravity'){'{"decision":"allow"}'}else{''})
try{
    $raw=Read-AgentOpsHookInput
    $res=Test-AgentOpsSecretGuardEvent -Harness $Harness -Json $raw
    if($res.Decision -eq 'allow'){Write-AgentOpsHookOutput $allow;exit 0}
    $dec=$(if($res.Decision -eq 'block' -or $res.Decision -eq 'deny'){'deny'}else{'ask'})
    if($Harness -eq 'antigravity'){$out=[ordered]@{decision=$dec;reason=$res.Reason}}
    else{$out=[ordered]@{hookSpecificOutput=[ordered]@{hookEventName='PreToolUse';permissionDecision=$dec;permissionDecisionReason=$res.Reason}}}
    Write-AgentOpsHookOutput ($out|ConvertTo-Json -Depth 5 -Compress)
    exit 0
}catch{
    try{Write-AgentOpsHookNote "Relay: la protección de credenciales no pudo ejecutarse ($($_.Exception.Message)); la acción continúa."}catch{}
}
Write-AgentOpsHookOutput $allow
exit 0
