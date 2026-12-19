BeforeAll {
    $source = Get-Content (Join-Path $PSScriptRoot '../read_aloud_daemon.ps1') -Raw
    $i = $source.IndexOf('# 2. Fragmentos recien sintetizados.')
    $j = $source.IndexOf('# Con audio real, el ritmo', $i)
    $script:drain = [scriptblock]::Create($source.Substring($i, $j - $i))
    function Get-WavDuration { param($Path) return 1.0 }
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
