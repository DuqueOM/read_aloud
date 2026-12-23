# Productor de texto y colas locales con sintetizador simulado. Sin modelos.
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot)
. "$root/lib/ReadAloud.Text.ps1"
. "$root/lib/ReadAloud.Cache.ps1"
. "$root/lib/ReadAloud.Player.ps1"
$errors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile("$root/read_aloud_daemon.ps1",[ref]$null,[ref]$errors)
if ($errors.Count) { throw $errors[0] }
foreach ($name in 'Start-Speaking','Add-ReadingChunk') {
    $node = $ast.Find({param($n)
        $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name
    },$true)
    . ([scriptblock]::Create($node.Extent.Text))
}
function Register-SupportUse {}
function Stop-Playback { param([switch]$KeepWindow,$Reason) $state.Chunks.Clear() }
function Stop-UselessGroup {}
function New-AudioWaitCounts {}
function Get-ConfiguredPauses { Get-DefaultPauses }
function Get-ReadingMs { $watch.ElapsedMilliseconds }
function Start-AudioWait {}
function Update-Offsets {}
function Build-TextPanel {}
function Update-ModeBadge {}
function Reset-ReadingBar {}
function Update-TranslateButtons {}
function Show-ReadingWindow {}
function Write-DaemonLog {}
function Write-ReadingEvent {
    param($FirstBatchMs,$PlanMs,$Reused)
    $times.Early=$FirstBatchMs
    $times.Total=$PlanMs
    $times.Reused=$Reused
}
function Copy-AudioFromCache {
    param($Destination)
    if ($state.Chunks.Count -eq $breakAt) { throw 'synthetic abort' }
    return $state.Chunks.Count % $every -eq 0
}
$settings = @{MinChunkChars=25;FirstChunkChars=70;MaxChunkChars=180;FallbackLanguage='es'}
$engines = [hashtable]::Synchronized(@{es='qwen';en='qwen'})
$paths = @{TmpDir=$root}
$synthConfig = @{AudioCache=@{Minutes=10};Qwen=@{VoiceDir='demo'}}
$text = & "$PSScriptRoot/S0-sample.ps1"
$baseline = Build-SpeechPlan -Text $text -Requested Auto -Engines $engines
if ($baseline.Chunks.Count -ne 144) { throw 'fixture' }
foreach ($scenario in 'fresh','mixed','cached','redo','short','abort') {
    $state = @{LastText='';LastTextAt=[datetime]::MinValue;Chunks=[Collections.Generic.List[object]]::new()}
    $sync = @{Generation=1;SynthDone=[Collections.Queue]::new();SynthJobs=[Collections.Queue]::new()
              SynthSignal=[Threading.AutoResetEvent]::new($false)}
    $times = @{}
    $every = if ($scenario -eq 'mixed') { 3 } elseif ($scenario -in 'cached','redo') { 1 } else { 999 }
    $breakAt = if ($scenario -eq 'abort') { 14 } else { -1 }
    $target = if ($scenario -eq 'redo') { @{Text=$baseline.Chunks[2].Text;Lang=$baseline.Chunks[2].Lang;Index=2} }
    $inputText = if ($scenario -eq 'short') { 'Una sola frase para el control.' } else { $text }
    $watch = [Diagnostics.Stopwatch]::StartNew()
    try {
        Start-Speaking -Text $inputText -Requested Auto -RedoChunk $target
        if ($scenario -eq 'abort') { throw 'failure not propagated' }
        $count = if ($scenario -eq 'short') { 1 } else { 144 }
        if ($state.Chunks.Count -ne $count -or $sync.SynthDone.Count + $sync.SynthJobs.Count -ne $count) { throw "count $scenario" }
        if ($times.Reused -ne $sync.SynthDone.Count) { throw 'cache' }
        if ($scenario -eq 'redo' -and ($sync.SynthJobs.Count -ne 1 -or $sync.SynthJobs.Peek().Index -ne 2)) { throw 'redo' }
        if ($scenario -in 'fresh','mixed') {
            if ($null -eq $times.Early -or $times.Early -gt $times.Total) { throw 'late' }
        } elseif ($null -ne $times.Early) { throw 'unexpected early signal' }
        if ($count -gt 1) {
            for ($i=0;$i -lt $count;$i++) {
                $chunk=$state.Chunks[$i]
                if ($chunk.Index -ne $i) { throw 'index' }
                foreach ($field in 'Lang','Block','Text','Display','PauseAfter','Kind') {
                    if ($chunk.$field -cne $baseline.Chunks[$i].$field) { throw "$i $field" }
                }
            }
        }
        "$scenario first=$($times.Early) plan=$($times.Total) cached=$($times.Reused) count=$count"
    } catch {
        if ($scenario -ne 'abort' -or $_.Exception.Message -ne 'synthetic abort') { throw }
        if ($sync.Generation -ne 3 -or $state.Chunks.Count) { throw 'invalid generation' }
        foreach ($job in $sync.SynthJobs) { if ($job.Generation -eq $sync.Generation) { throw 'stale' } }
        'abort discarded'
    } finally { $sync.SynthSignal.Dispose() }
}
