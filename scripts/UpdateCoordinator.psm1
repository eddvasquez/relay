# Stable bootstrap protocol v1. Windows PowerShell 5.1 and PowerShell 7.
Set-StrictMode -Version 2
$script:library=Import-Module (Join-Path $PSScriptRoot 'SkillsSync.psm1') -Force -PassThru
# capability: local-channel-v1
# capability: relay-catalogue-v1
# (The local channel checks for the line above in the bootstrap: an older bootstrap rejects local manifests.)
# Local channel Git calls read a repository on this PC (no network): a loaded machine can take more than 5 s to start Git.
$script:localGit=60
Import-Module (Join-Path $PSScriptRoot 'UpdateState.psm1') -Force -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'NativeProcess.psm1') -Force
function Up-GitBlobHash($path){
    $stream=[IO.File]::Open($path,'Open','Read','Read')
    $sha=[Security.Cryptography.SHA1]::Create()
    try{
        $header=[Text.Encoding]::ASCII.GetBytes(('blob '+$stream.Length+"`0"))
        [void]$sha.TransformBlock($header,0,$header.Length,$header,0)
        $buffer=New-Object byte[] 65536
        while(($count=$stream.Read($buffer,0,$buffer.Length)) -gt 0){[void]$sha.TransformBlock($buffer,0,$count,$buffer,0)}
        [void]$sha.TransformFinalBlock((New-Object byte[] 0),0,0)
        return ([BitConverter]::ToString($sha.Hash)).Replace('-','').ToLowerInvariant()
    }finally{$stream.Dispose();$sha.Dispose()}
}
function Up-Prepare($s,$runner){
    $clock=[Diagnostics.Stopwatch]::StartNew();$sha=$s.Candidate.Sha
    $local=$s.Candidate.ContainsKey('Local') -and $s.Candidate.Local -is [hashtable]
    if(-not $s.Candidate.VerifiedCI -and -not $local){throw 'Candidate has not passed the trusted CI workflow.'}
    if($local -and (Up-LocalProof $s $sha) -ne $s.Candidate.Local.ProofHash){throw 'Local release proof missing or changed.'}
    $record=@{Sha=$sha;Path=(Up-Child $s.Config.RuntimeDir ('releases/'+$sha))}
    if([IO.Directory]::Exists($record.Path)){Up-ValidateRelease $s $record|Out-Null;$s.Candidate.Path=$record.Path;$s.Candidate.Status='READY';Up-Save $s;return}
    $s.Candidate.Status='PREPARING';Up-Save $s
    $cache=Up-Child $s.Config.RuntimeDir 'repository.git'
    if(-not [IO.Directory]::Exists($cache)){
        Up-GitOk @('init','--bare',$cache) (120-$clock.Elapsed.TotalSeconds) $runner|Out-Null
        Up-GitOk @('--git-dir',$cache,'remote','add','origin',$s.Identity.RepoUrl) (120-$clock.Elapsed.TotalSeconds) $runner|Out-Null
    }
    $origin=(Up-GitOk @('--git-dir',$cache,'remote','get-url','origin') (120-$clock.Elapsed.TotalSeconds) $runner).Trim()
    if((Up-Repo $origin) -ne $s.Identity.RepoUrl){
        if(Test-AgentOpsLegacyRepoMigration $origin $s.Identity.RepoUrl){Up-GitOk @('--git-dir',$cache,'remote','set-url','origin',$s.Identity.RepoUrl) (120-$clock.Elapsed.TotalSeconds) $runner|Out-Null}
        else{throw 'Cached repository identity mismatch.'}
    }
    if($local){Up-GitOk @('--git-dir',$cache,'fetch','--no-tags',$s.Candidate.Local.Source,'HEAD') (120-$clock.Elapsed.TotalSeconds) $runner|Out-Null}
    else{Up-GitOk @('--git-dir',$cache,'fetch','--no-tags','--depth=1','origin','refs/heads/stable') (120-$clock.Elapsed.TotalSeconds) $runner|Out-Null}
    $fetched=(Up-GitOk @('--git-dir',$cache,'rev-parse','FETCH_HEAD') (120-$clock.Elapsed.TotalSeconds) $runner).Trim()
    if($fetched -ne $sha){throw 'Stable moved after approval; check again instead of substituting a different candidate.'}
    $tree=Up-GitOk @('--git-dir',$cache,'ls-tree','-r','-z',$sha) (120-$clock.Elapsed.TotalSeconds) $runner
    $expected=@{}
    foreach($line in @($tree -split "`0"|Where-Object {$_})){
        if($line -notmatch '^(100644|100755) blob ([a-f0-9]{40})\t(.+)$'){throw 'Release contains a link, submodule or unsupported object.'}
        $path=$Matches[3]
        if(-not (Up-AllowedFile $path) -or $expected.ContainsKey($path)){throw ('Unexpected/private file in public release: '+$path)}
        $expected[$path]=$Matches[2]
    }
    if($expected.Count -gt 512){throw 'Release exceeds file-count limit.'}
    [IO.Directory]::CreateDirectory((Up-Child $s.Config.RuntimeDir 'releases'))|Out-Null
    $stage=Up-Child $s.Config.RuntimeDir ('releases/.pending-'+[guid]::NewGuid().ToString('N'))
    [IO.Directory]::CreateDirectory($stage)|Out-Null
    $zipPath=Up-Child $s.Config.RuntimeDir ('candidate-'+[guid]::NewGuid().ToString('N')+'.zip')
    Up-GitOk @('-c','core.autocrlf=false','-c','core.eol=lf','--git-dir',$cache,'archive','--format=zip',('--output='+$zipPath),$sha) (120-$clock.Elapsed.TotalSeconds) $runner|Out-Null
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip=[IO.Compression.ZipFile]::OpenRead($zipPath);$files=@();$seen=@{};$total=0
    try{
        foreach($entry in $zip.Entries){
            if($clock.Elapsed.TotalSeconds -gt 120){throw [TimeoutException]::new('Preparation budget exhausted; active release unchanged.')}
            $path=$entry.FullName
            $destination=Up-Child $stage $path
            if($path.EndsWith('/')){continue}
            if(-not $expected.ContainsKey($path) -or $seen.ContainsKey($path) -or $entry.Length -gt 10485760){throw 'Unexpected, duplicated or oversized archive member.'}
            $total+=$entry.Length;if($total -gt 52428800){throw 'Release exceeds total size limit.'}
            [IO.Directory]::CreateDirectory((Split-Path -Parent $destination))|Out-Null
            $inputStream=$entry.Open();$outputStream=[IO.File]::Open($destination,'CreateNew','Write','None')
            try{$inputStream.CopyTo($outputStream);$outputStream.Flush($true)}finally{$outputStream.Dispose();$inputStream.Dispose()}
            if((Up-GitBlobHash $destination) -ne $expected[$path]){throw ('Archive bytes differ from the approved Git object: '+$path)}
            if($path -match '\.ps(m)?1$'){
                $errors=$null;$tokens=$null
                [void][Management.Automation.Language.Parser]::ParseFile($destination,[ref]$tokens,[ref]$errors)
                if($errors){throw ('Invalid PowerShell syntax in release: '+$path)}
            }
            $seen[$path]=$true;$files+=@{Path=$path;Hash=(Up-Hash $destination);Length=$entry.Length}
        }
    }finally{$zip.Dispose()}
    if($seen.Count -ne $expected.Count){throw 'Incomplete archive.'}
    Up-AssertReleaseCatalogue (Up-Read (Up-Child $stage 'release-contract.json')) $seen
    $release=@{SchemaVersion=1;Sha=$sha;RepoUrl=$s.Identity.RepoUrl;Channel='stable';VerifiedCI=$true;Files=$files}
    if($local){$release.Channel='local';$release.VerifiedCI=$false;$release.VerifiedLocal=@{Sha=$sha;ProofHash=$s.Candidate.Local.ProofHash}}
    Up-Write (Up-Child $stage '.agent-ops-release.json') $release
    # Rename is on the same volume. No existing version is overwritten.
    [IO.Directory]::Move($stage,$record.Path)
    Up-ValidateRelease $s $record|Out-Null
    [IO.File]::Delete($zipPath)
    $s.Candidate.Path=$record.Path;$s.Candidate.Status='READY';$s.Candidate.Worker=@{}
    $s.Samples.PrepareSeconds=@(@($s.Samples.PrepareSeconds)+@($clock.Elapsed.TotalSeconds)|Select-Object -Last 10)
    Up-Save $s
}

function Up-Task($action,$config,$previous=$null){
    if(-not $config.WatcherEnabled){return @{Present=$false;Enabled=$false;Running=$false;Healthy=$true}}
    $task=Get-ScheduledTask -TaskName 'AgentOpsSkillsWatcher' -ErrorAction SilentlyContinue
    $entry=Join-Path $config.InstallRoot 'scripts/watch-entry.ps1'
    $legacy=Join-Path $config.InstallRoot 'scripts/watch-skills.ps1'
    $configPath=Join-Path $config.StateDir 'watch-config.json'
    if($task -and -not @($task.Actions|Where-Object {($_.Arguments.Contains('"'+$entry+'"') -or $_.Arguments.Contains('"'+$legacy+'"')) -and $_.Arguments.Contains('"'+$configPath+'"')}).Count){throw 'Watcher task belongs to a different installation.'}
    if($action -eq 'Suspend'){
        $result=@{Present=[bool]$task;Enabled=($task -and $task.State -ne 'Disabled');Running=($task -and $task.State -eq 'Running')}
        if($task){Stop-ScheduledTask -TaskName 'AgentOpsSkillsWatcher';Disable-ScheduledTask -TaskName 'AgentOpsSkillsWatcher'|Out-Null}
        return $result
    }
    if($previous -and $previous.Present -and $previous.Enabled){
        $heartbeat=Up-Child $config.StateDir 'watch-heartbeat.json'
        if([IO.File]::Exists($heartbeat)){[IO.File]::Delete($heartbeat)}
        Enable-ScheduledTask -TaskName 'AgentOpsSkillsWatcher'|Out-Null;Start-ScheduledTask -TaskName 'AgentOpsSkillsWatcher'
        $expected=Up-State $configPath;$deadline=[datetime]::UtcNow.AddSeconds(10)
        while([datetime]::UtcNow -lt $deadline){
            if([IO.File]::Exists($heartbeat)){
                try{$beat=Up-Read $heartbeat;if($beat.Sha -eq $expected.Active.Sha -and $beat.FrameworkDir -eq $expected.Active.Path){return @{Healthy=$true}}}catch{}
            }
            Start-Sleep -Milliseconds 100
        }
        return @{Healthy=$false}
    }
    return @{Healthy=$true}
}
function Up-Snapshot($s,$key){
    $path=Up-Child $s.Config.StateDir $key
    $hash=if([IO.File]::Exists($path)){Up-Hash $path}else{'-'}
    if($hash -ne '-') {& $script:library {param($d,$p,$h) Save-SyncBlob $d $p $h} $s.Config.StateDir $path $hash|Out-Null}
    return @{Key=$key;Before=$hash;After=$null}
}
function Up-UndoFile($s,$action,$backups){
    $path=Up-Child $action.Root $action.Key
    $current=if([IO.File]::Exists($path)){Up-Hash $path}else{'-'}
    if($current -eq $action.Before){return $true}
    if(-not $action.After -or $current -ne $action.After){return $false}
    $inverse=@{Root=$action.Root;Key=$action.Key;Before=$current;Hash=$action.Before;BackupPath=(Join-Path (Split-Path -Parent $path) ('.aoc-'+[guid]::NewGuid().ToString('N')+'.tmp'))}
    & $script:library {param($a,$d,$b) Set-SyncFile $a $d 'update-rollback' $b} $inverse $s.Config.StateDir $backups
    return $true
}
function Up-Recover($s,$taskController){
    $guard=Up-Child $s.Config.StateDir 'activation-pending.json'
    if(-not [IO.File]::Exists($guard)){return @{Complete=$true;State=$s}}
    $pending=Up-Read $guard
    if($pending.Journal -notmatch '^updates/[a-f0-9]{32}/journal\.json$'){throw 'Invalid activation journal reference.'}
    $journalPath=Up-Child $s.Config.StateDir $pending.Journal;$j=Up-Read $journalPath
    if($j.SchemaVersion -ne 1 -or $j.Meta -isnot [hashtable]){throw 'Invalid activation journal.'}
    $backups=New-Object 'Collections.Generic.List[object]';$review=@()
    foreach($a in $j.Files){
        if($a.Root -notin (@($s.Config.HubDir)+@($s.Config.Targets)) -or -not (Up-IsPublicSkillName ($a.Key -split '/')[0])){throw 'Activation journal contains an unrelated path.'}
        Up-Child $a.Root $a.Key|Out-Null
        if($a.Before -notmatch '^(-|[a-f0-9]{64})$' -or $a.After -notmatch '^[a-f0-9]{64}$'){throw 'Invalid rollback hash.'}
    }
    foreach($key in @('Sync','Config','Update')){
        $expected=@{Sync='state.json';Config='watch-config.json';Update='update-state.json'}[$key]
        if($j.Meta[$key].Key -ne $expected -or $j.Meta[$key].Before -notmatch '^(-|[a-f0-9]{64})$'){throw 'Invalid rollback metadata path.'}
    }
    if($j.Status -ne 'Complete'){
        foreach($a in @($j.Files)){
            try{if(-not (Up-UndoFile $s $a $backups)){$review+=($a.Root+'/'+$a.Key)}}catch{$review+=$_.Exception.Message}
        }
        if(-not $review.Count){
            foreach($key in @('Sync','Config','Update')){
                $a=@{Root=$s.Config.StateDir;Key=$j.Meta[$key].Key;Before=$j.Meta[$key].Before;After=$j.Meta[$key].After}
                try{if(-not (Up-UndoFile $s $a $backups)){$review+=$a.Key}}catch{$review+=$_.Exception.Message}
            }
        }
    }
    $j.RollbackBackups=@($backups.ToArray());$j.Review=@($review)
    if($review.Count){$j.Status='ReviewRequired';Up-Write $journalPath $j;return @{Complete=$false;State=$s;Issues=$review}}
    if($j.Status -ne 'Complete'){
        $restored=Up-State (Join-Path $s.Config.StateDir 'watch-config.json')
        if($restored.Candidate.Count){$restored.Candidate.Status='FAILED';$restored.Candidate.Approved=$false}
        $restored.LastError='Interrupted/failed activation rolled back; candidate requires a new decision.';Up-Save $restored
        $s=$restored;$j.Status='RolledBack'
    }
    Up-Write $journalPath $j
    # Keep temporary rollback captures until their durable blob and journal exist.
    foreach($b in $backups){
        if([IO.File]::Exists($b.Path) -and (Up-Hash $b.Path) -eq $b.Hash -and (Up-Hash (Up-Child $s.Config.StateDir ('blobs/'+$b.Hash))) -eq $b.Hash){[IO.File]::Delete($b.Path)}
    }
    [IO.File]::Delete($guard)
    if($j.TaskBefore){if($taskController){& $taskController 'Resume' $s.Config $j.TaskBefore|Out-Null}else{Up-Task 'Resume' $s.Config $j.TaskBefore|Out-Null}}
    return @{Complete=$true;State=$s}
}
function Up-TextHash($text){$sha=[Security.Cryptography.SHA256]::Create();try{return ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($text)))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}}
function Up-Apply($s,$taskController){
    $clock=[Diagnostics.Stopwatch]::StartNew();$record=@{Sha=$s.Candidate.Sha;Path=$s.Candidate.Path}
    $path=Up-ValidateRelease $s $record
    $engine=Import-Module (Join-Path $path 'scripts/SkillsSync.psm1') -Force -PassThru
    $skillNames=@(Up-GetReleaseSkillNames (Up-Read (Up-Child $path 'release-contract.json')))
    $invoke=@{HubDir=$s.Config.HubDir;Targets=$s.Config.Targets;StateDir=$s.Config.StateDir;FrameworkDir=$path;SkillNames=$skillNames}
    # The watcher runs a full synchronization every few minutes; wait for it briefly instead of failing the activation.
    $syncLock=Up-Mutex 'SkillsSync';$owned=Up-Lock $syncLock 10000
    # Contention is transient: report BUSY (retryable) and keep the candidate and the user's approval untouched.
    if(-not $owned){$syncLock.Dispose();throw 'BUSY: Another synchronization is running.'}
    $previous=$null;$guard=Up-Child $s.Config.StateDir 'activation-pending.json';$journal=$null;$watchLock=$null;$watchOwned=$false
    try{
        $plan=& $engine {param($p) Invoke-SkillSync @p -Mode Plan} $invoke
        if($plan.Code -ne 0){throw 'SKILL_CONFLICT: resolve public skill differences before activation.'}
        if([IO.File]::Exists($guard)){throw 'Pending activation must be recovered first.'}
        $journal=@{SchemaVersion=1;Status='Applying';OldActive=$s.Active;Candidate=$record;Files=@();Meta=@{};TaskBefore=$null;RollbackBackups=@();Review=@()}
        foreach($action in $plan.Actions){
            if($action.Before -ne '-') {& $script:library {param($d,$p,$h) Save-SyncBlob $d $p $h} $s.Config.StateDir (Up-Child $action.Root $action.Key) $action.Before|Out-Null}
            $journal.Files+=@{Root=$action.Root;Key=$action.Key;Before=$action.Before;After=$action.Hash}
        }
        $journal.Meta.Sync=Up-Snapshot $s 'state.json';$journal.Meta.Config=Up-Snapshot $s 'watch-config.json';$journal.Meta.Update=Up-Snapshot $s 'update-state.json'
        $relative='updates/'+[guid]::NewGuid().ToString('N')+'/journal.json';$journalPath=Up-Child $s.Config.StateDir $relative
        Up-Write $journalPath $journal;Up-Write $guard @{Journal=$relative}
        $previous=if($taskController){& $taskController 'Suspend' $s.Config}else{Up-Task 'Suspend' $s.Config}
        $journal.TaskBefore=$previous;Up-Write $journalPath $journal
        $watchLock=New-Object Threading.Mutex($false,(& $script:library {param($d) Get-SyncWatcherMutexName $d} $s.Config.StateDir));$watchOwned=Up-Lock $watchLock 5000
        if(-not $watchOwned){throw 'An unmanaged watcher is running; activation cannot replace its code.'}
        $r=& $engine {param($p) Invoke-SkillSync @p -Mode Apply} $invoke
        if($r.Code -ne 0){throw ('Skill deployment failed: '+($r.Issues -join '; '))}
        $journal.Meta.Sync.After=Up-Hash (Up-Child $s.Config.StateDir 'state.json');Up-Write $journalPath $journal
        & $engine {param($p) Save-SkillSyncConfiguration -HubDir $p.HubDir -Targets $p.Targets -StateDir $p.StateDir -FrameworkDir $p.FrameworkDir} $invoke|Out-Null
        $journal.Meta.Config.After=Up-Hash (Up-Child $s.Config.StateDir 'watch-config.json');Up-Write $journalPath $journal
        $verified=& $engine {param($p) Invoke-SkillSync @p -Mode Verify} $invoke
        if($verified.Code -ne 0){throw 'Post-activation verification failed.'}
        $s.Active=$record
        $journal.Status='Probing';$journal.Meta.Update.After=Up-TextHash ($s|ConvertTo-Json -Depth 40);Up-Write $journalPath $journal
        Up-Save $s
        # The task may acquire its singleton while probing, but its synchronization
        # loop stays paused by activation-pending.json until this transaction commits.
        $watchLock.ReleaseMutex();$watchOwned=$false
        $health=if($taskController){& $taskController 'Resume' $s.Config $previous}else{Up-Task 'Resume' $s.Config $previous}
        if(-not $health.Healthy){throw 'Watcher health check failed.'}
        $s.LastGood=$record;$s.Candidate=@{};$s.Deferred=@{}
        $s.Samples.ActivateSeconds=@(@($s.Samples.ActivateSeconds)+@($clock.Elapsed.TotalSeconds)|Select-Object -Last 10)
        $journal.Meta.Update.After=Up-TextHash ($s|ConvertTo-Json -Depth 40);Up-Write $journalPath $journal;Up-Save $s
        $journal.Status='Complete';Up-Write $journalPath $journal;[IO.File]::Delete($guard)
    }catch{
        $failure=$_.Exception.Message
        if($journal -and [IO.File]::Exists($guard)){
            # Stop the candidate task before restoring a previous configuration.
            try{if($taskController){& $taskController 'Suspend' $s.Config|Out-Null}else{Up-Task 'Suspend' $s.Config|Out-Null}}catch{}
            $recovery=Up-Recover $s $taskController
            if(-not $recovery.Complete){throw ('ACTIVATION_REVIEW_REQUIRED: '+($recovery.Issues -join '; '))}
            $restored=$recovery.State;$s.Clear();foreach($key in $restored.Keys){$s[$key]=$restored[$key]}
        }
        throw $failure
    }finally{if($watchOwned){$watchLock.ReleaseMutex()};if($watchLock){$watchLock.Dispose()};if($owned){$syncLock.ReleaseMutex()};$syncLock.Dispose()}
}

function Up-WorkerAlive($worker){
    if(-not $worker.Count -or -not $worker.Id){return $false}
    try{
        $expected=if($worker.StartedUtc -is [datetime]){$worker.StartedUtc}else{[datetime]::Parse([string]$worker.StartedUtc,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::RoundtripKind)}
        $p=Get-Process -Id $worker.Id -ErrorAction Stop
        try{return $p.StartTime.ToUniversalTime().Ticks -eq $expected.ToUniversalTime().Ticks}finally{$p.Dispose()}
    }catch{return $false}
}
function Up-WorkerTimedOut($worker,[int]$maxMinutes=10){
    if(-not $worker.Count){return $false}
    $raw=if($worker.ContainsKey('StartedAtUtc') -and $worker.StartedAtUtc){$worker.StartedAtUtc}elseif($worker.ContainsKey('StartedUtc') -and $worker.StartedUtc){$worker.StartedUtc}else{return $false}
    try{
        $started=if($raw -is [datetime]){$raw.ToUniversalTime()}else{[datetime]::Parse([string]$raw,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()}
        return ([datetime]::UtcNow-$started).TotalMinutes -ge $maxMinutes
    }catch{return $false}
}
function Up-LaunchWorker($s,$configPath){
    $workerScript=Up-Child $s.Config.InstallRoot 'scripts/update-worker.ps1'
    if(-not [IO.File]::Exists($workerScript)){throw 'Bootstrap worker missing; rerun the installer.'}
    $logId=[guid]::NewGuid().ToString('N');$out=Up-Child $s.Config.StateDir ('updates/worker-'+$logId+'.json');$err=Up-Child $s.Config.StateDir ('updates/worker-'+$logId+'.err')
    [IO.Directory]::CreateDirectory((Split-Path -Parent $out))|Out-Null
    $s.Candidate.Status='PREPARING';Up-Save $s
    $exe=Join-Path $env:WINDIR 'System32/WindowsPowerShell/v1.0/powershell.exe'
    $arguments=Up-Arguments @('-NoProfile','-NonInteractive','-WindowStyle','Hidden','-ExecutionPolicy','Bypass','-File',$workerScript,'-ConfigPath',$configPath,'-CandidateSha',$s.Candidate.Sha,'-SessionId',$s.Candidate.SessionId)
    $process=Start-Process -FilePath $exe -ArgumentList $arguments -WindowStyle Hidden -RedirectStandardOutput $out -RedirectStandardError $err -PassThru
    try{$s.Candidate.Worker=@{Id=$process.Id;StartedUtc=$process.StartTime.ToUniversalTime().ToString('o');StartedAtUtc=[datetime]::UtcNow.ToString('o');Output=$out;Error=$err}}finally{$process.Dispose()}
    Up-Save $s
    return $s.Candidate.Worker.Id
}

function Initialize-AgentOpsUpdate {
    [CmdletBinding(SupportsShouldProcess=$true)]
    param([Parameter(Mandatory=$true)][string]$InstallRoot,[Parameter(Mandatory=$true)][string]$RepoUrl,
          [Parameter(Mandatory=$true)][string]$StateDir,[string]$RuntimeDir='',
          [Parameter(Mandatory=$true)][string]$HubDir,[Parameter(Mandatory=$true)][string[]]$Targets,
          [bool]$WatcherEnabled=$true,[bool]$AutoUpdate=$true,[switch]$LocalDevelopment,[scriptblock]$Verifier,[scriptblock]$GitRunner,[scriptblock]$TaskController)
    $s=$null;$mutex=Up-Mutex 'Update';$owned=$false
    try{
        if(-not $RuntimeDir){$RuntimeDir=$StateDir+'-runtime'}
        $config=@{InstallRoot=$InstallRoot;RuntimeDir=$RuntimeDir;StateDir=$StateDir;HubDir=$HubDir;Targets=$Targets;WatcherEnabled=$WatcherEnabled;AutoUpdate=$AutoUpdate}
        Up-Paths $config;$repo=Up-Repo $RepoUrl
        $statePath=Up-Child $config.StateDir 'update-state.json'
        if(-not $PSCmdlet.ShouldProcess($config.StateDir,'Initialize verified update coordinator')){return [pscustomobject](Up-Result $null 'WHAT_IF')}
        $owned=Up-Lock $mutex
        if(-not $owned){return [pscustomobject](Up-Result $null 'BUSY' 3)}
        if([IO.File]::Exists($statePath)){
            $s=Up-State (Join-Path $config.StateDir 'watch-config.json')
            if($s.Config.InstallRoot -ne $config.InstallRoot){throw 'Installation identity changed; existing state preserved.'}
            if($s.Identity.RepoUrl -ne $repo){
                if(Test-AgentOpsLegacyRepoMigration $s.Identity.RepoUrl $repo){
                    $s.Identity.RepoUrl=$repo;Up-Save $s
                    $cache=Up-Child $s.Config.RuntimeDir 'repository.git'
                    if([IO.Directory]::Exists($cache)){
                        $co=(Up-Git @('--git-dir',$cache,'remote','get-url','origin') $script:localGit)
                        if($co.ExitCode -eq 0 -and (Test-AgentOpsLegacyRepoMigration ([string]$co.Output).Trim() $repo)){Up-Git @('--git-dir',$cache,'remote','set-url','origin',$repo) $script:localGit|Out-Null}
                    }
                }
                else{throw 'Installation identity changed; existing state preserved.'}
            }
            if(($s.Mode -eq 'LOCAL_DEV') -ne [bool]$LocalDevelopment){throw 'Do not silently mix development and verified installations. Use a separate state/bootstrap directory.'}
            $s.Config.WatcherEnabled=$WatcherEnabled;$s.Config.AutoUpdate=$AutoUpdate;Up-Save $s
            return (Invoke-AgentOpsUpdate -ConfigPath (Join-Path $config.StateDir 'watch-config.json') -Action Check -Verifier $Verifier -GitRunner $GitRunner -TaskController $TaskController)
        }
        $s=@{SchemaVersion=1;Mode=if($LocalDevelopment){'LOCAL_DEV'}else{'MANAGED'};Identity=@{RepoUrl=$repo;Channel='stable'};Config=$config;Active=$null;LastGood=$null;Candidate=@{};Deferred=@{};LastAttemptUtc=$null;LastSuccessfulCheckUtc=$null;LastError=$null;Samples=@{PrepareSeconds=@();ActivateSeconds=@()}}
        & $script:library {param($c) Save-SkillSyncConfiguration -HubDir $c.HubDir -Targets $c.Targets -StateDir $c.StateDir -FrameworkDir $c.InstallRoot} $config|Out-Null
        Up-Save $s
        if($LocalDevelopment){return [pscustomobject](Up-Result $s 'LOCAL_DEV')}
        $session='install-'+[guid]::NewGuid().ToString('N')
        $check=Invoke-AgentOpsUpdate -ConfigPath (Join-Path $config.StateDir 'watch-config.json') -Action Check -SessionId $session -Verifier $Verifier -GitRunner $GitRunner -TaskController $TaskController
        if($check.Code -ne 0 -or -not $check.CandidateSha){return $check}
        return (Invoke-AgentOpsUpdate -ConfigPath (Join-Path $config.StateDir 'watch-config.json') -Action Apply -CandidateSha $check.CandidateSha -SessionId $session -Verifier $Verifier -GitRunner $GitRunner -TaskController $TaskController)
    }catch{$r=Up-Result $s 'FAILED' 1;$r.Issues=@($_.Exception.Message);return [pscustomobject]$r}
    finally{if($owned){$mutex.ReleaseMutex()};$mutex.Dispose()}
}

function Invoke-AgentOpsUpdate {
    [CmdletBinding(SupportsShouldProcess=$true)]
    param([string]$ConfigPath=(Join-Path $env:LOCALAPPDATA 'AgentOps/watch-config.json'),
          [ValidateSet('Check','Prepare','Apply','Defer','Repair','HotReload')][string]$Action='Check',
          [string]$SessionId='',[switch]$BeginSession,[string]$CandidateSha='',[string]$RepoUrl='',
          [switch]$Background,[switch]$Worker,[scriptblock]$Verifier,[scriptblock]$GitRunner,[scriptblock]$TaskController)
    $s=$null;$mutex=Up-Mutex 'Update';$owned=$false
    try{
        if(-not [IO.File]::Exists($ConfigPath)){return [pscustomobject](Up-Result $null 'NOT_INSTALLED')}
        if(-not [IO.File]::Exists((Join-Path (Split-Path -Parent $ConfigPath) 'update-state.json'))){return [pscustomobject](Up-Result $null 'MIGRATION_REQUIRED' 2)}
        $s=Up-State $ConfigPath
        if($RepoUrl -and (Up-Repo $RepoUrl) -ne $s.Identity.RepoUrl){
            if(Test-AgentOpsLegacyRepoMigration $s.Identity.RepoUrl $RepoUrl){
                $s.Identity.RepoUrl=(Up-Repo $RepoUrl);Up-Save $s
                $cache=Up-Child $s.Config.RuntimeDir 'repository.git'
                if([IO.Directory]::Exists($cache)){
                    $co=(Up-Git @('--git-dir',$cache,'remote','get-url','origin') $script:localGit)
                    if($co.ExitCode -eq 0 -and (Test-AgentOpsLegacyRepoMigration ([string]$co.Output).Trim() $s.Identity.RepoUrl)){Up-Git @('--git-dir',$cache,'remote','set-url','origin',$s.Identity.RepoUrl) $script:localGit|Out-Null}
                }
            }
            else{throw 'Repository/channel mismatch; cached releases cannot be reused.'}
        }
        if($s.Mode -eq 'LOCAL_DEV'){return [pscustomobject](Up-Result $s 'LOCAL_DEV')}
        if($s.Active -and -not [IO.File]::Exists((Join-Path $s.Config.StateDir 'activation-pending.json'))){Up-ValidateRelease $s $s.Active|Out-Null}
        if($BeginSession -and -not $SessionId){$SessionId=[guid]::NewGuid().ToString('N')}
        if($SessionId.Length -gt 128 -or $SessionId -match '[\x00-\x1f]'){throw 'Invalid session identifier.'}
        if($Action -notin @('Check','Repair') -and -not $SessionId){throw 'A decision must be bound to a work-session identifier.'}
        if(-not $PSCmdlet.ShouldProcess($s.Config.StateDir,($Action+' verified framework update'))){return [pscustomobject](Up-Result $s 'WHAT_IF')}
        $owned=Up-Lock $mutex $(if($Worker){5000}else{0})
        if(-not $owned){return [pscustomobject](Up-Result $s 'BUSY' 3)}
        # Re-read after acquiring the lock; another process may have prepared a release.
        $s=Up-State $ConfigPath
        $guard=Up-Child $s.Config.StateDir 'activation-pending.json'
        if([IO.File]::Exists($guard)){
            $syncLock=Up-Mutex 'SkillsSync';$syncOwned=Up-Lock $syncLock
            if(-not $syncOwned){$syncLock.Dispose();return [pscustomobject](Up-Result $s 'BUSY' 3)}
            try{$recovery=Up-Recover $s $TaskController}finally{$syncLock.ReleaseMutex();$syncLock.Dispose()}
            return [pscustomobject](Up-Result $recovery.State $(if($recovery.Complete){'RECOVERED'}else{'ACTIVATION_REVIEW_REQUIRED'}) $(if($recovery.Complete){0}else{2}))
        }
        if($s.Active){Up-ValidateRelease $s $s.Active|Out-Null}
        if($Action -eq 'Repair'){return [pscustomobject](Up-Result $s 'UP_TO_DATE')}
        if($Worker -and ($Action -ne 'Prepare' -or -not $s.Candidate.Count -or $s.Candidate.Sha -ne $CandidateSha -or $s.Candidate.SessionId -ne $SessionId -or -not $s.Candidate.Approved -or $s.Candidate.Status -ne 'PREPARING')){
            # A delayed child cannot grant consent or replace a newer decision.
            return [pscustomobject](Up-Result $s 'WORKER_CANCELLED')
        }
        if($s.Candidate.Count -and $s.Candidate.Status -eq 'PREPARING' -and -not $Worker -and (-not (Up-WorkerAlive $s.Candidate.Worker) -or (Up-WorkerTimedOut $s.Candidate.Worker))){
            if(Up-WorkerAlive $s.Candidate.Worker){try{Stop-NativeProcessTree -ProcessId ([int]$s.Candidate.Worker.Id)}catch{}}
            $s.Candidate.Status='FAILED';$s.Candidate.Approved=$false;$s.LastError='Preparation worker stopped or timed out; active release preserved.';Up-Save $s
        }
        $autoUpdate=$true;if($s.Config -is [System.Collections.IDictionary] -and $s.Config.Contains('AutoUpdate')){$autoUpdate=[bool]$s.Config['AutoUpdate']}
        if($Action -eq 'Check'){
            if($s.Candidate.Count -and $s.Candidate.Status -eq 'PREPARING'){$r=Up-Result $s 'PREPARING';$r.SessionId=$SessionId;return [pscustomobject]$r}
            if($BeginSession -and $s.Candidate.Count -and $s.Candidate.Status -eq 'READY' -and ($s.Candidate.Approved -or $autoUpdate) -and $s.Candidate.SessionId -ne $SessionId){
                Up-Apply $s $TaskController;$r=Up-Result $s 'UPDATED';$r.SessionId=$SessionId;return [pscustomobject]$r
            }
            $s.LastAttemptUtc=[datetime]::UtcNow.ToString('o');$clock=[Diagnostics.Stopwatch]::StartNew()
            try{$line=Up-GitOk @('ls-remote',$s.Identity.RepoUrl,'refs/heads/stable') 5 $GitRunner}
            catch{
                $s.LastError='Remote unavailable; active release preserved.';Up-Save $s
                $r=Up-Result $s $(if($s.Active){'OFFLINE_CACHED'}else{'NO_VERIFIED_INSTALLATION'}) $(if($s.Active){0}else{1});$r.SessionId=$SessionId;return [pscustomobject]$r
            }
            $remote=@($line.Trim() -split '\s+')
            if($remote.Count -ne 2 -or $remote[0] -notmatch '^[a-fA-F0-9]{40}$' -or $remote[1] -ne 'refs/heads/stable'){throw 'Invalid remote SHA or stable reference.'}
            $sha=$remote[0].ToLowerInvariant()
            if(Up-IsLocal $s.Active){
                $ahead=($sha -in @($s.Active.Lineage)) -or ($s.ContainsKey('LastVerifiedCI') -and $s.LastVerifiedCI -and $sha -eq $s.LastVerifiedCI.Sha)
                if($sha -eq $s.Active.Sha){
                    try{$evidence=$(if($Verifier){& $Verifier $s.Identity.RepoUrl $sha (5-$clock.Elapsed.TotalSeconds)}else{Up-CIProof $s.Identity.RepoUrl $sha (5-$clock.Elapsed.TotalSeconds)})}catch{$evidence=$null}
                    if($evidence -and $evidence.Verified -and $evidence.Sha -eq $sha){$s.Active.Source='stable';$s.LastVerifiedCI=@{Sha=$s.Active.Sha;Path=$s.Active.Path};$ahead=$false}else{$ahead=$true}
                }
                if($ahead){$s.LastSuccessfulCheckUtc=[datetime]::UtcNow.ToString('o');$s.LastError=$null;Up-Save $s;$r=Up-Result $s 'LOCAL_AHEAD';$r.SessionId=$SessionId;return [pscustomobject]$r}
            }
            if($s.Active -and $sha -eq $s.Active.Sha){$s.LastSuccessfulCheckUtc=[datetime]::UtcNow.ToString('o');$s.LastError=$null;Up-Save $s;$r=Up-Result $s 'UP_TO_DATE';$r.SessionId=$SessionId;return [pscustomobject]$r}
            try{
                if($s.Candidate.Count -and $s.Candidate.Sha -eq $sha -and $s.Candidate.VerifiedCI){$evidence=@{Verified=$true;Sha=$sha;Summary=@($s.Candidate.Summary)}}
                elseif($Verifier){$evidence=& $Verifier $s.Identity.RepoUrl $sha (5-$clock.Elapsed.TotalSeconds)}
                else{$evidence=Up-CIProof $s.Identity.RepoUrl $sha (5-$clock.Elapsed.TotalSeconds)}
            }catch{
                $s.LastError='CI verification unavailable; active release and previous approval preserved.';Up-Save $s
                $r=Up-Result $s $(if($s.Active){'OFFLINE_CACHED'}else{'NO_VERIFIED_INSTALLATION'}) $(if($s.Active){0}else{1});$r.SessionId=$SessionId;return [pscustomobject]$r
            }
            if(-not $evidence.Verified -or $evidence.Sha -ne $sha){$s.LastError='Candidate has no successful trusted CI run.';Up-Save $s;return [pscustomobject](Up-Result $s 'UNVERIFIED_CANDIDATE' 2)}
            if(-not $s.Candidate.Count -or $s.Candidate.Sha -ne $sha){$s.Candidate=@{Sha=$sha;Status='DETECTED';Path=$null;VerifiedCI=$true;Summary=@($evidence.Summary);SessionId='';Approved=$false;Worker=@{}}}
            $s.LastSuccessfulCheckUtc=[datetime]::UtcNow.ToString('o');$s.LastError=$null;Up-Save $s
            $status=if($s.Candidate.Status -eq 'READY' -and $s.Candidate.Approved){'READY_NEXT_SESSION'}elseif($s.Deferred.Count -and $s.Deferred.Sha -eq $sha -and $s.Deferred.SessionId -eq $SessionId){'DEFERRED'}else{'UPDATE_AVAILABLE'}
            if($BeginSession -and $status -eq 'UPDATE_AVAILABLE' -and $autoUpdate -and -not $Worker){
                $s.Candidate.SessionId=$SessionId;$s.Candidate.Approved=$true;Up-Save $s
                $workerId=Up-LaunchWorker $s $ConfigPath
                $r=Up-Result $s 'PREPARING';$r.WorkerId=$workerId;$r.NeedsUserChoice=$false;$r.SessionId=$SessionId;return [pscustomobject]$r
            }
            $r=Up-Result $s $status;$r.NeedsUserChoice=$status -eq 'UPDATE_AVAILABLE';$r.SessionId=$SessionId;return [pscustomobject]$r
        }
        if($Action -eq 'HotReload'){
            if($CandidateSha -and $CandidateSha -match '^[a-f0-9]{40}$' -and (-not $s.Candidate.Count -or $s.Candidate.Sha -ne $CandidateSha)){
                $s.Candidate=@{Sha=$CandidateSha;Status='DETECTED';Path=$null;VerifiedCI=$true;Summary=@();SessionId=$SessionId;Approved=$true;Worker=@{}}
            }
            if($s.Candidate.Count -and $s.Candidate.Status -ne 'READY'){
                $s.Candidate.SessionId=$SessionId;$s.Candidate.Approved=$true;Up-Save $s
                Up-Prepare $s $GitRunner
            }
            if($s.Candidate.Count -and $s.Candidate.Status -eq 'READY'){Up-Apply $s $TaskController}
            $r=Up-Result $s 'UPDATED';$r['HotReload']=$true;$r['ReReadRequired']=$true
            $r['Note']='Relay actualizado en caliente: relee AGENTS.md y .context/ antes de continuar.'
            return [pscustomobject]$r
        }
        if($CandidateSha -notmatch '^[a-f0-9]{40}$' -or -not $s.Candidate.Count -or $s.Candidate.Sha -ne $CandidateSha){throw 'Decision must refer to the exact verified candidate shown to the user.'}
        if($Action -eq 'Defer'){$s.Deferred=@{Sha=$CandidateSha;SessionId=$SessionId};$s.Candidate.Approved=$false;Up-Save $s;return [pscustomobject](Up-Result $s 'DEFERRED')}
        if($Background -and $Action -ne 'Prepare'){throw 'Only preparation may run in the background.'}
        if($Background -and $s.Candidate.Status -eq 'PREPARING' -and (Up-WorkerAlive $s.Candidate.Worker)){$r=Up-Result $s 'PREPARING';$r.WorkerId=$s.Candidate.Worker.Id;return [pscustomobject]$r}
        $s.Candidate.SessionId=$SessionId;$s.Candidate.Approved=$true;Up-Save $s
        if($Background -and $s.Candidate.Status -ne 'READY'){$workerId=Up-LaunchWorker $s $ConfigPath;$r=Up-Result $s 'PREPARING';$r.WorkerId=$workerId;return [pscustomobject]$r}
        Up-Prepare $s $GitRunner
        if($Action -eq 'Apply'){Up-Apply $s $TaskController;return [pscustomobject](Up-Result $s 'UPDATED')}
        return [pscustomobject](Up-Result $s 'READY_NEXT_SESSION')
    }catch{
        $message=$_.Exception.Message
        $pending=$s -and [IO.File]::Exists((Join-Path $s.Config.StateDir 'activation-pending.json'))
        if(-not $pending -and $message.StartsWith('BUSY:')){$r=Up-Result $s 'BUSY' 3;$r.Issues=@($message);return [pscustomobject]$r}
        if($s -and $owned -and -not $pending){try{if($s.Candidate.Count){$s.Candidate.Status='FAILED';$s.Candidate.Approved=$false};$s.LastError=$message;Up-Save $s}catch{}}
        $status=if($pending){'ACTIVATION_REVIEW_REQUIRED'}elseif($message.StartsWith('SKILL_CONFLICT:')){'SKILL_CONFLICT'}else{'FAILED'}
        $code=if($status -in @('SKILL_CONFLICT','ACTIVATION_REVIEW_REQUIRED')){2}else{1}
        $r=Up-Result $s $status $code;if($pending){$r.ActivePath=$null};$r.Issues=@($message);return [pscustomobject]$r
    }finally{if($owned){$mutex.ReleaseMutex()};$mutex.Dispose()}
}
# Local channel (R-014): a commit tested on this PC in both PowerShell editions, before GitHub has it.
function Install-AgentOpsLocalRelease {
    [CmdletBinding()]
    param([string]$ConfigPath=(Join-Path $env:LOCALAPPDATA 'AgentOps/watch-config.json'),[string]$SourceRepo='',
          [Parameter(Mandatory=$true)][string]$SessionId,[switch]$Revert,[scriptblock]$Verifier,[scriptblock]$GitRunner,[scriptblock]$TaskController)
    $s=$null;$mutex=Up-Mutex 'Update';$owned=$false
    $stop={param($status,[int]$code,[string]$issue) $r=Up-Result $s $status $code;if($issue){$r.Issues=@($issue)};[pscustomobject]$r}
    try{
        if(-not [IO.File]::Exists($ConfigPath)){return [pscustomobject](Up-Result $null 'NOT_INSTALLED')}
        $owned=Up-Lock $mutex
        if(-not $owned){return [pscustomobject](Up-Result $null 'BUSY' 3)}
        $s=Up-State $ConfigPath
        if($s.Mode -ne 'MANAGED'){return (& $stop 'NOT_MANAGED' 2 'The local channel needs a managed installation.')}
        if([IO.File]::Exists((Up-Child $s.Config.StateDir 'activation-pending.json'))){return (& $stop 'ACTIVATION_REVIEW_REQUIRED' 2 'Recover the pending activation first (start-session.ps1).')}
        if($Revert){
            if(-not ($s.ContainsKey('LastVerifiedCI') -and $s.LastVerifiedCI)){return (& $stop 'NOTHING_TO_REVERT' 2 'There is no version confirmed by GitHub to return to.')}
            $target=@{Sha=$s.LastVerifiedCI.Sha;Path=$s.LastVerifiedCI.Path}
            Up-ValidateRelease $s $target|Out-Null
            $s.Candidate=@{Sha=$target.Sha;Status='READY';Path=$target.Path;VerifiedCI=$true;Summary=@('Return to the last version GitHub confirmed');SessionId=$SessionId;Approved=$true;Worker=@{}}
            Up-Save $s;Up-Apply $s $TaskController
            $s.Active.Source='stable';Up-Save $s
            return [pscustomobject](Up-Result $s 'UPDATED')
        }
        $src=Up-Root $SourceRepo
        $origin=(Up-Git @('-C',$src,'remote','get-url','origin') $script:localGit $GitRunner)
        $repo=$(if($origin.ExitCode -eq 0){try{Up-Repo ([string]$origin.Output).Trim()}catch{''}}else{''})
        if($repo -ne $s.Identity.RepoUrl){return (& $stop 'LOCAL_OTHER_REPOSITORY' 2 'The local repository is not the one this installation follows.')}
        # Every session is checked by the bootstrap (InstallRoot), not by the active release: it must read local manifests.
        $boot=Up-Child $s.Config.InstallRoot 'scripts/UpdateCoordinator.psm1'
        if(-not [IO.File]::Exists($boot) -or [IO.File]::ReadAllText($boot) -notmatch '(?m)^# capability: local-channel-v1\s*$'){return (& $stop 'BOOTSTRAP_TOO_OLD' 2 'El arranque de esta instalacion no entiende versiones locales y responderia FAILED en cada sesion. Actualizalo desde stable con install.ps1 (cuando GitHub tenga una version con canal local) y vuelve a intentarlo.')}
        # The release is built from the commit only: uncommitted changes never reach it, so they only earn a notice.
        $dirtyNote=$(if(([string](Up-GitOk @('-C',$src,'status','--porcelain','--untracked-files=all') $script:localGit $GitRunner)).Trim()){'Hay cambios sin guardar en el repositorio: no se incluyen; se instala el ultimo commit.'}else{$null})
        $sha=([string](Up-GitOk @('-C',$src,'rev-parse','HEAD') $script:localGit $GitRunner)).Trim().ToLowerInvariant()
        if($s.Active -and $sha -eq $s.Active.Sha){return [pscustomobject](Up-Result $s 'UP_TO_DATE')}
        if($s.Active -and (Up-Git @('-C',$src,'merge-base','--is-ancestor',$s.Active.Sha,$sha) $script:localGit $GitRunner).ExitCode -ne 0){return (& $stop 'LOCAL_NOT_AHEAD' 2 'The local commit does not descend from the active version.')}
        $proof=Up-LocalProof $s $sha
        if(-not $proof){return (& $stop 'LOCAL_PROOF_MISSING' 2 'Run publish-local.ps1: every suite must be green for this exact commit in Windows PowerShell and PowerShell 7.')}
        $lineage=@()
        if($s.Active){$lineage=@(([string](Up-GitOk @('-C',$src,'rev-list','--max-count=2000',($s.Active.Sha+'..'+$sha)) $script:localGit $GitRunner)) -split '\s+'|Where-Object {$_ -match '^[a-f0-9]{40}$'})}
        $previous=$s.Active
        $s.Candidate=@{Sha=$sha;Status='DETECTED';Path=$null;VerifiedCI=$false;Summary=@('Local release verified on this PC');SessionId=$SessionId;Approved=$true;Worker=@{};Local=@{Source=$src;ProofHash=$proof}}
        Up-Save $s
        Up-Prepare $s $GitRunner
        Up-Apply $s $TaskController
        if(Up-IsLocal $previous){$lineage=@($lineage)+@($previous.Lineage)}
        elseif($previous){$s.LastVerifiedCI=@{Sha=$previous.Sha;Path=$previous.Path}}
        $s.Active.Source='local';$s.Active.Lineage=@($lineage|Select-Object -First 2000)
        Up-Save $s
        $done=Up-Result $s 'UPDATED';if($dirtyNote){$done.Issues=@($dirtyNote)}
        return [pscustomobject]$done
    }catch{
        $message=$_.Exception.Message
        if($message.StartsWith('BUSY:')){return (& $stop 'BUSY' 3 $message)}
        if($s){try{$s.Candidate=@{};$s.LastError=$message;Up-Save $s}catch{}}
        return (& $stop 'FAILED' 1 $message)
    }finally{if($owned){$mutex.ReleaseMutex()};$mutex.Dispose()}
}
Export-ModuleMember -Function Initialize-AgentOpsUpdate,Invoke-AgentOpsUpdate,Get-AgentOpsActiveRelease,Get-AgentOpsReleasePolicy,Set-AgentOpsHubDir,Install-AgentOpsLocalRelease
