Set-StrictMode -Version 2
# Automatic review before every commit, so the checks no longer depend on the agent remembering them.
# Test-AgentOpsPreCommit judges only what is staged: versioning (Protocol 7) and credentials in added lines.
# The Git hook is two files under the repository's hooks folder: a POSIX shim and a PowerShell launcher
# that resolves the active Agent Ops release at run time, so updates never require reinstalling it.
Import-Module (Join-Path $PSScriptRoot 'NativeProcess.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'Versioning.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'SecretScan.psm1') -Force
if(-not (Get-Command Test-AgentOpsSecretPath -ErrorAction SilentlyContinue)){Import-Module (Join-Path $PSScriptRoot 'SecretGuard.psm1') -Force}
Import-Module (Join-Path $PSScriptRoot 'Acceptance.psm1') -Force
$script:marker='agent-ops:pre-commit'
$script:hookVersion='1'
$script:shim="#!/bin/sh`n# $($script:marker) v$($script:hookVersion)`n# Managed by Relay: automatic review before each commit.`nif command -v powershell.exe >/dev/null 2>&1; then ps=powershell.exe; else ps=pwsh; fi`nexec `"`$ps`" -NoProfile -ExecutionPolicy Bypass -File `"`$(dirname `"`$0`")/agent-ops-pre-commit.ps1`"`n"
$script:launcher=@'
# agent-ops:pre-commit v1
# Managed by Agent Ops. Finds the active release and runs its pre-commit review on the staged changes.
$stateDir=$(if($env:AGENT_OPS_STATE_DIR){$env:AGENT_OPS_STATE_DIR}else{Join-Path $env:LOCALAPPDATA 'AgentOps'})
$frame=$null
try{
    $s=[IO.File]::ReadAllText((Join-Path $stateDir 'update-state.json'))|ConvertFrom-Json
    if($s.Active -and $s.Active.Path){$frame=[string]$s.Active.Path}
    elseif($s.Mode -eq 'LOCAL_DEV' -and $s.Config -and $s.Config.InstallRoot){$frame=[string]$s.Config.InstallRoot}
}catch{}
$check=$(if($frame){Join-Path $frame 'scripts/pre-commit-check.ps1'}else{$null})
if(-not $check -or -not (Test-Path -LiteralPath $check -PathType Leaf)){
    [Console]::Error.WriteLine('Relay: no se encontró la instalación en este equipo; la revisión automática se omitió en este guardado.')
    exit 0
}
& $check -RepositoryPath (Get-Location).Path
exit $LASTEXITCODE
'@

function Pc-Issue([string]$check,[string]$file,[string]$message,[string]$fix){[pscustomobject]@{Check=$check;File=$file;Message=$message;Fix=$fix}}
function Pc-VersioningFix([string]$message){
    if($message -match '(?:require an entry in|without an entry in) ([^\s]+?)\.?$'){return "Añade una línea en la sección '## [Unreleased]' de $($Matches[1]) que describa el cambio, prepárala junto al resto (git add) y vuelve a guardar."}
    return 'Corrige lo que indica el mensaje y vuelve a guardar. Para ver el detalle, ejecuta check-versioning.ps1 del marco.'
}
function Pc-PrivacyTerms([string]$overridePath=''){
    $p=$(if($overridePath){$overridePath}elseif($env:AGENT_OPS_PRIVACY_TERMS_PATH){$env:AGENT_OPS_PRIVACY_TERMS_PATH}else{Join-Path $env:LOCALAPPDATA 'AgentOps/privacy-terms.json'})
    if(-not $p -or -not [IO.File]::Exists($p)){return @()}
    try{
        $raw=[IO.File]::ReadAllText($p)|ConvertFrom-Json
        return @($raw|ForEach-Object {[string]$_}|Where-Object {$_.Trim().Length -ge 3})
    }catch{return @()}
}
function Pc-HasAdOrAnalyticsId([string]$line){
    if(-not $line){return $false}
    if($line -match '\bact_\d{6,}\b'){return $true}
    if($line -match '\bAW-\d{6,}\b'){return $true}
    if($line -match '\bGTM-(?!XXXX\b)[A-Z0-9]{4,}\b'){return $true}
    if($line -match '\bG-(?!XXXXXX\b)[A-Z0-9]{6,}\b'){return $true}
    if($line -match '(?i)(customer[_\s-]*id|google[_\s-]*ads|ad[_\s-]*account).*\b(?!000-000-0000\b)\d{3}-\d{3}-\d{4}\b'){return $true}
    return $false
}
function Pc-ScanDiffPrivacy([string]$diff,[string[]]$terms){
    $sec=@{};$adIds=@{};$priv=@{}
    $file=$null
    foreach($line in ($diff -split "\r?\n")){
        if($line.StartsWith('+++ ')){$file=$(if($line -eq '+++ /dev/null'){$null}else{$line.Substring(4) -replace '^b/',''});continue}
        if(-not $file -or -not $line.StartsWith('+')){continue}
        $added=$line.Substring(1)
        if(-not $sec.ContainsKey($file) -and (Test-AgentOpsSecret $added)){$sec[$file]=$true}
        if(-not $adIds.ContainsKey($file) -and (Pc-HasAdOrAnalyticsId $added)){$adIds[$file]=$true}
        if(-not $priv.ContainsKey($file) -and $terms.Count){
            foreach($t in $terms){if($added -match ('(?i)\b'+[regex]::Escape($t)+'\b')){$priv[$file]=$true;break}}
        }
    }
    return @{Secrets=$sec;AdIds=$adIds;PrivacyTerms=$priv}
}

function Test-AgentOpsPreCommit {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RepositoryPath)
    $issues=@()
    try{
        $root=(Resolve-Path -LiteralPath $RepositoryPath).Path
        $v=Test-AgentOpsVersioning -RepositoryPath $root -Staged
        foreach($i in @($v.Issues)){$issues+=Pc-Issue 'versioning' $null $i (Pc-VersioningFix $i)}
        # Credentials: only lines being added now, so a historical leak does not block unrelated work.
        $head=Invoke-Git $root @('rev-parse','--verify','-q','HEAD') -AllowFailure
        $against=$(if($head.ExitCode -eq 0){'HEAD'}else{'4b825dc642cb6eb9a060e54bf8d69288fbee4904'})
        $diff=(Invoke-Git $root @('-c','core.quotePath=false','diff','--cached','--no-color','--no-ext-diff','-U0','--diff-filter=ACMR',$against)).Output
        $terms=@(Pc-PrivacyTerms)
        $scan=Pc-ScanDiffPrivacy $diff $terms
        foreach($f in ($scan.Secrets.Keys|Sort-Object)){
            $issues+=Pc-Issue 'secrets' $f "Posible contraseña o clave en una línea nueva de $f." 'Quita la clave del archivo y guárdala fuera del proyecto (por ejemplo, en una variable de entorno). Si ya se compartió, cámbiala o revócala en el servicio.'
        }
        foreach($f in ($scan.AdIds.Keys|Sort-Object)){
            $issues+=Pc-Issue 'privacy-ids' $f "Posible ID de cuenta publicitaria o analítica en una línea nueva de $f." 'Mueve los IDs reales de cuentas publicitarias o medición a configuración fuera de Git.'
        }
        foreach($f in ($scan.PrivacyTerms.Keys|Sort-Object)){
            $issues+=Pc-Issue 'privacy-terms' $f "Posible dato privado de cliente o negocio en una línea nueva de $f." 'Reemplaza o anonimiza los nombres de clientes y datos privados antes de guardar en Git.'
        }
        $stagedRaw=(Invoke-Git $root @('-c','core.quotePath=false','diff','--cached','--name-only','--diff-filter=ACMR','-z')).Output
        $stagedFiles=@($stagedRaw -split "`0"|Where-Object {$_}|Sort-Object -Unique)
        foreach($sf in $stagedFiles){
            $norm=$sf -replace '\\','/'
            if(Test-AgentOpsSecretPath $norm){
                $issues+=Pc-Issue 'sensitive-file' $sf "Archivo de credenciales o estado sensible preparado en $sf." "Sacalo del guardado (git restore --staged `"$sf`"), anadelo a .gitignore o guardalo fuera del proyecto."
                continue
            }
            $isSql=($norm -match '\.sql$' -and ($norm -notmatch '^(?:.*/)?(?:db/)?(?:migrations?|schema|seeds?)/' -or $norm -match '(?i)(dump|backup)'))
            $isBak=($norm -match '\.(bak|old|orig|save|swp|swo|dump|sqlite|sqlite3|db)$' -or $norm -match '~$')
            $isArchive=($norm -match '(?i)(^|/)(.*(backup|dump).*|site|web|www|db)\.(zip|tar|tar\.gz|tgz|rar|7z)$')
            $isDiag=($norm -match '(?i)(^|/)(phpinfo\.php|debug\.log|error_log)$')
            if($isSql -or $isBak -or $isArchive -or $isDiag){
                $issues+=Pc-Issue 'backup-file' $sf "Archivo de respaldo, volcado o diagnostico preparado en $sf." "Sacalo del guardado (git restore --staged `"$sf`"), borralo si no sirve o anadelo a .gitignore."
            }
        }
        $rulesPath=Join-Path $root '.context/reglas_proyecto.md'
        if([IO.File]::Exists($rulesPath)){
            $ruleTargets=@()
            foreach($sf in $stagedFiles){
                $norm=$sf -replace '\\','/'
                if($norm -match '^(?:\.context|tests)/'){continue}
                $full=Join-Path $root $sf
                if([IO.File]::Exists($full)){$ruleTargets+=$full}
            }
            if($ruleTargets.Count){
                if(-not (Get-Command Test-AgentOpsRules -ErrorAction SilentlyContinue)){Import-Module (Join-Path $PSScriptRoot 'RulesCheck.psm1') -Force}
                $rc=Test-AgentOpsRules -RulesPath $rulesPath -Path $ruleTargets -Scope todas
                foreach($v in @($rc.Violations)){
                    $issues+=Pc-Issue 'rules' $v.File "Viola $($v.Rule) ($($v.Text)) en $($v.File) linea $($v.Line)." 'Corrige el archivo para cumplir .context/reglas_proyecto.md antes de guardar.'
                }
            }
        }
        $allStagedRaw=(Invoke-Git $root @('-c','core.quotePath=false','diff','--cached','--name-only','-z')).Output
        $hasFunctional=@($allStagedRaw -split "`0"|Where-Object {$_ -and ($_ -replace '\\','/') -notmatch '^\.context/'}).Count -gt 0
        if($hasFunctional){
            $accDir=Join-Path $root '.context/aceptacion'
            if([IO.Directory]::Exists($accDir)){
                foreach($af in @(Get-ChildItem -LiteralPath $accDir -Filter '*.md' -ErrorAction SilentlyContinue|Where-Object {$_.Name -notlike '*.review.md'}|Sort-Object Name)){
                    if([IO.File]::ReadAllText($af.FullName,[Text.Encoding]::UTF8) -notmatch '(?m)^Estado:\s*abierto\b'){continue}
                    $id=$af.BaseName
                    $av=Test-AgentOpsAcceptance -ProjectPath $root -Id $id -ReadOnly
                    if($av.Status -notin @('ACCEPTED','DELIVER_WITH_GAPS')){
                        $issues+=Pc-Issue 'acceptance' ".context/aceptacion/$($af.Name)" "Contrato de aceptacion abierto ($id) sin revision aprobada ($($av.Status))." "Completa la revision en contexto limpio (acceptance.ps1 -Action Review -Id $id -Deliverable <rutas> y -Action Verify) antes de guardar cambios funcionales, o guarda solo .context/."
                    }
                }
            }
        }
    }catch{$issues+=Pc-Issue 'error' $null $_.Exception.Message 'Revisa que la carpeta sea un repositorio Git válido y vuelve a intentarlo.'}
    $blocked=@($issues).Count -gt 0
    return [pscustomobject]@{Code=$(if($blocked){1}else{0});Status=$(if($blocked){'BLOCKED'}else{'PASSED'});Issues=@($issues)}
}

function Get-AgentOpsGitHookPlan {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$ProjectPath)
    $plan=[ordered]@{Status='NOT_GIT';HooksDir=$null;Files=@();Issues=@()}
    $root=(Resolve-Path -LiteralPath $ProjectPath).Path
    $top=Invoke-Git $root @('rev-parse','--show-toplevel') -AllowFailure
    if($top.ExitCode -ne 0 -or [IO.Path]::GetFullPath(($top.Output.Trim() -replace '/','\')).TrimEnd('\') -ne $root.TrimEnd('\')){return [pscustomobject]$plan}
    $custom=Invoke-Git $root @('config','--get','core.hooksPath') -AllowFailure
    if($custom.ExitCode -eq 0 -and $custom.Output.Trim()){
        $plan.Status='HOOK_REVIEW_REQUIRED';$plan.Issues=@("El proyecto usa su propia carpeta de hooks (core.hooksPath = $($custom.Output.Trim())); hay que integrar la revisión a mano.")
        return [pscustomobject]$plan
    }
    $rel=(Invoke-Git $root @('rev-parse','--git-path','hooks')).Output.Trim()
    $dir=$(if([IO.Path]::IsPathRooted($rel)){[IO.Path]::GetFullPath($rel)}else{[IO.Path]::GetFullPath((Join-Path $root $rel))})
    $plan.HooksDir=$dir
    $wanted=@(
        @{Name='pre-commit';Text=$script:shim;Bom=$false},
        @{Name='agent-ops-pre-commit.ps1';Text=($script:launcher -replace "`r",'');Bom=$true}
    )
    $files=@()
    foreach($w in $wanted){
        $path=Join-Path $dir $w.Name
        $key=$(if($path.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase)){$path.Substring($root.Length+1) -replace '\\','/'}else{$null})
        if([IO.File]::Exists($path)){
            $current=[IO.File]::ReadAllText($path)
            if(($current -replace "`r",'').TrimStart([char]0xFEFF) -eq $w.Text){continue}
            if($current -notmatch [regex]::Escape($script:marker)){
                $plan.Status='HOOK_REVIEW_REQUIRED';$plan.Issues=@("Ya existe un hook $($w.Name) de otra herramienta; no se sobrescribe. Hay que integrar la revisión a mano.")
                $plan.Files=@();return [pscustomobject]$plan
            }
        }
        $files+=[pscustomobject]@{Key=$key;Path=$path;Text=$w.Text;Bom=$w.Bom}
    }
    $plan.Files=@($files);$plan.Status=$(if($files.Count){'READY'}else{'UP_TO_DATE'})
    return [pscustomobject]$plan
}

function Get-AgentOpsGitHookBytes($file){
    $enc=New-Object Text.UTF8Encoding($file.Bom)
    return [byte[]]($enc.GetPreamble()+$enc.GetBytes($file.Text))
}

function Install-AgentOpsGitHook {
    [CmdletBinding(SupportsShouldProcess=$true)]
    param([Parameter(Mandatory)][string]$ProjectPath)
    $plan=Get-AgentOpsGitHookPlan -ProjectPath $ProjectPath
    $res=[ordered]@{Code=0;Status=$plan.Status;HooksDir=$plan.HooksDir;Files=@();Issues=@($plan.Issues)}
    if($plan.Status -eq 'HOOK_REVIEW_REQUIRED'){$res.Code=2}
    if($plan.Status -ne 'READY'){return [pscustomobject]$res}
    if(-not $PSCmdlet.ShouldProcess($plan.HooksDir,'Install the Agent Ops pre-commit review')){return [pscustomobject]$res}
    [IO.Directory]::CreateDirectory($plan.HooksDir)|Out-Null
    foreach($f in $plan.Files){[IO.File]::WriteAllBytes($f.Path,(Get-AgentOpsGitHookBytes $f));$res.Files+=@($f.Path)}
    $res.Status='INSTALLED'
    return [pscustomobject]$res
}
function Test-AgentOpsOutgoingPrivacy {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RepositoryPath,[string]$PrivacyTermsPath='')
    $issues=@()
    try{
        $root=(Resolve-Path -LiteralPath $RepositoryPath).Path
        $terms=@(Pc-PrivacyTerms $PrivacyTermsPath)
        $up=Invoke-Git $root @('rev-parse','--abbrev-ref','--symbolic-full-name','@{u}') -AllowFailure
        $range=$(if($up.ExitCode -eq 0){"$($up.Output.Trim())..HEAD"}else{'4b825dc642cb6eb9a060e54bf8d69288fbee4904..HEAD'})
        $head=Invoke-Git $root @('rev-parse','--verify','-q','HEAD') -AllowFailure
        $diffs=@()
        if($head.ExitCode -eq 0){$diffs+=@(Invoke-Git $root @('-c','core.quotePath=false','diff','--no-color','--no-ext-diff','-U0','--diff-filter=ACMR',$range) -AllowFailure).Output}
        $staged=(Invoke-Git $root @('-c','core.quotePath=false','diff','--cached','--no-color','--no-ext-diff','-U0','--diff-filter=ACMR') -AllowFailure).Output
        if($staged){$diffs+=@($staged)}
        $names=@()
        if($head.ExitCode -eq 0){$names+=(Invoke-Git $root @('-c','core.quotePath=false','diff','--name-only','--diff-filter=ACMR',$range) -AllowFailure).Output -split "\r?\n"}
        $names+=(Invoke-Git $root @('-c','core.quotePath=false','diff','--cached','--name-only','--diff-filter=ACMR') -AllowFailure).Output -split "\r?\n"
        foreach($nf in @($names|Where-Object {$_}|Select-Object -Unique)){
            $norm=$nf -replace '\\','/'
            if((Test-AgentOpsSecretPath $norm) -or ($norm -match '\.(sql|sqlite|sqlite3|db|bak|dump)$')){
                $issues+=Pc-Issue 'privacy-files' $nf "Archivo sensible o base de datos en $nf." 'Quita el archivo sensible/DB antes de subir a GitHub.'
            }
        }
        foreach($d in $diffs){
            if(-not $d){continue}
            $scan=Pc-ScanDiffPrivacy $d $terms
            foreach($f in ($scan.Secrets.Keys|Sort-Object)){$issues+=Pc-Issue 'secrets' $f "Posible credencial en $f." 'Quita la credencial antes de subir.'}
            foreach($f in ($scan.AdIds.Keys|Sort-Object)){$issues+=Pc-Issue 'privacy-ids' $f "Posible ID publicitario/analítica en $f." 'Quita el ID real antes de subir.'}
            foreach($f in ($scan.PrivacyTerms.Keys|Sort-Object)){$issues+=Pc-Issue 'privacy-terms' $f "Posible dato privado de cliente/negocio en $f." 'Anonimiza el dato privado antes de subir.'}
        }
    }catch{$issues+=Pc-Issue 'error' $null $_.Exception.Message 'Revisa el repositorio.'}
    $blocked=@($issues).Count -gt 0
    $summary=$(if($blocked){"Se detectaron $(@($issues).Count) riesgos de privacidad o credenciales."}else{'Sin filtraciones detectadas.'})
    return [pscustomobject]@{Code=$(if($blocked){1}else{0});Status=$(if($blocked){'BLOCKED'}else{'PASSED'});Summary=$summary;Issues=@($issues)}
}
Export-ModuleMember -Function Test-AgentOpsPreCommit,Test-AgentOpsOutgoingPrivacy,Get-AgentOpsGitHookPlan,Get-AgentOpsGitHookBytes,Install-AgentOpsGitHook
