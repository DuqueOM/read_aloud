# El reproductor de archivos, respaldo del audio continuo: el planificador y los
# eventos del residente con WAV reales en disco, sin altavoces.
param([string]$Root = (Resolve-Path "$PSScriptRoot/../../..").Path)
$ErrorActionPreference = 'Stop'
. "$root/lib/ReadAloud.Player.ps1"
. "$root/lib/ReadAloud.Core.ps1"
. "$root/lib/ReadAloud.Reading.ps1"
$errors=$null
$tree=[Management.Automation.Language.Parser]::ParseFile("$root/read_aloud_daemon.ps1",[ref]$null,[ref]$errors)
if ($errors.Count) { throw $errors[0] }
foreach($name in 'Test-AlternateVoice','Update-Offsets','Add-ReadingChunk','Start-Settle','Stop-Settle','Find-Settle','Suspend-Settle','Get-GlobalPosition','Get-ActivePosition','Get-PlayerSlot','Open-NextChunk','Start-Chunk','Switch-ToPreloaded','Toggle-Playback','Resume-ActivePlayer','Complete-Playback'){
    $fn=$tree.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)
    . ([scriptblock]::Create($fn.Extent.Text))
}
$events=@{}
foreach($name in 'add_MediaEnded','add_MediaFailed','add_MediaOpened'){
    $node=$tree.Find({param($n) $n -is [Management.Automation.Language.InvokeMemberExpressionAst] -and $n.Member.Value -eq $name -and $n.Expression.Extent.Text -eq '$instancia'},$true)
    $events[$name]=$node.Arguments[0].ScriptBlock.GetScriptBlock()
}
function Get-ActivePlayer { $players[$state.Active] }
function Get-IdlePlayer { $players[1-$state.Active] }
$script:settling=[Collections.Generic.List[object]]::new()
$relojAsentar=[Diagnostics.Stopwatch]::new()
function Update-ModeBadge {}
function Write-ActionEvent {}
function Write-DaemonLog {}
function Set-PlayIcon {}
function New-PlayerDouble {
    $p=[pscustomobject]@{Source=$null;Opens=0;Plays=0;Position=[timespan]::Zero;SpeedRatio=1;Volume=1}
    $p|Add-Member ScriptMethod Open {param($url) $this.Source=$url; $this.Opens++}
    $p|Add-Member ScriptMethod Play { $this.Plays++ }
    $p|Add-Member ScriptMethod Stop {}
    $p|Add-Member ScriptMethod Pause {}
    $p|Add-Member ScriptMethod Close { $this.Source=$null }
    return $p
}
function Check-Result($ok,$label){ if(!$ok){throw $label}; $script:checks++ }
$script:checks=0
$script:volume=1
$script:speed=1
$script:settled=@($null,$null)
$script:pcmOutput=$false
$settings=@{SkipSeconds=10}
$dir=[IO.Path]::Combine([IO.Path]::GetTempPath(),('ra-check-'+[guid]::NewGuid().ToString('N')))
[void][IO.Directory]::CreateDirectory($dir)
$paths=@{TmpDir=$dir}
$chunks=@()
try {
    foreach($i in 0..5){
        $path=Join-Path $dir "$i.wav"
        $w=[IO.BinaryWriter]::new([IO.File]::Create($path))
        try {
            $w.Write([Text.Encoding]::ASCII.GetBytes('RIFF')); $w.Write([int]48036)
            $w.Write([Text.Encoding]::ASCII.GetBytes('WAVEfmt ')); $w.Write([int]16)
            $w.Write([int]65537); $w.Write([int]24000); $w.Write([int]48000); $w.Write([int]1048578)
            $w.Write([Text.Encoding]::ASCII.GetBytes('data')); $w.Write([int]48000)
            $data=[byte[]]::new(48000)
            $data[0]=$i+1; $data[47998]=100+$i
            $w.Write($data)
        } finally { $w.Dispose() }
        $chunks+=[pscustomobject]@{Wav=$path;Index=$i;Duration=1;Offset=$i;Lang='es';Engine='qwen';Ready=$true
            AudioFailed=$false;AlternateVoice=$false;Retired=[Collections.Generic.List[string]]::new()}
    }
    $players=@((New-PlayerDouble),(New-PlayerDouble))
    $state=@{Estimates=(New-ReadingEstimates);Active=0;PlayIndex=0;PreloadIndex=-1;Chunks=$chunks;WaitingForNext=$false;IsPlaying=$true
        WaitTarget = -1; WaitExtra = 0.0;ActivePcm=$null;Finished=$false;PendingSeek=$null}
    $players[0].Source=[uri]$chunks[0].Wav
    Open-NextChunk
    Check-Result ($state.PreloadIndex -eq 1 -and $players[1].Source.LocalPath -eq $chunks[1].Wav) 'precarga'
    & $events.add_MediaOpened $players[1] $null
    & $events.add_MediaEnded $players[0] $null
    Check-Result ($state.PlayIndex -eq 1 -and $state.PreloadIndex -eq 2 -and $players[1].Plays -eq 1) 'relevo'
    $players[1].Position=[timespan]::FromSeconds(0.5)
    Check-Result ((Get-GlobalPosition) -eq 1.5) 'reloj'
    Toggle-Playback
    Check-Result (!$state.IsPlaying -and (Get-ActivePosition) -eq 0.5) 'pausa'
    Toggle-Playback
    Check-Result ($state.IsPlaying -and $players[1].Opens -eq 1) 'continuar'
    Start-Chunk -Index 3 -Offset 0.3 -AutoPlay $false
    Check-Result (!$state.ActivePcm -and $state.PendingSeek -eq 0.3 -and (Get-ActivePlayer).Source.LocalPath -eq $chunks[3].Wav) 'salto'
    # Un MediaPlayer recien abierto suena al ponerle la velocidad, salvo si se pauso.
    $real=New-PlayerDouble
    $real|Add-Member NoteProperty Suena $false
    $real|Add-Member NoteProperty Pausado $false
    $real.PSObject.Properties.Remove('SpeedRatio')
    $real|Add-Member ScriptProperty SpeedRatio {1} {if(!$this.Pausado){$this.Suena=$true}}
    $real|Add-Member -Force ScriptMethod Play {$this.Suena=$true;$this.Pausado=$false}
    $real|Add-Member -Force ScriptMethod Pause {$this.Suena=$false;$this.Pausado=$true}
    $antes=$players[$state.Active];$players[$state.Active]=$real
    foreach($suena in $false,$true){
        $real.Suena=$false;$real.Pausado=$false
        Start-Chunk -Index 3 -Offset 0.3 -AutoPlay $suena
        & $events.add_MediaOpened $real $null
        Check-Result ($real.Suena -eq $suena -and $real.Position.TotalSeconds -eq 0.3) "abrir en el punto, sonando=$suena"
    }
    $players[$state.Active]=$antes
    $state.IsPlaying=$true
    foreach($speedCase in 0.9,1.25){
        $script:speed=$speedCase
        Start-Chunk -Index 0
        $state.PendingSeek=$null
        Open-NextChunk
        $idle=Get-IdlePlayer
        & $events.add_MediaOpened $idle $null
        Check-Result ($idle.Volume -eq 0 -and $idle.SpeedRatio -eq $speedCase) "precarga $speedCase"
        & $events.add_MediaEnded (Get-ActivePlayer) $null
        Toggle-Playback
        Check-Result (!$state.IsPlaying -and $idle.Position.TotalSeconds -eq 0) 'pausa durante arranque'
        Toggle-Playback
        $r=Find-Settle -Slot $state.Active
        Check-Result ($r.Mode -eq 'sonar' -and $r.Target -eq 0) 'reanudar al comienzo'
        Stop-Settle
    }
    # Recorrido de 144 fragmentos y sus 143 cambios de frase.
    $base=$chunks
    $chunks=@()
    foreach($i in 0..143){
        $chunk=$base[$i%6].PSObject.Copy()
        $chunk.Index=$i
        $chunk.Offset=$i
        $chunks+=$chunk
    }
    $state.Chunks=$chunks
    $script:speed=1
    $players=@((New-PlayerDouble),(New-PlayerDouble))
    $state.Active=0
    Start-Chunk -Index 0
    & $events.add_MediaOpened $players[0] $null
    $ticks=[Collections.Generic.List[double]]::new()
    for($i=0;$i -lt 144;$i++){
        $active=Get-ActivePlayer
        $active.Position=[timespan]::FromSeconds(0.5)
        Check-Result ($state.PlayIndex -eq $i -and (Get-GlobalPosition) -eq ($i+0.5)) "linea de tiempo $i"
        if ($i -lt 143) {
            $watch=[Diagnostics.Stopwatch]::StartNew()
            & $events.add_MediaEnded $active $null
            $ticks.Add($watch.Elapsed.TotalMilliseconds)
        }
    }
    $opens=$players[0].Opens+$players[1].Opens
    Check-Result ($opens -eq 144 -and $state.PlayIndex -eq 143) 'numero de aperturas'
    $sorted=@($ticks | Sort-Object)
    "144 frases, $opens aperturas, p95 de relevo simulado $([math]::Round($sorted[[math]::Ceiling($sorted.Count*0.95)-1],2)) ms"
    $chunks=$base
    # Plan real, cola de produccion, control de duracion y pausas del pulso del residente.
    . "$root/lib/ReadAloud.Text.ps1"
    . "$root/lib/ReadAloud.Cache.ps1"
    function Write-ChunkEvent {}
    $code=$tree.Extent.Text
    $begin=$code.IndexOf('# 2. Fragmentos recien sintetizados.')
    $end=$code.IndexOf('# 2b. Lo que sale del hilo de traduccion.')
    if ($begin -lt 0 -or $end -le $begin) { throw 'pulso no localizado' }
    $pulse=[scriptblock]::Create($code.Substring($begin,$end-$begin))
    $text=& "$PSScriptRoot/../S0-sample.ps1"
    $engines=@{es='piper';en='piper'}
    $plan=Build-SpeechPlan -Text $text -Requested Auto -Engines $engines
    $synthConfig=@{AudioCache=@{Minutes=0}}
    $sync=@{SynthJobs=[Collections.Queue]::new(); SynthDone=[Collections.Concurrent.ConcurrentQueue[object]]::new()}
    $state.Chunks=[Collections.Generic.List[object]]::new()
    $state.Generation=44
    $state.PlayIndex=-1
    $state.ActivePcm=$null
    $state.Active=0
    $players=@((New-PlayerDouble),(New-PlayerDouble))
    try {
        foreach($item in $plan.Chunks){ [void](Add-ReadingChunk $item -Fresh) }
        Check-Result ($sync.SynthJobs.Count -eq 144) 'plan a cola'
        while($sync.SynthJobs.Count){
            $job=$sync.SynthJobs.Dequeue()
            [IO.File]::Copy($base[$job.Index%6].Wav,$job.Wav)
            $job.Ok=$true
            $job.Engine='piper'
            $sync.SynthDone.Enqueue($job)
        }
        # El calculo de los tiempos puede quedar para un pulso posterior.
        $limite=[Diagnostics.Stopwatch]::StartNew()
        while(($sync.SynthDone.Count -or $state.Estimates.Dirty) -and $limite.Elapsed.TotalSeconds -lt 60) { & $pulse }
        Check-Result ($state.ReadyDuration -ge 144 -and $state.ReadyDuration -eq $state.Total) 'reserva completa'
        Start-Chunk -Index 0
        & $events.add_MediaOpened $players[0] $null
        foreach($item in $state.Chunks){
            $active=Get-ActivePlayer
            $active.Position=[timespan]::FromSeconds(0.2)
            Check-Result ($item.Ready -and $state.PlayIndex -eq $item.Index -and
                [math]::Abs((Get-GlobalPosition)-$item.Offset-0.2) -lt 0.00001) "plan a panel $($item.Index)"
            if($item.Index -lt 143){
                & $events.add_MediaEnded $active $null
            }
        }
        $opens=$players[0].Opens+$players[1].Opens
        Check-Result ($opens -eq 144 -and $state.ReadyDuration -eq $state.Total) 'una apertura por frase'
        "Plan a reloj, 144 frases, $opens aperturas, $([math]::Round($state.Total,4)) s con pausas"
    } finally {
        foreach($item in $state.Chunks){
            foreach($tmp in $item.Retired){ [IO.File]::Delete($tmp) }
            [IO.File]::Delete($item.Wav)
        }
    }
    "OK $script:checks controles del respaldo"
} finally {
    foreach($chunk in $chunks){
        foreach($tmp in $chunk.Retired){ [IO.File]::Delete($tmp) }
        [IO.File]::Delete($chunk.Wav)
    }
    [IO.Directory]::Delete($dir,$false)
}
