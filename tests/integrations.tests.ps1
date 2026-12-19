# Integrations: after every update the framework adjusts its hooks, plugin and permissions in the harnesses the user
# has, with no scripts to run. What changes a tool's own configuration (the Codex permission profile) needs consent,
# asked once and remembered. An outdated bootstrap is reported so the agent can offer to update it.
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$source=Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $source 'scripts/Integrations.psm1') -Force
$script:base=Join-Path ([IO.Path]::GetTempPath()) ('aoc-integrations-'+[guid]::NewGuid().ToString('N'))
. (Join-Path $PSScriptRoot 'TestFixtures.ps1')
[IO.Directory]::CreateDirectory($script:base)|Out-Null
$script:passed=0;$script:failed=0
$utf8=New-Object Text.UTF8Encoding($false)
function Assert($c,$m){if(-not $c){throw $m}}
function Test($n,[scriptblock]$b){try{& $b;$script:passed++;Write-Host "PASS $n"}catch{$script:failed++;Write-Host "FAIL $n : $_"}}
# A fake user profile with the chosen harnesses, an installation state and a bootstrap (with or without the capability).
function Machine([string[]]$harnesses=@('claude','codex','gemini'),[bool]$modernBoot=$true,[string]$sha=('a'*40)){
    $m=Join-Path $script:base ('m-'+[guid]::NewGuid().ToString('N').Substring(0,6));$home2=Join-Path $m 'home';$state=Join-Path $m 'state';$boot=Join-Path $m 'boot'
    foreach($d in $home2,$state,(Join-Path $boot 'scripts')){[IO.Directory]::CreateDirectory($d)|Out-Null}
    foreach($h in $harnesses){$dir=$(switch($h){'claude'{'.claude'}'codex'{'.codex'}'gemini'{'.gemini/config'}});[IO.Directory]::CreateDirectory((Join-Path $home2 $dir))|Out-Null}
    if($harnesses -contains 'codex'){[IO.File]::WriteAllText((Join-Path $home2 '.codex/config.toml'),"model = `"gpt-5`"`n",$utf8)}
    [IO.File]::WriteAllText((Join-Path $boot 'scripts/UpdateCoordinator.psm1'),$(if($modernBoot){"# capability: local-channel-v1`n# capability: relay-catalogue-v1`n"}else{"# capability: local-channel-v1`n"}),$utf8)
    [IO.File]::WriteAllText((Join-Path $state 'update-state.json'),(@{SchemaVersion=1;Mode='MANAGED';Active=@{Sha=$sha;Path=$source};Config=@{InstallRoot=$boot;RuntimeDir=(Join-Path $m 'runtime');WatcherEnabled=$true};Identity=@{RepoUrl='https://github.com/eddvasquez/relay'}}|ConvertTo-Json -Depth 4),$utf8)
    [IO.File]::WriteAllText((Join-Path $state 'watch-config.json'),(@{HubDir=(Join-Path $m 'hub');Targets=@((Join-Path $m 't1'),(Join-Path $m 't2'));StateDir=$state}|ConvertTo-Json -Depth 4),$utf8)
    return @{Home=$home2;State=$state;Boot=$boot}
}
$okPlugin={param($d) $true}
$noClaude={param($a) @{Code=1;Output='no claude in test'}}
$okClaude={param($a) @{Code=0;Output='OK'}}
function Sync($m,[string]$sha=''){Sync-AgentOpsIntegrations -StateDir $m.State -HomeDir $m.Home -AntigravityValidator $okPlugin -ClaudeRunner $noClaude}

Test 'only the harnesses the user has are adjusted, and nothing is created for the others' {
    $m=Machine -harnesses @('claude')
    $r=Sync $m
    Assert ($r.Code -eq 0 -and $r.Status -eq 'SYNCED' -and (@($r.Harnesses) -join ',') -eq 'claude') ($r|ConvertTo-Json -Depth 4)
    $c=[IO.File]::ReadAllText((Join-Path $m.Home '.claude/settings.json'))
    Assert ($c -match 'session-start' -and $c -match 'secret-guard' -and $c -match 'post-tool') 'Claude hooks missing'
    Assert (-not (Test-Path (Join-Path $m.Home '.codex')) -and -not (Test-Path (Join-Path $m.Home '.gemini'))) 'Created folders for absent harnesses'
}
Test 'a second adjustment changes nothing' {
    $m=Machine;Sync $m|Out-Null
    $r=Sync $m
    Assert ($r.Code -eq 0 -and $r.Status -eq 'UP_TO_DATE' -and -not @($r.Files).Count) ($r|ConvertTo-Json -Depth 4)
}
Test 'the Codex configuration is only changed with consent; asked once, and a no is never asked again' {
    $m=Machine;$toml=Join-Path $m.Home '.codex/config.toml';$before=[IO.File]::ReadAllText($toml)
    $r=Sync $m
    Assert ([IO.File]::ReadAllText($toml) -eq $before -and @($r.NeedsConsent) -contains 'codex-profile') ('Changed without consent or did not ask: '+($r|ConvertTo-Json -Depth 4))
    Set-AgentOpsConsent -StateDir $m.State -Name 'codex-profile' -Answer 'no'
    $r=Sync $m
    Assert ([IO.File]::ReadAllText($toml) -eq $before -and -not (@($r.NeedsConsent) -contains 'codex-profile')) 'A no must not change it nor ask again'
    Set-AgentOpsConsent -StateDir $m.State -Name 'codex-profile' -Answer 'yes'
    Sync $m|Out-Null
    Assert ([IO.File]::ReadAllText($toml) -match 'default_permissions = "relay"') 'A yes must apply the profile'
}
Test 'a conflicting Codex profile is preserved and reported' {
    $m=Machine -harnesses @('codex');$toml=Join-Path $m.Home '.codex/config.toml'
    $custom="[permissions.relay]`nextends = `":workspace`"`n"
    [IO.File]::WriteAllText($toml,$custom,$utf8)
    Set-AgentOpsConsent -StateDir $m.State -Name 'codex-profile' -Answer 'yes'
    $r=Sync $m
    Assert ([IO.File]::ReadAllText($toml) -eq $custom -and (@($r.Issues) -join ' ') -match 'Codex') 'Conflict must be preserved and reported'
    $again=Invoke-AgentOpsIntegrationsIfNeeded -StateDir $m.State -HomeDir $m.Home -AntigravityValidator $okPlugin -ClaudeRunner $noClaude
    Assert ((@($again.Issues) -join ' ') -match 'Codex') 'Conflict was lost on the next session'
    [IO.File]::WriteAllText($toml,"model = `"gpt-5`"`n",$utf8)
    $fixed=Invoke-AgentOpsIntegrationsIfNeeded -StateDir $m.State -HomeDir $m.Home -AntigravityValidator $okPlugin -ClaudeRunner $noClaude
    Assert ([IO.File]::ReadAllText($toml) -match 'default_permissions = "relay"' -and -not ((@($fixed.Issues) -join ' ') -match 'Codex')) 'Resolved conflict was not retried'
}
Test 'Antigravity gets the framework plugin and no loose entries' {
    $m=Machine -harnesses @('gemini')
    Sync $m|Out-Null
    $cfg=Join-Path $m.Home '.gemini/config'
    Assert ([IO.File]::Exists((Join-Path $cfg 'plugins/agent-ops-core/plugin.json'))) 'Plugin not installed'
    $h=Join-Path $cfg 'hooks.json'
    Assert (-not [IO.File]::Exists($h) -or -not (([IO.File]::ReadAllText($h)|ConvertFrom-Json).PSObject.Properties.Name|Where-Object {$_ -like 'agent-ops-*'})) 'Loose entries left'
}
Test 'an outdated bootstrap is reported; a current one is not' {
    $old=Machine -modernBoot $false
    Assert ((Sync $old).Bootstrap -eq 'OUTDATED') 'Old bootstrap not reported'
    Assert ((Sync (Machine)).Bootstrap -eq 'OK') 'Current bootstrap reported as outdated'
}
Test 'at session start the adjustment runs only when the active version changed' {
    $m=Machine
    $first=Invoke-AgentOpsIntegrationsIfNeeded -StateDir $m.State -HomeDir $m.Home -AntigravityValidator $okPlugin -ClaudeRunner $noClaude
    Assert ($first.Status -eq 'SYNCED') ($first|ConvertTo-Json -Depth 4)
    $again=Invoke-AgentOpsIntegrationsIfNeeded -StateDir $m.State -HomeDir $m.Home -AntigravityValidator $okPlugin -ClaudeRunner $noClaude
    Assert ($again.Status -eq 'SKIPPED') 'Ran again with the same version'
    $s=[IO.File]::ReadAllText((Join-Path $m.State 'update-state.json')) -replace ('a'*40),('b'*40);[IO.File]::WriteAllText((Join-Path $m.State 'update-state.json'),$s,$utf8)
    $next=Invoke-AgentOpsIntegrationsIfNeeded -StateDir $m.State -HomeDir $m.Home -AntigravityValidator $okPlugin -ClaudeRunner $noClaude
    Assert ($next.Status -in @('SYNCED','UP_TO_DATE')) 'Did not run after an update'
    $none=Join-Path $script:base 'nostate';[IO.Directory]::CreateDirectory($none)|Out-Null
    Assert ((Invoke-AgentOpsIntegrationsIfNeeded -StateDir $none -HomeDir $m.Home).Status -eq 'NOT_INSTALLED') 'No installation must do nothing'
}
Test 'updating the bootstrap uses the real hub and targets of this installation and skips the scheduled task' {
    $m=Machine -modernBoot $false;$script:got=$null
    $runner={param($installer,$options) $script:got=@{Installer=$installer;Options=$options};0}
    $r=Update-AgentOpsBootstrap -StateDir $m.State -Runner $runner
    $w=[IO.File]::ReadAllText((Join-Path $m.State 'watch-config.json'))|ConvertFrom-Json
    $s=[IO.File]::ReadAllText((Join-Path $m.State 'update-state.json'))|ConvertFrom-Json
    $o=$script:got.Options
    Assert ($r.Code -eq 0 -and $script:got.Installer -like '*install.ps1' -and $o.SkipTask -and $o.BootstrapOnly) ($r|ConvertTo-Json -Depth 4)
    Assert ($o.HubDir -eq $w.HubDir -and (@($o.Targets) -join ';') -eq (@($w.Targets) -join ';')) 'Hub or replicas were reset to defaults'
    Assert ($o.TargetDir -eq $m.Boot -and $o.StateDir -eq $m.State -and $o.RuntimeDir -eq $s.Config.RuntimeDir -and $o.RepoUrl -eq $s.Identity.RepoUrl) 'Installer identity was reset to defaults'
}
Test 'bootstrap-only validation reads a non-ASCII installation path from UTF-8 state' {
    $m=Machine -harnesses @()
    $target=Join-Path $m.Boot ('Jos'+[char]0x00e9)
    [IO.Directory]::CreateDirectory($target)|Out-Null
    $statePath=Join-Path $m.State 'update-state.json'
    $saved=[IO.File]::ReadAllText($statePath)|ConvertFrom-Json
    $saved.Config.InstallRoot=$target
    [IO.File]::WriteAllText($statePath,($saved|ConvertTo-Json -Depth 4),$utf8)

    $output=& (Join-Path $source 'install.ps1') -TargetDir $target -StateDir $m.State `
        -RuntimeDir $saved.Config.RuntimeDir -HubDir (Join-Path $target 'hub') `
        -Targets @(Join-Path $m.Home 'skills') -BootstrapOnly -SkipTask 6>&1
    $code=$LASTEXITCODE
    # The overlapping fixture paths stop the installer after it has accepted the saved path.
    Assert ($code -eq 1 -and ($output -join "`n") -match 'Bootstrap, runtime, state, hub and replicas must not overlap') ($output -join "`n")
}
Test 'bootstrap-only update preserves the checkout until stable has the catalogue capability' {
    $m=Machine -harnesses @() -modernBoot $false
    $remote=Join-Path (Split-Path -Parent $m.Boot) 'remote'
    $repoUrl='https://relay-fixture.invalid/repo.git'
    $coordinator='scripts/UpdateCoordinator.psm1'
    & git init -q -b stable -- $m.Boot
    Assert ($LASTEXITCODE -eq 0) 'Could not initialize the bootstrap fixture'
    & git -C $m.Boot add -- $coordinator
    & git -C $m.Boot -c user.name=Tests -c user.email=tests@localhost commit -qm bootstrap
    Assert ($LASTEXITCODE -eq 0) 'Could not create the bootstrap fixture commit'
    $before=& git -C $m.Boot rev-parse HEAD
    & git clone -q -- $m.Boot $remote
    Assert ($LASTEXITCODE -eq 0) 'Could not create the stable fixture'
    & git -C $remote -c user.name=Tests -c user.email=tests@localhost commit --allow-empty -qm 'stable without the bridge'
    Assert ($LASTEXITCODE -eq 0) 'Could not advance the stable fixture'
    & git -C $m.Boot remote add origin $repoUrl
    $gitExecutable=(Get-Command git -CommandType Application | Select-Object -First 1).Source
    function git {
        $arguments=@($args)
        if($arguments[2] -eq 'fetch' -and $arguments[3] -eq 'origin'){
            $arguments=@($arguments[0..2])+@('--quiet',$remote)+@($arguments[4..($arguments.Count-1)])
        }
        if($arguments[2] -eq 'checkout'){$arguments+= '--quiet'}
        & $gitExecutable @arguments
    }
    function Invoke-FixtureBootstrap {
        $deadline=[datetime]::UtcNow.AddSeconds(45)
        do {
            $output=& (Join-Path $source 'install.ps1') -RepoUrl $repoUrl -TargetDir $m.Boot -StateDir $m.State `
                -HubDir (Join-Path $m.Home 'hub') -Targets @(Join-Path $m.Home 'skills') -BootstrapOnly -SkipTask *>&1
            $code=$LASTEXITCODE
            if($code -ne 3){break}
            Start-Sleep -Seconds 2
        } while([datetime]::UtcNow -lt $deadline)
        return @{Code=$code;Output=($output -join "`n")}
    }

    $attempt=Invoke-FixtureBootstrap
    $after=& git -C $m.Boot rev-parse HEAD
    Assert ($after -eq $before) 'Bootstrap checkout changed before stable had the catalogue capability'
    Assert ($attempt.Code -eq 1 -and $attempt.Output -match 'Stable does not support both Relay skill catalogues') $attempt.Output

    $runtimeFixture=@'
# capability: relay-catalogue-v1
function Get-AgentOpsActiveRelease($ConfigPath) {
    @{Sha=('a'*40);Path=(Split-Path -Parent $ConfigPath)}
}
'@
    [IO.File]::WriteAllText((Join-Path $remote $coordinator),$runtimeFixture,$utf8)
    [IO.File]::WriteAllText((Join-Path $remote 'scripts/SkillsSync.psm1'),'# Fixture module',$utf8)
    & git -C $remote add -- $coordinator scripts/SkillsSync.psm1
    & git -C $remote -c user.name=Tests -c user.email=tests@localhost commit -qm 'stable supports both catalogues'
    Assert ($LASTEXITCODE -eq 0) 'Could not publish the bridge fixture'
    $bridge=& git -C $remote rev-parse HEAD
    $attempt=Invoke-FixtureBootstrap
    $after=& git -C $m.Boot rev-parse HEAD
    Assert ($attempt.Code -eq 0 -and $after -eq $bridge -and $attempt.Output -match 'BOOTSTRAP_UPDATED') $attempt.Output
}
Test 'Antigravity permissions are only added with consent; a no is never asked again; a yes asks for a restart' {
    $m=Machine -harnesses @('gemini');$cfg=Join-Path $m.Home '.gemini/config/config.json'
    [IO.File]::WriteAllText($cfg,'{"userSettings":{"globalPermissionGrants":{"allow":["command(git)"]}}}',$utf8)
    [IO.Directory]::CreateDirectory((Join-Path $m.Home '.ssh'))|Out-Null
    $before=[IO.File]::ReadAllText($cfg)
    $r=Sync $m
    Assert ([IO.File]::ReadAllText($cfg) -eq $before -and @($r.NeedsConsent) -contains 'antigravity-permissions' -and -not $r.AntigravityRestart) ('Changed without consent or did not ask: '+($r|ConvertTo-Json -Depth 4))
    Set-AgentOpsConsent -StateDir $m.State -Name 'antigravity-permissions' -Answer 'no'
    $r=Sync $m
    Assert ([IO.File]::ReadAllText($cfg) -eq $before -and -not (@($r.NeedsConsent) -contains 'antigravity-permissions')) 'A no must not change it nor ask again'
    Set-AgentOpsConsent -StateDir $m.State -Name 'antigravity-permissions' -Answer 'yes'
    $r=Sync $m
    $ask=@((([IO.File]::ReadAllText($cfg)|ConvertFrom-Json).userSettings.globalPermissionGrants.ask))
    Assert ($r.Code -eq 0 -and $r.Status -eq 'SYNCED' -and $r.AntigravityRestart -and ($ask -join '|') -match '/\.ssh\)$') ('A yes must add the rule and ask for a restart: '+($r|ConvertTo-Json -Depth 4))
    Assert (@($r.Files) -contains $cfg) 'The changed configuration is not reported'
    $again=Sync $m
    Assert (-not $again.AntigravityRestart) 'Asked for a restart with nothing changed'
}
Test 'pending consents for Codex and Antigravity are both kept, also when the adjustment is skipped' {
    $m=Machine -harnesses @('claude','codex','gemini')
    [IO.File]::WriteAllText((Join-Path $m.Home '.gemini/config/config.json'),'{"userSettings":{}}',$utf8)
    $first=Invoke-AgentOpsIntegrationsIfNeeded -StateDir $m.State -HomeDir $m.Home -AntigravityValidator $okPlugin -ClaudeRunner $noClaude
    Assert ((@($first.NeedsConsent)|Sort-Object) -join ',' -eq 'antigravity-permissions,codex-profile') ('Sync: '+(@($first.NeedsConsent) -join ','))
    $skip=Invoke-AgentOpsIntegrationsIfNeeded -StateDir $m.State -HomeDir $m.Home -AntigravityValidator $okPlugin -ClaudeRunner $noClaude
    Assert ($skip.Status -eq 'SKIPPED' -and ((@($skip.NeedsConsent)|Sort-Object) -join ',') -eq 'antigravity-permissions,codex-profile' -and -not $skip.AntigravityRestart) ('Skipped: '+($skip|ConvertTo-Json -Depth 4))
}
Test 'Claude Code gets the framework plugin and no loose hook entries when claude succeeds' {
    $m=Machine -harnesses @('claude')
    $r=Sync-AgentOpsIntegrations -StateDir $m.State -HomeDir $m.Home -AntigravityValidator $okPlugin -ClaudeRunner $okClaude
    Assert ($r.Code -eq 0 -and $r.Status -eq 'SYNCED') ($r|ConvertTo-Json -Depth 4)
    Assert ([IO.File]::Exists((Join-Path $m.State 'claude-plugin/agent-ops-core/.claude-plugin/plugin.json'))) 'Claude plugin not generated'
    $c=[IO.File]::ReadAllText((Join-Path $m.Home '.claude/settings.json'))
    Assert ($c -notmatch 'agent-ops-hook\.ps1') 'Loose Claude hook entries remained'
}
Test 'a state folder other than the real one never touches the real user folder unless one is given' {
    $m=Machine
    $r=Sync-AgentOpsIntegrations -StateDir $m.State -AntigravityValidator $okPlugin
    Assert ($r.Code -eq 0 -and $r.Status -eq 'ISOLATED' -and -not @($r.Files).Count) ($r|ConvertTo-Json -Depth 4)
    $i=Invoke-AgentOpsIntegrationsIfNeeded -StateDir $m.State -AntigravityValidator $okPlugin
    Assert ($i.Status -eq 'ISOLATED') ($i|ConvertTo-Json -Depth 4)
    Assert (-not [IO.File]::Exists((Join-Path $m.State 'integrations.json'))) 'Recorded an adjustment that did not happen'
}
Test 'the real installation is recognised (with or without a trailing separator), any other is isolated' {
    $real=Join-Path $script:base 'lad\AgentOps';$me=Join-Path $script:base 'me'
    Assert ((Resolve-AgentOpsIntegrationHome -StateDir $real -RealStateDir $real -RealHome $me) -eq $me) 'Real installation not recognised'
    Assert ((Resolve-AgentOpsIntegrationHome -StateDir ($real+'\') -RealStateDir $real -RealHome $me) -eq $me) 'Trailing separator breaks it'
    Assert ((Resolve-AgentOpsIntegrationHome -StateDir ($real.Replace('\','/')+'/') -RealStateDir $real -RealHome $me) -eq $me) 'Forward slashes break it'
    Assert (-not (Resolve-AgentOpsIntegrationHome -StateDir (Join-Path $script:base 'other') -RealStateDir $real -RealHome $me)) 'Another state folder must be isolated'
    Assert ((Resolve-AgentOpsIntegrationHome -StateDir (Join-Path $script:base 'other') -HomeDir 'X:\given' -RealStateDir $real -RealHome $me) -eq 'X:\given') 'An explicit user folder must win'
}
Test 'DeferProjectInit persists per-project opt-out and plugin-bootstrap-hook guides install when runtime is missing' {
    $m=Machine
    Set-AgentOpsProjectInitDefer -StateDir $m.State -ProjectPath (Join-Path $script:base 'p-demo')|Out-Null
    Assert (Test-Path (Join-Path $m.State 'uninitialized-defer.json')) 'uninitialized-defer.json not created'
    $boot=Join-Path $source 'scripts/plugin-bootstrap-hook.ps1'
    Assert (Test-Path $boot) 'plugin-bootstrap-hook.ps1 missing'
    $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=(Get-Process -Id $PID).Path
    $psi.Arguments="-NoProfile -ExecutionPolicy Bypass -File `"$boot`" -Hook session-start -Harness claude"
    $psi.UseShellExecute=$false;$psi.CreateNoWindow=$true;$psi.RedirectStandardInput=$true;$psi.RedirectStandardOutput=$true;$psi.RedirectStandardError=$true
    $psi.StandardOutputEncoding=$utf8;$psi.EnvironmentVariables['AGENT_OPS_STATE_DIR']=(Join-Path $script:base 'empty-state')
    $pr=[Diagnostics.Process]::Start($psi);$b=$utf8.GetBytes((@{cwd=$script:base;source='startup'}|ConvertTo-Json -Compress));$pr.StandardInput.BaseStream.Write($b,0,$b.Length);$pr.StandardInput.Close()
    $et=$pr.StandardError.ReadToEndAsync();$out=$pr.StandardOutput.ReadToEnd();if(-not $pr.WaitForExit(30000)){try{$pr.Kill()}catch{};throw 'Hook timed out'};$null=$et.GetAwaiter().GetResult()
    Assert ($pr.ExitCode -eq 0 -and $out -match 'additionalContext' -and $out -match 'install\.ps1') "Bootstrap hook output: $out"
}
Test 'Install-AgentOpsSessionStart installs UserPromptSubmit hook for Claude Code' {
    Import-Module (Join-Path $source 'scripts/SessionStart.psm1') -Force
    $m=Machine -harnesses @('claude')
    $cPath=Join-Path $m.Home '.claude/settings.json'
    $r=Install-AgentOpsSessionStart -StateDir $m.State -ClaudeSettingsPath $cPath -CodexHooksPath (Join-Path $m.Home '.codex/hooks.json') -AntigravityHooksPath (Join-Path $m.Home '.gemini/config/hooks.json')
    Assert ($r.Code -eq 0) ($r|ConvertTo-Json)
    $cfg=[IO.File]::ReadAllText($cPath)|ConvertFrom-Json
    Assert ($cfg.hooks.PSObject.Properties['UserPromptSubmit'] -and ($cfg.hooks.UserPromptSubmit|ConvertTo-Json -Depth 6 -Compress) -match 'user-prompt') "Missing UserPromptSubmit in Claude settings: $($cfg.hooks|ConvertTo-Json -Depth 6)"
}
Write-Host "Integrations: $script:passed passed, $script:failed failed. Fixtures: $script:base"
if(-not $script:failed){Remove-TestFixtures $script:base}
if($script:failed){exit 1}
