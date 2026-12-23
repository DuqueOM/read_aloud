# Controles en memoria. No se inicia WPF, Pester, el lector ni sus motores.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
$errors = $null
$tree = [Management.Automation.Language.Parser]::ParseFile("$root/read_aloud_daemon.ps1",[ref]$null,[ref]$errors)
if ($errors.Count) { throw $errors[0] }
foreach ($name in 'Test-AlternateVoice','Update-AlternateVoice','Restart-AlternateVoice','Request-ChunkRepair') {
    $fn = $tree.Find({param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
    },$true)
    if (!$fn) { throw $name }
    . ([scriptblock]::Create($fn.Extent.Text))
}
function Restore-PlayerCorner {}
function Stop-Settle {}
function Start-AudioWait { param($Index,$Kind) $state.AudioWait=@{Index=$Index;Kind=$Kind} }
function Update-SynthSettings { $engines.es = 'qwen' }
$script:checks = 0
function Assert-VoiceResult($ok, $label) {
    if (!$ok) { throw $label }
    $script:checks++
}

Assert-VoiceResult (Test-AlternateVoice qwen @{Engine='qwen';Substituted=$true}) 'cambio dentro de Qwen'
Assert-VoiceResult (Test-AlternateVoice qwen @{Engine='piper'}) 'Piper de respaldo'
Assert-VoiceResult (Test-AlternateVoice kokoro @{Engine='piper'}) 'Kokoro caido'
Assert-VoiceResult (!(Test-AlternateVoice qwen @{Engine='guardado';CachedEngine='qwen'})) 'acierto normal'
Assert-VoiceResult (Test-AlternateVoice qwen @{Engine='guardado';CachedEngine='kokoro'}) 'otra voz guardada'
Assert-VoiceResult (!(Test-AlternateVoice piper @{Engine='piper'})) 'Piper elegido'
$paths = @{TmpDir=$root}
foreach ($playing in $false,$true) {
    $engines = @{es='piper'}
    $sync = @{SynthJobs=[Collections.Generic.Queue[object]]::new();SynthSignal=[Threading.AutoResetEvent]::new($false)}
    $ui = @{AlternateVoice=@{Visibility='Collapsed'};BtnRetryVoice=@{Tag=$null}}
    $players = @()
    $chunk = @{Index=1;Ready=$true;AlternateVoice=$true;ExpectedEngine='qwen';Lang='es';Text='Texto de prueba'
        Wav='antes.wav';Retired=[Collections.Generic.List[string]]::new();RepairCount=0}
    $panel = @{Id=10}
    $state = @{Chunks=@(@{Ready=$true},$chunk,@{Ready=$true});Translation=$panel;PlayIndex=1
        Generation=4;IsPlaying=$playing;Finished=$false;WaitingForNext=$false}
    try {
        Update-AlternateVoice
        Assert-VoiceResult ($ui.AlternateVoice.Visibility -eq 'Visible') 'aviso'
        $target = $ui.BtnRetryVoice.Tag
        Restart-AlternateVoice @{Generation=3;Index=1}
        Restart-AlternateVoice @{Generation=4;Index=0}
        Assert-VoiceResult ($sync.SynthJobs.Count -eq 0) 'otro turno o frase'
        Restart-AlternateVoice $target
        Restart-AlternateVoice $target
        Assert-VoiceResult ($sync.SynthJobs.Count -eq 1 -and $sync.SynthJobs.Peek().Index -eq 1) 'una sola orden'
        Assert-VoiceResult ($ui.AlternateVoice.Visibility -eq 'Collapsed' -and !$ui.BtnRetryVoice.Tag) 'limpiar aviso'
        Assert-VoiceResult ($state.IsPlaying -eq $playing -and $state.WaitTarget -eq 1) 'mantener pausa'
        Assert-VoiceResult ($state.Chunks[0].Ready -and $state.Chunks[2].Ready -and !$chunk.Ready) 'conservar vecinos'
        Assert-VoiceResult ([object]::ReferenceEquals($panel,$state.Translation)) 'mismo panel'
        Assert-VoiceResult ($engines.es -eq 'qwen' -and $chunk.Wav -ne 'antes.wav') 'pedir regeneracion'
    } finally { $sync.SynthSignal.Dispose() }
}
"voz alternativa: $script:checks controles correctos"
