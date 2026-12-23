# Solo el tramo de decision. El instalador y la consulta remota quedan fuera del AST ejecutado.
$ErrorActionPreference='Stop'
$root=(Resolve-Path "$PSScriptRoot/../../..").Path
. "$root/lib/ReadAloud.Update.ps1"
$errors=$null
$tree=[Management.Automation.Language.Parser]::ParseFile("$root/read_aloud_daemon.ps1",[ref]$null,[ref]$errors)
if($errors.Count){throw $errors[0]}
$fn=$tree.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Step-AutoUpdate'},$true)
$parts=foreach($stmt in $fn.Body.EndBlock.Statements){
    $line=$stmt.Extent.Text
    if($line -like 'if (-not $u.Ready)*'){continue}
    if($line -match 'Start-Process|Update-GitCheckout|Invoke-|EndInvoke|Write-UpdateState'){throw 'operacion inesperada'}
    $line
    if($line.Contains('Test-ReadyToApplyUpdate')){break}
}
if(!$parts[-1].Contains('Test-ReadyToApplyUpdate')){throw 'falta decision'}
$decision=[scriptblock]::Create(($parts -join [Environment]::NewLine)+"`nreturn " + '$true')
$ajustesVentana=@{IsVisible=$false}
$script:idiomaEnMarcha=$null
$script:autoActualizacion=@{Ready=$true;Manual=$false}
$cases=0
foreach($seconds in 59,60,62,600){
    foreach($mode in 'playing','paused','translation','finished','empty'){
        $state=@{IsPlaying=($mode -eq 'playing');Finished=($mode -eq 'finished');Chunks=@(1);Translation=$null}
        if($mode -in 'translation','empty'){$state.Chunks=@()}
        if($mode -eq 'translation'){$state.Translation=@{Done=$true}}
        $script:ultimaActividad=[datetime]::UtcNow.AddSeconds(-$seconds)
        $ok=[bool](& $decision)
        $expected=($mode -in 'finished','empty') -and $seconds -ge 60
        if($ok -ne $expected){throw "$mode $seconds decision"}
        if($mode -notin 'finished','empty' -and ([datetime]::UtcNow-$script:ultimaActividad).TotalSeconds -gt 2){throw 'reloj de pausa'}
        $cases++
    }
}
"OK $cases escenarios sin instalar ni reiniciar"
