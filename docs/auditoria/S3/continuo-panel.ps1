# Las funciones y los eventos del residente con un flujo continuo simulado.
param([string]$Root = (Resolve-Path "$PSScriptRoot/../../..").Path)
$ErrorActionPreference = 'Stop'
. "$Root/lib/ReadAloud.Player.ps1"
. "$Root/lib/ReadAloud.Reading.ps1"
$errors = $null
$tree = [Management.Automation.Language.Parser]::ParseFile("$Root/read_aloud_daemon.ps1", [ref]$null, [ref]$errors)
if ($errors.Count) { throw $errors[0] }
foreach ($name in 'Set-AudioOutput', 'Add-LiveChunks', 'Get-ActivePlayer', 'Get-IdlePlayer', 'Get-PlayerSlot', 'Find-Settle', 'Stop-Settle',
    'Start-Settle', 'Suspend-Settle', 'Step-PcmPosition', 'Get-GlobalPosition', 'Get-ActivePosition', 'Update-Offsets', 'Open-NextChunk', 'Start-Chunk', 'Start-RestOfChunk',
    'Switch-ToPreloaded', 'Invoke-Seek', 'Toggle-Playback', 'Resume-ActivePlayer', 'Update-SettleForSpeed', 'Complete-Playback') {
    $fn = $tree.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true)
    . ([scriptblock]::Create($fn.Extent.Text))
}
$events = @{}
foreach ($name in 'add_MediaEnded', 'add_MediaFailed', 'add_MediaOpened') {
    $node = $tree.Find({ param($n) $n -is [Management.Automation.Language.InvokeMemberExpressionAst] -and $n.Member.Value -eq $name -and $n.Expression.Extent.Text -eq '$instancia' }, $true)
    $events[$name] = $node.Arguments[0].ScriptBlock.GetScriptBlock()
}
foreach ($name in 'Update-ModeBadge', 'Write-ActionEvent', 'Write-DaemonLog', 'Set-PlayIcon', 'Complete-AudioWait', 'Set-ChunkFailure', 'Write-AudioWaitSummary',
    'Stop-UselessGroup', 'Stop-Playback', 'Request-ChunkRepair') { Set-Item "function:$name" {} }
function Test-PlayerAutoClose { $false }
function Start-AudioWait { param($Index, $Kind) $state.AudioWait = $Kind }
function ConvertTo-EventNumber { param($a) $a }
$relojAsentar = New-Object Diagnostics.Stopwatch
function New-Double([bool]$Live) {
    $p = [pscustomobject]@{ Source = $null; Opens = 0; Plays = 0; Position = [timespan]::Zero; SpeedRatio = 1.0; Volume = 1.0; LastError = 'prueba'; Reopens = 0
        Playing = $false; Files = (New-Object Collections.Generic.List[string]); Length = 0.0; Refuse = $false; Live = $Live }
    $p | Add-Member ScriptMethod Open { param($u) $this.Source = $u; $this.Opens++; $this.Files.Clear(); $this.Files.Add($u.LocalPath); $this.Length = 1.0; $this.Position = [timespan]::Zero; $this.Playing = $false }
    $p | Add-Member ScriptMethod Append { param($f) if ($this.Refuse) { return -1.0 }; $at = $this.Length; $this.Files.Add($f); $this.Length += 1.0; return $at }
    $p | Add-Member ScriptMethod Play { $this.Plays++; $this.Playing = $true }
    $p | Add-Member ScriptMethod Pause { $this.Playing = $false }
    $p | Add-Member ScriptMethod Stop { $this.Playing = $false; $this.Position = [timespan]::Zero }
    $p | Add-Member ScriptMethod Close { $this.Source = $null; $this.Playing = $false; $this.Length = 0.0 }
    return $p
}
$script:checks = 0
function Confirm-Result($Ok, $Label) { if (!$Ok) { throw $Label }; $script:checks++ }
function Reset-Case([int]$Count = 8, [int]$Ready = 8) {
    $script:speed = 1.0; $script:volume = 0.8; $script:pcmFailures = 0
    $script:settled = @($null, $null); $script:settling = New-Object Collections.Generic.List[object]
    $script:wpfPlayers = @((New-Double $false), (New-Double $false)); $script:pcmPlayers = @((New-Double $true), (New-Double $true))
    $script:players = $script:wpfPlayers; $script:pcmOutput = $false
    $script:settings = @{ SkipSeconds = 10 }; $script:paths = @{ TmpDir = '' }
    $script:sync = @{ Generation = 1; Priority = -1; PriorityGen = 0; SynthSignal = (New-Object Threading.AutoResetEvent $false) }
    $script:ui = @{ LangBadge = @{ MinWidth = 0; ActualWidth = 1; Text = '' } }
    $list = New-Object Collections.Generic.List[object]
    for ($i = 0; $i -lt $Count; $i++) {
        $list.Add([pscustomobject]@{ Wav = "C:\x\$i.wav"; Index = $i; Duration = 1.0; Offset = [double]$i; Ready = ($i -lt $Ready); AudioFailed = $false; Retired = @(); PauseAfter = 0; Estimate = 1.0 })
    }
    $script:state = [pscustomobject]@{ Active = 0; PlayIndex = -1; PreloadIndex = -1; ActivePcm = $null; Chunks = $list
        WaitingForNext = $false; WaitTarget = -1; WaitExtra = 0.0; PendingSeek = $null; IsPlaying = $true; Finished = $false; AudioWait = $null; AudioWaits = $null; Translation = $null; Plan = $null; Estimates = (New-ReadingEstimates)
        Total = [double]$Count; ReadyDuration = 0.0; Generation = 1; IsSeeking = $false }
    Set-AudioOutput $true
}
function Start-Case { Start-Chunk -Index 0; & $events.add_MediaOpened (Get-ActivePlayer) $null }
function Step-To([double]$Seconds) { (Get-ActivePlayer).Position = [timespan]::FromSeconds($Seconds); Step-PcmPosition; Open-NextChunk }

Reset-Case
Confirm-Result ($pcmOutput -and $players[0].Live -and $players[0].Volume -eq 0.8) 'elige el flujo y conserva el volumen'
Start-Case
Confirm-Result ($players[0].Opens -eq 1 -and $state.ActivePcm.Last -eq 3 -and $players[0].Playing) 'suena y anade tres'
Step-To 1.5
Confirm-Result ($state.PlayIndex -eq 1 -and $state.ActivePcm.Last -eq 4 -and (Get-GlobalPosition) -eq 1.5 -and (Get-ActivePosition) -eq 0.5) 'reloj de frase'
Toggle-Playback
Confirm-Result (!$players[0].Playing -and (Get-GlobalPosition) -eq 1.5) 'pausa en el punto'
Toggle-Playback
Confirm-Result ($players[0].Playing -and $players[0].Opens -eq 1 -and (Get-GlobalPosition) -eq 1.5) 'sigue sin reabrir'
foreach ($speed in 0.9, 2.0) {
    $script:speed = $speed; Update-SettleForSpeed
    Confirm-Result ($settling.Count -eq 0) "sin arranque callado a $speed"
}
$script:speed = 1.0
# Saltos dentro y fuera de lo anadido.
Invoke-Seek 3.25
Confirm-Result ($players[0].Opens -eq 1 -and $state.PlayIndex -eq 3 -and (Get-GlobalPosition) -eq 3.25) 'salto dentro del flujo'
Invoke-Seek 0.5
Confirm-Result ($players[0].Opens -eq 1 -and $state.PlayIndex -eq 0 -and (Get-GlobalPosition) -eq 0.5) 'salto atras'
Invoke-Seek 7.5
& $events.add_MediaOpened $players[0] $null
Confirm-Result ($players[0].Opens -eq 2 -and $state.ActivePcm.First -eq 7 -and (Get-GlobalPosition) -eq 7.5) 'salto fuera del flujo'
& $events.add_MediaEnded $players[0] $null
Confirm-Result ($state.Finished -and !$state.IsPlaying) 'final'
# Una frase regenerada no reutiliza el audio viejo que ya estaba anadido.
Reset-Case; Start-Case; Step-To 0.2
$state.Chunks[2].Wav = 'C:\x\nuevo.wav'
Invoke-Seek 2.1
Confirm-Result ($players[0].Opens -eq 2 -and $players[0].Source.LocalPath -eq 'C:\x\nuevo.wav') 'audio regenerado'
# La frase siguiente llega tarde.
Reset-Case 4 1; Start-Case
Confirm-Result ($state.ActivePcm.Last -eq 0) 'nada que anadir'
$state.Chunks[1].Ready = $true; Open-NextChunk
Confirm-Result ($state.ActivePcm.Last -eq 1 -and $players[0].Files.Count -eq 2) 'anade en marcha'
Step-To 1.9
& $events.add_MediaEnded $players[0] $null
Confirm-Result ($state.WaitingForNext -and $state.AudioWait -eq 'frase' -and $state.PlayIndex -eq 1) 'espera la tercera'
$state.Chunks[2].Ready = $true; $state.WaitingForNext = $false; Start-Chunk -Index 2
& $events.add_MediaOpened $players[0] $null
Confirm-Result ($state.PlayIndex -eq 2 -and $players[0].Playing) 'sigue al llegar'
# Final de una frase justo despues de pulsar pausa.
Reset-Case 4 2; Start-Case; Step-To 1.9; Toggle-Playback
& $events.add_MediaEnded $players[0] $null
Confirm-Result ($state.WaitingForNext -and $state.WaitTarget -eq 2 -and !$state.IsPlaying) 'pausa y final a la vez'
# Otra frecuencia: el flujo no la admite y se abre aparte.
Reset-Case; $players[0].Refuse = $true; Start-Case; Open-NextChunk
Confirm-Result ($state.ActivePcm.Full -and $state.ActivePcm.Last -eq 0) 'no insiste'
$players[0].Refuse = $false
& $events.add_MediaEnded $players[0] $null
Confirm-Result ($state.PlayIndex -eq 1 -and $players[0].Opens -eq 2) 'abre la siguiente'
# El dispositivo no vuelve: la misma frase, en el mismo punto, con WPF.
foreach ($playing in $true, $false) {
    Reset-Case; Start-Case; Step-To 2.4
    if (!$playing) { Toggle-Playback }
    $live = $players[0]
    & $events.add_MediaFailed $live $null
    Confirm-Result (!$pcmOutput -and !$players[0].Live -and $null -eq $live.Source -and $pcmFailures -eq 1) 'respaldo'
    Confirm-Result ($state.PlayIndex -eq 2 -and $players[0].Source.LocalPath -eq 'C:\x\2.wav') 'misma frase'
    & $events.add_MediaOpened $players[0] $null
    Confirm-Result ([Math]::Abs((Get-GlobalPosition) - 2.4) -lt 1e-6 -and $players[0].Playing -eq $playing) 'mismo punto y estado'
    # Un aviso atrasado del flujo no toca lo que ya suena.
    & $events.add_MediaEnded $live $null
    Confirm-Result ($state.PlayIndex -eq 2) 'aviso atrasado'
}
# Con el archivo en disco, lo que falta de la frase va en otro que se abre desde
# el principio: el reloj, la pausa, el salto y el relevo siguen igual.
Add-Type -Path "$Root/lib/ReadAloud.Audio.cs"
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('ra-resto-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($tmp)
try {
    $wav = [byte[]](New-Object 'byte[]' 48044)
    [Text.Encoding]::ASCII.GetBytes('RIFF').CopyTo($wav, 0); [BitConverter]::GetBytes(48036).CopyTo($wav, 4); [Text.Encoding]::ASCII.GetBytes('WAVEfmt ').CopyTo($wav, 8)
    [BitConverter]::GetBytes(16).CopyTo($wav, 16); [BitConverter]::GetBytes(65537).CopyTo($wav, 20); [BitConverter]::GetBytes(24000).CopyTo($wav, 24)
    [BitConverter]::GetBytes(48000).CopyTo($wav, 28); [BitConverter]::GetBytes(1048578).CopyTo($wav, 32); [Text.Encoding]::ASCII.GetBytes('data').CopyTo($wav, 36); [BitConverter]::GetBytes(48000).CopyTo($wav, 40)
    [IO.File]::WriteAllBytes("$tmp\2.wav", $wav)
    foreach ($caso in @(@(1.0, $true), @(1.0, $false), @(1.5, $true), @(0.9, $false))) {
        $vel, $playing = $caso
        Reset-Case; $script:speed = $vel; $state.Chunks[2].Wav = "$tmp\2.wav"; Start-Case; Step-To 1.9
        # Ya suena la frase 2 y el pulso aun no lo vio.
        $players[0].Position = [timespan]::FromSeconds(2.4)
        if (!$playing) { Toggle-Playback }
        & $events.add_MediaFailed $players[0] $null
        $w = $players[0]
        Confirm-Result ($w.Source.LocalPath -eq "$tmp\2_resto.wav" -and $state.PlayIndex -eq 2 -and [Math]::Abs((Get-GlobalPosition) - 2.4) -lt 1e-3) "resto a $vel"
        Confirm-Result ((Get-Item "$tmp\2_resto.wav").Length -eq 44 + 28800) 'solo lo que falta'
        & $events.add_MediaOpened $w $null
        Confirm-Result ($w.Position.TotalSeconds -eq 0) 'desde el principio, sin buscar'
        $r = Find-Settle -Slot 0
        if ($vel -ne 1.0 -and $playing) { Confirm-Result ($r.Target -eq 0 -and $r.Mode -eq 'sonar') 'arranque callado en el corte'; Stop-Settle }
        else { Confirm-Result ($w.Playing -eq $playing) 'mismo estado' }
        $w.Position = [timespan]::FromSeconds(0.3); Step-PcmPosition
        Confirm-Result ([Math]::Abs((Get-GlobalPosition) - 2.7) -lt 1e-3 -and $state.PlayIndex -eq 2) 'reloj y palabra sobre la frase entera'
        if (!$playing) { continue }
        Confirm-Result ($state.PreloadIndex -eq 3) 'precarga la siguiente'
        & $events.add_MediaEnded $w $null
        Confirm-Result ($state.PlayIndex -eq 3 -and $null -eq $state.ActivePcm) 'relevo a la frase siguiente'
        # Volver dentro de la frase cortada abre la entera.
        Start-RestOfChunk -Index 2 -Offset 0.6 -AutoPlay $true
        & $events.add_MediaOpened (Get-ActivePlayer) $null
        Invoke-Seek 2.1
        Confirm-Result ((Get-ActivePlayer).Source.LocalPath -eq "$tmp\2.wav" -and [Math]::Abs((Get-GlobalPosition) - 2.1) -lt 1e-6) 'salto atras: la frase entera'
        # Si lo que falta no se puede abrir, la entera en el mismo punto.
        Start-RestOfChunk -Index 2 -Offset 0.6 -AutoPlay $true
        & $events.add_MediaFailed (Get-ActivePlayer) $null
        Confirm-Result ((Get-ActivePlayer).Source.LocalPath -eq "$tmp\2.wav" -and [Math]::Abs((Get-GlobalPosition) - 2.6) -lt 1e-3) 'resto que no abre'
    }
} finally { [IO.Directory]::Delete($tmp, $true) }
# Lectura larga de principio a fin con un solo archivo abierto.
Reset-Case 144 144; Start-Case
for ($i = 0; $i -lt 144; $i++) {
    Step-To ($i + 0.5)
    Confirm-Result ($state.PlayIndex -eq $i -and [Math]::Abs((Get-GlobalPosition) - $i - 0.5) -lt 1e-6) "frase $i"
}
& $events.add_MediaEnded $players[0] $null
Confirm-Result ($state.Finished -and $players[0].Opens -eq 1 -and $players[0].Files.Count -eq 144) 'una apertura para 144 frases'
"OK $script:checks controles del flujo continuo en el residente"
