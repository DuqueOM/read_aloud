# Como se turnan la voz propia, el traductor y un paso pesado (el entrenador) en
# la tarjeta grafica. Corren las funciones reales del hilo de traduccion; la
# tarjeta, los procesos y los tiempos de carga son simulados. No carga modelos
# ni usa la tuberia o los atajos del lector.

BeforeAll {
    $script:raiz = Split-Path -Parent $PSScriptRoot
    . (Join-Path $raiz 'lib\ReadAloud.Core.ps1')
    . (Join-Path $raiz 'lib\ReadAloud.Translate.ps1')
    . (Join-Path $raiz 'lib\ReadAloud.Translators.ps1')
    $script:daemon = [IO.File]::ReadAllText((Join-Path $raiz 'read_aloud_daemon.ps1')) -replace "`r`n", "`n"
    $errores = $null
    $arbol = [Management.Automation.Language.Parser]::ParseFile((Join-Path $raiz 'read_aloud_daemon.ps1'), [ref]$null, [ref]$errores)
    foreach ($nombre in 'Close-QwenForTranslation', 'Test-TranslationAbandoned', 'Request-VoiceYield', 'Restore-Voice', 'New-BasicCombo', 'Use-Combo', 'Invoke-PartTranslation', 'Invoke-TranslateMaintenance') {
        $f = $arbol.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $nombre }, $true)
        . ([scriptblock]::Create($f.Extent.Text))
    }

    # Lo que en el lector abre procesos o mide la tarjeta.
    function Write-TranslateLog { param($Message) [void]$sim.Log.Add($Message) }
    function Send-TranslateEvent { param([hashtable]$Evento) [void]$sim.Events.Add($Evento) }
    function Test-QwenRunning {
        # La voz se cierra cuando pasa el grupo que estaba generando.
        if ($sim.VoiceRunning -and $sync.QwenHold) {
            if ($null -eq $sim.HoldAt) { $sim.HoldAt = [DateTime]::UtcNow }
            if (([DateTime]::UtcNow - $sim.HoldAt).TotalMilliseconds -ge $sim.YieldMs) { $sim.VoiceRunning = $false; $sim.FreeMiB += 5120 }
        }
        if (-not $sync.QwenHold) { $sim.HoldAt = $null }
        return $sim.VoiceRunning
    }
    function Get-VoiceSnapshot { New-VoiceState -Available $true -Loaded ($sim.VoiceRunning -and -not $sync.QwenHold) }
    function Get-DeviceNow { @{ GpuFreeMiB = [double]$sim.FreeMiB; GpuUsedMiB = 8151.0 - $sim.FreeMiB; RamAvailableMiB = 16000.0; GpuBusy = (Test-GpuBusyFile -BusyFile $tcfg.BusyFile); PhysicalCores = 8 } }
    function Get-NvidiaMemory { param($Smi) @{ FreeMiB = [double]$sim.FreeMiB; UsedMiB = 8151.0 - $sim.FreeMiB } }
    function Test-BergamotAlive { $null -ne $t.Bergamot }
    function Open-Bergamot { param($Translator) $sim.BasicStarts++; $t.Bergamot = @{ Process = @{ HasExited = $false } } }
    function Stop-Bergamot { param($Why) $t.Bergamot = $null }
    function Reset-BergamotIfNeeded { param($Translator) }
    function Get-BergamotRoute { param($Source, $Target, $Pairs) , @(@{ Source = $Source; Target = $Target }) }
    function Invoke-BergamotRoute { param($Client, $Text, $Route, $TimeoutMs) 'basico' }
    function Update-TranslateCapabilities { }
    function Clear-ExpiredTranslations { param($Memory, $Minutes) 0 }
    function Select-Combo { param($Options, $Translators) @{ Selection = @{ Combo = $sim.Second; Notes = @() } } }
    function Open-TranslateServer {
        param([hashtable]$Translator, [string]$Where, [scriptblock]$Cancel = $null)
        # Dos modelos a la vez en la tarjeta es lo que nunca debe pasar.
        if ($Where -eq 'gpu' -and $sim.VoiceRunning -and $sim.FreeMiB -lt 5200) { $sim.DoubleLoad = $true }
        $sim.ModelStarts++
        $fin = [DateTime]::UtcNow.AddMilliseconds($sim.LoadMs)
        while ([DateTime]::UtcNow -lt $fin) {
            if ($null -ne $Cancel -and (& $Cancel)) { throw 'Ya no se pide ninguna traduccion.' }
            Start-Sleep -Milliseconds 20
        }
        if ($sim.LoadFails) { throw 'el modelo no cargo' }
        $sim.FreeMiB -= 5000
        $t.Server = @{ Id = $Translator.Id; Where = $Where; Translator = $Translator; Port = 1; LastUse = [DateTime]::Now
                       Baseline = -1.0; QwenSeen = $false; Process = @{ HasExited = $false; ExitCode = 0 } }
        $t.Yielded = $null
        if ($Where -eq 'gpu') { $t.VoiceUnused = $false }
    }
    function Stop-TranslateServer { param([string]$Why) if ($null -ne $t.Server) { $sim.FreeMiB += 5000; $t.Server = $null; [void]$sim.Log.Add($Why) } }
    function Invoke-LlamaTranslate {
        param($Port, $Family, $Text, $Source, $Target, $TimeoutSeconds)
        if ($sim.Crash) { throw 'se cerro la conexion' }
        return @{ Text = 'alta' }
    }
    function New-SevenCombo { @{ Id = 'piper+hymt2-7b@gpu'; Voice = 'piper'; Where = 'gpu'; Translator = $grande } }
    function Invoke-TestUse { Use-Combo -Combo (New-SevenCombo) -Options @{ Priority = 'auto' } -Translators @($grande, $basico) -Number 1 -Cancel { Test-TranslationAbandoned } }
    function Set-WantedLater {
        # La interfaz cambia lo que se pide mientras el hilo esta esperando.
        param([int]$Value, [int]$Ms)
        $ps = [PowerShell]::Create()
        [void]$ps.AddScript({ param($s, $v, $ms) Start-Sleep -Milliseconds $ms; $s.TranslateWanted = $v }).AddArgument($sync).AddArgument($Value).AddArgument($Ms)
        return @{ Ps = $ps; Run = $ps.BeginInvoke() }
    }
}

Describe 'La voz propia, el traductor y el entrenador en la tarjeta' {
    BeforeEach {
        $grande = @{ Id = 'hymt2-7b'; Engine = 'llama'; Family = 'hymt2'; FileMiB = 4400; CacheMiB = 300 }
        $basico = @{ Id = 'bergamot'; Engine = 'bergamot'; FileMiB = 80; CacheMiB = 0; Pairs = @() }
        $tcfg = @{ BusyFile = (Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))); Smi = ''; Priority = 'auto'; AutoReturn = $true; ReturnMinutes = 15; IdleMinutes = 10; CacheMinutes = 0; QwenReady = $true }
        $sync = [hashtable]::Synchronized(@{ QwenHold = $false; QwenWake = $false; Stopping = $false; TranslateWanted = 1; Reading = $false; SynthSignal = (New-Object Threading.AutoResetEvent $false) })
        $t = @{ Server = $null; Bergamot = $null; BergamotLastUse = [DateTime]::Now; Yielded = $null; LastTranslation = [DateTime]::Now; VoiceUnused = $false; AbandonedSince = $null; Abandoned = $false
                NextRoomCheck = [DateTime]::UtcNow; NextCacheClean = [DateTime]::MaxValue; NextCaps = [DateTime]::MaxValue; Installed = @(); PriorityNeeded = $true; HasNvidia = $true }
        $memoria = @{}
        $sim = @{ VoiceRunning = $true; YieldMs = 100; HoldAt = $null; LoadMs = 50; LoadFails = $false; Crash = $false; FreeMiB = 2000; ModelStarts = 0; BasicStarts = 0; DoubleLoad = $false; Second = $null
                  Log = (New-Object Collections.ArrayList); Events = (New-Object Collections.ArrayList) }
    }

    AfterEach { $sim.DoubleLoad | Should -BeFalse -Because 'la voz y el traductor grande no caben juntos' }

    It 'la voz cede, el modelo carga y el aviso de voz sale una vez' {
        (Invoke-TestUse).Translator.Id | Should -Be 'hymt2-7b'
        $sync.QwenHold | Should -BeTrue
        @($sim.Events | Where-Object { $_.Kind -eq 'voice' -and $_.State -eq 'yielded' }).Count | Should -Be 1
    }

    It 'si se para la traduccion mientras la voz cede, no espera los 30 s ni carga el modelo' {
        $sim.YieldMs = 20000
        $sync.TranslateWanted = 0
        $reloj = [Diagnostics.Stopwatch]::StartNew()
        { Invoke-TestUse } | Should -Throw '*Ya no se pide*'
        $reloj.Elapsed.TotalSeconds | Should -BeLessThan 5
        $sim.ModelStarts | Should -Be 0
        $sync.QwenHold | Should -BeFalse
        $sim.VoiceRunning | Should -BeTrue -Because 'no habia llegado a cerrarse'
    }

    It 'si se para la traduccion mientras el modelo carga, se corta y vuelve la voz' {
        $sim.LoadMs = 20000
        $cambio = Set-WantedLater -Value 0 -Ms 900
        $reloj = [Diagnostics.Stopwatch]::StartNew()
        { Invoke-TestUse } | Should -Throw '*Ya no se pide*'
        $reloj.Elapsed.TotalSeconds | Should -BeLessThan 8
        $cambio.Ps.Dispose()
        $sync.QwenHold | Should -BeFalse
        $sync.QwenWake | Should -BeTrue
        @($sim.Events | Where-Object { $_.State -eq 'returned' }).Count | Should -Be 1
    }

    It 'dos solicitudes seguidas comparten la carga: la segunda no empieza de nuevo' {
        $sim.LoadMs = 1500
        $cambio = Set-WantedLater -Value 2 -Ms 300
        [void](Invoke-TestUse)
        $cambio.Ps.Dispose()
        [void](Invoke-TestUse)
        $sim.ModelStarts | Should -Be 1
        $sync.QwenHold | Should -BeTrue
    }

    It 'el instante en que se reemplaza una traduccion no cuenta como abandono' {
        $sync.TranslateWanted = 0
        Test-TranslationAbandoned | Should -BeFalse
        $sync.TranslateWanted = 2
        Test-TranslationAbandoned | Should -BeFalse
        $sync.TranslateWanted = 0
        Test-TranslationAbandoned | Should -BeFalse
        Start-Sleep -Milliseconds 600
        Test-TranslationAbandoned | Should -BeTrue
    }

    It 'una vez abandonada, la respuesta no cambia hasta el trabajo siguiente' {
        # Visto con la tarjeta real: la voz volvia y, al llegar otra peticion en
        # ese momento, el trabajo viejo seguia con el traductor basico.
        $sync.TranslateWanted = 0
        [void](Test-TranslationAbandoned)
        Start-Sleep -Milliseconds 600
        Test-TranslationAbandoned | Should -BeTrue
        $sync.TranslateWanted = 2
        Test-TranslationAbandoned | Should -BeTrue
        [regex]::Match($daemon, '(?s)\n    function Invoke-TranslateJob \{.*?\n    \}\n').Value | Should -Match '\$t\.Abandoned = \$false'
    }

    It 'al reemplazar una traduccion por otra, siempre hay una pedida' {
        $f = [regex]::Match($daemon, '(?s)\nfunction Start-TranslationRequest \{.*?\n\}\n').Value
        $f | Should -Match 'Stop-Playback -KeepWindow -Reason ''reemplazada'' -NextTranslation \$id'
        $f.IndexOf('$id = $script:translateCount') | Should -BeLessThan $f.IndexOf('Stop-Playback -KeepWindow')
        [regex]::Match($daemon, '(?s)\nfunction Stop-Playback \{.*?\n\}\n').Value | Should -Match '\$sync\.TranslateWanted = \$NextTranslation'
    }

    It 'la voz que aun carga se cierra ya; la que esta lista termina su grupo' {
        function Write-SynthLog { param($Message) }
        function Test-QwenReady { $listo }
        foreach ($listo in $true, $false) {
            $p = New-Object psobject -Property @{ Muerto = $false }
            $p | Add-Member ScriptMethod Kill { $this.Muerto = $true }
            $processes = @{ qwen = @{ Process = $p; Writer = (New-Object IO.StringWriter) } }
            Close-QwenForTranslation
            $p.Muerto | Should -Be (-not $listo)
            $processes.ContainsKey('qwen') | Should -BeFalse
        }
    }

    It 'si el modelo no carga, la voz recupera la tarjeta' {
        $sim.LoadFails = $true
        { Invoke-TestUse } | Should -Throw '*no cargo*'
        $sync.QwenHold | Should -BeFalse
    }

    It 'cancelar y volver a pedir a los <Ms> ms: <Que>' -TestCases @(
        @{ Ms = 250; Que = 'sigue la misma carga'; Cargas = 1; Corta = $false }
        @{ Ms = 1100; Que = 'la primera se corta y la segunda carga de nuevo'; Cargas = 2; Corta = $true }
    ) {
        $sim.LoadMs = 2500
        $a = Set-WantedLater -Value 0 -Ms 500
        $b = Set-WantedLater -Value 2 -Ms (500 + $Ms)
        $cortada = $false
        try { [void](Invoke-TestUse) } catch { $cortada = $_.Exception.Message -like '*Ya no se pide*' }
        $cortada | Should -Be $Corta
        # Cortada o no, la tarjeta tiene un solo dueno.
        $sync.QwenHold | Should -Be (-not $Corta)
        [void]$b.Ps.EndInvoke($b.Run); [void]$a.Ps.EndInvoke($a.Run); $a.Ps.Dispose(); $b.Ps.Dispose()
        # Lo que hace Invoke-TranslateJob al empezar el trabajo siguiente.
        $t.Abandoned = $false; $t.AbandonedSince = $null
        $sim.LoadMs = 50
        (Invoke-TestUse).Translator.Id | Should -Be 'hymt2-7b'
        $sim.ModelStarts | Should -Be $Cargas
        $sync.QwenHold | Should -BeTrue
    }

    It 'si tras ceder la voz no hay memoria, no carga nada y la voz vuelve' {
        $sim.FreeMiB = 0
        { Invoke-TestUse } | Should -Throw '*Ningun traductor cabe*'
        $sim.ModelStarts | Should -Be 0
        $sync.QwenHold | Should -BeFalse
    }

    It 'si el entrenador marca la tarjeta mientras la voz cede, no se carga el modelo' {
        [IO.File]::WriteAllText($tcfg.BusyFile, [string]$PID)
        { Invoke-TestUse } | Should -Throw
        $sim.ModelStarts | Should -Be 0
        $sync.QwenHold | Should -BeFalse
    }

    It 'la marca de un entrenador que ya termino no bloquea' {
        [IO.File]::WriteAllText($tcfg.BusyFile, '2147483646')
        (Invoke-TestUse).Translator.Id | Should -Be 'hymt2-7b'
    }

    It 'una traduccion larga suelta la tarjeta entre dos partes si el entrenador la pide' {
        $c = Invoke-TestUse
        Invoke-PartTranslation -Combo $c -Text 'uno' -Source 'en' -Target 'es' | Should -Be 'alta'
        [IO.File]::WriteAllText($tcfg.BusyFile, [string]$PID)
        { Invoke-PartTranslation -Combo $c -Text 'dos' -Source 'en' -Target 'es' } | Should -Throw '*paso pesado*'
        $t.Server | Should -BeNullOrEmpty
        # El resto sale con el basico, sin tocar la tarjeta.
        $b = Use-Combo -Combo (New-BasicCombo -Translators @($grande, $basico)) -Options @{ Priority = 'auto' } -Translators @($grande, $basico) -Number 1
        Invoke-PartTranslation -Combo $b -Text 'dos' -Source 'en' -Target 'es' | Should -Be 'basico'
        # Mientras el entrenador siga, ni el traductor ni la voz vuelven.
        Invoke-TranslateMaintenance
        $sim.ModelStarts | Should -Be 1
        $sync.QwenHold | Should -BeTrue
        # Al terminar, el traductor vuelve solo.
        [IO.File]::Delete($tcfg.BusyFile)
        $t.NextRoomCheck = [DateTime]::UtcNow
        Invoke-TranslateMaintenance
        $sim.ModelStarts | Should -Be 2
    }

    It 'si el traductor se cae, la voz no espera los 15 minutos, pero tampoco vuelve a mitad de la lectura' {
        $c = Invoke-TestUse
        $sim.Crash = $true
        { Invoke-PartTranslation -Combo $c -Text 'uno' -Source 'en' -Target 'es' } | Should -Throw
        $sync.Reading = $true
        Invoke-TranslateMaintenance
        $sync.QwenHold | Should -BeTrue
        $sync.Reading = $false
        Invoke-TranslateMaintenance
        $sync.QwenHold | Should -BeFalse
        $sync.TranslateStatus.VoiceHeld | Should -BeFalse
    }

    It 'si el traductor termina solo entre dos lecturas, la voz vuelve en la revision siguiente' {
        [void](Invoke-TestUse)
        $t.Server.Process.HasExited = $true
        $t.Server.Process.ExitCode = 1
        Invoke-TranslateMaintenance
        Invoke-TranslateMaintenance
        $sync.QwenHold | Should -BeFalse
    }

    It 'mientras el traductor funciona, la voz sigue cedida' {
        [void](Invoke-TestUse)
        Invoke-TranslateMaintenance
        Invoke-TranslateMaintenance
        $sync.QwenHold | Should -BeTrue
    }
}
