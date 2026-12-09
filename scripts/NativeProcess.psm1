Set-StrictMode -Version 2
# Single launcher for native programs (git, etc.). Windows PowerShell 5.1 does not escape embedded
# double quotes and never stops on a native failure, so every call here builds a correctly escaped
# argument string (same rules as Up-Arguments in UpdateCoordinator.psm1) and returns the exit code.

function ConvertTo-NativeArgumentString([string[]]$Arguments){
    $quoted=foreach($v in $Arguments){
        if($v -and $v -notmatch '[\s"]'){$v}
        else{'"'+[regex]::Replace([regex]::Replace([string]$v,'(\\*)"','$1$1\"'),'(\\+)$','$1$1')+'"'}
    }
    return ($quoted -join ' ')
}

function Stop-NativeProcessTree {
    [CmdletBinding()]
    param([Diagnostics.Process]$Process,[int]$ProcessId=0)
    $targetId=if($Process){try{$Process.Id}catch{0}}else{$ProcessId}
    if($targetId -le 0){return}
    if($Process){
        try{if($Process.HasExited){return}}catch{return}
        $killTree=$Process.GetType().GetMethod('Kill',[type[]]@([bool]))
        if($killTree){
            try{$Process.Kill($true);[void]$Process.WaitForExit(3000);return}catch{}
        }
    }
    if($env:OS -eq 'Windows_NT' -or $PSVersionTable.PSEdition -eq 'Desktop'){
        $taskkill=Join-Path $env:WINDIR 'System32\taskkill.exe'
        if([IO.File]::Exists($taskkill)){
            $psi=New-Object Diagnostics.ProcessStartInfo
            $psi.FileName=$taskkill;$psi.Arguments="/PID $targetId /T /F"
            $psi.UseShellExecute=$false;$psi.CreateNoWindow=$true;$psi.WindowStyle='Hidden'
            $psi.RedirectStandardOutput=$true;$psi.RedirectStandardError=$true
            try{
                $k=[Diagnostics.Process]::Start($psi)
                if($k){try{[void]$k.WaitForExit(5000)}finally{$k.Dispose()}}
                return
            }catch{}
        }
    }
    try{Stop-Process -Id $targetId -Force -ErrorAction SilentlyContinue}catch{}
}

function Invoke-NativeProcess {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$FilePath,[string[]]$Arguments=@(),[string]$WorkingDirectory='',[int]$TimeoutSeconds=120)
    $info=New-Object Diagnostics.ProcessStartInfo
    $info.FileName=(Get-Command $FilePath -CommandType Application -ErrorAction Stop|Select-Object -First 1).Source
    $info.Arguments=ConvertTo-NativeArgumentString $Arguments
    if($WorkingDirectory){$info.WorkingDirectory=$WorkingDirectory}
    $info.UseShellExecute=$false;$info.CreateNoWindow=$true
    $info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
    $info.StandardOutputEncoding=[Text.Encoding]::UTF8;$info.StandardErrorEncoding=[Text.Encoding]::UTF8
    $info.EnvironmentVariables['GIT_TERMINAL_PROMPT']='0'
    $p=New-Object Diagnostics.Process;$p.StartInfo=$info
    try{
        [void]$p.Start()
        $outTask=$p.StandardOutput.ReadToEndAsync()
        $errTask=$p.StandardError.ReadToEndAsync()
        if($TimeoutSeconds -gt 0){
            if(-not $p.WaitForExit($TimeoutSeconds*1000)){
                Stop-NativeProcessTree -Process $p
                throw [TimeoutException]::new("Process '$FilePath' timed out after $TimeoutSeconds s.")
            }
            $p.WaitForExit()
        }else{
            $p.WaitForExit()
        }
        return [pscustomobject]@{ExitCode=$p.ExitCode;Output=$outTask.GetAwaiter().GetResult();Error=$errTask.GetAwaiter().GetResult()}
    }finally{
        try{if(-not $p.HasExited){Stop-NativeProcessTree -Process $p}}catch{}
        $p.Dispose()
    }
}

function Get-GitSslBackendArguments {
    [CmdletBinding()]
    param()
    if($env:GIT_SSL_CAINFO -and [IO.File]::Exists($env:GIT_SSL_CAINFO)){return @('-c','http.sslBackend=openssl')}
    return @()
}

function Invoke-Git {
    # git with the repository pinned via -C and UTF-8/unquoted paths; throws unless -AllowFailure.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RepositoryPath,[Parameter(Mandatory)][string[]]$Arguments,[switch]$AllowFailure,[int]$TimeoutSeconds=120)
    $all=@('-C',$RepositoryPath)+(Get-GitSslBackendArguments)+@('-c','core.quotepath=false','-c','i18n.commitEncoding=UTF-8','-c','i18n.logOutputEncoding=UTF-8')+$Arguments
    $r=Invoke-NativeProcess -FilePath 'git' -Arguments $all -TimeoutSeconds $TimeoutSeconds
    if($r.ExitCode -ne 0 -and -not $AllowFailure){throw ('git '+($Arguments -join ' ')+' failed ('+$r.ExitCode+'): '+$r.Error.Trim())}
    return $r
}
Export-ModuleMember -Function ConvertTo-NativeArgumentString,Stop-NativeProcessTree,Invoke-NativeProcess,Get-GitSslBackendArguments,Invoke-Git
