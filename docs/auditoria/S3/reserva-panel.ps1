# Prueba local de la duracion contigua. Sin dispositivo ni modelos.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
. "$root/lib/ReadAloud.Player.ps1"
. "$root/lib/ReadAloud.Reading.ps1"
$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile("$root/read_aloud_daemon.ps1",[ref]$null,[ref]$errors)
if ($errors.Count) { throw $errors[0] }
foreach ($name in 'Update-Offsets','Set-ChunkFailure','Request-ChunkRepair') {
    $fn=$ast.Find({ param($n)
        $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name
    },$true)
    . ([scriptblock]::Create($fn.Extent.Text))
}
function Get-PreviousDuration {
    $duration=0.0
    foreach ($chunk in $state.Chunks) {
        if (!$chunk.Ready) { break }
        $duration += $chunk.Duration
    }
    return $duration
}
$state=@{Chunks=[Collections.Generic.List[object]]::new();Generation=1;AudioWait=$null}
Update-Offsets
if ($state.Total -ne 0 -or $state.ReadyDuration -ne 0) { throw 'lista vacia' }
foreach ($i in 0..7) {
    $state.Chunks.Add(@{ Index=$i;Ready=$false;Duration=0.5+$i;RepairCount=0;Offset=0;Wav="a$i.wav"
                         Retired=[Collections.Generic.List[string]]::new() })
}
foreach ($mask in 0..255) {
    foreach ($c in $state.Chunks) { $c.Ready=[bool]($mask -band (1 -shl $c.Index)) }
    Update-Offsets
    if ($state.ReadyDuration -ne (Get-PreviousDuration) -or $state.Total -ne 32.0) { throw "mascara $mask" }
}
if ((Update-ChunkOffsets $state.Chunks) -ne $state.Total) { throw 'firma anterior' }
$paths=@{TmpDir=$root}
$sync=@{SynthJobs=[Collections.Queue]::new();SynthSignal=[Threading.AutoResetEvent]::new($false)}
try {
    Request-ChunkRepair $state.Chunks[5]
    if ($state.ReadyDuration -ne 12.5) { throw 'reparacion manual' }
    Set-ChunkFailure $state.Chunks[2]
    if ($state.ReadyDuration -ne 2.0) { throw 'fallo de apertura' }
    $state.Chunks[5].Ready=$true
    Update-Offsets
    if ($state.ReadyDuration -ne 2.0) { throw 'hueco' }
    $state.Chunks[2].Ready=$true
    $state.Chunks[2].Duration=1.5
    Update-Offsets
    if ($state.ReadyDuration -ne 31.0) { throw 'duracion corregida' }
} finally { $sync.SynthSignal.Dispose() }
$state.Chunks.Clear()
foreach ($i in 1..1000) { $state.Chunks.Add(@{Ready=$true;Duration=0.25;Offset=0}) }
Update-Offsets
if ($state.ReadyDuration -ne 250) { throw 'documento largo' }
$clock=[Diagnostics.Stopwatch]::StartNew()
foreach ($i in 1..250) { $before=Get-PreviousDuration }
$cost=$clock.Elapsed.TotalMilliseconds
$clock.Restart()
foreach ($i in 1..250) { $after=$state.ReadyDuration }
if ($before -ne $after) { throw 'duracion distinta' }
"OK 256 combinaciones y recuperacion. 250 consultas de 1000 piezas: $([math]::Round($cost,2)) ms / $([math]::Round($clock.Elapsed.TotalMilliseconds,2)) ms"
