#Requires -Version 5.1
# Si el proceso de una voz se cae a mitad de una lectura, sus frases vuelven
# para leerse con la voz de respaldo. Con @($lista) sobre una lista hecha con
# New-Object, PowerShell lanza un error y las frases se perdian en silencio.

BeforeAll {
    $raiz = Split-Path -Parent $PSScriptRoot
    $script:daemon = [IO.File]::ReadAllText((Join-Path $raiz 'read_aloud_daemon.ps1')) -replace "`r`n", "`n"
    $funcion = [regex]::Match($script:daemon, '(?s)\n    function Invoke-SynthBatch \{.*?\n    \}\n').Value
    $funcion | Should -Not -BeNullOrEmpty
    . ([scriptblock]::Create($funcion))
    function Get-JobMilliseconds { param($Job) 0 }
    function Send-SynthDone { param($Job, $Ok, $ErrorText, $Engine, $Group, $GroupId) $script:avisos.Add(@{ Index = $Job.Index; Ok = $Ok }) }
    function Get-PiperProcess { param($Lang, $Key) throw 'se cerro' }
    function New-Lote {
        $lote = New-Object System.Collections.Generic.List[object]
        foreach ($i in 0, 1) { $lote.Add(@{ Generation = 1; Index = $i; Lang = 'es'; Text = 'Hola.'; Wav = 'x.wav' }) }
        # La coma: que no se deshaga al devolverla.
        return , $lote
    }
}

Describe 'Una voz que se cae' {
    BeforeEach {
        $script:avisos = New-Object System.Collections.Generic.List[object]
        $cfg = @{ Qwen = @{ Dirs = @{} }; EventLog = '' }
        $sync = @{ Generation = 1; Speed = 1.0 }
        $processes = @{}
    }

    It 'devuelve todas sus frases para la voz de respaldo' {
        $r = Invoke-SynthBatch -Key 'qwen' -Batch (New-Lote)
        $r.Error | Should -BeExactly 'se cerro'
        @($r.Batch | ForEach-Object { $_.Index }) | Should -Be @(0, 1)
        $avisos.Count | Should -Be 0
    }

    It 'sin respaldo, avisa de cada una que fallo' {
        [void](Invoke-SynthBatch -Key 'es' -Batch (New-Lote) -Final)
        @($avisos | ForEach-Object { $_.Index }) | Should -Be @(0, 1)
        @($avisos | Where-Object { $_.Ok }).Count | Should -Be 0
    }

    It 'lo que sobra de un grupo se recorre con ToArray' {
        $script:daemon | Should -Not -Match 'foreach \(\$b in @\(\$(leftover\.)?Batch\)\)'
    }
}
