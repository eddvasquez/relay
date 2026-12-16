# Acceptance review: before work, the user's literal request, criteria and what must not change are
# fixed in a contract; before delivery a reviewer in a clean context (with the project's rules and sources, never
# empty) judges each item with a citation. Invariants with a pattern are checked by script. At most three rounds.
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$source=Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $source 'scripts/Acceptance.psm1') -Force
$script:base=Join-Path ([IO.Path]::GetTempPath()) ('aoc-acceptance-'+[guid]::NewGuid().ToString('N'))
. (Join-Path $PSScriptRoot 'TestFixtures.ps1')
[IO.Directory]::CreateDirectory($script:base)|Out-Null
$script:passed=0;$script:failed=0
$utf8=New-Object Text.UTF8Encoding($false)
function Assert($c,$m){if(-not $c){throw $m}}
function Test($n,[scriptblock]$b){try{& $b;$script:passed++;Write-Host "PASS $n"}catch{$script:failed++;Write-Host "FAIL $n : $_"}}
function Put($r,$k,$t){$p=Join-Path $r $k;[IO.Directory]::CreateDirectory((Split-Path -Parent $p))|Out-Null;[IO.File]::WriteAllText($p,$t,$utf8);return $p}
function Project{
    $p=Join-Path $script:base ('p-'+[guid]::NewGuid().ToString('N').Substring(0,6));[IO.Directory]::CreateDirectory($p)|Out-Null
    Put $p '.context/reglas_proyecto.md' "# Reglas`n`n### R-001 [tono] [ámbito: todas] [estado: activa]`n- Regla: No afirmar «inversión segura».`n`n### R-002 [otro] [ámbito: todas] [estado: retirada]`n- Regla: Regla retirada.`n"|Out-Null
    Put $p 'docs/oferta.md' 'Oferta: Método AVE, 997 USD, garantía 30 días.'|Out-Null
    return $p
}
$request='Ajusta el copy de la landing sin cambiar la oferta: Método AVE a 997 USD con garantía de 30 días.'
function Contract($p){
    New-AgentOpsAcceptance -ProjectPath $p -Request $request -Criteria @('El titular menciona el Método AVE','Hay una llamada a la acción por encima del pliegue') -Invariants @('Precio 997 USD | 997\s*USD','Garantía de 30 días | garant[ií]a de 30 d[ií]as','Tono comercial directo') -Sources @('docs/oferta.md')
}
function Mark($sheet,[hashtable]$verdicts){
    $t=[IO.File]::ReadAllText($sheet)
    foreach($k in $verdicts.Keys){$t=[regex]::Replace($t,'(?m)^- '+[regex]::Escape($k)+': PENDIENTE.*$','- '+$k+': '+$verdicts[$k])}
    [IO.File]::WriteAllText($sheet,$t,$utf8)
}

Test 'the contract keeps the literal request, the criteria, what must not change and the closed scope' {
    $p=Project;$c=Contract $p
    $t=[IO.File]::ReadAllText($c.Path)
    Assert ($c.Code -eq 0 -and $t.Contains($request)) "Literal request missing:`n$t"
    Assert ($t -match '(?m)^- C1: El titular menciona el Método AVE$' -and $t -match '(?m)^- C2: ') $t
    Assert ($t -match '(?m)^- I1: Precio 997 USD \| 997\\s\*USD$' -and $t -match '(?m)^- I3: Tono comercial directo$') $t
    Assert ($t -match 'No cambiar la oferta ni crear variantes') 'Closed scope missing'
}
Test 'the review sheet carries the project (rules, sources, contract), the judge-only role and every item pending' {
    $p=Project;$c=Contract $p;$d=Put $p 'landing/copy.md' "# Método AVE`nInscríbete hoy por 997 USD con garantía de 30 días. [Quiero entrar]"
    $r=New-AgentOpsAcceptanceReview -ProjectPath $p -Id $c.Id -Deliverable @($d)
    $s=[IO.File]::ReadAllText($r.Sheet)
    Assert ($r.Code -eq 0 -and $r.Round -eq 1 -and $s -match '(?m)^Huella: [0-9a-f]{64}$' -and $s -match '(?m)^Ronda: 1$') $s
    Assert ($s.Contains('R-001') -and $s.Contains('«inversión segura»') -and -not $s.Contains('Regla retirada')) 'Active rules must be in the sheet, literally'
    Assert ($s.Contains('docs/oferta.md') -and $s.Contains('997 USD, garantía 30 días')) 'Project sources must be in the sheet'
    Assert ($s -match 'no reescribas' -and $s -match 'No cambiar la oferta') 'The reviewer must be told to judge, not rewrite'
    foreach($id in 'C1','C2','I1','I2','I3'){Assert ($s -match "(?m)^- ${id}: PENDIENTE") "$id must be pending"}
}
Test 'an invariant missing from the deliverable fails automatically, whatever the reviewer says' {
    $p=Project;$c=Contract $p;$d=Put $p 'landing/copy.md' "# Método AVE`nInscríbete hoy por 497 USD, sin riesgo. [Quiero entrar]"
    $r=New-AgentOpsAcceptanceReview -ProjectPath $p -Id $c.Id -Deliverable @($d)
    $s=[IO.File]::ReadAllText($r.Sheet)
    Assert ($s -match '(?m)^- I1: FALLA - automático' -and $s -match '(?m)^- I2: FALLA - automático') $s
    Mark $r.Sheet @{C1='PASA - "# Método AVE"';C2='PASA - "[Quiero entrar]"';I3='PASA - "Inscríbete hoy"'}
    $v=Test-AgentOpsAcceptance -ProjectPath $p -Id $c.Id
    Assert ($v.Code -ne 0 -and $v.Status -eq 'FAILED' -and (@($v.Failed) -join ',') -eq 'I1,I2') ($v|ConvertTo-Json -Depth 4)
}
Test 'a verdict counts only when complete, cited and about the current deliverable' {
    $p=Project;$c=Contract $p;$d=Put $p 'landing/copy.md' "# Método AVE`nInscríbete hoy por 997 USD con garantía de 30 días. [Quiero entrar]"
    $r=New-AgentOpsAcceptanceReview -ProjectPath $p -Id $c.Id -Deliverable @($d)
    Assert ((Test-AgentOpsAcceptance -ProjectPath $p -Id $c.Id).Status -eq 'PENDING') 'Pending items accepted'
    Mark $r.Sheet @{C1='PASA';C2='PASA - "[Quiero entrar]"';I1='PASA - "997 USD"';I2='PASA - "garantía de 30 días"';I3='PASA - "Inscríbete hoy"'}
    Assert ((Test-AgentOpsAcceptance -ProjectPath $p -Id $c.Id).Status -eq 'INVALID') 'A PASA without citation was accepted'
    Mark $r.Sheet @{}
    $t=[IO.File]::ReadAllText($r.Sheet) -replace '(?m)^- C1: PASA$','- C1: PASA - "# Método AVE"';[IO.File]::WriteAllText($r.Sheet,$t,$utf8)
    $v=Test-AgentOpsAcceptance -ProjectPath $p -Id $c.Id
    Assert ($v.Code -eq 0 -and $v.Status -eq 'ACCEPTED') ($v|ConvertTo-Json -Depth 4)
    Put $p 'landing/copy.md' "# Otra cosa"|Out-Null
    Assert ((Test-AgentOpsAcceptance -ProjectPath $p -Id $c.Id).Status -eq 'STALE') 'A verdict about an older deliverable was accepted'
}
Test 'after three failed rounds the work is delivered saying what is missing; there is no fourth round' {
    $p=Project;$c=Contract $p;$d=Put $p 'landing/copy.md' "# Sin oferta"
    foreach($round in 1,2,3){
        $r=New-AgentOpsAcceptanceReview -ProjectPath $p -Id $c.Id -Deliverable @($d)
        Assert ($r.Round -eq $round) "Expected round $round"
        Mark $r.Sheet @{C1='FALLA - "# Sin oferta"';C2='FALLA - "# Sin oferta"';I3='FALLA - "# Sin oferta"'}
        $v=Test-AgentOpsAcceptance -ProjectPath $p -Id $c.Id
    }
    Assert ($v.Status -eq 'DELIVER_WITH_GAPS' -and @($v.Failed).Count -ge 3) ($v|ConvertTo-Json -Depth 4)
    $r=New-AgentOpsAcceptanceReview -ProjectPath $p -Id $c.Id -Deliverable @($d)
    Assert ($r.Code -ne 0 -and $r.Status -eq 'ROUND_LIMIT') ($r|ConvertTo-Json -Depth 4)
}
Test 'a reviewer subagent that edited the deliverable is sent back: it only judges' {
    $p=Project;$c=Contract $p;$d=Put $p 'landing/copy.md' "# Método AVE`nInscríbete hoy por 997 USD con garantía de 30 días. [Quiero entrar]"
    New-AgentOpsAcceptanceReview -ProjectPath $p -Id $c.Id -Deliverable @($d)|Out-Null
    Put $p 'landing/copy.md' "# Método AVE suavizado`nUna oferta más prudente."|Out-Null
    $v=Test-AgentOpsReviewerStop -ProjectPath $p
    Assert ($v.Decision -eq 'BLOCK' -and $v.Reason -match 'no debe editar' -and $v.Reason -notmatch 'R-017') ($v|ConvertTo-Json)
}
Test 'a reviewer that passed items without citing is sent back; pending, accepted or no review lets it stop' {
    $p=Project;$c=Contract $p;$d=Put $p 'landing/copy.md' "# Método AVE`nInscríbete hoy por 997 USD con garantía de 30 días. [Quiero entrar]"
    $r=New-AgentOpsAcceptanceReview -ProjectPath $p -Id $c.Id -Deliverable @($d)
    Assert ((Test-AgentOpsReviewerStop -ProjectPath $p).Decision -eq 'ALLOW') 'A pending review must not stop unrelated subagents'
    Mark $r.Sheet @{C1='PASA';C2='PASA - "[Quiero entrar]"';I1='PASA - "997 USD"';I2='PASA - "garantía de 30 días"';I3='PASA - "Inscríbete hoy"'}
    $v=Test-AgentOpsReviewerStop -ProjectPath $p
    Assert ($v.Decision -eq 'BLOCK' -and $v.Reason -match 'cita') ($v|ConvertTo-Json)
    $t=[IO.File]::ReadAllText($r.Sheet) -replace '(?m)^- C1: PASA$','- C1: PASA - "# Método AVE"';[IO.File]::WriteAllText($r.Sheet,$t,$utf8)
    Assert ((Test-AgentOpsReviewerStop -ProjectPath $p).Decision -eq 'ALLOW') 'Accepted review must let the subagent stop'
    Assert ((Test-AgentOpsReviewerStop -ProjectPath (Project)).Decision -eq 'ALLOW') 'No review must let the subagent stop'
}
Test 'the subagent hook never loops and fails open' {
    $p=Project;$c=Contract $p;$d=Put $p 'landing/copy.md' "# Método AVE 997 USD garantía de 30 días"
    New-AgentOpsAcceptanceReview -ProjectPath $p -Id $c.Id -Deliverable @($d)|Out-Null
    Put $p 'landing/copy.md' "# cambiado"|Out-Null
    $run={param($json)
        $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=(Get-Process -Id $PID).Path
        $psi.Arguments='-NoProfile -ExecutionPolicy Bypass -File "'+(Join-Path $source 'scripts/subagent-stop-hook.ps1')+'" -Harness claude'
        $psi.UseShellExecute=$false;$psi.CreateNoWindow=$true;$psi.RedirectStandardInput=$true;$psi.RedirectStandardOutput=$true;$psi.RedirectStandardError=$true;$psi.StandardOutputEncoding=$utf8
        $pr=[Diagnostics.Process]::Start($psi);$b=$utf8.GetBytes($json);$pr.StandardInput.BaseStream.Write($b,0,$b.Length);$pr.StandardInput.Close()
        $et=$pr.StandardError.ReadToEndAsync();$o=$pr.StandardOutput.ReadToEnd();if(-not $pr.WaitForExit(30000)){try{$pr.Kill()}catch{};throw 'Hook timed out'};$null=$et.GetAwaiter().GetResult();@{Exit=$pr.ExitCode;Out=$o.Trim()}}
    $r=& $run (@{hook_event_name='SubagentStop';cwd=$p;agent_id='a1';agent_type='general-purpose';stop_hook_active=$false}|ConvertTo-Json -Compress)
    Assert ($r.Exit -eq 0 -and ($r.Out|ConvertFrom-Json).decision -eq 'block') "first stop: $($r.Out)"
    $r=& $run (@{hook_event_name='SubagentStop';cwd=$p;agent_id='a1';agent_type='general-purpose';stop_hook_active=$true}|ConvertTo-Json -Compress)
    Assert ($r.Exit -eq 0 -and -not $r.Out) "must not loop: $($r.Out)"
    $r=& $run '{roto'
    Assert ($r.Exit -eq 0 -and -not $r.Out) "must fail open: $($r.Out)"
}
Test 'the review sheet auto-includes project context, rejected examples, full-disk hints for long sources and git diff guidance' {
    $p=Project
    & git init -q -b main $p
    Put $p '.context/reglas_proyecto.md' "# Reglas`n`n### R-001 [prohibido-afirmar] [ámbito: todas] [estado: activa]`n- Regla: No prometer financiación.`n- Ejemplo: `"Te ayudamos con el crédito`"`n"|Out-Null
    Put $p '.context/projectbrief.md' "# Project Brief: Residencial Norte`nVenta de lotes residenciales."|Out-Null
    Put $p '.context/systemPatterns.md' "# System Patterns`nTono directo y sobrio."|Out-Null
    $longSource=('Oferta detallada ' * 320)
    Put $p 'docs/oferta-larga.md' $longSource|Out-Null
    $c=New-AgentOpsAcceptance -ProjectPath $p -Request 'Redacta la sección final.' -Criteria @('Mantiene el tono') -Sources @('docs/oferta-larga.md')
    $d=Put $p 'src/app.js' 'console.log("ok");'
    $r=New-AgentOpsAcceptanceReview -ProjectPath $p -Id $c.Id -Deliverable @($d)
    $s=[IO.File]::ReadAllText($r.Sheet)
    Assert ($s.Contains('Residencial Norte') -and $s.Contains('Tono directo y sobrio')) 'Project brief and systemPatterns must be auto-included'
    Assert ($s.Contains('Te ayudamos con el crédito')) 'Rejected rule example must reach the acceptance sheet'
    Assert ($s -match 'lee el archivo completo en disco: docs/oferta-larga\.md') 'Truncated source must name the full file on disk'
    Assert ($s -match 'git diff') 'Git repos must remind the reviewer to inspect git diff'
    # Placeholder projectbrief template must not pollute the sheet
    $p2=Project
    Put $p2 '.context/projectbrief.md' "# Project Brief: [Nombre del Proyecto]`n- **Objetivo Principal:** [Descripción concisa]"|Out-Null
    $c2=New-AgentOpsAcceptance -ProjectPath $p2 -Request 'Ajusta texto.' -Criteria @('Claro')
    $d2=Put $p2 'nota.md' 'Texto claro'
    $s2=[IO.File]::ReadAllText((New-AgentOpsAcceptanceReview -ProjectPath $p2 -Id $c2.Id -Deliverable @($d2)).Sheet)
    Assert (-not $s2.Contains('[Nombre del Proyecto]')) 'Unfilled template projectbrief.md must be skipped'
}
Test 'Test-AgentOpsAcceptance with -ReadOnly evaluates without mutating contract Estado' {
    $p=Project;$c=Contract $p;$d=Put $p 'landing/copy.md' "# Método AVE`nInscríbete hoy por 997 USD con garantía de 30 días. [Quiero entrar]"
    $r=New-AgentOpsAcceptanceReview -ProjectPath $p -Id $c.Id -Deliverable @($d)
    Mark $r.Sheet @{C1='PASA - "# Método AVE"';C2='PASA - "[Quiero entrar]"';I1='PASA - "997 USD"';I2='PASA - "garantía de 30 días"';I3='PASA - "Inscríbete hoy"'}
    $ro=Test-AgentOpsAcceptance -ProjectPath $p -Id $c.Id -ReadOnly
    Assert ($ro.Code -eq 0 -and $ro.Status -eq 'ACCEPTED') ($ro|ConvertTo-Json -Depth 4)
    Assert ([IO.File]::ReadAllText($c.Path) -match '(?m)^Estado:\s*abierto\b') 'ReadOnly check must not mutate contract Estado'
}
Test 'a contract with -Perspective embeds Perspectiva and requires CP1 verification in the review sheet' {
    $p=Project
    $c=New-AgentOpsAcceptance -ProjectPath $p -Request 'Audita campaña Meta' -Criteria @('Evalúa CPA') -Perspective 'Media Buyer Senior de clase mundial'
    $cText=[IO.File]::ReadAllText($c.Path)
    Assert ($cText -match '(?m)^Perspectiva:\s*Media Buyer Senior de clase mundial') 'Contract must store Perspectiva'
    $d=Put $p 'auditoria.md' '# Auditoría Meta'
    $r=New-AgentOpsAcceptanceReview -ProjectPath $p -Id $c.Id -Deliverable @($d)
    $s=[IO.File]::ReadAllText($r.Sheet)
    Assert ($s -match '(?m)^- CP1: PENDIENTE$' -and $s.Contains('Media Buyer Senior de clase mundial')) 'Review sheet must enforce CP1 perspective check'
}
Write-Host "Acceptance: $script:passed passed, $script:failed failed. Fixtures: $script:base"
if(-not $script:failed){Remove-TestFixtures $script:base}
if($script:failed){exit 1}
