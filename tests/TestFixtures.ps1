# Shared by the test suites (dot-sourced). Deletes a suite's fixtures folder once the suite has passed.
# Safety: only an aoc-* folder directly under %TEMP% is ever removed; anything else is left untouched.
function Tf-RemoveDir([string]$full){
    if(-not $full -or -not [IO.Directory]::Exists($full)){return}
    # Git marks pack files read-only; clear that so the folder can go.
    Get-ChildItem -LiteralPath $full -Recurse -Force -File -ErrorAction SilentlyContinue|ForEach-Object {if($_.IsReadOnly){$_.IsReadOnly=$false}}
    Remove-Item -LiteralPath $full -Recurse -Force -ErrorAction SilentlyContinue
}
function Remove-TestFixtures([string]$Path,[switch]$NoSweep){
    if(-not $Path){return}
    $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    $full=[IO.Path]::GetFullPath($Path).TrimEnd('\')
    $leaf=Split-Path -Leaf $full
    if((Split-Path -Parent $full) -ne $temp -or $leaf -notlike 'aoc-*'){return}
    Tf-RemoveDir $full
    # Once a suite passes, older failed fixtures (>10 min) of that same suite prefix are no longer needed.
    if(-not $NoSweep -and $leaf -match '^(aoc-[^-]+)-'){
        $prefix=$Matches[1]+'-'
        $sweepLimit=(Get-Date).AddMinutes(-10)
        foreach($d in @(Get-ChildItem -LiteralPath $temp -Directory -Filter ($prefix+'*') -ErrorAction SilentlyContinue)){
            if($d.FullName -ne $full -and $d.CreationTime -lt $sweepLimit -and $d.LastWriteTime -lt $sweepLimit){Tf-RemoveDir $d.FullName}
        }
    }
}

# Leftovers kept by failed runs are useful only while the failure is being investigated: after 12 h they go.
# Ephemeral snapshot/run folders (>2 h) and lock ready files (>1 h) are swept faster; non-aoc-* items stay untouched.
function Clear-StaleTestFixtures([int]$OlderThanHours=12){
    $temp=[IO.Path]::GetTempPath()
    $limit=(Get-Date).AddHours(-$OlderThanHours)
    $fastLimit=(Get-Date).AddHours(-2)
    $lockLimit=(Get-Date).AddHours(-1)
    foreach($d in @(Get-ChildItem -LiteralPath $temp -Directory -Filter 'aoc-*' -ErrorAction SilentlyContinue)){
        $cut=if($d.Name -like 'aoc-snapshot-*' -or $d.Name -like 'aoc-run-*'){$fastLimit}else{$limit}
        if($d.CreationTime -lt $cut -and $d.LastWriteTime -lt $cut){Tf-RemoveDir $d.FullName}
    }
    foreach($f in @(Get-ChildItem -LiteralPath $temp -File -Filter 'aoc-lock-*.ready' -ErrorAction SilentlyContinue)){
        if($f.CreationTime -lt $lockLimit -and $f.LastWriteTime -lt $lockLimit){Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue}
    }
}
Clear-StaleTestFixtures
# Locks: every suite gets its own namespace, so it never waits on (or blocks) this computer's real installation.
# Real processes never set AGENT_OPS_LOCK_NAMESPACE, so their lock names stay exactly as before.
$env:AGENT_OPS_LOCK_NAMESPACE='tests-'+[guid]::NewGuid().ToString('N').Substring(0,12)

# Holds a lock with its real installation name from another process (in the same thread Windows would let the
# suite take it again), returning once it is held. Stop it with Stop-HeldRealLock.
function Start-HeldRealLock([string]$Name){
    $ready=Join-Path ([IO.Path]::GetTempPath()) ('aoc-lock-'+[guid]::NewGuid().ToString('N')+'.ready')
    $real='Local\AgentOps'+$Name+'-'+[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $job=Start-Job -ArgumentList $real,$ready -ScriptBlock {
        param($name,$ready)
        # If the real installation already holds it (the skills watcher syncs every few minutes), a real holder
        # exists already: that is the situation under test, so do not wait for it to finish.
        $m=New-Object Threading.Mutex($false,$name)
        $own=$false;try{$own=$m.WaitOne(0)}catch [Threading.AbandonedMutexException]{$own=$true}
        [IO.File]::WriteAllText($ready,$(if($own){'held'}else{'busy'}))
        if($own){Start-Sleep -Seconds 120;$m.ReleaseMutex()}
    }
    for($i=0;$i -lt 300 -and -not [IO.File]::Exists($ready);$i++){Start-Sleep -Milliseconds 100}
    if(-not [IO.File]::Exists($ready)){Stop-Job $job;Remove-Job $job -Force;throw "Could not hold the real $Name lock."}
    Remove-Item -LiteralPath $ready -Force
    return $job
}
function Stop-HeldRealLock($Job){if($Job){Stop-Job $Job -ErrorAction SilentlyContinue;Remove-Job $Job -Force -ErrorAction SilentlyContinue}}
# Shards: -Shard 'k/n' runs only the k-th of n parts of a suite (tests are dealt round-robin by declaration order),
# so a slow suite can run as n processes at once. No shard: every test runs.
function Test-InTestShard([int]$Index,[string]$Shard){
    if(-not $Shard){return $true}
    if($Shard -notmatch '^([1-9][0-9]*)/([1-9][0-9]*)$' -or [int]$Matches[1] -gt [int]$Matches[2]){throw "Invalid shard '$Shard': use k/n with 1 <= k <= n."}
    return ((($Index-1) % [int]$Matches[2]) -eq ([int]$Matches[1]-1))
}

# The upgrade and recovery fixtures deliberately start with the pre-rename public catalogue.
function Copy-TestLegacyReleaseContract([string]$Source,[string]$Destination){
    $contract=[IO.File]::ReadAllText((Join-Path $Source 'release-contract.json'))|ConvertFrom-Json
    $contract.CoreSkills=@($contract.CoreSkills|ForEach-Object {$_ -replace '^relay-','ops-'})
    [IO.File]::WriteAllText((Join-Path $Destination 'release-contract.json'),($contract|ConvertTo-Json))
}
