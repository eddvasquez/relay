# Repository hygiene: traps that broke releases or agent work on Windows PowerShell 5.1.
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$source=Split-Path -Parent $PSScriptRoot
$failures=New-Object Collections.Generic.List[string];$passed=0
$tracked=@(& git -C $source -c core.quotepath=false ls-files)

# 1. Windows PowerShell 5.1 reads BOM-less scripts as ANSI: non-ASCII code must carry a UTF-8 BOM.
foreach($f in @($tracked|Where-Object {$_ -match '\.(ps1|psm1)$'})){
    $bytes=[IO.File]::ReadAllBytes((Join-Path $source $f))
    $bom=$bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
    if(-not $bom -and @($bytes|Where-Object {$_ -gt 127}).Count){$failures.Add("$f has non-ASCII characters without a UTF-8 BOM")}
}
if(-not $failures.Count){$passed++;Write-Host 'PASS every PowerShell file is ASCII or UTF-8 with BOM'}

# 2. Agent instructions must not tell agents to compose commits by hand (quotes break on 5.1; no fail-fast).
$before=$failures.Count
$instructions=@($tracked|Where-Object {($_ -match '^(skills|templates)/.*\.md$') -or $_ -eq 'README.md'})
foreach($f in $instructions){
    $n=0
    foreach($line in [IO.File]::ReadAllLines((Join-Path $source $f),[Text.Encoding]::UTF8)){
        $n++
        # Lines that forbid the pattern are fine ("Prohibido `git add .`", "No ejecutar `git add -A`").
        if($line -match '(?i)prohib|no ejecutar|nunca|never|do not|don''t'){continue}
        if($line -match 'git\s+commit\s+-m\b'){$failures.Add("${f}:$n instructs 'git commit -m'; use scripts/commit.ps1")}
        if($line -match 'git\s+add\s+(\.|-A|--all)(\s|`|$)'){$failures.Add("${f}:$n instructs 'git add .'/'-A'; stage explicit paths through scripts/commit.ps1")}
        if($line -match 'git\s+tag\s+-a\b'){$failures.Add("${f}:$n instructs 'git tag -a'; use scripts/commit.ps1 -Tag")}
    }
}
if($failures.Count -eq $before){$passed++;Write-Host 'PASS agent instructions delegate commits and tags to scripts/commit.ps1'}

# 3. Suites clean up after themselves: 711 leftover aoc-* folders (1,2 GB) once filled the disk mid-run.
$before=$failures.Count
foreach($suite in @(Get-ChildItem (Join-Path $source 'tests') -Filter '*.tests.ps1')){
    $text=[IO.File]::ReadAllText($suite.FullName)
    if($text -notmatch "GetTempPath\(\)\)\s*\(\s*'aoc-"){continue}
    if($text -notmatch "\.\s*\(Join-Path\s+\`$PSScriptRoot\s+'TestFixtures\.ps1'\)"){$failures.Add("tests/$($suite.Name) creates an aoc-* folder in %TEMP% but does not load tests/TestFixtures.ps1")}
    if($text -notmatch 'Remove-TestFixtures\s'){$failures.Add("tests/$($suite.Name) never calls Remove-TestFixtures, so its aoc-* folder stays in %TEMP%")}
    # Text is not enough: inside a function the helper vanishes when the function returns, and a folder
    # created per call has no single root to remove. Both must sit at the top level of the suite.
    $ast=[Management.Automation.Language.Parser]::ParseInput($text,[ref]$null,[ref]$null)
    $inFunction={param($node) for($p=$node.Parent;$p;$p=$p.Parent){if($p -is [Management.Automation.Language.FunctionDefinitionAst]){return $true}};return $false}
    $loads=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst] -and $n.InvocationOperator -eq 'Dot' -and $n.Extent.Text -match 'TestFixtures\.ps1'},$true))
    if(@($loads|Where-Object {& $inFunction $_}).Count -or -not @($loads|Where-Object {-not (& $inFunction $_)}).Count){$failures.Add("tests/$($suite.Name) must load TestFixtures.ps1 at the top level, not inside a function")}
    $command={param($node) for($p=$node.Parent;$p;$p=$p.Parent){if($p -is [Management.Automation.Language.CommandAst]){return $p}};return $null}
    $roots=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.InvokeMemberExpressionAst] -and $n.Member.Extent.Text -eq 'GetTempPath'},$true)|Where-Object {$c=& $command $_;$c -and $c.Extent.Text -match "'aoc-"})
    if(@($roots|Where-Object {& $inFunction $_}).Count){$failures.Add("tests/$($suite.Name) creates its aoc-* folder inside a function; create one root at the top level and put each case in a subfolder")}
}
if($failures.Count -eq $before){$passed++;Write-Host 'PASS every suite that creates fixtures in %TEMP% removes them'}

# 4. The cleanup helper only ever deletes aoc-* folders directly under %TEMP%.
$before=$failures.Count
try{
    . (Join-Path $PSScriptRoot 'TestFixtures.ps1')
    $temp=[IO.Path]::GetTempPath()
    $mine=Join-Path $temp ('aoc-hygiene-'+[guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory((Join-Path $mine 'repo/.git'))|Out-Null
    $readOnly=Join-Path $mine 'repo/.git/pack.idx';[IO.File]::WriteAllText($readOnly,'x');(Get-Item $readOnly).IsReadOnly=$true
    $other=Join-Path $temp ('no-borrar-'+[guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($other)|Out-Null
    $outside=Join-Path $source ('aoc-'+[guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($outside)|Out-Null
    try{
        Remove-TestFixtures $mine;Remove-TestFixtures $other;Remove-TestFixtures $outside;Remove-TestFixtures ''
        if(Test-Path -LiteralPath $mine){$failures.Add('Remove-TestFixtures left an aoc-* folder (with read-only files) in %TEMP%')}
        if(-not (Test-Path -LiteralPath $other)){$failures.Add('Remove-TestFixtures deleted a %TEMP% folder without the aoc- prefix')}
        if(-not (Test-Path -LiteralPath $outside)){$failures.Add('Remove-TestFixtures deleted an aoc-* folder outside %TEMP%')}
    }finally{
        foreach($d in @($other,$outside)){if(Test-Path -LiteralPath $d){Remove-Item -LiteralPath $d -Recurse -Force}}
    }
}catch{$failures.Add("TestFixtures.ps1: $($_.Exception.Message)")}
if($failures.Count -eq $before){$passed++;Write-Host 'PASS the cleanup helper only deletes aoc-* folders directly under %TEMP%'}

# 5. Leftovers of failed runs do not stay forever: aoc-* folders older than 48 h are swept at the start of any suite.
$before=$failures.Count
try{
    . (Join-Path $PSScriptRoot 'TestFixtures.ps1')
    $temp=[IO.Path]::GetTempPath()
    $old=Join-Path $temp ('aoc-hygiene-old-'+[guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($old)|Out-Null
    $recent=Join-Path $temp ('aoc-hygiene-new-'+[guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($recent)|Out-Null
    $foreign=Join-Path $temp ('ajena-'+[guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($foreign)|Out-Null
    foreach($d in @($old,$foreign)){$i=Get-Item $d;$i.CreationTime=(Get-Date).AddDays(-3);$i.LastWriteTime=(Get-Date).AddDays(-3)}
    try{
        Clear-StaleTestFixtures
        if(Test-Path -LiteralPath $old){$failures.Add('Clear-StaleTestFixtures kept an aoc-* folder older than 48 h')}
        if(-not (Test-Path -LiteralPath $recent)){$failures.Add('Clear-StaleTestFixtures deleted a recent aoc-* folder (it may belong to a run in progress)')}
        if(-not (Test-Path -LiteralPath $foreign)){$failures.Add('Clear-StaleTestFixtures deleted an old %TEMP% folder without the aoc- prefix')}
    }finally{foreach($d in @($recent,$foreign,$old)){if(Test-Path -LiteralPath $d){Remove-Item -LiteralPath $d -Recurse -Force}}}
    $loader=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'TestFixtures.ps1'))
    if($loader -notmatch '(?m)^Clear-StaleTestFixtures\s*$'){$failures.Add('TestFixtures.ps1 must run Clear-StaleTestFixtures when loaded, so every suite sweeps old leftovers')}
}catch{$failures.Add("Clear-StaleTestFixtures: $($_.Exception.Message)")}
if($failures.Count -eq $before){$passed++;Write-Host 'PASS leftovers older than 48 h are swept automatically; recent and foreign folders are kept'}

# 6. Promoting to stable races GitHub: right after the tests finish, branch protection can still report
#    "Required status check ... is in progress" for a few seconds (3.9.1 and 3.11.0 failed that way).
#    The push must retry on exactly that rejection, a bounded number of times, and fail on anything else.
$before=$failures.Count
$workflow=[IO.File]::ReadAllText((Join-Path $source '.github/workflows/windows-tests.yml'))
$promote=[regex]::Match($workflow,'(?s)- name: Promote only this tested SHA.*$').Value
if($promote -notmatch 'for attempt in [0-9 ]+; do'){$failures.Add('promote: the push to stable must be retried a bounded number of times')}
if($promote -notmatch "grep -q 'is in progress'"){$failures.Add('promote: only the "is in progress" rejection may be retried')}
if($promote -notmatch 'sleep [1-9][0-9]*'){$failures.Add('promote: retries must wait between attempts')}
if($promote -match '(?m)^\s*git push origin "\$GITHUB_SHA:refs/heads/stable"\s*$'){$failures.Add('promote: a single unretried push to stable is still present')}
if($failures.Count -eq $before){$passed++;Write-Host 'PASS promotion to stable retries only while GitHub still reports the tests in progress'}

# 7. CI runs in parallel jobs: no suite may be forgotten, every exit code must count (a step that ran two suites
#    reported only the last one, so a red rules-check passed), a split suite must run all its parts, and the
#    checks stable requires ("test (powershell)", "test (pwsh)") must fail when a part fails or is skipped.
$before=$failures.Count
foreach($suite in @($tracked|Where-Object {$_ -match '^tests/[^/]+\.tests\.ps1$'}|ForEach-Object {[IO.Path]::GetFileName($_) -replace '\.tests\.ps1$',''})){
    if($workflow -notmatch "['""/ ]$([regex]::Escape($suite))(\.tests\.ps1)?(?![\w-])"){$failures.Add("ci: suite $suite is not run by the workflow")}
}
$pending=$null
foreach($line in ($workflow -split "`r?`n")){
    if($line -match '^\s*(- name:|run:)'){$pending=$null}
    if($line -match '-File \./(tests|scripts)/[^ ]+'){
        if($pending){$failures.Add("ci: the exit code of $pending is overwritten by the next command")}
        $pending=$Matches[0]
    }
    if($line -match 'LASTEXITCODE'){$pending=$null}
}
$shards=@([regex]::Matches($workflow,'-Shard ([0-9]+)/([0-9]+)')|ForEach-Object {$_.Value})
if($shards.Count){
    $n=[int](@($shards)[0] -replace '.*/','')
    foreach($k in 1..$n){if($shards -notcontains "-Shard $k/$n"){$failures.Add("ci: part $k/$n of the split suite is never run")}}
}
$gate=[regex]::Match($workflow,'(?s)\n  [a-z-]+:\r?\n    name: test \(\$\{\{ matrix\.shell \}\}\)\r?\n.*?(?=\n  [a-z-]+:\r?\n|\z)').Value
if(-not $gate){$failures.Add('ci: no job keeps the required check names "test (powershell)" and "test (pwsh)"')}
elseif($gate -match '(?m)^    needs:' -and ($gate -notmatch 'if: always\(\)' -or $gate -notmatch "needs\.[a-z-]+\.result")){$failures.Add('ci: the required checks must run always and fail unless every part succeeded (a skipped job counts as passed)')}
if($failures.Count -eq $before){$passed++;Write-Host 'PASS CI runs every suite and part, counts every exit code and keeps the required checks honest'}

# 8. Public repository privacy: no private client/project names, personal emails or real user paths in tracked files.
$before=$failures.Count
$privacyPattern='Kav[a]n|Villas de Tosk[a]na|Arv[e]nda|ecov[a]cs|@gma[i]l\.com|C:\\Users\\P[C]'
foreach($f in @($tracked|Where-Object {$_ -notmatch '\.(png|jpg|exe|dll|zip)$'})){
    $p=Join-Path $source $f
    if(-not [IO.File]::Exists($p)){continue}
    $text=[IO.File]::ReadAllText($p,[Text.Encoding]::UTF8)
    if($text -match $privacyPattern){$failures.Add("privacy: $f contains a private project name, personal email or local user path ($($Matches[0]))")}
}
if($failures.Count -eq $before){$passed++;Write-Host 'PASS tracked files contain no private project names, personal emails or local user paths'}

# 9. Core framework skills catalogue: valid YAML, within 1024-char official cap and no duplicate names.
$before=$failures.Count
try{
    Import-Module (Join-Path $source 'scripts/LearningProposals.psm1') -Force
    $cat=Test-SkillCatalog -FrameworkPath $source -Strict
    foreach($err in @($cat.Errors)){$failures.Add("catalog: $($err.Message)")}
}catch{$failures.Add("catalog: $($_.Exception.Message)")}
if($failures.Count -eq $before){$passed++;Write-Host 'PASS core skills catalogue passes strict structural checks'}

# 10. Passing a suite sweeps older leftovers of the same suite (>10 min); snapshot/run/lock leftovers are swept faster; TurnGate isolates temp files under aoc-run-*.
$before=$failures.Count
try{
    . (Join-Path $PSScriptRoot 'TestFixtures.ps1')
    $temp=[IO.Path]::GetTempPath()
    $cur=Join-Path $temp ('aoc-hygienetmp-'+[guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($cur)|Out-Null
    $oldSame=Join-Path $temp ('aoc-hygienetmp-'+[guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($oldSame)|Out-Null
    $parSame=Join-Path $temp ('aoc-hygienetmp-'+[guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($parSame)|Out-Null
    $snapOld=Join-Path $temp ('aoc-snapshot-'+[guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($snapOld)|Out-Null
    $runOld=Join-Path $temp ('aoc-run-'+[guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($runOld)|Out-Null
    $lockOld=Join-Path $temp ('aoc-lock-'+[guid]::NewGuid().ToString('N')+'.ready');[IO.File]::WriteAllText($lockOld,'held')
    $foreign2=Join-Path $temp ('ajena2-'+[guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($foreign2)|Out-Null
    foreach($x in @($oldSame,$snapOld,$runOld,$lockOld,$foreign2)){
        $it=Get-Item $x;$it.CreationTime=(Get-Date).AddHours(-3);$it.LastWriteTime=(Get-Date).AddHours(-3)
    }
    try{
        Remove-TestFixtures $cur
        if(Test-Path -LiteralPath $cur){$failures.Add('Remove-TestFixtures kept current folder')}
        if(Test-Path -LiteralPath $oldSame){$failures.Add('Remove-TestFixtures kept older folder of the same suite prefix (>10 min)')}
        if(-not (Test-Path -LiteralPath $parSame)){$failures.Add('Remove-TestFixtures deleted recent parallel folder (<10 min) of the same prefix')}
        Clear-StaleTestFixtures
        if(Test-Path -LiteralPath $snapOld){$failures.Add('Clear-StaleTestFixtures kept aoc-snapshot-* older than 2 h')}
        if(Test-Path -LiteralPath $runOld){$failures.Add('Clear-StaleTestFixtures kept aoc-run-* older than 2 h')}
        if(Test-Path -LiteralPath $lockOld){$failures.Add('Clear-StaleTestFixtures kept aoc-lock-*.ready older than 1 h')}
        if(-not (Test-Path -LiteralPath $foreign2)){$failures.Add('Clear-StaleTestFixtures deleted a foreign folder')}
        $tg=[IO.File]::ReadAllText((Join-Path $source 'scripts/TurnGate.psm1'))
        if($tg -notmatch 'aoc-run-'){$failures.Add('TurnGate.psm1 must isolate temp stdout/stderr files under aoc-run-*')}
    }finally{
        foreach($x in @($cur,$oldSame,$parSame,$snapOld,$runOld,$lockOld,$foreign2)){
            if(Test-Path -LiteralPath $x){Remove-Item -LiteralPath $x -Recurse -Force -ErrorAction SilentlyContinue}
        }
    }
}catch{$failures.Add("Temp cleanup: $($_.Exception.Message)")}
if($failures.Count -eq $before){$passed++;Write-Host 'PASS same-suite sweep, fast snapshot/run/lock cleanup and TurnGate aoc-run-* isolation'}

# 11. Modularity: every PowerShell module stays under 550 lines and public exports of refactored modules stay intact.
$before=$failures.Count
foreach($m in @('UpdateState.psm1','SkillCatalog.psm1')){
    if(-not [IO.File]::Exists((Join-Path $source "scripts/$m"))){$failures.Add("modularity: missing extracted module scripts/$m")}
}
foreach($f in @(Get-ChildItem (Join-Path $source 'scripts') -Filter '*.psm1')){
    $lines=@(Get-Content -LiteralPath $f.FullName).Count
    if($lines -ge 550){$failures.Add("modularity: scripts/$($f.Name) has $lines lines (must be < 550)")}
}
if($failures.Count -eq $before){$passed++;Write-Host 'PASS PowerShell modules stay modular (<550 lines) with UpdateState and SkillCatalog extracted'}

# 12. Process wait safety: scripts in scripts/ must not use unbounded WaitForExit() without a timeout guard.
$before=$failures.Count
foreach($f in @($tracked|Where-Object {$_ -match '^scripts/.*\.(ps1|psm1)$'})){
    $text=[IO.File]::ReadAllText((Join-Path $source $f))
    if($text -match '\.WaitForExit\(\s*\)' -and $text -notmatch '\.WaitForExit\([^)\s]+'){
        $failures.Add("$f calls unbounded .WaitForExit() without a timeout guard")
    }
}
if($failures.Count -eq $before){$passed++;Write-Host 'PASS scripts/ has no unbounded WaitForExit() without a timeout guard'}

# 13. The public catalogue agrees with tracked definitions, Git exceptions and the published changelogs.
$before=$failures.Count
$contract=[IO.File]::ReadAllText((Join-Path $source 'release-contract.json'))|ConvertFrom-Json
$expected=@('dev-systematic-debugging','dev-tdd','relay-git-worktrees','relay-project-init','relay-project-migrate','relay-session-handoff')
if(@(Compare-Object $expected @($contract.CoreSkills) -CaseSensitive).Count){$failures.Add('public catalogue does not declare the six current skill names')}
foreach($name in $expected){
    $relative="skills/$name/SKILL.md"
    $file=Join-Path $source $relative
    if(-not [IO.File]::Exists($file) -or $tracked -cnotcontains $relative){$failures.Add("missing tracked skill definition: $name");continue}
    if([IO.File]::ReadAllText($file) -cnotmatch ('(?m)^name: '+[regex]::Escape($name)+'\s*$')){$failures.Add("skill definition has the wrong declared name: $name")}
    $null=& git -C $source check-ignore --quiet --no-index -- $relative
    if($LASTEXITCODE -ne 1){$failures.Add("Git does not allow the public skill path: $name")}
    if(-not [IO.File]::Exists((Join-Path $source "docs/changelogs/$name.md"))){$failures.Add("missing public skill changelog: $name")}
}
if($failures.Count -eq $before){$passed++;Write-Host 'PASS public catalogue agrees with tracked definitions, Git exceptions and changelogs'}
if($failures.Count){$failures|ForEach-Object {Write-Host "FAIL $_"};Write-Host "Repository hygiene: $passed passed, $($failures.Count) failures.";exit 1}
Write-Host "Repository hygiene: $passed passed."
