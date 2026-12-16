Set-StrictMode -Version 2
# Safe Relay process hygiene: detects and cleans up orphaned or expired Relay background processes
# (test runners, update workers, CI waiters) without ever touching active watchers or user processes.
Import-Module (Join-Path $PSScriptRoot 'NativeProcess.psm1') -Force

$script:relayProcessRe='(?i)(run-tests\.ps1|\.tests\.ps1|update-worker\.ps1|wait-ci\.ps1|publish-local\.ps1|aoc-(run|snapshot|localrelease)-)'
$script:excludedProcessRe='(?i)(watch-entry\.ps1|watch-skills\.ps1|cleanup-processes\.ps1)'

function Phg-DefaultProcessProvider {
    param([switch]$IncludeProjectProcesses)
    if($env:OS -eq 'Windows_NT' -or $PSVersionTable.PSEdition -eq 'Desktop'){
        $filter=if($IncludeProjectProcesses){
            "Name='powershell.exe' OR Name='pwsh.exe' OR Name='ssh.exe' OR Name='scp.exe' OR Name='git.exe' OR Name='curl.exe' OR Name='node.exe' OR Name='cmd.exe' OR Name='python.exe' OR Name='php.exe' OR Name='chrome.exe'"
        }else{
            "Name='powershell.exe' OR Name='pwsh.exe'"
        }
        return @(Get-CimInstance Win32_Process -Filter $filter -ErrorAction SilentlyContinue |
            Select-Object ProcessId,ParentProcessId,Name,CreationDate,CommandLine)
    }
    return @()
}

function Phg-ParseUtc([string]$val){
    if(-not $val){return $null}
    try{return [datetime]::Parse($val,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()}catch{return $null}
}

function Phg-AncestorIds([int]$startPid,$byId){
    $set=@{};$cur=$startPid;$guard=0
    while($cur -gt 0 -and -not $set.ContainsKey($cur) -and $guard -lt 64){
        $set[$cur]=$true;$guard++
        if($byId.ContainsKey($cur)){$cur=[int]$byId[$cur].ParentProcessId}else{break}
    }
    return $set
}

function Get-AgentOpsStaleProcesses {
    [CmdletBinding()]
    param([string]$ProjectPath='',[int]$MaxAgeMinutes=30,[switch]$IncludeProjectProcesses,[scriptblock]$ProcessProvider)
    $res=[ordered]@{Code=0;Status='CLEAN';Stale=@();StaleMarks=@();Issues=@()}
    try{
        $procs=if($ProcessProvider){@(& $ProcessProvider)}else{@(Phg-DefaultProcessProvider -IncludeProjectProcesses:$IncludeProjectProcesses)}
        $byId=@{};foreach($p in $procs){if($p -and $p.ProcessId){$byId[[int]$p.ProcessId]=$p}}
        $liveAll=@{}
        if(-not $ProcessProvider){
            foreach($gp in @(Get-Process -ErrorAction SilentlyContinue)){$liveAll[$gp.Id]=$true}
        }else{
            foreach($k in $byId.Keys){$liveAll[$k]=$true}
        }
        $liveAll[$PID]=$true
        $ancestors=Phg-AncestorIds $PID $byId
        $now=[datetime]::UtcNow
        $projNorm=if($ProjectPath){$ProjectPath.TrimEnd('\','/')}else{''}
        $projSlash=if($projNorm){$projNorm.Replace('\','/')}else{''}
        $projRe=if($projNorm){'(?i)('+([regex]::Escape($projNorm))+'|'+([regex]::Escape($projSlash))+')'}else{''}
        $stale=@()
        foreach($p in $procs){
            if(-not $p -or -not $p.ProcessId){continue}
            $procId=[int]$p.ProcessId
            if($ancestors.ContainsKey($procId)){continue}
            $cmd=[string]$p.CommandLine
            if(-not $cmd -or $cmd -match $script:excludedProcessRe){continue}
            $isRelay=($cmd -match $script:relayProcessRe)
            $isProj=($IncludeProjectProcesses -and $projRe -and ($cmd -match $projRe))
            if(-not $isRelay -and -not $isProj){continue}
            $parentId=[int]$p.ParentProcessId
            $parentAlive=($parentId -gt 0 -and $liveAll.ContainsKey($parentId))
            $ageMin=0.0
            if($p.CreationDate){
                try{
                    $created=if($p.CreationDate -is [datetime]){$p.CreationDate.ToUniversalTime()}else{[datetime]::Parse([string]$p.CreationDate).ToUniversalTime()}
                    $ageMin=[math]::Round(($now-$created).TotalMinutes,1)
                }catch{}
            }
            $reason=''
            if(-not $parentAlive){$reason='orphan-parent-dead'}
            elseif($MaxAgeMinutes -gt 0 -and $ageMin -ge $MaxAgeMinutes){$reason="expired-age-${ageMin}m"}
            if($reason){
                $stale+=[pscustomobject]@{ProcessId=$procId;ParentProcessId=$parentId;Name=[string]$p.Name;AgeMinutes=$ageMin;Reason=$reason;CommandLine=$cmd}
            }
        }
        $res.Stale=@($stale)
        if($ProjectPath){
            $marks=@()
            if([IO.Directory]::Exists((Join-Path $ProjectPath '.context/test-runs'))){
                foreach($f in @(Get-ChildItem -LiteralPath (Join-Path $ProjectPath '.context/test-runs') -Filter '*.json' -ErrorAction SilentlyContinue)){
                    $m=$null;try{$m=[IO.File]::ReadAllText($f.FullName)|ConvertFrom-Json}catch{}
                    $dead=(-not $m) -or (-not $liveAll.ContainsKey([int]$m.Pid))
                    $old=$false
                    if($m -and $m.PSObject.Properties['StartedUtc'] -and $m.StartedUtc){
                        $st=Phg-ParseUtc ([string]$m.StartedUtc)
                        if($st -and ($now-$st).TotalMinutes -gt [math]::Max($MaxAgeMinutes,45)){$old=$true}
                    }
                    if($dead -or $old){$marks+=$f.FullName}
                }
            }
            $regPath=Join-Path $ProjectPath '.context/active-processes.json'
            if([IO.File]::Exists($regPath)){
                $entries=$null;try{$rawReg=[IO.File]::ReadAllText($regPath)|ConvertFrom-Json;$entries=@($rawReg|ForEach-Object {$_})}catch{}
                $hasStale=$false
                if($null -eq $entries){$hasStale=$true}
                else{
                    foreach($e in $entries){
                        if(-not $e -or -not $e.PSObject.Properties['Pid'] -or -not $liveAll.ContainsKey([int]$e.Pid)){$hasStale=$true;break}
                        if($e.PSObject.Properties['StartedUtc'] -and $e.StartedUtc){
                            $st=Phg-ParseUtc ([string]$e.StartedUtc)
                            if($st -and ($now-$st).TotalMinutes -gt [math]::Max($MaxAgeMinutes,45)){$hasStale=$true;break}
                        }
                    }
                }
                if($hasStale){$marks+=$regPath}
            }
            $res.StaleMarks=@($marks)
        }
        if($res.Stale.Count -or $res.StaleMarks.Count){$res.Status='STALE_FOUND'}
    }catch{$res.Code=1;$res.Status='FAILED';$res.Issues=@($_.Exception.Message)}
    return [pscustomobject]$res
}

function Stop-AgentOpsStaleProcesses {
    [CmdletBinding(SupportsShouldProcess=$true)]
    param([string]$ProjectPath='',[int]$MaxAgeMinutes=30,[switch]$IncludeProjectProcesses,[switch]$Apply,[scriptblock]$ProcessProvider,[scriptblock]$Killer)
    $scan=Get-AgentOpsStaleProcesses -ProjectPath $ProjectPath -MaxAgeMinutes $MaxAgeMinutes -IncludeProjectProcesses:$IncludeProjectProcesses -ProcessProvider $ProcessProvider
    $res=[ordered]@{Code=$scan.Code;Status=$scan.Status;Found=@($scan.Stale);Killed=@();RemovedMarks=@();Issues=@($scan.Issues)}
    if($scan.Code -ne 0){return [pscustomobject]$res}
    if(-not $scan.Stale.Count -and -not $scan.StaleMarks.Count){$res.Status='CLEAN';return [pscustomobject]$res}
    if(-not $Apply){$res.Status='DRY_RUN';return [pscustomobject]$res}
    $killed=@();$removed=@()
    foreach($s in $scan.Stale){
        if($PSCmdlet.ShouldProcess("PID $($s.ProcessId)",'Stop stale Relay process tree')){
            try{
                if($Killer){& $Killer ([int]$s.ProcessId)}
                else{Stop-NativeProcessTree -ProcessId ([int]$s.ProcessId)}
                $killed+=[int]$s.ProcessId
            }catch{$res.Issues+=@("PID $($s.ProcessId): $($_.Exception.Message)")}
        }
    }
    $procs=if($ProcessProvider){@(& $ProcessProvider)}else{@(Phg-DefaultProcessProvider -IncludeProjectProcesses:$IncludeProjectProcesses)}
    $liveAll=@{}
    if(-not $ProcessProvider){foreach($gp in @(Get-Process -ErrorAction SilentlyContinue)){$liveAll[$gp.Id]=$true}}
    else{foreach($p in $procs){if($p -and $p.ProcessId){$liveAll[[int]$p.ProcessId]=$true}}}
    $now=[datetime]::UtcNow
    foreach($m in $scan.StaleMarks){
        if($PSCmdlet.ShouldProcess($m,'Remove stale test-run mark')){
            try{
                if([IO.File]::Exists($m)){
                    if((Split-Path -Leaf $m) -eq 'active-processes.json'){
                        $keep=@()
                        try{
                            $rawKeep=[IO.File]::ReadAllText($m)|ConvertFrom-Json
                            foreach($e in @($rawKeep|ForEach-Object {$_})){
                                if(-not $e -or -not $e.PSObject.Properties['Pid']){continue}
                                $ep=[int]$e.Pid
                                if(($killed -contains $ep) -or (-not $liveAll.ContainsKey($ep))){continue}
                                if($e.PSObject.Properties['StartedUtc'] -and $e.StartedUtc){
                                    $st=Phg-ParseUtc ([string]$e.StartedUtc)
                                    if($st -and ($now-$st).TotalMinutes -gt [math]::Max($MaxAgeMinutes,45)){continue}
                                }
                                $keep+=$e
                            }
                        }catch{}
                        if($keep.Count -gt 0){[IO.File]::WriteAllText($m,(ConvertTo-Json -InputObject @($keep) -Depth 5),(New-Object Text.UTF8Encoding($false)))}
                        else{[IO.File]::Delete($m)}
                        $removed+=$m
                    }else{
                        [IO.File]::Delete($m);$removed+=$m
                    }
                }
            }catch{$res.Issues+=@("${m}: $($_.Exception.Message)")}
        }
    }
    $res.Killed=@($killed);$res.RemovedMarks=@($removed)
    $res.Status=if($res.Issues.Count){'PARTIAL'}else{'CLEANED'}
    return [pscustomobject]$res
}
Export-ModuleMember -Function Get-AgentOpsStaleProcesses,Stop-AgentOpsStaleProcesses
