BeforeAll {
    $source = Get-Content (Join-Path $PSScriptRoot '../read_aloud_daemon.ps1') -Raw
    $i = $source.IndexOf('# 2. Fragmentos recien sintetizados.')
    $j = $source.IndexOf('# Con audio real, el ritmo', $i)
    $script:drain = [scriptblock]::Create($source.Substring($i, $j - $i))
    $errors = $null
    $tree = [Management.Automation.Language.Parser]::ParseInput($source,[ref]$null,[ref]$errors)
    if ($errors.Count) { throw $errors[0] }
    foreach ($name in 'Request-ChunkRepair','Set-ChunkFailure','Step-ChunkFailure','Test-AlternateVoice') {
        $fn = $tree.Find({param($x)
            $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $name
        },$true)
        . ([scriptblock]::Create($fn.Extent.Text))
    }
    . (Join-Path $PSScriptRoot '../lib/ReadAloud.Reading.ps1')
    function Write-DaemonLog {}
    function Set-PlayIcon {}
    function Get-WavDuration { param($Path) if ($Path -eq 'invalid.wav') { return 0.0 }; return 1.0 }
    function Wait-WavDuration { param($Path, $Cancel) Get-WavDuration $Path }
    function Write-ChunkEvent { param($Chunk,$Done) $seen.Add($Done.Index) }
    function Complete-AudioWait { $state.AudioWait = $null }
}

Describe 'Resultados de audio en el pulso de WPF' {
    BeforeEach {
        $seen = New-Object 'Collections.Generic.List[int]'
        $sync = @{ SynthDone = New-Object 'Collections.Concurrent.ConcurrentQueue[object]' }
        $state = @{ Generation=2; AudioWait=@{ Index=0 }; Chunks=@() }
        foreach ($n in 0..99) {
            $state.Chunks += @{ PauseAfter=0; Ready=$false }
            $sync.SynthDone.Enqueue(@{ Generation=2; Index=$n; Ok=$true; Wav=$null; Engine='guardado' })
        }
    }

    It 'reintenta una vez sin abrir un WAV fallido ni aceptar un resultado antiguo' {
        $sync.SynthDone = [Collections.Concurrent.ConcurrentQueue[object]]::new()
        $sync.SynthJobs = [Collections.Concurrent.ConcurrentQueue[object]]::new()
        $sync.SynthSignal = [Threading.AutoResetEvent]::new($false)
        $paths = @{TmpDir=$PSScriptRoot}
        $state.PlayIndex = -1
        $state.IsPlaying = $true
        $chunk = $state.Chunks[0]
        $chunk.Index = 0
        $chunk.RepairCount = 0
        $chunk.Retired = [Collections.Generic.List[string]]::new()
        $chunk.Wav = 'invalid.wav'
        try {
            $sync.SynthDone.Enqueue(@{Generation=2;Index=0;Wav='invalid.wav';Ok=$true})
            & $script:drain
            $sync.SynthJobs.Count | Should -Be 1
            $chunk.Ready | Should -BeFalse
            $chunk.Wav | Should -Not -Be 'invalid.wav'
            $sync.SynthDone.Enqueue(@{Generation=2;Index=0;Wav='invalid.wav';Ok=$true})
            $sync.SynthDone.Enqueue(@{Generation=2;Index=0;Wav=$chunk.Wav;Ok=$false})
            & $script:drain
            Step-ChunkFailure
            $sync.SynthJobs.Count | Should -Be 1
            $state.IsPlaying | Should -BeFalse
            $state.WaitTarget | Should -Be 0
            $chunk.Ready | Should -BeFalse
            $chunk.AudioFailed | Should -BeTrue
            $seen.Count | Should -Be 2
        } finally { $sync.SynthSignal.Dispose() }
    }

    It 'no pausa por un fallo futuro mientras sigue la frase anterior' {
        $state.PlayIndex = 0
        $state.IsPlaying = $true
        $state.Chunks[1].AudioFailed = $true
        Step-ChunkFailure
        $state.IsPlaying | Should -BeTrue
        $state.WaitingForNext = $true
        Step-ChunkFailure
        $state.IsPlaying | Should -BeFalse
        $state.WaitTarget | Should -Be 1
    }

    It 'abre el primero sin preparar el resto de la cache' {
        & $script:drain
        $state.Chunks[0].Ready | Should -BeTrue
        $state.AudioWait | Should -BeNullOrEmpty
        $sync.SynthDone.Count | Should -Be 99
        $state.Chunks[1].Ready | Should -BeFalse
        for ($i=0; $i -lt 100 -and $sync.SynthDone.Count; $i++) { & $script:drain }
        $seen.ToArray() | Should -Be (0..99)
    }

    It 'despues de un salto cede al llegar al fragmento esperado' {
        $state.AudioWait.Index=5
        for ($i=0; $i -lt 6 -and $state.AudioWait; $i++) { & $script:drain }
        $seen.ToArray() | Should -Be (0..5)
        $sync.SynthDone.Count | Should -Be 94
    }

    It 'descarta audio de una generacion anterior sin activar el reproductor' {
        $state.Generation=3
        for ($i=0; $i -lt 100 -and $sync.SynthDone.Count; $i++) { & $script:drain }
        $sync.SynthDone.Count | Should -Be 0
        $seen.Count | Should -Be 0
        $state.Chunks[0].Ready | Should -BeFalse
    }
}
