# Integra el planificador y los eventos del residente con PCM real en disco, sin altavoces.
param([string]$Root = (Resolve-Path "$PSScriptRoot/../../..").Path)
$ErrorActionPreference = 'Stop'
. "$root/lib/ReadAloud.Player.ps1"
. "$root/lib/ReadAloud.Core.ps1"
$errors=$null
$tree=[Management.Automation.Language.Parser]::ParseFile("$root/read_aloud_daemon.ps1",[ref]$null,[ref]$errors)
if ($errors.Count) { throw $errors[0] }
foreach($name in 'Test-AlternateVoice','Update-Offsets','Add-ReadingChunk','Start-Settle','Stop-Settle','Find-Settle','Suspend-Settle','Step-PcmPosition','Get-GlobalPosition','Get-ActivePosition','Get-PlayerSlot','Open-NextChunk','Start-Chunk','Switch-ToPreloaded','Toggle-Playback','Resume-ActivePlayer'){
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
$settings=@{PcmPreload=$true}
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
            AudioFailed=$false;AlternateVoice=$false;PcmAttempted=$false;Retired=[Collections.Generic.List[string]]::new()}
    }
    foreach($change in 'Lang','Engine','AlternateVoice','AudioFailed','Ready','Duration'){
        $save=$chunks[2].$change
        $chunks[2].$change=@{Lang='en';Engine='piper';AlternateVoice=$true;AudioFailed=$true;Ready=$false;Duration=0.75}[$change]
        $chunks[1].PcmAttempted=$false
        Check-Result ($null -eq (New-PcmPreload $chunks 1 $dir 32MB)) $change
        $chunks[2].$change=$save
    }
    $original=[IO.File]::ReadAllBytes($chunks[2].Wav)
    foreach($case in 'rate','tail','short'){
        $bad=$original.Clone()
        if($case -eq 'rate'){
            [BitConverter]::GetBytes([int]16000).CopyTo($bad,24)
            [BitConverter]::GetBytes([int]32000).CopyTo($bad,28)
            $chunks[2].Duration=1.5
        } elseif($case -eq 'tail'){ $bad[40]=1 }
        else { $bad=[byte[]]::new(40) }
        [IO.File]::WriteAllBytes($chunks[2].Wav,$bad)
        $chunks[1].PcmAttempted=$false
        Check-Result ($null -eq (New-PcmPreload $chunks 1 $dir 32MB)) $case
        [IO.File]::WriteAllBytes($chunks[2].Wav,$original)
        $chunks[2].Duration=1
    }
    $chunks[1].PcmAttempted=$false
    Check-Result ($null -eq (New-PcmPreload $chunks 1 $dir 48044)) 'presupuesto'
    $chunks[1].PcmAttempted=$false
    $players=@((New-PlayerDouble),(New-PlayerDouble))
    $state=@{Active=0;PlayIndex=0;PreloadIndex=-1;Chunks=$chunks;WaitingForNext=$false;IsPlaying=$true
        WaitTarget=-1;PcmBytes=0;Finished=$false;PendingSeek=$null}
    $players[0].Source=[uri]$chunks[0].Wav
    Open-NextChunk
    $pack=$state.PreloadPcm
    Check-Result ($null -ne $pack -and $pack.Last -eq 4) 'union de cuatro'
    Check-Result ((Get-WavDuration $pack.Path) -eq 4) 'duracion'
    $joined=[IO.File]::ReadAllBytes($pack.Path)
    foreach($i in 1..4){
        $raw=[IO.File]::ReadAllBytes($chunks[$i].Wav)
        Check-Result ([Convert]::ToBase64String($raw,44,48000) -ceq [Convert]::ToBase64String($joined,44+($i-1)*48000,48000)) "PCM $i"
    }
    & $events.add_MediaOpened $players[1] $null
    & $events.add_MediaEnded $players[0] $null
    Check-Result ($state.PlayIndex -eq 1 -and $state.PreloadIndex -eq 5 -and $players[1].Plays -eq 1) 'relevo'
    foreach($t in 0.2,0.999,1.0,1.25,2.5,3.5){
        $players[1].Position=[timespan]::FromSeconds($t)
        Step-PcmPosition
        Check-Result ($state.PlayIndex -eq 1+[math]::Floor($t)) "frase $t"
        Check-Result ([math]::Abs((Get-GlobalPosition)-1-$t) -lt 0.00001) "tiempo $t"
    }
    Toggle-Playback
    Check-Result (!$state.IsPlaying -and (Get-ActivePosition) -eq 0.5) 'pausa'
    Toggle-Playback
    Check-Result ($state.IsPlaying -and $players[1].Opens -eq 1) 'continuar'
    & $events.add_MediaEnded $players[1] $null
    Check-Result ($state.PlayIndex -eq 5 -and !$state.ActivePcm) 'sin repetir'
    $chunks[1].PcmAttempted=$false
    Start-Chunk -Index 0
    $state.PendingSeek=$null
    Open-NextChunk
    $idle=Get-IdlePlayer
    Check-Result ($null -ne $state.PreloadPcm) 'nueva precarga'
    & $events.add_MediaFailed $idle $null
    Check-Result (!$state.PreloadPcm -and $idle.Source.LocalPath -eq $chunks[1].Wav) 'recuperacion al original'
    Start-Chunk -Index 3 -Offset 0.3 -AutoPlay $false
    Check-Result (!$state.ActivePcm -and $state.PendingSeek -eq 0.3 -and (Get-ActivePlayer).Source.LocalPath -eq $chunks[3].Wav) 'salto'
    foreach($speedCase in 0.9,1.25){
        $script:speed=$speedCase
        $chunks[1].PcmAttempted=$false
        Start-Chunk -Index 0
        $state.PendingSeek=$null
        Open-NextChunk
        $idle=Get-IdlePlayer
        & $events.add_MediaOpened $idle $null
        Check-Result ($idle.Volume -eq 0 -and $idle.SpeedRatio -eq $speedCase) "precarga $speedCase"
        & $events.add_MediaEnded (Get-ActivePlayer) $null
        $idle.Position=[timespan]::FromSeconds(1.4)
        Step-PcmPosition
        Check-Result ($state.PlayIndex -eq 1 -and (Get-ActivePosition) -eq 0) 'ignorar el arranque mudo'
        Toggle-Playback
        Check-Result (!$state.IsPlaying -and $idle.Position.TotalSeconds -eq 0) 'pausa durante arranque'
        Toggle-Playback
        $r=Find-Settle -Slot $state.Active
        Check-Result ($r.Mode -eq 'sonar' -and $r.Target -eq 0) 'reanudar al comienzo'
        Stop-Settle
        $script:settled[$state.Active]=$speedCase
        $idle.Position=[timespan]::FromSeconds(2.62)
        Step-PcmPosition
        Check-Result ($state.PlayIndex -eq 3 -and [math]::Abs((Get-ActivePosition)-0.62) -lt 0.001) 'frase tras cambio'
        & $events.add_MediaFailed $idle $null
        Check-Result (!$state.ActivePcm -and $idle.Source.LocalPath -eq $chunks[3].Wav) 'recuperar la frase activa'
    }
    # Recorrido de 144 fragmentos y sus 143 cambios de frase.
    $base=$chunks
    $chunks=@()
    foreach($i in 0..143){
        $chunk=$base[$i%6].PSObject.Copy()
        $chunk.PcmAttempted=$false
        $chunk.Index=$i
        $chunk.Offset=$i
        $chunks+=$chunk
    }
    $state.Chunks=$chunks
    $state.PcmBytes=0
    $script:speed=1
    $players=@((New-PlayerDouble),(New-PlayerDouble))
    $state.Active=0
    Start-Chunk -Index 0
    & $events.add_MediaOpened $players[0] $null
    $ticks=[Collections.Generic.List[double]]::new()
    for($i=0;$i -lt 144;$i++){
        $active=Get-ActivePlayer
        $begin=if($state.ActivePcm){$state.ActivePcm.First}else{$i}
        $active.Position=[timespan]::FromSeconds($i-$begin+0.5)
        Step-PcmPosition
        Check-Result ($state.PlayIndex -eq $i -and (Get-GlobalPosition) -eq ($i+0.5)) "linea de tiempo $i"
        if ($i -lt 143 -and (!$state.ActivePcm -or $state.ActivePcm.Last -eq $i)) {
            $watch=[Diagnostics.Stopwatch]::StartNew()
            & $events.add_MediaEnded $active $null
            $ticks.Add($watch.Elapsed.TotalMilliseconds)
        }
    }
    $opens=$players[0].Opens+$players[1].Opens
    Check-Result ($opens -eq 37 -and $state.PlayIndex -eq 143) 'numero de aperturas'
    $sorted=@($ticks | Sort-Object)
    "144 frases, $opens aperturas, $($state.PcmBytes) bytes acumulados, p95 de relevo simulado $([math]::Round($sorted[[math]::Ceiling($sorted.Count*0.95)-1],2)) ms"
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
    foreach ($enabled in $false,$true) {
        $settings.PcmPreload=$enabled
        $sync=@{SynthJobs=[Collections.Queue]::new(); SynthDone=[Collections.Concurrent.ConcurrentQueue[object]]::new()}
        $state.Chunks=[Collections.Generic.List[object]]::new()
        $state.Generation=44
        $state.PcmBytes=0
        $state.PlayIndex=-1
        $state.ActivePcm=$null
        $state.PreloadPcm=$null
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
            while($sync.SynthDone.Count) { & $pulse }
            Check-Result ($state.ReadyDuration -ge 144 -and $state.ReadyDuration -eq $state.Total) 'reserva completa'
            Start-Chunk -Index 0
            & $events.add_MediaOpened $players[0] $null
            foreach($item in $state.Chunks){
                $active=Get-ActivePlayer
                $first=if($state.ActivePcm){$state.ActivePcm.First}else{$item.Index}
                $active.Position=[timespan]::FromSeconds($item.Offset-$state.Chunks[$first].Offset+0.2)
                Step-PcmPosition
                Check-Result ($item.Ready -and $state.PlayIndex -eq $item.Index -and
                    [math]::Abs((Get-GlobalPosition)-$item.Offset-0.2) -lt 0.00001) "plan a panel $($item.Index)"
                if($item.Index -lt 143 -and (!$state.ActivePcm -or $state.ActivePcm.Last -eq $item.Index)){
                    & $events.add_MediaEnded $active $null
                }
            }
            $opens=$players[0].Opens+$players[1].Opens
            if ($enabled) {
                Check-Result ($opens -lt $baselineOpens -and $state.Total -eq $baselineSeconds) 'misma duracion, menos aperturas'
            } else {
                $baselineOpens=$opens
                $baselineSeconds=$state.Total
                Check-Result ($opens -eq 144) 'referencia sin precarga PCM'
            }
            "Plan a reloj PCM=$enabled, 144 frases, $opens aperturas, $([math]::Round($state.Total,4)) s con pausas"
        } finally {
            foreach($item in $state.Chunks){
                foreach($tmp in $item.Retired){ [IO.File]::Delete($tmp) }
                [IO.File]::Delete($item.Wav)
            }
        }
    }
    "OK $script:checks controles PCM y eventos"
} finally {
    foreach($chunk in $chunks){
        foreach($tmp in $chunk.Retired){ [IO.File]::Delete($tmp) }
        [IO.File]::Delete($chunk.Wav)
    }
    [IO.Directory]::Delete($dir,$false)
}
