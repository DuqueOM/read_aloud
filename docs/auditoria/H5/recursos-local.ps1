# Funciones reales del hilo de traduccion, dispositivos y servidores simulados.
param([string]$Root = (Resolve-Path "$PSScriptRoot/../../..").Path)
$ErrorActionPreference='Stop'
. "$root/lib/ReadAloud.Translate.ps1"
$errors=$null
$tree=[Management.Automation.Language.Parser]::ParseFile("$root/read_aloud_daemon.ps1",[ref]$null,[ref]$errors)
if ($errors.Count) { throw $errors[0] }
foreach($name in 'Use-Combo','New-BasicCombo'){
    $fn=$tree.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)
    . ([scriptblock]::Create($fn.Extent.Text))
}
function Get-DeviceNow { return $device }
function Get-VoiceSnapshot { return New-VoiceState -Available $true -Loaded ($running -and !$sync.QwenHold) }
function Test-BergamotAlive { return $false }
function Test-QwenRunning { return $script:running }
function Request-VoiceYield {
    $sync.QwenHold=$true
    if ($scenario -eq 'timeout') {return $false}
    $script:running=$false
    return $true
}
function Restore-Voice {param($Why) $sync.QwenHold=$false}
function Open-TranslateServer {
    param($Translator,$Where)
    $stats.Starts++
    if ($scenario -eq 'error') { throw 'fallo simulado' }
}
function Open-Bergamot {param($Translator) $stats.Basic++}
function Write-TranslateLog {}
function Select-Combo { return @{Selection=@{Combo=$null;Notes=@()}} }
function Confirm-Route($ok,$message){if (!$ok){throw $message};$script:checks++}
$script:checks=0
$options=@{Priority='auto'}
$llama=@{Engine='llama';Id='local';FileMiB=2700;CacheMiB=300}
$basic=@{Engine='bergamot';Id='bergamot';FileMiB=80;CacheMiB=0}
$installed=@($llama,$basic)
foreach($scenario in 'timeout','still-running','pressure','busy','error','normal','stop','coexist','cold','no-fit','cpu'){
    $t=@{Server=$null}
    $sync=@{QwenHold=($scenario -eq 'still-running');Stopping=($scenario -eq 'stop')}
    $stats=@{Starts=0;Basic=0}
    $script:running=$scenario -ne 'cold'
    $device=@{GpuFreeMiB=6969;RamAvailableMiB=8192;GpuBusy=($scenario -eq 'busy')}
    if ($scenario -eq 'pressure'){$device.GpuFreeMiB=3999}
    if ($scenario -eq 'no-fit'){$device.GpuFreeMiB=5433}
    $voice=if($scenario -in 'busy','coexist','cold','no-fit','cpu'){'qwen'}else{'piper'}
    $where=if($scenario -eq 'cpu'){'cpu'}else{'gpu'}
    $combo=@{Voice=$voice;Where=$where;Translator=$llama;Id='test'}
    $failed=$false
    try { $used=Use-Combo $combo $options $installed 1 }
    catch {
        if ($_.Exception.Message -notmatch 'tarjeta|Cierre solicitado|fallo simulado|Ningun traductor') { throw }
        $failed=$true
        if (!$sync.Stopping) {
            $fallback=New-BasicCombo -Translators $installed
            $used=Use-Combo $fallback $options $installed 1
        }
    }
    $ok=$scenario -in 'normal','coexist','cpu'
    Confirm-Route ($failed -eq (!$ok)) "decision $scenario"
    Confirm-Route ($stats.Starts -eq [int]($ok -or $scenario -eq 'error')) "arranque $scenario"
    Confirm-Route ($stats.Basic -eq [int](!$ok -and !$sync.Stopping)) "basico $scenario"
    if (!$ok -and !$sync.Stopping) {
        Confirm-Route ($used.Where -eq 'cpu' -and $used.Translator.Engine -eq 'bergamot') "CPU $scenario"
        if ($scenario -ne 'still-running') { Confirm-Route (!$sync.QwenHold) "reserva $scenario" }
    }
}
"OK $script:checks controles de coordinacion, 11 escenarios"
