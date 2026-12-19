# UserPromptSubmit hook adapter (Claude Code): refreshes session ActiveSha and triggers background AutoUpdate check
# before the model processes any prompt, including text-only queries without tool calls.
[CmdletBinding()]
param([Parameter(Mandatory=$true)][ValidateSet('claude','codex','antigravity')][string]$Harness)
$ErrorActionPreference='Stop'
$utf8=New-Object Text.UTF8Encoding($false)
$out=''
try{
    $file=$env:AGENT_OPS_HOOK_INPUT_FILE
    $json=$(if($file -and [IO.File]::Exists($file)){$utf8.GetString([IO.File]::ReadAllBytes($file))}else{$b=New-Object IO.MemoryStream;[Console]::OpenStandardInput().CopyTo($b);$utf8.GetString($b.ToArray())})
    $state=$(if($env:AGENT_OPS_STATE_DIR){$env:AGENT_OPS_STATE_DIR}else{Join-Path $env:LOCALAPPDATA 'AgentOps'})
    $ev=$json.TrimStart([char]0xFEFF)|ConvertFrom-Json
    $sid=$(if($ev.PSObject.Properties['session_id']){[string]$ev.session_id}elseif($ev.PSObject.Properties['conversationId']){[string]$ev.conversationId}else{''})
    $pDir=$(if($ev.PSObject.Properties['cwd']){[string]$ev.cwd}elseif($ev.PSObject.Properties['workspacePaths']){[string](@($ev.workspacePaths)|Select-Object -First 1)}else{''})
    Import-Module (Join-Path $PSScriptRoot 'SessionStart.psm1') -Force
    $ref=Invoke-AgentOpsConversationRefresh -StateDir $state -SessionId $sid -ProjectPath $pDir
    if($ref -and $ref.Message){
        $out=(@{hookSpecificOutput=@{hookEventName='UserPromptSubmit';additionalContext=$ref.Message}}|ConvertTo-Json -Compress -Depth 4)
    }
}catch{}
if($out){$bytes=$utf8.GetBytes($out);$so=[Console]::OpenStandardOutput();$so.Write($bytes,0,$bytes.Length);$so.Flush()}
exit 0
