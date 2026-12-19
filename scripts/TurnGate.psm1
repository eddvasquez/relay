Set-StrictMode -Version 2
# Turn gate (end-of-turn sensor). An agent may finish its turn only when the code it changed has green tests
# recorded by the framework itself (run-tests.ps1), never on its own word. Harness adapters only translate.
# Pilot: active only in the framework repository. Loop guard: at most two returns in a row per session.
Import-Module (Join-Path $PSScriptRoot 'NativeProcess.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'HarnessRadar.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'Acceptance.psm1') -Force
$script:codePattern='\.(ps1|psm1|psd1|sh|bat|cmd|py|js|mjs|cjs|ts)$|^\.github/workflows/.+\.ya?ml$|^scripts/.+\.json$|^skills/[^/]+/SKILL\.md$'
$script:maxReturns=2

function Tg-Sha([byte[]]$bytes){$h=[Security.Cryptography.SHA256]::Create();try{([BitConverter]::ToString($h.ComputeHash($bytes))).Replace('-','').ToLowerInvariant()}finally{$h.Dispose()}}
function Tg-Evidence([string]$root){Join-Path $root '.context/test-evidence.json'}
# Runs in progress: each run marks the project with the state it tests, so the end-of-turn check does not
# send the agent back to run what is already running. A mark counts only while its process is alive (same start time).
function Tg-RunsDir([string]$root){Join-Path $root '.context/test-runs'}
function Tg-MarkRun([string]$root,[string]$fingerprint){
    $dir=Tg-RunsDir $root;[IO.Directory]::CreateDirectory($dir)|Out-Null
    $path=Join-Path $dir ([string]$PID+'-'+[guid]::NewGuid().ToString('N').Substring(0,8)+'.json')
    $me=Get-Process -Id $PID
    [IO.File]::WriteAllText($path,([ordered]@{Fingerprint=$fingerprint;Pid=$PID;ProcessStart=$me.StartTime.ToUniversalTime().Ticks;StartedUtc=[datetime]::UtcNow.ToString('o');Edition=$PSVersionTable.PSEdition}|ConvertTo-Json),(New-Object Text.UTF8Encoding($false)))
    return $path
}
function Tg-Alive($mark){
    try{$p=Get-Process -Id ([int]$mark.Pid) -ErrorAction Stop;try{return $p.StartTime.ToUniversalTime().Ticks -eq [long]$mark.ProcessStart}finally{$p.Dispose()}}catch{return $false}
}
function Get-AgentOpsActiveTestRun {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$ProjectPath,[string]$Fingerprint='',[int]$MaxAgeMinutes=45)
    $dir=Tg-RunsDir $ProjectPath;if(-not [IO.Directory]::Exists($dir)){return $null}
    $found=$null
    foreach($f in @(Get-ChildItem -LiteralPath $dir -Filter '*.json' -ErrorAction SilentlyContinue)){
        $m=$null;try{$m=[IO.File]::ReadAllText($f.FullName)|ConvertFrom-Json}catch{}
        $expired=$false
        if($m -and $MaxAgeMinutes -gt 0 -and $m.PSObject.Properties['StartedUtc'] -and $m.StartedUtc){
            try{$started=[datetime]::Parse([string]$m.StartedUtc,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::RoundtripKind);if(([datetime]::UtcNow-$started).TotalMinutes -gt $MaxAgeMinutes){$expired=$true}}catch{}
        }
        if(-not $m -or $expired -or -not (Tg-Alive $m)){Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue;continue}
        if((-not $Fingerprint -or [string]$m.Fingerprint -eq $Fingerprint) -and -not $found){$found=$m}
    }
    return $found
}
function Tg-RunningFor([string]$root,[string]$fingerprint){Get-AgentOpsActiveTestRun -ProjectPath $root -Fingerprint $fingerprint}
# Acceptance: an open contract that has not passed review keeps the turn open (even before .review.md exists).
function Tg-AcceptancePending([string]$root){
    $dir=Join-Path $root '.context/aceptacion';if(-not [IO.Directory]::Exists($dir)){return $null}
    foreach($f in @(Get-ChildItem -LiteralPath $dir -Filter '*.md' -ErrorAction SilentlyContinue|Where-Object {$_.Name -notlike '*.review.md'})){
        $id=$f.BaseName
        if([IO.File]::ReadAllText($f.FullName) -notmatch '(?m)^Estado:\s*abierto\b'){continue}
        $v=Test-AgentOpsAcceptance -ProjectPath $root -Id $id -ReadOnly
        if($v.Status -notin @('ACCEPTED','DELIVER_WITH_GAPS')){return $v}
    }
    return $null
}
function Tg-Head([string]$root){$r=Invoke-Git $root @('rev-parse','--verify','-q','HEAD') -AllowFailure;if($r.ExitCode -eq 0){$r.Output.Trim()}else{''}}

# Fingerprint of the uncommitted code: changed, new or deleted code files and their exact content.
function Get-AgentOpsCodeFingerprint {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$ProjectPath)
    $root=(Resolve-Path -LiteralPath $ProjectPath).Path
    $raw=(Invoke-Git $root @('-c','core.quotePath=false','status','--porcelain=v1','-z','--untracked-files=all')).Output
    $items=@($raw -split "`0");$files=@()
    for($i=0;$i -lt $items.Count;$i++){
        $e=$items[$i];if($e.Length -lt 4){continue}
        $code=$e.Substring(0,2);$path=$e.Substring(3)
        if($code -match 'R|C'){$i++}  # renames/copies carry the old path as the next item
        if($path -match '^(\.context|docs)/' -or $path -notmatch $script:codePattern){continue}
        $full=Join-Path $root $path
        $hash=$(if([IO.File]::Exists($full)){Tg-Sha ([IO.File]::ReadAllBytes($full))}else{'deleted'})
        $files+=[pscustomobject]@{Path=$path;Hash=$hash}
    }
    $files=@($files|Sort-Object Path -Unique)
    $print=$(if($files.Count){Tg-Sha ([Text.Encoding]::UTF8.GetBytes((($files|ForEach-Object {"$($_.Path):$($_.Hash)"}) -join "`n")))}else{$null})
    $hashes=[ordered]@{};foreach($f in $files){$hashes[$f.Path]=$f.Hash}
    return [pscustomobject]@{Fingerprint=$print;Files=@($files|ForEach-Object {$_.Path});Hashes=$hashes}
}

# Runs the project's suites with the current engine and records evidence only if every suite is green
# and the code did not change while they ran.
# Which suites cover the uncommitted code: a suite file itself; for a script or module, every suite that loads
# it directly or through modules that import it. Shared test helpers, CI or anything unresolved select all.
function Get-AgentOpsSuitesForChanges {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$ProjectPath)
    $root=(Resolve-Path -LiteralPath $ProjectPath).Path
    $suites=@(Get-ChildItem (Join-Path $root 'tests') -Filter '*.tests.ps1' -ErrorAction SilentlyContinue)
    $all=@($suites|ForEach-Object {$_.Name -replace '\.tests\.ps1$',''}|Sort-Object)
    $fp=Get-AgentOpsCodeFingerprint -ProjectPath $root
    $changed=@($fp.Files);$res=[ordered]@{Suites=@();All=$false;Files=$changed;Since=$null}
    # After a green run in this same PowerShell edition, only what changed since it. Same commit only: changes
    # brought by Git would not show up. A run in the other edition never exempts this one.
    $ev=Tg-Evidence $root
    if([IO.File]::Exists($ev)){
        try{
            $recorded=[IO.File]::ReadAllText($ev)|ConvertFrom-Json;$edition=$PSVersionTable.PSEdition
            $e=$(if($recorded.PSObject.Properties['ByEdition'] -and $recorded.ByEdition -and $recorded.ByEdition.PSObject.Properties[$edition]){$recorded.ByEdition.$edition}else{$null})
            if($e -and $e.PSObject.Properties['Hashes'] -and $e.PSObject.Properties['Head'] -and $e.Head -and $e.Head -eq (Tg-Head $root)){
                $old=@{};if($e.Hashes){foreach($pr in $e.Hashes.PSObject.Properties){$old[$pr.Name]=[string]$pr.Value}}
                $since=@($changed|Where-Object {-not $old.ContainsKey($_) -or $old[$_] -ne $fp.Hashes[$_]})
                $since+=@($old.Keys|Where-Object {-not $fp.Hashes.Contains($_)})
                $changed=@($since|Sort-Object -Unique);$res.Files=$changed;$res.Since=[string]$e.Fingerprint
            }
        }catch{}
    }
    if(-not $changed.Count){return [pscustomobject]$res}
    $code=@(Get-ChildItem (Join-Path $root 'scripts') -File -ErrorAction SilentlyContinue)
    $text=@{};foreach($f in @($code)+@($suites)){$text[$f.FullName]=[IO.File]::ReadAllText($f.FullName)}
    $picked=@()
    foreach($path in $changed){
        if($path -match '^tests/([^/]+)\.tests\.ps1$'){$picked+=$Matches[1];continue}
        if($path -match '^(tests|\.github)/'){$res.All=$true;break}
        if($path -match '^(scripts/.*\.(ps1|psm1)|skills/[^/]+/SKILL\.md)$' -and [IO.File]::Exists((Join-Path $root 'tests/repo-hygiene.tests.ps1'))){$picked+='repo-hygiene'}
        # Closure: the changed file plus every script/module that references a name already in the set.
        $names=@([IO.Path]::GetFileName($path));$grew=$true
        while($grew){
            $grew=$false
            foreach($f in $code){
                if($names -contains $f.Name){continue}
                foreach($n in $names){if($text[$f.FullName].IndexOf($n,[StringComparison]::OrdinalIgnoreCase) -ge 0){$names+=$f.Name;$grew=$true;break}}
            }
        }
        $cover=@($suites|Where-Object {$s=$text[$_.FullName];@($names|Where-Object {$s.IndexOf($_,[StringComparison]::OrdinalIgnoreCase) -ge 0}).Count}|ForEach-Object {$_.Name -replace '\.tests\.ps1$',''})
        if(-not $cover.Count){$res.All=$true;break}
        $picked+=$cover
    }
    $res.Suites=$(if($res.All){$all}else{@($picked|Sort-Object -Unique)})
    return [pscustomobject]$res
}

# Runs suites as separate processes sharing this console (some suites start git or PowerShell that need one),
# up to -Parallel at a time (each suite has its own temp folder and lock
# namespace, so they do not collide). Evidence is recorded only if all are green and the code did not change.
# Parts to run at once with -Parallel 0, from the machine's real capacity and with no fixed ceiling: half the
# logical cores (measured on 8: 4 parts fastest; 6 no faster and timing-sensitive tests failed, since every part also
# runs Git and the antivirus scans its files) and 250 MB of free memory per part.
function Get-AgentOpsTestSlots {
    [CmdletBinding()]
    param([int]$Cores=[Environment]::ProcessorCount,[int]$FreeMB=-1)
    if($FreeMB -lt 0){try{$FreeMB=[int]((Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).FreePhysicalMemory/1KB)}catch{$FreeMB=1024}}
    $slots=[Math]::Floor($Cores/2)
    $slots=[Math]::Min($slots,[Math]::Floor($FreeMB/250))
    return [int][Math]::Max(1,$slots)
}
function Tg-AcceptsShard([string]$file){
    $tokens=$null;$errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile($file,[ref]$tokens,[ref]$errors)
    return [bool]($ast.ParamBlock -and @($ast.ParamBlock.Parameters|Where-Object {$_.Name.VariablePath.UserPath -eq 'Shard'}).Count)
}
# -Snapshot: the suites run on a copy of the current state (a worktree of HEAD plus every uncommitted change), so
# the project can keep being edited meanwhile. The evidence belongs to the copied state and is written to the
# project; the copy is always removed. Only aoc-snapshot-* folders directly under %TEMP% are ever deleted.
function Tg-RemoveSnapshot([string]$root,[string]$dir){
    $null=Invoke-Git $root @('worktree','remove','--force',$dir) -AllowFailure
    $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    if([IO.Directory]::Exists($dir) -and (Split-Path -Parent $dir) -eq $temp -and (Split-Path -Leaf $dir) -like 'aoc-snapshot-*'){
        Get-ChildItem -LiteralPath $dir -Recurse -Force -File -ErrorAction SilentlyContinue|ForEach-Object {if($_.IsReadOnly){$_.IsReadOnly=$false}}
        Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
    }
    $null=Invoke-Git $root @('worktree','prune') -AllowFailure
}
function Tg-SnapshotRun([string]$projectPath,[string[]]$suites,[int]$parallel,[bool]$changed,[int]$suiteTimeoutSeconds=600){
    $res=[ordered]@{Code=1;Status='RED';Fingerprint=$null;Results=@();Evidence=$null;Issues=@();Snapshot=$null}
    $root=(Resolve-Path -LiteralPath $projectPath).Path;$mark=$null
    $dir=Join-Path ([IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')) ('aoc-snapshot-'+[guid]::NewGuid().ToString('N').Substring(0,12))
    try{
        if(-not (Tg-Head $root)){throw 'La copia necesita al menos un commit en el repositorio.'}
        $before=Get-AgentOpsCodeFingerprint -ProjectPath $root;$res.Fingerprint=$before.Fingerprint
        if($before.Fingerprint){$mark=Tg-MarkRun $root $before.Fingerprint}
        $raw=(Invoke-Git $root @('-c','core.quotePath=false','status','--porcelain=v1','-z','--untracked-files=all')).Output
        $null=Invoke-Git $root @('worktree','add','--detach','--quiet',$dir,'HEAD')
        $items=@($raw -split "`0")
        for($i=0;$i -lt $items.Count;$i++){
            $e=$items[$i];if($e.Length -lt 4){continue}
            $code=$e.Substring(0,2);$path=$e.Substring(3)
            if($code -match 'R|C'){$i++;if($code -match 'R' -and $i -lt $items.Count){$gone=Join-Path $dir $items[$i];if([IO.File]::Exists($gone)){[IO.File]::Delete($gone)}}}
            $from=Join-Path $root $path;$to=Join-Path $dir $path
            if([IO.File]::Exists($from)){[IO.Directory]::CreateDirectory((Split-Path -Parent $to))|Out-Null;[IO.File]::Copy($from,$to,$true)}
            elseif([IO.File]::Exists($to)){[IO.File]::Delete($to)}
        }
        $ev=Tg-Evidence $root
        if([IO.File]::Exists($ev)){$dest=Tg-Evidence $dir;[IO.Directory]::CreateDirectory((Split-Path $dest))|Out-Null;[IO.File]::Copy($ev,$dest,$true)}
        if((Get-AgentOpsCodeFingerprint -ProjectPath $dir).Fingerprint -ne $before.Fingerprint){throw 'La copia no reproduce el estado actual; ejecuta sin -Snapshot.'}
        $res.Snapshot=$dir
        $run=Invoke-AgentOpsTestRun -ProjectPath $dir -Suites $suites -Parallel $parallel -Changed:$changed -SuiteTimeoutSeconds $suiteTimeoutSeconds
        foreach($k in 'Code','Status','Results','Issues'){$res[$k]=$run.$k}
        if($run.Code -eq 0 -and $run.Evidence){
            $dest=Tg-Evidence $root;[IO.Directory]::CreateDirectory((Split-Path $dest))|Out-Null
            [IO.File]::Copy($run.Evidence,$dest,$true);$res.Evidence=$dest
        }
    }catch{$res.Code=1;$res.Status='RED';$res.Issues=@($_.Exception.Message)}
    finally{if($mark){Remove-Item -LiteralPath $mark -Force -ErrorAction SilentlyContinue};Tg-RemoveSnapshot $root $dir}
    return [pscustomobject]$res
}
function Invoke-AgentOpsTestRun {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$ProjectPath,[string[]]$Suites=@(),[int]$Parallel=1,[switch]$Changed,[switch]$Snapshot,[int]$SuiteTimeoutSeconds=600)
    if($Snapshot){return (Tg-SnapshotRun $ProjectPath $Suites $Parallel ([bool]$Changed) $SuiteTimeoutSeconds)}
    $res=[ordered]@{Code=1;Status='RED';Fingerprint=$null;Results=@();Evidence=$null;Issues=@()}
    $runDir=Join-Path ([IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')) ('aoc-run-'+[guid]::NewGuid().ToString('N').Substring(0,12))
    $runMark=$null
    try{
        [IO.Directory]::CreateDirectory($runDir)|Out-Null
        $root=(Resolve-Path -LiteralPath $ProjectPath).Path
        $before=Get-AgentOpsCodeFingerprint -ProjectPath $root;$res.Fingerprint=$before.Fingerprint
        if($before.Fingerprint){$runMark=Tg-MarkRun $root $before.Fingerprint}
        if($Changed){
            $names=@((Get-AgentOpsSuitesForChanges -ProjectPath $root).Suites)
            if(-not $names.Count){$res.Code=0;$res.Status='NOTHING_TO_RUN';return [pscustomobject]$res}
        }elseif($Suites.Count){$names=$Suites}
        else{$names=@(Get-ChildItem (Join-Path $root 'tests') -Filter '*.tests.ps1'|ForEach-Object {$_.Name -replace '\.tests\.ps1$',''})}
        $engine=(Get-Process -Id $PID).Path;$slots=if($Parallel -le 0){Get-AgentOpsTestSlots}else{$Parallel}
        # With -Parallel N, a suite that accepts -Shard runs as N parts at once (its slowest part sets the pace).
        # Split suites are the slow ones: their parts go first so the run does not end waiting on them.
        $queue=New-Object Collections.Queue;$parts=@{};$split=@();$whole=@()
        foreach($n in $names){
            $file=Join-Path $root "tests/$n.tests.ps1"
            $parts[$n]=New-Object Collections.ArrayList
            if($slots -gt 1 -and [IO.File]::Exists($file) -and (Tg-AcceptsShard $file)){$split+=@(1..$slots|ForEach-Object {[pscustomobject]@{Suite=$n;File=$file;Shard="$_/$slots"}})}
            else{$whole+=@([pscustomobject]@{Suite=$n;File=$file;Shard=''})}
        }
        foreach($job in @($split)+@($whole)){$queue.Enqueue($job)}
        $running=@()
        while($queue.Count -or $running.Count){
            while($queue.Count -and $running.Count -lt $slots){
                $job=$queue.Dequeue()
                if(-not [IO.File]::Exists($job.File)){[void]$parts[$job.Suite].Add([pscustomobject]@{Exit=-1;Summary='no existe';Shard='';Failures=@()});continue}
                $id=[guid]::NewGuid().ToString('N').Substring(0,12);$out=Join-Path $runDir ($id+'.out');$err=Join-Path $runDir ($id+'.err')
                $arguments=@('-NoProfile','-ExecutionPolicy','Bypass','-File',"`"$($job.File)`"");if($job.Shard){$arguments+=@('-Shard',$job.Shard)}
                $proc=Start-Process -FilePath $engine -ArgumentList $arguments -RedirectStandardOutput $out -RedirectStandardError $err -NoNewWindow -PassThru
                $null=$proc.Handle  # keeps the exit code available after the process ends
                $running+=@([pscustomobject]@{Job=$job;Process=$proc;Out=$out;StartedAt=[datetime]::UtcNow})
            }
            $finished=@($running|Where-Object {$_.Process.HasExited})
            $timedOut=@()
            if($SuiteTimeoutSeconds -gt 0){
                $now=[datetime]::UtcNow
                $timedOut=@($running|Where-Object {$finished -notcontains $_ -and ($now-$_.StartedAt).TotalSeconds -ge $SuiteTimeoutSeconds})
            }
            if(-not $finished.Count -and -not $timedOut.Count){$null=$running[0].Process.WaitForExit(250);continue}
            foreach($r in $timedOut){
                Stop-NativeProcessTree -Process $r.Process
                [void]$parts[$r.Job.Suite].Add([pscustomobject]@{Exit=124;Summary="FAIL (TIMEOUT: ${SuiteTimeoutSeconds}s)";Shard=$r.Job.Shard;Failures=@("FAIL (TIMEOUT: $($r.Job.Suite) exceeded ${SuiteTimeoutSeconds}s)")})
                $r.Process.Dispose()
            }
            foreach($r in $finished){
                $r.Process.WaitForExit()
                $lines=@([IO.File]::ReadAllLines($r.Out)|Where-Object {$_.Trim()})
                # A red part keeps its FAIL lines (at most 10) so the run says which tests failed.
                $fails=$(if($r.Process.ExitCode -ne 0){@($lines|Where-Object {$_ -match '^\s*FAIL\b'}|Select-Object -First 10|ForEach-Object {$t=$_.Trim();if($t.Length -gt 300){$t.Substring(0,300)}else{$t}})}else{@()})
                [void]$parts[$r.Job.Suite].Add([pscustomobject]@{Exit=$r.Process.ExitCode;Summary=$(if($lines.Count){$lines[-1].Trim()}else{''});Shard=$r.Job.Shard;Failures=$fails})
                $r.Process.Dispose()
            }
            $done=@($finished)+@($timedOut)
            $running=@($running|Where-Object {$done -notcontains $_})
        }
        $res.Results=@($names|ForEach-Object {
            $p=@($parts[$_]|Sort-Object Shard)
            $exit=0;foreach($x in $p){if($x.Exit -ne 0){$exit=$x.Exit}}
            $summary=if($p.Count -eq 1 -and -not $p[0].Shard){$p[0].Summary}else{($p|ForEach-Object {"[$($_.Shard)] $($_.Summary)"}) -join ' | '}
            $failures=@(foreach($x in $p){foreach($l in @($x.Failures)){if($x.Shard){"[$($x.Shard)] $l"}else{$l}}})
            [pscustomobject]@{Suite=$_;Exit=$exit;Summary=$summary;Failures=$failures}
        })
        $after=Get-AgentOpsCodeFingerprint -ProjectPath $root
        if(@($res.Results|Where-Object {$_.Exit -ne 0}).Count){return [pscustomobject]$res}
        if($after.Fingerprint -ne $before.Fingerprint){$res.Issues=@('El código cambió mientras corrían las pruebas; vuelve a ejecutarlas.');return [pscustomobject]$res}
        $edition=$PSVersionTable.PSEdition
        # Each edition keeps its own green base for -Changed; the gate reads the top-level fingerprint.
        $byEdition=[ordered]@{};$path=Tg-Evidence $root
        if([IO.File]::Exists($path)){try{$prev=[IO.File]::ReadAllText($path)|ConvertFrom-Json;if($prev.PSObject.Properties['ByEdition'] -and $prev.ByEdition){foreach($pr in $prev.ByEdition.PSObject.Properties){if($pr.Name -ne $edition){$byEdition[$pr.Name]=$pr.Value}}}}catch{}}
        $byEdition[$edition]=[ordered]@{Fingerprint=$before.Fingerprint;Hashes=$before.Hashes;Head=(Tg-Head $root)}
        $evidence=[ordered]@{SchemaVersion=1;Fingerprint=$before.Fingerprint;Files=$before.Files;ByEdition=$byEdition;Suites=@($res.Results|ForEach-Object {"$($_.Suite) ($edition): $($_.Summary)"});At=[datetime]::UtcNow.ToString('o')}
        [IO.Directory]::CreateDirectory((Split-Path $path))|Out-Null
        [IO.File]::WriteAllText($path,($evidence|ConvertTo-Json -Depth 8),(New-Object Text.UTF8Encoding($false)))
        $res.Code=0;$res.Status='GREEN';$res.Evidence=$path
    }catch{$res.Issues=@($_.Exception.Message)}
    finally{
        foreach($r in @($running)){if($r -and $r.Process){try{Stop-NativeProcessTree -Process $r.Process}catch{};try{$r.Process.Dispose()}catch{}}}
        if([IO.Directory]::Exists($runDir)){Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue}
        if($runMark){Remove-Item -LiteralPath $runMark -Force -ErrorAction SilentlyContinue}
    }
    return [pscustomobject]$res
}
function Tg-Counter([string]$stateDir,[string]$sessionId){
    $dir=Join-Path $stateDir 'turn-gate';[IO.Directory]::CreateDirectory($dir)|Out-Null
    return Join-Path $dir ((Tg-Sha ([Text.Encoding]::UTF8.GetBytes([string]$sessionId))).Substring(0,16)+'.json')
}

function Tg-ActiveTempProcesses([string]$root){
    $reg=Join-Path $root '.context/active-processes.json'
    if(-not [IO.File]::Exists($reg)){return @()}
    $entries=$null;try{$rawReg=[IO.File]::ReadAllText($reg)|ConvertFrom-Json;$entries=@($rawReg|ForEach-Object {$_})}catch{try{[IO.File]::Delete($reg)}catch{};return @()}
    $live=@();$changed=$false
    foreach($e in $entries){
        if(-not $e -or -not $e.PSObject.Properties['Pid']){$changed=$true;continue}
        $proc=$null;try{$proc=Get-Process -Id ([int]$e.Pid) -ErrorAction Stop}catch{}
        if(-not $proc -or $proc.HasExited){$changed=$true;continue}
        $live+=$e
    }
    if($changed){
        if($live.Count -gt 0){[IO.File]::WriteAllText($reg,(ConvertTo-Json -InputObject @($live) -Depth 5),(New-Object Text.UTF8Encoding($false)))}
        else{try{[IO.File]::Delete($reg)}catch{}}
    }
    return @($live|Where-Object {-not $_.PSObject.Properties['Temporary'] -or [bool]$_.Temporary})
}

function Tg-RulesViolations([string]$root){
    $rulesPath=Join-Path $root '.context/reglas_proyecto.md'
    if(-not [IO.File]::Exists($rulesPath) -or -not [IO.Directory]::Exists((Join-Path $root '.git'))){return $null}
    $st=Invoke-Git $root @('-c','core.quotePath=false','status','--porcelain=v1','-z') -AllowFailure
    if($st.ExitCode -ne 0 -or -not $st.Output){return $null}
    $files=@()
    foreach($entry in @($st.Output -split "`0"|Where-Object {$_.Length -gt 3})){
        $code=$entry.Substring(0,2);if($code -match 'D'){continue}
        $rel=$entry.Substring(3);if($rel -match ' -> '){$rel=($rel -split ' -> ')[-1]}
        $norm=$rel.Replace('\','/')
        if($norm -match '^(?:\.context|tests|\.git|node_modules)/'){continue}
        $full=Join-Path $root $rel
        if([IO.File]::Exists($full)){$files+=$full}
    }
    if(-not $files.Count){return $null}
    if(-not (Get-Command Test-AgentOpsRules -ErrorAction SilentlyContinue)){Import-Module (Join-Path $PSScriptRoot 'RulesCheck.psm1') -Force}
    return (Test-AgentOpsRules -RulesPath $rulesPath -Path $files -Scope todas)
}

function Test-AgentOpsTurnGate {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$ProjectPath,[string]$StateDir=(Join-Path $env:LOCALAPPDATA 'AgentOps'),[string]$SessionId='')
    $res=[ordered]@{Decision='ALLOW';Status='CLEAN';Reason='';Files=@()}
    $rootPath=$ProjectPath;try{$rootPath=(Resolve-Path -LiteralPath $ProjectPath).Path}catch{}
    if([IO.File]::Exists((Join-Path $rootPath 'AGENTS.md'))){
        try{
            if(-not (Get-Command Invoke-AgentOpsConversationRefresh -ErrorAction SilentlyContinue)){Import-Module (Join-Path $PSScriptRoot 'SessionStart.psm1') -Force}
            Invoke-AgentOpsConversationRefresh -StateDir $StateDir -SessionId $SessionId -ProjectPath $rootPath|Out-Null
        }catch{}
    }
    $counter=Tg-Counter $StateDir $SessionId
    $tempProcs=@(Tg-ActiveTempProcesses $rootPath)
    if($tempProcs.Count -gt 0){
        $returns=0;if([IO.File]::Exists($counter)){try{$returns=[int](([IO.File]::ReadAllText($counter)|ConvertFrom-Json).Returns)}catch{}}
        $names=@($tempProcs|ForEach-Object {"$($_.Name) (PID $($_.Pid))"})
        if($returns -ge $script:maxReturns){[IO.File]::Delete($counter);$res.Status='UNVERIFIED';$res.Reason="Relay: el turno termina con procesos temporales aún activos ($($names -join ', ')).";return [pscustomobject]$res}
        [IO.File]::WriteAllText($counter,(@{Returns=$returns+1}|ConvertTo-Json),(New-Object Text.UTF8Encoding($false)))
        $res.Decision='BLOCK';$res.Status='ACTIVE_PROCESSES'
        $res.Reason="Relay: hay procesos temporales del turno aún activos ($($names -join ', ')) registrados en .context/active-processes.json. Ciérralos (o ejecuta scripts/cleanup-processes.ps1 -Apply) antes de terminar."
        return [pscustomobject]$res
    }
    $rc=Tg-RulesViolations $rootPath
    if($rc -and @($rc.Violations).Count -gt 0){
        $returns=0;if([IO.File]::Exists($counter)){try{$returns=[int](([IO.File]::ReadAllText($counter)|ConvertFrom-Json).Returns)}catch{}}
        $vList=(@($rc.Violations|Select-Object -First 4|ForEach-Object {"$($_.Rule) en $($_.File) l.$($_.Line)"}) -join '; ')
        if($returns -ge $script:maxReturns){[IO.File]::Delete($counter);$res.Status='UNVERIFIED';$res.Reason="Relay: el turno termina con violaciones de reglas ($vList).";return [pscustomobject]$res}
        [IO.File]::WriteAllText($counter,(@{Returns=$returns+1}|ConvertTo-Json),(New-Object Text.UTF8Encoding($false)))
        $res.Decision='BLOCK';$res.Status='RULES_VIOLATED'
        $res.Reason="Relay: los archivos modificados violan reglas activas de .context/reglas_proyecto.md ($vList). Corrígelas antes de entregar (y verifica las reglas manuales aplicables)."
        return [pscustomobject]$res
    }
    if(-not (Test-AgentOpsFrameworkRepository -ProjectPath $ProjectPath)){$res.Status='NOT_PILOT';return [pscustomobject]$res}
    $root=$rootPath
    $fp=Get-AgentOpsCodeFingerprint -ProjectPath $root
    $acceptance=Tg-AcceptancePending $root
    if($acceptance){
        $returns=0;if([IO.File]::Exists($counter)){try{$returns=[int](([IO.File]::ReadAllText($counter)|ConvertFrom-Json).Returns)}catch{}}
        if($returns -ge $script:maxReturns){[IO.File]::Delete($counter);$res.Status='UNVERIFIED';$res.Reason="Relay: el turno termina con la revisión de aceptación $($acceptance.Id) sin superar ($($acceptance.Status)); díselo al usuario.";return [pscustomobject]$res}
        [IO.File]::WriteAllText($counter,(@{Returns=$returns+1}|ConvertTo-Json),(New-Object Text.UTF8Encoding($false)))
        $res.Decision='BLOCK';$res.Status='ACCEPTANCE_PENDING'
        if($acceptance.Status -eq 'NO_REVIEW'){
            $res.Reason="Relay: hay un contrato de aceptación abierto ($($acceptance.Id)) sin revisión iniciada (NO_REVIEW). Genera la hoja con acceptance.ps1 -Action Review -Id $($acceptance.Id) -Deliverable <rutas>, pásala a un revisor en contexto limpio con las reglas y fuentes del proyecto, y comprueba con acceptance.ps1 -Action Verify."
        }else{
            $res.Reason="Relay: la revisión de aceptación $($acceptance.Id) no está superada ($($acceptance.Status): $(@($acceptance.Issues) -join ' ')). Que un revisor en contexto limpio, con las reglas y las fuentes del proyecto, complete .context/aceptacion/$($acceptance.Id).review.md; si falla, corrige dentro del contrato y genera la siguiente ronda con acceptance.ps1 -Action Review; comprueba con acceptance.ps1 -Action Verify."
        }
        return [pscustomobject]$res
    }
    if(-not $fp.Fingerprint){if([IO.File]::Exists($counter)){[IO.File]::Delete($counter)};return [pscustomobject]$res}
    $res.Files=$fp.Files
    $ev=Tg-Evidence $root
    if([IO.File]::Exists($ev)){
        try{if(([IO.File]::ReadAllText($ev)|ConvertFrom-Json).Fingerprint -eq $fp.Fingerprint){$res.Status='VERIFIED';if([IO.File]::Exists($counter)){[IO.File]::Delete($counter)};return [pscustomobject]$res}}catch{}
    }
    $running=Tg-RunningFor $root $fp.Fingerprint
    if($running){
        $res.Status='RUNNING'
        $res.Reason="Relay: las pruebas de este estado ya están corriendo (desde $(([datetime]$running.StartedUtc).ToLocalTime().ToString('HH:mm'))). No esperes pasivamente (ni digas que vas a esperar): ofrece ya con botones qué siguiente tarea o diseño adelantar en paralelo (usa relay-git-worktrees si toca código)."
        return [pscustomobject]$res
    }
    $returns=0;if([IO.File]::Exists($counter)){try{$returns=[int](([IO.File]::ReadAllText($counter)|ConvertFrom-Json).Returns)}catch{}}
    if($returns -ge $script:maxReturns){
        [IO.File]::Delete($counter)
        $res.Status='UNVERIFIED';$res.Reason="Relay: el turno termina sin pruebas verificadas tras $returns avisos; quedan cambios sin verificar en: $($fp.Files -join ', ')."
        return [pscustomobject]$res
    }
    [IO.File]::WriteAllText($counter,(@{Returns=$returns+1}|ConvertTo-Json),(New-Object Text.UTF8Encoding($false)))
    $shown=@($fp.Files|Select-Object -First 8);$more=$(if($fp.Files.Count -gt 8){" y $($fp.Files.Count-8) más"}else{''})
    $runner=Join-Path $root 'scripts/run-tests.ps1'
    $res.Decision='BLOCK';$res.Status='UNTESTED'
    $res.Reason="Relay: hay cambios de código sin pruebas en verde de este estado: $($shown -join ', ')$more. Ejecuta las suites que los cubren con & `"$runner`" -ProjectPath `"$root`" -Suites <nombres> (o sin -Suites para todas) y vuelve a terminar. Si no puedes ejecutarlas, explícaselo al usuario."
    return [pscustomobject]$res
}

# --- Harness configuration (pilot: framework repository only) -------------------------------------------
function Tg-ToPlain($o){
    if($null -eq $o){return $null}
    if($o -is [Management.Automation.PSCustomObject]){$h=[ordered]@{};foreach($p in $o.PSObject.Properties){$h[$p.Name]=Tg-ToPlain $p.Value};return $h}
    if($o -is [Collections.IDictionary]){$h=[ordered]@{};foreach($k in $o.Keys){$h[$k]=Tg-ToPlain $o[$k]};return $h}
    if($o -is [Collections.IEnumerable] -and $o -isnot [string]){return ,@($o|ForEach-Object {Tg-ToPlain $_})}
    return $o
}
function Tg-Read([string]$path){if([IO.File]::Exists($path)){Tg-ToPlain ([IO.File]::ReadAllText($path)|ConvertFrom-Json)}else{[ordered]@{}}}
function Tg-Write([string]$path,$value){[IO.Directory]::CreateDirectory((Split-Path $path))|Out-Null;[IO.File]::WriteAllText($path,($value|ConvertTo-Json -Depth 12),(New-Object Text.UTF8Encoding($false)))}
function Tg-HasGate($list){@($list|Where-Object {($_|ConvertTo-Json -Depth 12 -Compress) -match 'turn-gate-hook\.ps1'}).Count -gt 0}

function Install-AgentOpsTurnGate {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$ProjectPath)
    $res=[ordered]@{Code=0;Status='NOT_PILOT';Files=@();Issues=@()}
    if(-not (Test-AgentOpsFrameworkRepository -ProjectPath $ProjectPath)){return [pscustomobject]$res}
    try{
        $root=(Resolve-Path -LiteralPath $ProjectPath).Path
        $hook=Join-Path $root 'scripts\turn-gate-hook.ps1'
        $win={param($h) "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$hook`" -Harness $h"}
        $changed=@()
        # Claude Code: personal project settings (not published); exec form with ${CLAUDE_PROJECT_DIR}.
        $p=Join-Path $root '.claude/settings.local.json';$c=Tg-Read $p
        if(-not $c.Contains('hooks')){$c['hooks']=[ordered]@{}}
        if(-not $c['hooks'].Contains('Stop')){$c['hooks']['Stop']=@()}
        if(-not (Tg-HasGate $c['hooks']['Stop'])){
            $c['hooks']['Stop']=@($c['hooks']['Stop'])+@([ordered]@{hooks=@([ordered]@{type='command';command='powershell.exe';args=@('-NoProfile','-ExecutionPolicy','Bypass','-File','${CLAUDE_PROJECT_DIR}/scripts/turn-gate-hook.ps1','-Harness','claude');timeout=60})})
            Tg-Write $p $c;$changed+=@($p)
        }
        # Codex: project hooks (trusted projects only; Codex asks to review them once).
        $p=Join-Path $root '.codex/hooks.json';$c=Tg-Read $p
        if(-not $c.Contains('hooks')){$c['hooks']=[ordered]@{}}
        if(-not $c['hooks'].Contains('Stop')){$c['hooks']['Stop']=@()}
        if(-not (Tg-HasGate $c['hooks']['Stop'])){
            $c['hooks']['Stop']=@($c['hooks']['Stop'])+@([ordered]@{hooks=@([ordered]@{type='command';command="pwsh -NoProfile -File `"$($hook -replace '\\','/')`" -Harness codex";commandWindows=(& $win 'codex');timeout=60})})
            Tg-Write $p $c;$changed+=@($p)
        }
        # Antigravity: workspace hooks, one named definition with Stop handlers directly under the event.
        $p=Join-Path $root '.agents/hooks.json';$c=Tg-Read $p
        if(-not $c.Contains('agent-ops-turn-gate')){
            $c['agent-ops-turn-gate']=[ordered]@{Stop=@([ordered]@{type='command';command=(& $win 'antigravity');timeout=60})}
            Tg-Write $p $c;$changed+=@($p)
        }
        $res.Files=$changed;$res.Status=$(if($changed.Count){'INSTALLED'}else{'UP_TO_DATE'})
    }catch{$res.Code=1;$res.Status='FAILED';$res.Issues=@($_.Exception.Message)}
    return [pscustomobject]$res
}
Export-ModuleMember -Function Get-AgentOpsCodeFingerprint,Get-AgentOpsSuitesForChanges,Get-AgentOpsTestSlots,Get-AgentOpsActiveTestRun,Invoke-AgentOpsTestRun,Test-AgentOpsTurnGate,Install-AgentOpsTurnGate
