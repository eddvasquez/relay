# Stable bootstrap protocol v1. Windows PowerShell 5.1 and PowerShell 7.
Set-StrictMode -Version 2
$script:library=Import-Module (Join-Path $PSScriptRoot 'SkillsSync.psm1') -Force -PassThru
$script:core=@('dev-systematic-debugging','dev-tdd','ops-git-worktrees','ops-project-init','ops-project-migrate','ops-session-handoff')
$script:relayCore=@($script:core|ForEach-Object {$_ -replace '^ops-','relay-'})
$script:supportedSkills=@($script:core+$script:relayCore|Sort-Object -Unique)
# capability: local-channel-v1
# (The local channel checks for the line above in the bootstrap: an older bootstrap rejects local manifests.)
# Local channel Git calls read a repository on this PC (no network): a loaded machine can take more than 5 s to start Git.
$script:localGit=60
function Up-Root($path){& $script:library {param($p) Get-SyncRoot $p} $path}
function Up-Child($root,$key){& $script:library {param($r,$k) Get-SyncChild $r $k} $root $key}
function Up-Hash($path){& $script:library {param($p) Get-SyncHash $p} $path}
function Up-Write($path,$value){& $script:library {param($p,$v) Write-SyncJson $p $v} $path $value}
function Up-Read($path){
    # New PowerShell versions otherwise coerce ISO-looking identifiers to dates.
    $share=[IO.FileShare]([int][IO.FileShare]::ReadWrite -bor [int][IO.FileShare]::Delete)
    $stream=[IO.File]::Open($path,'Open','Read',$share)
    $reader=New-Object IO.StreamReader($stream,[Text.Encoding]::UTF8,$true)
    try{$json=$reader.ReadToEnd()}finally{$reader.Dispose()}
    if((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')){$value=ConvertFrom-Json $json -DateKind String}
    else{$value=ConvertFrom-Json $json}
    & $script:library {param($v) ConvertTo-SyncMap $v} $value
}
# Same naming as SkillsSync Get-SyncLockName, inline: the stable bootstrap keeps no new dependencies.
function Up-Mutex($name){$n='Local\AgentOps'+$name+'-'+[Security.Principal.WindowsIdentity]::GetCurrent().User.Value;if($env:AGENT_OPS_LOCK_NAMESPACE){$n+='-'+$env:AGENT_OPS_LOCK_NAMESPACE};New-Object Threading.Mutex($false,$n)}
function Up-Lock($mutex,[int]$milliseconds=0){try{return $mutex.WaitOne($milliseconds)}catch [Threading.AbandonedMutexException]{return $true}}
function Up-Arguments([string[]]$values){
    $quoted=foreach($v in $values){
        if($v -and $v -notmatch '[\s"]'){$v}else{'"'+[regex]::Replace([regex]::Replace([string]$v,'(\\*)"','$1$1\"'),'(\\+)$','$1$1')+'"'}
    }
    return ($quoted -join ' ')
}
function Up-Git([string[]]$arguments,[double]$seconds=5,$runner=$null){
    if($env:GIT_SSL_CAINFO -and [IO.File]::Exists($env:GIT_SSL_CAINFO) -and ($arguments -join ' ') -notmatch 'http\.sslBackend'){$arguments=@('-c','http.sslBackend=openssl')+$arguments}
    if($runner){return (& $runner $arguments $seconds)}
    if($seconds -le 0){throw [TimeoutException]::new('Git time budget exhausted.')}
    $info=New-Object Diagnostics.ProcessStartInfo
    $info.FileName=(Get-Command git.exe -ErrorAction Stop).Source
    $info.Arguments=Up-Arguments $arguments
    $info.UseShellExecute=$false;$info.CreateNoWindow=$true;$info.WindowStyle='Hidden'
    $info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
    $info.StandardOutputEncoding=[Text.Encoding]::UTF8;$info.StandardErrorEncoding=[Text.Encoding]::UTF8
    $info.EnvironmentVariables['GIT_TERMINAL_PROMPT']='0';$info.EnvironmentVariables['GCM_INTERACTIVE']='Never'
    $process=New-Object Diagnostics.Process;$process.StartInfo=$info
    try{
        [void]$process.Start()
        $stdout=$process.StandardOutput.ReadToEndAsync();$stderr=$process.StandardError.ReadToEndAsync()
        if(-not $process.WaitForExit([int][math]::Ceiling($seconds*1000))){
            if(-not $process.HasExited){
                if($process.GetType().GetMethod('Kill',[type[]]@([bool]))){$process.Kill($true)}
                else{
                    $stop=New-Object Diagnostics.ProcessStartInfo
                    $stop.FileName=Join-Path $env:WINDIR 'System32/taskkill.exe';$stop.Arguments="/PID $($process.Id) /T /F"
                    $stop.UseShellExecute=$false;$stop.CreateNoWindow=$true;$stop.WindowStyle='Hidden'
                    $stop.RedirectStandardOutput=$true;$stop.RedirectStandardError=$true
                    $killer=[Diagnostics.Process]::Start($stop);[void]$killer.WaitForExit(5000);$killer.Dispose()
                }
            }
            throw [TimeoutException]::new('Git operation timed out.')
        }
        return @{ExitCode=$process.ExitCode;Output=$stdout.GetAwaiter().GetResult();Error=$stderr.GetAwaiter().GetResult()}
    }finally{$process.Dispose()}
}
function Up-GitOk($arguments,$seconds,$runner){
    $r=Up-Git $arguments $seconds $runner
    # Deliberately do not include credential-helper output or URLs in errors.
    if($r.ExitCode -ne 0){throw 'Git operation failed (network, credentials, channel or local repository unavailable).'}
    return [string]$r.Output
}
function Up-Repo([string]$url){
    if([string]::IsNullOrWhiteSpace($url)){throw 'Repository URL required.'}
    if($url -match '^https://'){
        $uri=[uri]$url
        if($uri.UserInfo -or $uri.Query -or $uri.Fragment){throw 'Credentials/query strings must not be embedded in repository URLs.'}
        return $url.TrimEnd('/') -replace '\.git$',''
    }
    if([IO.Path]::IsPathRooted($url)){return (Up-Root $url)}
    throw 'Use an HTTPS repository URL or an explicit local development repository.'
}
$script:legacyRepo='https://github.com/eddvasquez/agent-ops-core'
$script:canonicalRepo='https://github.com/eddvasquez/relay'
function Test-AgentOpsLegacyRepoMigration([string]$FromUrl,[string]$ToUrl){
    if([string]::IsNullOrWhiteSpace($FromUrl) -or [string]::IsNullOrWhiteSpace($ToUrl)){return $false}
    $a=$FromUrl.Trim().TrimEnd('/') -replace '\.git$',''
    $b=$ToUrl.Trim().TrimEnd('/') -replace '\.git$',''
    return ($a -ieq $script:legacyRepo -and $b -ieq $script:canonicalRepo)
}
function Up-CIProof($repo,$sha,[double]$seconds){
    $uri=[uri]$repo
    if($uri.Scheme -ne 'https' -or $uri.Host -ne 'github.com' -or $uri.AbsolutePath -notmatch '^/[^/]+/[^/]+$'){return @{Verified=$false;Sha=$sha;Summary=@()}}
    if($seconds -le 0){throw [TimeoutException]::new('Check time budget exhausted.')}
    Add-Type -AssemblyName System.Net.Http
    $client=New-Object Net.Http.HttpClient
    try{
        $client.Timeout=[timespan]::FromSeconds($seconds)
        [void]$client.DefaultRequestHeaders.TryAddWithoutValidation('User-Agent','AgentOps-Update/1')
        [void]$client.DefaultRequestHeaders.TryAddWithoutValidation('Accept','application/vnd.github+json')
        [void]$client.DefaultRequestHeaders.TryAddWithoutValidation('X-GitHub-Api-Version','2022-11-28')
        if($env:GITHUB_TOKEN){$client.DefaultRequestHeaders.Authorization=New-Object Net.Http.Headers.AuthenticationHeaderValue('Bearer',$env:GITHUB_TOKEN)}
        $url='https://api.github.com/repos'+$uri.AbsolutePath+'/actions/workflows/windows-tests.yml/runs?event=push&head_sha='+$sha+'&per_page=100'
        $response=$client.GetAsync($url).GetAwaiter().GetResult()
        try{
            if(-not $response.IsSuccessStatusCode){throw ('CI verification unavailable (HTTP '+[int]$response.StatusCode+').')}
            $body=$response.Content.ReadAsStringAsync().GetAwaiter().GetResult()|ConvertFrom-Json
            $runs=@($body.workflow_runs|Where-Object {$_.head_sha -eq $sha -and $_.head_branch -eq 'main' -and $_.event -eq 'push' -and $_.status -eq 'completed' -and $_.conclusion -eq 'success'})
            $summary=@();if($runs.Count){$summary=@(([string]$runs[0].display_title -replace '[\x00-\x1f]',' ').Substring(0,[math]::Min(300,([string]$runs[0].display_title).Length)))}
            return @{Verified=($runs.Count -gt 0);Sha=$sha;Summary=$summary;Workflow='windows-tests.yml'}
        }finally{$response.Dispose()}
    }finally{$client.Dispose()}
}
function Up-Paths($config){
    foreach($name in @('InstallRoot','StateDir','RuntimeDir','HubDir')){$config[$name]=Up-Root $config[$name]}
    $config.Targets=@($config.Targets|ForEach-Object {Up-Root $_})
    $all=@($config.InstallRoot,$config.StateDir,$config.RuntimeDir,$config.HubDir)+@($config.Targets)
    for($i=0;$i -lt $all.Count;$i++){for($j=$i+1;$j -lt $all.Count;$j++){
        if($all[$i] -eq $all[$j] -or $all[$i].StartsWith($all[$j]+'\',[StringComparison]::OrdinalIgnoreCase) -or $all[$j].StartsWith($all[$i]+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Bootstrap, runtime, state, hub and replicas must be distinct, non-overlapping roots.'}
    }}
}
function Up-State($configPath){
    $configPath=[IO.Path]::GetFullPath($configPath)
    $stateDir=Up-Root (Split-Path -Parent $configPath)
    Up-Child $stateDir ([IO.Path]::GetFileName($configPath))|Out-Null
    $path=Up-Child $stateDir 'update-state.json'
    $s=Up-Read $path
    if($s -isnot [hashtable] -or $s.SchemaVersion -ne 1 -or $s.Identity -isnot [hashtable] -or $s.Config -isnot [hashtable] -or $s.Candidate -isnot [hashtable] -or $s.Samples -isnot [hashtable]){throw 'Invalid update state schema; existing state is preserved.'}
    if($s.Identity.Channel -ne 'stable' -or (Up-Repo $s.Identity.RepoUrl) -ne $s.Identity.RepoUrl){throw 'Invalid update source identity.'}
    if($s.Mode -notin @('MANAGED','LOCAL_DEV') -or $s.Config.WatcherEnabled -isnot [bool]){throw 'Invalid installation mode/settings.'}
    Up-Paths $s.Config
    if($s.Config.StateDir -ne $stateDir){throw 'Update state is bound to a different directory.'}
    foreach($record in @($s.Active,$s.LastGood,$(if($s.ContainsKey('LastVerifiedCI')){$s.LastVerifiedCI}else{$null}))){
        if($null -ne $record -and ($record -isnot [hashtable] -or $record.Sha -notmatch '^[a-f0-9]{40}$' -or $record.Path -ne (Up-Child $s.Config.RuntimeDir ('releases/'+$record.Sha)))){throw 'Invalid active release record.'}
    }
    if($s.Candidate.Count -and ($s.Candidate.Sha -notmatch '^[a-f0-9]{40}$' -or $s.Candidate.Status -notin @('DETECTED','PREPARING','READY','FAILED'))){throw 'Invalid candidate state.'}
    if($s.Candidate.Count -and ($s.Candidate.Approved -isnot [bool] -or $s.Candidate.VerifiedCI -isnot [bool] -or $s.Candidate.Worker -isnot [hashtable] -or $s.Candidate.SessionId -isnot [string])){throw 'Invalid candidate consent/proof.'}
    foreach($sample in @($s.Samples.PrepareSeconds)+@($s.Samples.ActivateSeconds)){if($sample -isnot [ValueType] -or [double]$sample -le 0 -or [double]::IsNaN([double]$sample) -or [double]::IsInfinity([double]$sample)){throw 'Invalid update timing measurements.'}}
    $sync=Up-Read $configPath
    if($sync.HubDir -ne $s.Config.HubDir -or $sync.StateDir -ne $stateDir -or @(Compare-Object @($sync.Targets|Sort-Object) @($s.Config.Targets|Sort-Object)).Count){throw 'Synchronization configuration changed; review before updating.'}
    if($s.Active -and -not [IO.File]::Exists((Join-Path $stateDir 'activation-pending.json')) -and $sync.FrameworkDir -ne $s.Active.Path){throw 'Active runtime and synchronization configuration disagree.'}
    return $s
}
function Up-Save($s){Up-Write (Up-Child $s.Config.StateDir 'update-state.json') $s}
function Up-Estimate($s){
    $prepared=$s.Candidate.Count -and $s.Candidate.Status -eq 'READY'
    $measured=$s.Samples.ActivateSeconds.Count -ge 3 -and ($prepared -or $s.Samples.PrepareSeconds.Count -ge 3)
    $low=$null;$high=$null
    if($measured){
        $mean=($s.Samples.ActivateSeconds|Measure-Object -Average).Average
        if(-not $prepared){$mean+=($s.Samples.PrepareSeconds|Measure-Object -Average).Average}
        $low=[math]::Max(1,[math]::Floor($mean*0.75));$high=[math]::Max($low+1,[math]::Ceiling($mean*1.5))
    }
    return @{Measured=[bool]$measured;MinimumSeconds=$low;MaximumSeconds=$high;NetworkBudgetSeconds=120;CheckBudgetSeconds=5;Prepared=[bool]$prepared;Note=if($measured){'Estimate based on previous successful operations on this machine; not a deadline.'}else{'No reliable measurements yet. Remote check: up to 5 seconds; preparation network budget: 120 seconds. Activation may take additional time.'}}
}
function Up-Result($s,[string]$status,[int]$code=0){
    $blocked=$s -and [IO.File]::Exists((Join-Path $s.Config.StateDir 'activation-pending.json'))
    return [ordered]@{Code=$code;Status=$status;SessionId=$null;CanStartWork=[bool]($s -and ($s.Active -or $s.Mode -eq 'LOCAL_DEV') -and -not $blocked);ActiveSha=if($s -and $s.Active){$s.Active.Sha}else{$null};ActivePath=if($s -and $s.Active -and -not $blocked){$s.Active.Path}elseif($s -and $s.Mode -eq 'LOCAL_DEV' -and -not $blocked){$s.Config.InstallRoot}else{$null};LastGoodSha=if($s -and $s.LastGood){$s.LastGood.Sha}else{$null};CandidateSha=if($s -and $s.Candidate.Count){$s.Candidate.Sha}else{$null};CandidateStatus=if($s -and $s.Candidate.Count){$s.Candidate.Status}else{$null};NeedsUserChoice=$false;Choices=@('Apply','Prepare','Defer');Summary=@(if($s -and $s.Candidate.Count){$s.Candidate.Summary});Estimate=if($s){Up-Estimate $s}else{$null};WorkerId=if($s -and $s.Candidate.Count -and $s.Candidate.Worker.Count){$s.Candidate.Worker.Id}else{$null};Issues=@()}
}
function Up-IsPublicSkillName([string]$name){return $name -cin $script:supportedSkills}
function Up-AllowedFile([string]$path){
    if($path -match '(^|/)[^/]*\.env($|\.)|(^|/)(credentials|secrets)(\.|/)|(^|/)[^/]*(token|credential|secret)[^/]*\.(json|toml|ya?ml|key|pem|pfx|p12)$|\.py[co]$|(^|/)__pycache__/'){return $false}
    if($path -match '^skills/([^/]+)/'){
        if(Up-IsPublicSkillName $Matches[1]){return $true}
        return ($path -match '^skills/scripts/(rescue_local_edits|sync_hub_to_gemini|watch_skills_hub)\.ps1$')
    }
    if($path -match '^skills/'){return $path -match '^skills/(pull_replica_to_hub|setup_ai_skills_machine|setup_antigravity_machine|sync_antigravity_junctions)\.bat$'}
    if($path -match '^changelogs/'){return $path -match '^changelogs/(archive/)?[A-Za-z0-9._-]+\.md$'}
    return ($path -match '^(scripts|templates|tests|docs|\.github)/' -or $path -in @('.gitignore','README.md','LICENSE','install.ps1','install.sh','update.ps1','update.sh','release-contract.json','CHANGELOG.md','VERSION'))
}
function Up-GetReleaseSkillNames($contract){
    $names=@($contract.CoreSkills)
    if($contract.ProtocolVersion -ne 1 -or $contract.SyncStateSchema -ne 1 -or $names.Count -ne $script:core.Count){throw 'Release contract/catalogue mismatch.'}
    $sorted=@($names|Sort-Object)
    foreach($catalogue in @($script:core,$script:relayCore)){
        if(-not @(Compare-Object $sorted @($catalogue|Sort-Object) -CaseSensitive).Count){return $catalogue}
    }
    throw 'Release contract/catalogue mismatch.'
}
function Up-AssertReleaseCatalogue($contract,$files){
    $names=@(Up-GetReleaseSkillNames $contract)
    foreach($name in $names){if(-not $files.ContainsKey("skills/$name/SKILL.md")){throw 'Incomplete public skill catalogue.'}}
    foreach($file in $files.Keys){
        if($file -match '^skills/([^/]+)/' -and $Matches[1] -ne 'scripts' -and $Matches[1] -cnotin $names){throw "Skill file outside the declared release catalogue: $file"}
    }
}
function Up-IsLocal($record){return ($record -is [hashtable] -and $record.ContainsKey('Source') -and $record.Source -eq 'local')}
function Up-LocalProof($s,[string]$sha){
    $path=Up-Child $s.Config.StateDir ('local-proofs/'+$sha+'.json')
    if(-not [IO.File]::Exists($path)){return $null}
    try{$p=Up-Read $path}catch{return $null}
    if($p.SchemaVersion -ne 1 -or $p.Sha -ne $sha -or $p.Green -ne $true -or @($p.Editions) -notcontains 'Desktop' -or @($p.Editions) -notcontains 'Core'){return $null}
    return (Up-Hash $path)
}
function Up-ValidateRelease($s,$record){
    if($record.Sha -notmatch '^[a-f0-9]{40}$'){throw 'Invalid release SHA.'}
    $root=Up-Child $s.Config.RuntimeDir ('releases/'+$record.Sha)
    if($record.Path -ne $root){throw 'Release path does not match its SHA.'}
    $manifest=Up-Read (Up-Child $root '.agent-ops-release.json')
    if($manifest.SchemaVersion -ne 1 -or $manifest.Sha -ne $record.Sha -or ($manifest.RepoUrl -ne $s.Identity.RepoUrl -and -not (Test-AgentOpsLegacyRepoMigration $manifest.RepoUrl $s.Identity.RepoUrl))){throw 'Release source/proof mismatch.'}
    if($manifest.Channel -eq 'stable'){if(-not $manifest.VerifiedCI){throw 'Release source/proof mismatch.'}}
    elseif($manifest.Channel -eq 'local'){
        if($manifest.VerifiedLocal -isnot [hashtable] -or $manifest.VerifiedLocal.Sha -ne $record.Sha -or (Up-LocalProof $s $record.Sha) -ne $manifest.VerifiedLocal.ProofHash){throw 'Local release proof missing or changed.'}
    }else{throw 'Release source/proof mismatch.'}
    $seen=@{}
    foreach($f in $manifest.Files){
        if(-not (Up-AllowedFile $f.Path) -or $seen.ContainsKey($f.Path) -or $f.Hash -notmatch '^[a-f0-9]{64}$'){throw 'Invalid release manifest file.'}
        $seen[$f.Path]=$true
        if((Up-Hash (Up-Child $root $f.Path)) -ne $f.Hash){throw ('Release content changed: '+$f.Path)}
    }
    $stack=New-Object 'Collections.Generic.Stack[string]';$stack.Push($root)
    while($stack.Count){
        foreach($path in [IO.Directory]::EnumerateFileSystemEntries($stack.Pop())){
            $relative=$path.Substring($root.Length+1).Replace('\','/');Up-Child $root $relative|Out-Null
            if([IO.Directory]::Exists($path)){$stack.Push($path)}
            elseif($relative -ne '.agent-ops-release.json' -and -not $seen.ContainsKey($relative)){throw 'Unexpected file in immutable release.'}
        }
    }
    $contract=Up-Read (Up-Child $root 'release-contract.json')
    Up-AssertReleaseCatalogue $contract $seen
    foreach($required in @('scripts/SkillsSync.psm1','scripts/UpdateCoordinator.psm1','scripts/start-session.ps1','scripts/update-worker.ps1','scripts/watch-entry.ps1','scripts/watch-skills.ps1','scripts/manage-skills-watcher.ps1')){if(-not $seen.ContainsKey($required)){throw ('Incomplete runtime: '+$required)}}
    return $root
}
function Get-AgentOpsActiveRelease {
    [CmdletBinding()]
    param([string]$ConfigPath=(Join-Path $env:LOCALAPPDATA 'AgentOps/watch-config.json'),[switch]$ForWatcher)
    $s=Up-State $ConfigPath
    if($s.Mode -eq 'LOCAL_DEV'){return [pscustomobject]@{Sha=$null;Path=$s.Config.InstallRoot;Mode='LOCAL_DEV'}}
    $guard=Up-Child $s.Config.StateDir 'activation-pending.json'
    if([IO.File]::Exists($guard)){
        $pending=Up-Read $guard
        if($pending.Journal -notmatch '^updates/[a-f0-9]{32}/journal\.json$'){throw 'Invalid activation guard.'}
        $j=Up-Read (Up-Child $s.Config.StateDir $pending.Journal)
        if(-not $ForWatcher -or $j.Status -ne 'Probing' -or -not $s.Active -or $s.Active.Sha -ne $j.Candidate.Sha){throw 'Activation pending; recover before starting a session.'}
    }
    if(-not $s.Active){throw 'No verified installation available.'}
    Up-ValidateRelease $s $s.Active|Out-Null
    return [pscustomobject]@{Sha=$s.Active.Sha;Path=$s.Active.Path;Mode='MANAGED'}
}
function Get-AgentOpsReleasePolicy {
    [CmdletBinding()]
    param([string]$RepositoryPath=(Split-Path -Parent $PSScriptRoot),[string]$Commit='HEAD')
    $result=[ordered]@{Code=0;Files=0;SkillDefinitions=0;Issues=@()}
    try{
        $RepositoryPath=Up-Root $RepositoryPath
        if($Commit -notmatch '^(HEAD|[a-f0-9]{40})$'){throw 'Select HEAD or an exact commit SHA.'}
        $tree=Up-GitOk @('-C',$RepositoryPath,'ls-tree','-r','-z',$Commit) 10 $null
        $seen=@{};$definitions=@()
        foreach($line in @($tree -split "`0"|Where-Object {$_})){
            if($line -notmatch '^(100644|100755) blob ([a-f0-9]{40})\t(.+)$'){throw 'Links/submodules are not allowed in public releases.'}
            $blob=$Matches[2];$path=$Matches[3]
            if(-not (Up-AllowedFile $path) -or $seen.ContainsKey($path)){throw ('Unexpected/private release path: '+$path)}
            $seen[$path]=$true
            if($path -match '(^|/)SKILL\.md$'){$definitions+=$path}
            $size=[long](Up-GitOk @('-C',$RepositoryPath,'cat-file','-s',$blob) 10 $null).Trim()
            if($size -gt 10485760){throw ('Oversized public file: '+$path)}
            $text=Up-GitOk @('-C',$RepositoryPath,'cat-file','blob',$blob) 10 $null
            if($text -match '-----BEGIN (?:[A-Z]+ )?PRIVATE KEY-----|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|AIza[A-Za-z0-9_-]{30,}|sk-[A-Za-z0-9_-]{24,}') {throw ('Possible credential in public file: '+$path)}
        }
        if(-not $seen.ContainsKey('release-contract.json')){throw 'Release contract missing.'}
        $contract=(Up-GitOk @('-C',$RepositoryPath,'show',($Commit+':release-contract.json')) 10 $null)|ConvertFrom-Json
        Up-AssertReleaseCatalogue $contract $seen
        if($definitions.Count -ne 6){throw 'Release must contain exactly the six public skill definitions.'}
        $result.Files=$seen.Count;$result.SkillDefinitions=$definitions.Count
    }catch{$result.Code=1;$result.Issues=@($_.Exception.Message)}
    return [pscustomobject]$result
}
function Set-AgentOpsHubDir {
    # Supported way to move the hub: both watch-config.json and update-state.json change together,
    # only after a read-only synchronization plan against the new hub reports no conflicts.
    [CmdletBinding(SupportsShouldProcess=$true)]
    param([string]$ConfigPath=(Join-Path $env:LOCALAPPDATA 'AgentOps/watch-config.json'),[Parameter(Mandatory=$true)][string]$HubDir)
    $r=[ordered]@{Code=0;Status='';HubDir=$null;PreviousHubDir=$null;Backup=$null;Conflicts=@();Issues=@()}
    $update=$null;$sync=$null;$updateOwned=$false;$syncOwned=$false
    try{
        $HubDir=[IO.Path]::GetFullPath($HubDir).TrimEnd('\','/');$r.HubDir=$HubDir
        $configPath=[IO.Path]::GetFullPath($ConfigPath);$stateDir=Split-Path -Parent $configPath
        $statePath=Join-Path $stateDir 'update-state.json'
        $syncConfig=Up-Read $configPath
        # A switch interrupted between both files is resumable, but only towards the same hub.
        try{$s=Up-State $configPath}catch{
            if($_.Exception.Message -notmatch 'Synchronization configuration changed'){throw}
            if($syncConfig.HubDir -ne $HubDir){throw 'watch-config.json already points to a different hub; review it before switching.'}
            $s=Up-Read $statePath
        }
        $r.PreviousHubDir=$s.Config.HubDir
        if($s.Config.HubDir -eq $HubDir -and $syncConfig.HubDir -eq $HubDir){$r.Status='UNCHANGED';return [pscustomobject]$r}
        if(-not [IO.Directory]::Exists($HubDir)){throw "Hub directory does not exist: $HubDir"}
        $candidate=@{}+$s.Config;$candidate.HubDir=$HubDir;Up-Paths $candidate
        if([IO.File]::Exists((Join-Path $stateDir 'activation-pending.json'))){$r.Code=2;$r.Status='ACTIVATION_REVIEW_REQUIRED';return [pscustomobject]$r}
        $update=Up-Mutex 'Update';$updateOwned=Up-Lock $update 10000
        $sync=Up-Mutex 'SkillsSync';$syncOwned=Up-Lock $sync 10000
        if(-not $updateOwned -or -not $syncOwned){$r.Code=3;$r.Status='BUSY';return [pscustomobject]$r}
        $framework=if($syncConfig.FrameworkDir){[string]$syncConfig.FrameworkDir}else{$s.Config.InstallRoot}
        $plan=& $script:library {param($h,$t,$d,$f) Invoke-SkillSync -HubDir $h -Targets $t -StateDir $d -FrameworkDir $f -Mode Plan -WhatIf} $HubDir ([string[]]$s.Config.Targets) $stateDir $framework
        if($plan.Code -ne 0 -or @($plan.Conflicts).Count -or @($plan.Issues).Count){
            $r.Code=2;$r.Status='REVIEW_REQUIRED';$r.Conflicts=@($plan.Conflicts);$r.Issues=@($plan.Issues);return [pscustomobject]$r
        }
        if(-not $PSCmdlet.ShouldProcess($HubDir,'Switch the skills hub')){$r.Status='WHAT_IF';return [pscustomobject]$r}
        $backup=Join-Path $stateDir ('hub-switch/'+(Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssfff')+'-'+[guid]::NewGuid().ToString('N').Substring(0,8))
        [IO.Directory]::CreateDirectory($backup)|Out-Null
        Copy-Item -LiteralPath $configPath -Destination (Join-Path $backup 'watch-config.json')
        Copy-Item -LiteralPath $statePath -Destination (Join-Path $backup 'update-state.json')
        $r.Backup=$backup
        & $script:library {param($h,$t,$d,$f) Save-SkillSyncConfiguration -HubDir $h -Targets $t -StateDir $d -FrameworkDir $f} $HubDir ([string[]]$s.Config.Targets) $stateDir $framework|Out-Null
        $s.Config.HubDir=$HubDir;Up-Save $s
        Up-State $configPath|Out-Null
        $r.Status='RECONFIGURED'
    }catch{$r.Code=1;$r.Status='FAILED';$r.Issues=@($_.Exception.Message)}
    finally{
        if($syncOwned){$sync.ReleaseMutex()};if($sync){$sync.Dispose()}
        if($updateOwned){$update.ReleaseMutex()};if($update){$update.Dispose()}
    }
    return [pscustomobject]$r
}
Export-ModuleMember -Function Up-Root,Up-Child,Up-Hash,Up-Write,Up-Read,Up-Mutex,Up-Lock,Up-Arguments,Up-Git,Up-GitOk,Up-Repo,Test-AgentOpsLegacyRepoMigration,Up-CIProof,Up-Paths,Up-State,Up-Save,Up-Estimate,Up-Result,Up-AllowedFile,Up-IsPublicSkillName,Up-GetReleaseSkillNames,Up-AssertReleaseCatalogue,Up-IsLocal,Up-LocalProof,Up-ValidateRelease,Get-AgentOpsActiveRelease,Get-AgentOpsReleasePolicy,Set-AgentOpsHubDir
