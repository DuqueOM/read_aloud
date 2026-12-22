#Requires -Version 5.1
# Si el proceso de una voz se cae a mitad de una lectura, sus frases vuelven
# para leerse con la voz de respaldo. Con @($lista) sobre una lista hecha con
# New-Object, PowerShell lanza un error y las frases se perdian en silencio.

BeforeAll {
    $raiz = Split-Path -Parent $PSScriptRoot
    . (Join-Path $raiz 'lib\ReadAloud.Core.ps1')
    . (Join-Path $raiz 'lib\ReadAloud.Player.ps1')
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

Describe 'Una voz que se queda colgada' {
    BeforeAll {
        function New-Tuberia {
            $s = New-Object IO.Pipes.AnonymousPipeServerStream
            $c = New-Object IO.Pipes.AnonymousPipeClientStream('In', $s.ClientSafePipeHandle)
            return @{ Escribe = (New-Object IO.StreamWriter $s); Lee = (New-Object IO.StreamReader $c) }
        }
    }

    It 'lee cada linea en cuanto llega y reconoce el cierre' {
        $t = New-Tuberia
        $t.Escribe.WriteLine('uno'); $t.Escribe.WriteLine('dos'); $t.Escribe.Flush()
        Read-EngineLine -Reader $t.Lee -Seconds 5 | Should -BeExactly 'uno'
        Read-EngineLine -Reader $t.Lee -Seconds 5 | Should -BeExactly 'dos'
        $t.Escribe.Dispose()
        Read-EngineLine -Reader $t.Lee -Seconds 5 | Should -BeNullOrEmpty
    }

    It 'si no contesta, no espera para siempre' {
        $t = New-Tuberia
        $r = [Diagnostics.Stopwatch]::StartNew()
        { Read-EngineLine -Reader $t.Lee -Seconds 0.5 } | Should -Throw '*no responde*'
        $r.Elapsed.TotalSeconds | Should -BeLessThan 5
        $t.Escribe.Dispose()
    }

    It 'si ya nadie espera ese audio, se rinde antes' {
        $t = New-Tuberia
        $r = [Diagnostics.Stopwatch]::StartNew()
        { Read-EngineLine -Reader $t.Lee -Seconds 60 -Abandoned { $true } -AbandonedSeconds 0.5 } | Should -Throw '*no responde*'
        $r.Elapsed.TotalSeconds | Should -BeLessThan 5
        $t.Escribe.Dispose()
    }

    It 'el lector cierra el proceso colgado y repite la frase con otro' {
        $cfg = @{ Qwen = @{ Dirs = @{} }; EventLog = '' }
        $sync = @{ Generation = 1; Speed = 1.0; Stopping = $false }
        $script:avisos = New-Object System.Collections.Generic.List[object]
        $script:cerrados = 0; $script:abiertos = 0
        $processes = @{}
        $bueno = Join-Path $TestDrive 'a.wav'; [IO.File]::WriteAllText($bueno, 'x')
        function Get-EngineText { param($Engine, $Lang, $Text) $Text }
        function ConvertFrom-SynthOutput { param($x) @{ Metrics = $null; Path = $x } }
        function Get-PiperProcess {
            param($Lang, $Key)
            if (-not $processes.ContainsKey($Key)) {
                $script:abiertos++
                $t = New-Tuberia
                if ($script:abiertos -gt 1) { $t.Escribe.WriteLine($bueno); $t.Escribe.Flush() }
                $p = [pscustomobject]@{ StandardOutput = $t.Lee; Tubo = $t }
                $p | Add-Member ScriptMethod Kill { $script:cerrados++ }
                $w = New-Object IO.StringWriter
                $processes[$Key] = @{ Process = $p; Writer = $w }
            }
            return $processes[$Key]
        }
        $real = ${function:Read-EngineLine}
        function Read-EngineLine { param($Reader, $Seconds, $Abandoned) $Seconds | Should -Be 120; & $real -Reader $Reader -Seconds 0.5 }
        $lote = New-Object System.Collections.Generic.List[object]
        $lote.Add(@{ Generation = 1; Index = 0; Lang = 'es'; Text = 'Hola.'; Wav = $bueno })
        [void](Invoke-SynthBatch -Key 'es' -Batch $lote -Final)
        $cerrados | Should -Be 1
        $avisos.Count | Should -Be 1
        $avisos[0].Ok | Should -BeTrue
    }
}
