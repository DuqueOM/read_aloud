# Prueba de eventos en memoria. Sin WPF, audio, procesos hijos ni Pester.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
. "$root/lib/ReadAloud.Reading.ps1"
$errors = $null
$tree = [Management.Automation.Language.Parser]::ParseFile("$root/read_aloud_daemon.ps1",[ref]$null,[ref]$errors)
if ($errors.Count) { throw $errors[0] }
foreach ($name in 'Toggle-Playback','Start-AudioWait','Start-Chunk','Switch-ToPreloaded','Complete-TranslationReading','New-AudioWaitCounts','Measure-FirstProgress','Complete-Playback') {
    $fn = $tree.Find({param($n)
        $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name
    },$true)
    if (!$fn) { throw $name }
    . ([scriptblock]::Create($fn.Extent.Text))
}
$node = $tree.Find({param($n)
    $n -is [Management.Automation.Language.InvokeMemberExpressionAst] -and
    $n.Member.Value -eq 'add_MediaEnded' -and $n.Expression.Extent.Text -eq '$instancia'
},$true)
$ended = $node.Arguments[0].ScriptBlock.GetScriptBlock()
function New-FakePlayer {
    $p = [pscustomobject]@{Plays=0;Opens=0;Source=$null;Position=[timespan]::Zero;Volume=1;SpeedRatio=1}
    $p | Add-Member ScriptMethod Pause {}
    $p | Add-Member ScriptMethod Stop {}
    $p | Add-Member ScriptMethod Open {param($path) $this.Opens++; $this.Source=$path}
    $p | Add-Member ScriptMethod Play { $this.Plays++ }
    return $p
}
function Get-ActivePlayer { $players[$state.Active] }
function Get-IdlePlayer { $players[1-$state.Active] }
function Find-Settle { if ($script:preparing) { return @{Mode="sonar"} } }
function Stop-Settle {}
function Suspend-Settle {}
function Test-SettleNeeded { $false }
function Set-PlayIcon {}
function Write-ActionEvent {}
function Write-AudioWaitSummary {}
function Update-ModeBadge {}
function Open-NextChunk {}
function Test-PlayerAutoClose { $true }
function Stop-Playback { $state.Closed=$true }
function Update-TranslateButtons {}
function Restore-PlayerCorner {}
function Write-DaemonLog {}
function Write-Event {}
function Get-ReadingMs { $script:nowMs }
function Resume-ActivePlayer { throw 'No debe volver a sonar el anterior' }
function Complete-AudioWait { $state.AudioWait=$null }
function Request-ChunkRepair { $state.Repairs++ }
$script:checks=0
function Confirm-Result($ok,$case) { if (!$ok) { throw $case }; $script:checks++ }
function Reset-Case {
    $script:players=@((New-FakePlayer),(New-FakePlayer))
    $script:settled=@($null,$null)
    $script:sync=@{Priority=-1;PriorityGen=0;PriorityJump=$false;SynthSignal=[Threading.AutoResetEvent]::new($false)}
    $script:speed=1
    $script:volume=1
    $script:state=@{Active=0;PlayIndex=0;PreloadIndex=-1;IsPlaying=$true;WaitingForNext=$false
        Finished=$false;WaitTarget = -1; WaitExtra = 0.0;AudioWait=$null;Translation=$null;Repairs=0
        Chunks=@(@{Wav='C:\a.wav';Ready=$true},@{Wav='C:\b.wav';Ready=$true})}
    $players[0].Source=[uri]$state.Chunks[0].Wav
}
foreach($loaded in $true,$false) {
    Reset-Case
    if ($loaded) { $state.PreloadIndex=1; $players[1].Source=[uri]$state.Chunks[1].Wav }
    Toggle-Playback
    & $ended $players[0] $null
    & $ended $players[0] $null
    Confirm-Result (!$state.IsPlaying -and $state.WaitTarget -eq 1 -and $state.WaitingForNext) 'pausa al cambiar'
    Confirm-Result (($players.Plays -join ',') -eq '0,0' -and ($players.Opens -join ',') -eq '0,0') 'sin inicio prematuro'
    Toggle-Playback
    Confirm-Result ($state.IsPlaying -and $state.PlayIndex -eq 1 -and !$state.WaitingForNext) 'reanudar en la siguiente'
    if ($loaded) {
        Confirm-Result ($players[1].Plays -eq 1 -and $players[1].Opens -eq 0) 'aprovechar precarga'
    } else {
        Confirm-Result ($players[0].Opens -eq 1 -and $players[0].Source.LocalPath -eq $state.Chunks[1].Wav) 'apertura unica'
    }
    & $ended $players[0] $null
    if ($loaded) { Confirm-Result (!$state.Finished) 'evento antiguo' }
}
Reset-Case
$state.Chunks[1].Ready=$false
Toggle-Playback
& $ended $players[0] $null
Confirm-Result (!$state.AudioWait.Clock.IsRunning) 'no contar pausa al esperar'
Toggle-Playback
Confirm-Result ($state.AudioWait.Clock.IsRunning -and $state.WaitingForNext) 'espera activa'
Toggle-Playback
Confirm-Result (!$state.AudioWait.Clock.IsRunning) 'segunda pausa'
$state.Chunks[1].AudioFailed=$true
Toggle-Playback
Confirm-Result ($state.Repairs -eq 1 -and $state.AudioWait.Clock.IsRunning) 'reparar al seguir'
Reset-Case
$state.Chunks=@()
$state.PlayIndex=-1
$state.Translation=@{Done=$false}
Start-AudioWait 0 arranque
Toggle-Playback
Confirm-Result (!$state.IsPlaying -and !$state.AudioWait.Clock.IsRunning) 'pausa antes del primer bloque'
Toggle-Playback
Confirm-Result ($state.IsPlaying -and $state.AudioWait.Clock.IsRunning) 'reanudar antes del primer bloque'
Reset-Case
$state.Chunks=@($state.Chunks[0])
$state.Translation=@{Done=$false}
Toggle-Playback
& $ended $players[0] $null
Confirm-Result ($state.WaitingForNext -and !$state.AudioWait.Clock.IsRunning) 'entre traducciones'
Toggle-Playback
Confirm-Result ($state.IsPlaying -and $state.AudioWait.Clock.IsRunning) 'reanudar traduccion'
Reset-Case
& $ended $players[0] $null
Confirm-Result ($state.PlayIndex -eq 1 -and $state.IsPlaying -and $players[0].Opens -eq 1) 'sin pausa'
foreach ($pause in $true,$false) {
    Reset-Case
    $state.Chunks=@($state.Chunks[0])
    if ($pause) { Toggle-Playback }
    & $ended $players[0] $null
    Confirm-Result ($state.Finished -and [bool]$state.Closed -eq (!$pause)) 'cierre de lectura'
    Reset-Case
    $state.Chunks=@($state.Chunks[0])
    $state.Translation=@{Done=$false}
    & $ended $players[0] $null
    if ($pause) { Toggle-Playback }
    Complete-TranslationReading @{Text='Texto.'}
    Confirm-Result ($state.Finished -and [bool]$state.Closed -eq (!$pause)) 'cierre de traduccion'
}
Reset-Case
$state.PlayIndex=-1
$state.Chunks[0].Ready=$false
Start-AudioWait 0 arranque
$timer=$state.AudioWait.Clock
Toggle-Playback
Toggle-Playback
Confirm-Result ($state.IsPlaying -and $timer.IsRunning -and [object]::ReferenceEquals($timer,$state.AudioWait.Clock)) 'mismo reloj'
Reset-Case
$state.IsPlaying=$false
Start-AudioWait 1 salto
Confirm-Result (!$state.AudioWait.Clock.IsRunning) 'salto en pausa'
$script:translationPromptOpen=$true
$state.WaitTarget=1
$state.Chunks[1].Ready=$false
Toggle-Playback
Confirm-Result (!$state.AudioWait.Clock.IsRunning) 'no cobrar el dialogo'
$script:translationPromptOpen=$false
Reset-Case
$state.Generation=7
$state.AudioWaits=New-AudioWaitCounts 7
$script:nowMs=120
Measure-FirstProgress
Confirm-Result ($null -eq $state.AudioWaits.FirstProgressMs) 'posicion cero'
$players[0].Position=[timespan]::FromMilliseconds(20)
$script:preparing=$true
Measure-FirstProgress
Confirm-Result ($null -eq $state.AudioWaits.FirstProgressMs) 'arranque mudo'
$script:preparing=$false
$players[0].Source=[uri]'C:\anterior.wav'
Measure-FirstProgress
Confirm-Result ($null -eq $state.AudioWaits.FirstProgressMs) 'origen antiguo'
$players[0].Source=[uri]$state.Chunks[0].Wav
$state.PendingSeek=0
Measure-FirstProgress
Confirm-Result ($null -eq $state.AudioWaits.FirstProgressMs) 'posicion pendiente'
$state.PendingSeek=$null
$state.Generation=8
Measure-FirstProgress
Confirm-Result ($null -eq $state.AudioWaits.FirstProgressMs) 'otra lectura'
$state.Generation=7
Measure-FirstProgress
$script:nowMs=420
Measure-FirstProgress
Confirm-Result ($state.AudioWaits.FirstProgressMs -eq 120) 'una sola vez'
$state.AudioWaits=New-AudioWaitCounts 7
Toggle-Playback
$state.IsPlaying=$true
Measure-FirstProgress
Confirm-Result ($null -eq $state.AudioWaits.FirstProgressMs) 'descartar inicio interrumpido'
"OK $script:checks controles de pausa y posicion"
