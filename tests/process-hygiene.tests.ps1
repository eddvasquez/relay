# Process hygiene, timeouts, and zombie prevention tests (R-011 compliant).
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$source=Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'TestFixtures.ps1')
$root=Join-Path ([IO.Path]::GetTempPath()) ('aoc-prochyg-'+[guid]::NewGuid().ToString('N').Substring(0,12))
[IO.Directory]::CreateDirectory($root)|Out-Null

$failures=New-Object Collections.Generic.List[string];$passed=0
function Assert($cond,[string]$msg){if($cond){$script:passed++;Write-Host "PASS $msg"}else{$script:failures.Add($msg);Write-Host "FAIL $msg"}}

Import-Module (Join-Path $source 'scripts/NativeProcess.psm1') -Force

try{
    # 1. Stop-NativeProcessTree terminates parent and spawned child process.
    $pidFile=Join-Path $root 'child.pid'
    $readyFile=Join-Path $root 'ready.flag'
    $engine=(Get-Process -Id $PID).Path
    $scriptPath=Join-Path $root 'spawn-tree.ps1'
    $scriptBody=@"
param([string]`$PidFile,[string]`$ReadyFile)
`$c=Start-Process -FilePath '$engine' -ArgumentList @('-NoProfile','-Command','Start-Sleep -Seconds 60') -WindowStyle Hidden -PassThru
[IO.File]::WriteAllText(`$PidFile,[string]`$c.Id)
[IO.File]::WriteAllText(`$ReadyFile,'ok')
Start-Sleep -Seconds 60
"@
    [IO.File]::WriteAllText($scriptPath,$scriptBody)
    $parent=Start-Process -FilePath $engine -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',$scriptPath,'-PidFile',$pidFile,'-ReadyFile',$readyFile) -WindowStyle Hidden -PassThru
    $childPid=0
    try{
        for($i=0;$i -lt 100 -and -not [IO.File]::Exists($readyFile);$i++){Start-Sleep -Milliseconds 100}
        if([IO.File]::Exists($pidFile)){$childPid=[int]([IO.File]::ReadAllText($pidFile).Trim())}
        Assert ($childPid -gt 0 -and (Get-Command Stop-NativeProcessTree -ErrorAction SilentlyContinue)) 'Stop-NativeProcessTree exists and child process started'
        if(Get-Command Stop-NativeProcessTree -ErrorAction SilentlyContinue){
            Stop-NativeProcessTree -Process $parent
            for($w=0;$w -lt 20;$w++){
                $pUp=$null -ne (Get-Process -Id $parent.Id -ErrorAction SilentlyContinue)
                $cUp=$childPid -gt 0 -and $null -ne (Get-Process -Id $childPid -ErrorAction SilentlyContinue)
                if(-not $pUp -and -not $cUp){break}
                Start-Sleep -Milliseconds 150
            }
            $parentAlive=$null -ne (Get-Process -Id $parent.Id -ErrorAction SilentlyContinue)
            $childAlive=$childPid -gt 0 -and $null -ne (Get-Process -Id $childPid -ErrorAction SilentlyContinue)
            Assert (-not $parentAlive -and -not $childAlive) 'Stop-NativeProcessTree kills both parent and child'
        }
    }finally{
        if(-not $parent.HasExited){try{$parent.Kill()}catch{}}
        $parent.Dispose()
        if($childPid -gt 0){try{Stop-Process -Id $childPid -Force -ErrorAction SilentlyContinue}catch{}}
    }

    # 2. Invoke-NativeProcess -TimeoutSeconds throws TimeoutException and kills process tree.
    $pidFile2=Join-Path $root 'child2.pid'
    $readyFile2=Join-Path $root 'ready2.flag'
    $scriptPath2=Join-Path $root 'hang-tree.ps1'
    $scriptBody2=@"
param([string]`$PidFile,[string]`$ReadyFile)
`$c=Start-Process -FilePath '$engine' -ArgumentList @('-NoProfile','-Command','Start-Sleep -Seconds 60') -WindowStyle Hidden -PassThru
[IO.File]::WriteAllText(`$PidFile,[string]`$c.Id)
[IO.File]::WriteAllText(`$ReadyFile,'ok')
Start-Sleep -Seconds 60
"@
    [IO.File]::WriteAllText($scriptPath2,$scriptBody2)
    $timedOut=$false;$sw=[Diagnostics.Stopwatch]::StartNew()
    try{
        $null=Invoke-NativeProcess -FilePath $engine -Arguments @('-NoProfile','-ExecutionPolicy','Bypass','-File',$scriptPath2,'-PidFile',$pidFile2,'-ReadyFile',$readyFile2) -TimeoutSeconds 2
    }catch [TimeoutException]{
        $timedOut=$true
    }catch{
        $failures.Add("Expected TimeoutException but got $($_.Exception.GetType().FullName): $($_.Exception.Message)")
    }finally{$sw.Stop()}
    for($w=0;$w -lt 20;$w++){
        if(-not [IO.File]::Exists($pidFile2)){break}
        $c2=[int]([IO.File]::ReadAllText($pidFile2).Trim())
        if($null -eq (Get-Process -Id $c2 -ErrorAction SilentlyContinue)){break}
        Start-Sleep -Milliseconds 150
    }
    $child2Alive=$false
    if([IO.File]::Exists($pidFile2)){
        $c2=[int]([IO.File]::ReadAllText($pidFile2).Trim())
        $child2Alive=$null -ne (Get-Process -Id $c2 -ErrorAction SilentlyContinue)
        if($child2Alive){try{Stop-Process -Id $c2 -Force -ErrorAction SilentlyContinue}catch{}}
    }
    Assert ($timedOut -and $sw.Elapsed.TotalSeconds -lt 15 -and -not $child2Alive) 'Invoke-NativeProcess -TimeoutSeconds aborts promptly and cleans child tree'

    # 3. Invoke-AgentOpsTestRun -SuiteTimeoutSeconds kills hung suite and its child process tree.
    Import-Module (Join-Path $source 'scripts/TurnGate.psm1') -Force
    $tgRepo=Join-Path $root 'tg-repo'
    [IO.Directory]::CreateDirectory((Join-Path $tgRepo 'tests'))|Out-Null
    & git -C $tgRepo init -q
    & git -C $tgRepo config user.email 'test@example.com'
    & git -C $tgRepo config user.name 'Test'
    $tgPidFile=Join-Path $root 'tg-child.pid'
    $tgSuite=@"
`$c=Start-Process -FilePath '$engine' -ArgumentList @('-NoProfile','-Command','Start-Sleep -Seconds 60') -WindowStyle Hidden -PassThru
[IO.File]::WriteAllText('$($tgPidFile.Replace("'","''"))',[string]`$c.Id)
Start-Sleep -Seconds 60
"@
    [IO.File]::WriteAllText((Join-Path $tgRepo 'tests/hung.tests.ps1'),$tgSuite)
    & git -C $tgRepo add tests/hung.tests.ps1
    & git -C $tgRepo commit -q --no-verify -m init
    $tgSw=[Diagnostics.Stopwatch]::StartNew()
    $tgRes=Invoke-AgentOpsTestRun -ProjectPath $tgRepo -Suites @('hung') -SuiteTimeoutSeconds 2
    $tgSw.Stop()
    Start-Sleep -Milliseconds 300
    $tgChildAlive=$false
    if([IO.File]::Exists($tgPidFile)){
        $tc=[int]([IO.File]::ReadAllText($tgPidFile).Trim())
        $tgChildAlive=$null -ne (Get-Process -Id $tc -ErrorAction SilentlyContinue)
        if($tgChildAlive){try{Stop-Process -Id $tc -Force -ErrorAction SilentlyContinue}catch{}}
    }
    Assert ($tgRes.Code -ne 0 -and $tgSw.Elapsed.TotalSeconds -lt 10 -and -not $tgChildAlive -and ($tgRes.Results[0].Summary -match 'TIMEOUT' -or ($tgRes.Results[0].Failures -join ' ') -match 'TIMEOUT')) 'Invoke-AgentOpsTestRun -SuiteTimeoutSeconds cuts hung suite and cleans child tree'

    # 4. Get-AgentOpsActiveTestRun expires stale test-run marks older than MaxAgeMinutes even if PID is alive.
    $staleDir=Join-Path $tgRepo '.context/test-runs'
    [IO.Directory]::CreateDirectory($staleDir)|Out-Null
    $me=Get-Process -Id $PID
    $staleMark=Join-Path $staleDir "$PID-stale.json"
    [IO.File]::WriteAllText($staleMark,(@{Fingerprint=('a'*64);Pid=$PID;ProcessStart=$me.StartTime.ToUniversalTime().Ticks;StartedUtc=[datetime]::UtcNow.AddMinutes(-60).ToString('o');Edition=$PSVersionTable.PSEdition}|ConvertTo-Json))
    $activeStale=Get-AgentOpsActiveTestRun -ProjectPath $tgRepo
    Assert ($null -eq $activeStale -and -not [IO.File]::Exists($staleMark)) 'Get-AgentOpsActiveTestRun expires stale >45m run mark'

    # 5. UpdateCoordinator times out a PREPARING worker older than 10 minutes.
    Import-Module (Join-Path $source 'scripts/UpdateCoordinator.psm1') -Force
    $upRoot=Join-Path $root 'up'
    $upState=Join-Path $upRoot 'state';$upRuntime=Join-Path $upRoot 'runtime';$upHub=Join-Path $upRoot 'hub';$upTarget=Join-Path $upRoot 'target';$upInst=Join-Path $upRoot 'install'
    foreach($d in @($upState,$upRuntime,$upHub,$upTarget,$upInst)){[IO.Directory]::CreateDirectory($d)|Out-Null}
    $hungWorker=Start-Process -FilePath $engine -ArgumentList @('-NoProfile','-Command','Start-Sleep -Seconds 60') -WindowStyle Hidden -PassThru
    try{
        $cfgPath=Join-Path $upState 'watch-config.json'
        $statePath=Join-Path $upState 'update-state.json'
        [IO.File]::WriteAllText($cfgPath,(@{HubDir=$upHub;Targets=@($upTarget);StateDir=$upState;FrameworkDir=$upInst}|ConvertTo-Json))
        $upObj=@{
            SchemaVersion=1;Mode='MANAGED';Identity=@{RepoUrl='https://github.com/eddvasquez/relay';Channel='stable'}
            Config=@{InstallRoot=$upInst;RuntimeDir=$upRuntime;StateDir=$upState;HubDir=$upHub;Targets=@($upTarget);WatcherEnabled=$false}
            Active=$null;LastGood=$null
            Candidate=@{Sha=('b'*40);Status='PREPARING';VerifiedCI=$true;Summary=@('test');Approved=$true;SessionId='sess1';Worker=@{Id=$hungWorker.Id;StartedUtc=$hungWorker.StartTime.ToUniversalTime().ToString('o');StartedAtUtc=[datetime]::UtcNow.AddMinutes(-15).ToString('o')}}
            Deferred=@{};LastAttemptUtc=$null;LastSuccessfulCheckUtc=$null;LastError=$null;Samples=@{PrepareSeconds=@();ActivateSeconds=@()}
        }
        [IO.File]::WriteAllText($statePath,($upObj|ConvertTo-Json -Depth 8))
        $upRes=Invoke-AgentOpsUpdate -ConfigPath $cfgPath -Action Check -SessionId 'sess2' -GitRunner {param($a,$s) @{ExitCode=0;Output="aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa`trefs/heads/stable`n";Error=''}}
        Start-Sleep -Milliseconds 300
        $workerAlive=$null -ne (Get-Process -Id $hungWorker.Id -ErrorAction SilentlyContinue)
        Assert ($upRes.Status -ne 'PREPARING' -and -not $workerAlive) "UpdateCoordinator expires hung PREPARING worker (Status=$($upRes.Status), workerAlive=$workerAlive, issues=$($upRes.Issues -join '; '))"
    }finally{
        if(-not $hungWorker.HasExited){try{$hungWorker.Kill()}catch{}}
        $hungWorker.Dispose()
    }

    # 6. ProcessHygiene: detects only Relay orphan/expired processes, never watch-entry or user processes.
    Import-Module (Join-Path $source 'scripts/ProcessHygiene.psm1') -Force
    $nowUtc=[datetime]::UtcNow
    $mockProcs=@(
        [pscustomobject]@{ProcessId=1001;ParentProcessId=999999;Name='powershell.exe';CreationDate=$nowUtc.AddMinutes(-2).ToLocalTime();CommandLine='powershell.exe -File C:\repo\scripts\run-tests.ps1'}
        [pscustomobject]@{ProcessId=1002;ParentProcessId=999999;Name='powershell.exe';CreationDate=$nowUtc.AddHours(-5).ToLocalTime();CommandLine='powershell.exe -File C:\Users\demo\.agent-ops\scripts\watch-entry.ps1'}
        [pscustomobject]@{ProcessId=1003;ParentProcessId=999999;Name='powershell.exe';CreationDate=$nowUtc.AddHours(-5).ToLocalTime();CommandLine='powershell.exe -Command cloudflared tunnel run'}
        [pscustomobject]@{ProcessId=1004;ParentProcessId=$PID;Name='pwsh.exe';CreationDate=$nowUtc.AddMinutes(-45).ToLocalTime();CommandLine='pwsh.exe -File C:\repo\scripts\update-worker.ps1'}
        [pscustomobject]@{ProcessId=1005;ParentProcessId=$PID;Name='powershell.exe';CreationDate=$nowUtc.AddMinutes(-2).ToLocalTime();CommandLine='powershell.exe -File C:\repo\scripts\run-tests.ps1'}
        [pscustomobject]@{ProcessId=$PID;ParentProcessId=1;Name='powershell.exe';CreationDate=$nowUtc.AddMinutes(-5).ToLocalTime();CommandLine='powershell.exe -File tests/process-hygiene.tests.ps1'}
    )
    $provider={param() $mockProcs}
    $staleRes=Get-AgentOpsStaleProcesses -ProjectPath $tgRepo -MaxAgeMinutes 30 -ProcessProvider $provider
    $staleIds=@($staleRes.Stale|ForEach-Object {$_.ProcessId}|Sort-Object)
    Assert ($staleRes.Status -eq 'STALE_FOUND' -and ($staleIds -join ',') -eq '1001,1004') "Get-AgentOpsStaleProcesses selects only 1001,1004 (got: $($staleIds -join ','))"

    # 7. Stop-AgentOpsStaleProcesses: DryRun does not kill; -Apply kills only stale IDs.
    $killedList=New-Object Collections.Generic.List[int]
    $killer={param([int]$id) $killedList.Add($id)}
    $dryRes=Stop-AgentOpsStaleProcesses -ProjectPath $tgRepo -MaxAgeMinutes 30 -ProcessProvider $provider -Killer $killer
    Assert ($dryRes.Status -eq 'DRY_RUN' -and $killedList.Count -eq 0) 'Stop-AgentOpsStaleProcesses dry-run does not kill'
    $applyRes=Stop-AgentOpsStaleProcesses -ProjectPath $tgRepo -MaxAgeMinutes 30 -Apply -ProcessProvider $provider -Killer $killer
    $killedSorted=@($killedList|Sort-Object)
    Assert ($applyRes.Status -eq 'CLEANED' -and ($killedSorted -join ',') -eq '1001,1004') "Stop-AgentOpsStaleProcesses -Apply kills 1001,1004 (got: $($killedSorted -join ','))"

    # 8. cleanup-processes.ps1 CLI runs cleanly in dry-run mode.
    $cliOut=& $engine -NoProfile -ExecutionPolicy Bypass -File (Join-Path $source 'scripts/cleanup-processes.ps1') -ProjectPath $tgRepo | Out-String
    $cliJson=$cliOut|ConvertFrom-Json
    Assert ($LASTEXITCODE -eq 0 -and $cliJson.Code -eq 0) 'cleanup-processes.ps1 returns valid JSON'

    # 9. GIT_SSL_CAINFO triggers -c http.sslBackend=openssl in NativeProcess and UpdateState.
    Import-Module (Join-Path $source 'scripts/NativeProcess.psm1') -Force
    Import-Module (Join-Path $source 'scripts/UpdateState.psm1') -Force -DisableNameChecking
    $fakePem=Join-Path $root 'proxy.pem'
    [IO.File]::WriteAllText($fakePem,'dummy')
    $prevCa=$env:GIT_SSL_CAINFO
    try{
        $env:GIT_SSL_CAINFO=$fakePem
        $seenArgs=$null
        $null=Up-Git @('ls-remote','https://example.com/r.git') 5 {param($a,$s) $script:seenArgs=$a; @{ExitCode=0;Output='';Error=''}}
        Assert ($seenArgs -contains 'http.sslBackend=openssl') "Up-Git adds http.sslBackend=openssl when GIT_SSL_CAINFO exists (got: $($seenArgs -join ' '))"
        $npArgs=Get-GitSslBackendArguments
        Assert ($npArgs -contains 'http.sslBackend=openssl') 'Get-GitSslBackendArguments returns openssl flag when GIT_SSL_CAINFO exists'
        $env:GIT_SSL_CAINFO=''
        $npEmpty=Get-GitSslBackendArguments
        Assert ($npEmpty.Count -eq 0) 'Get-GitSslBackendArguments returns empty when GIT_SSL_CAINFO is unset'
    }finally{
        $env:GIT_SSL_CAINFO=$prevCa
    }

    # 10. IncludeProjectProcesses detects orphaned/expired project processes (ssh, node, python, etc.) without touching unrelated user processes.
    $projPath=Join-Path $root 'portal-turistico'
    $otherPath=Join-Path $root 'otro-proyecto'
    [IO.Directory]::CreateDirectory((Join-Path $projPath '.context'))|Out-Null
    $mockProjProcs=@(
        [pscustomobject]@{ProcessId=2001;ParentProcessId=999999;Name='ssh.exe';CreationDate=$nowUtc.AddMinutes(-3).ToLocalTime();CommandLine="ssh.exe -i key.pem user@host cd $projPath"}
        [pscustomobject]@{ProcessId=2002;ParentProcessId=$PID;Name='node.exe';CreationDate=$nowUtc.AddMinutes(-45).ToLocalTime();CommandLine="node.exe $projPath\scripts\deploy.js"}
        [pscustomobject]@{ProcessId=2003;ParentProcessId=$PID;Name='node.exe';CreationDate=$nowUtc.AddMinutes(-2).ToLocalTime();CommandLine="node.exe $projPath\scripts\build.js"}
        [pscustomobject]@{ProcessId=2004;ParentProcessId=999999;Name='node.exe';CreationDate=$nowUtc.AddHours(-2).ToLocalTime();CommandLine="node.exe $otherPath\server.js"}
        [pscustomobject]@{ProcessId=2005;ParentProcessId=999999;Name='chrome.exe';CreationDate=$nowUtc.AddHours(-4).ToLocalTime();CommandLine='chrome.exe --profile-directory=Default'}
    )
    $projProvider={param() $mockProjProcs}
    $projStale=Get-AgentOpsStaleProcesses -ProjectPath $projPath -MaxAgeMinutes 30 -IncludeProjectProcesses -ProcessProvider $projProvider
    $projIds=@($projStale.Stale|ForEach-Object {$_.ProcessId}|Sort-Object)
    Assert ($projStale.Status -eq 'STALE_FOUND' -and ($projIds -join ',') -eq '2001,2002') "IncludeProjectProcesses selects only 2001,2002 (got: $($projIds -join ','))"

    # 11. Active-processes registry: dead/expired entries in .context/active-processes.json are flagged and pruned on -Apply.
    $regFile=Join-Path $projPath '.context/active-processes.json'
    [IO.File]::WriteAllText($regFile,(@(
        [pscustomobject]@{Pid=999998;Name='ssh.exe';Purpose='deploy';Temporary=$true;StartedUtc=$nowUtc.AddMinutes(-5).ToString('o')}
        [pscustomobject]@{Pid=2003;Name='node.exe';Purpose='build';Temporary=$true;StartedUtc=$nowUtc.AddMinutes(-2).ToString('o')}
    )|ConvertTo-Json))
    $regScan=Get-AgentOpsStaleProcesses -ProjectPath $projPath -MaxAgeMinutes 30 -IncludeProjectProcesses -ProcessProvider $projProvider
    Assert ($regScan.StaleMarks -contains $regFile) 'Dead entry in active-processes.json is flagged in StaleMarks'
    $regKilled=New-Object Collections.Generic.List[int]
    $regClean=Stop-AgentOpsStaleProcesses -ProjectPath $projPath -MaxAgeMinutes 30 -IncludeProjectProcesses -Apply -ProcessProvider $projProvider -Killer {param([int]$id) $regKilled.Add($id)}
    $regAfter=@(Get-Content -LiteralPath $regFile -Raw|ConvertFrom-Json)
    Assert ($regClean.Status -eq 'CLEANED' -and $regAfter.Count -eq 1 -and [int]$regAfter[0].Pid -eq 2003) 'Stop-AgentOpsStaleProcesses prunes dead entry and preserves live entry in active-processes.json'
}finally{
    if(-not $failures.Count){Remove-TestFixtures $root}
}

Write-Host "Passed: $passed, Failed: $($failures.Count)"
if($failures.Count){exit 1}
exit 0
