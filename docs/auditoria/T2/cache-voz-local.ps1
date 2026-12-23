# Solo memoria. Extrae la entrega del trabajador y simula el disco y el motor.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
. "$root/lib/ReadAloud.Cache.ps1"
$errors = $null
$tree = [Management.Automation.Language.Parser]::ParseFile("$root/read_aloud_daemon.ps1",[ref]$null,[ref]$errors)
if ($errors.Count) { throw $errors[0] }
$node = $tree.Find({param($n)
    $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Send-SynthDone'
},$true)
. ([scriptblock]::Create($node.Extent.Text))
function Get-WavDuration { param($Path) return $duration }
function Get-QwenVoiceRevision { param($Directory) return $revision }
function Save-AudioToCache { param($Wav,$CacheDir,$Key) $saved.Add($Key) }
$saved = [Collections.Generic.List[string]]::new()
$sync = @{ SynthDone=[Collections.Queue]::new() }
$job = @{ Index=0;Generation=1;Wav='example.wav';Lang='es';Text='Texto.' }
$cfg = @{ Qwen=@{ Dirs=@{es='a'};Revisions=@{a='v1';b='v1'} }
          AudioCache=@{Minutes=1;Dir='dummy'};Models=@{es='example.onnx'} }
$revision = 'v1'
$duration = 1
$old = Get-SynthAudioKey $cfg qwen es $job.Text
if (!$old) { throw 'missing key' }
foreach ($case in 'normal','changed','late','substituted','cancelled','empty','new','piper','unknown') {
    $saved.Clear()
    $duration = if ($case -eq 'empty') { 0 } else { 1 }
    $cfg.Qwen.Dirs.es = if ($case -eq 'late') { 'b' } else { 'a' }
    $revision = if ($case -in 'changed','new') { 'v2' } else { 'v1' }
    $cfg.Qwen.Revisions.a = if ($case -eq 'new') { 'v2' } else { 'v1' }
    $engine = if ($case -eq 'piper') { 'piper' } else { 'qwen' }
    $metrics = switch ($case) {
        'cancelled' { @{cancelado=$true;voz_sustituida=@()} }
        'unknown' { @{} }
        default { @{voz_sustituida=@()} }
    }
    $cacheable = Test-QwenCacheAdmission $metrics 0 a a
    Send-SynthDone -Job $job -Ok $true -ErrorText '' -Engine $engine -Cacheable $cacheable -SentVoice a -Substituted ($case -eq 'substituted')
    $notice = $sync.SynthDone.Dequeue()
    if ($notice.Ok -ne ($case -ne 'empty')) { throw "delivery $case" }
    if ($saved.Count -ne [int]($case -in 'normal','new','piper')) { throw "cache $case" }
    if ($saved.Count -and (($saved[0] -eq $old) -ne ($case -eq 'normal'))) { throw "key $case" }
}
'OK 9 casos de cache'
