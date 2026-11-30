# Unix parity (install.sh / update.sh): Relay branding, stable branch, non-destructive target guard,
# separated HubDir (~/.agent-ops-hub), XDG state integration when pwsh is available, and bash syntax check.
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$source=Split-Path -Parent $PSScriptRoot
$script:passed=0;$script:failed=0
function Assert($c,$m){if(-not $c){throw $m}}
function Test($n,[scriptblock]$b){try{& $b;$script:passed++;Write-Host "PASS $n"}catch{$script:failed++;Write-Host "FAIL $n : $_"}}

$installSh=[IO.File]::ReadAllText((Join-Path $source 'install.sh'),[Text.Encoding]::UTF8)
$updateSh=[IO.File]::ReadAllText((Join-Path $source 'update.sh'),[Text.Encoding]::UTF8)

Test 'install.sh uses Relay branding, stable branch, eddvasquez/relay.git, and never rm -rf TARGET_DIR' {
    Assert ($installSh -match 'Relay') 'Missing Relay branding in install.sh'
    Assert ($installSh -match 'eddvasquez/relay\.git') 'Missing eddvasquez/relay.git in install.sh'
    Assert ($installSh -match 'RELAY_BRANCH:-stable') 'install.sh must default to stable branch'
    Assert ($installSh -notmatch 'rm\s+-rf\s+"?\$TARGET_DIR"?') 'install.sh still performs destructive rm -rf on TARGET_DIR'
}
Test 'install.sh separates HubDir and integrates pwsh + XDG_DATA_HOME/AgentOps when available' {
    Assert ($installSh -match 'HUB_DIR=.*\.agent-ops-hub') 'install.sh must separate HUB_DIR (~/.agent-ops-hub)'
    Assert ($installSh -match 'XDG_DATA_HOME' -and $installSh -match 'command -v pwsh') 'install.sh must support pwsh + XDG_DATA_HOME/AgentOps'
}
Test 'update.sh uses Relay branding, updates from origin/stable only, and delegates to start-session.ps1 when pwsh + state exist' {
    Assert ($updateSh -match 'Relay') 'Missing Relay branding in update.sh'
    Assert ($updateSh -match 'RELAY_BRANCH:-stable' -and $updateSh -match 'git .*fetch origin' -and $updateSh -match 'ff-only.*origin/') 'update.sh must fetch and ff-only merge origin/stable'
    Assert ($updateSh -match 'start-session\.ps1' -and $updateSh -match 'XDG_DATA_HOME') 'update.sh must delegate to start-session.ps1 when pwsh + XDG state exist'
}
Test 'install.sh migrates origin from eddvasquez/agent-ops-core to eddvasquez/relay when updating existing install' {
    Assert ($installSh -match 'eddvasquez/agent-ops-core' -and $installSh -match 'remote\s+set-url\s+origin') 'install.sh must migrate existing eddvasquez/agent-ops-core origin to eddvasquez/relay'
}
Test 'install.sh and update.sh pass bash -n syntax check when bash is available' {
    $bash=Get-Command bash -ErrorAction SilentlyContinue
    if(-not $bash){Write-Host 'SKIP bash not found';return}
    foreach($f in @('install.sh','update.sh')){
        $scriptText=[IO.File]::ReadAllText((Join-Path $source $f),[Text.Encoding]::UTF8) -replace "`r`n","`n"
        $scriptText | & $bash.Source -n
        Assert ($LASTEXITCODE -eq 0) "$f failed bash -n (exit $LASTEXITCODE)"
    }
}

Write-Host "Unix parity: $script:passed passed, $script:failed failed."
if($script:failed){exit 1}
