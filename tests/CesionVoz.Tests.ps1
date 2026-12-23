# El cierre de la voz propia para dejarle la tarjeta al traductor, con procesos
# de verdad que hacen de servidor: cargan un rato, avisan que estan listos y
# atienden su entrada. No carga modelos ni usa la tarjeta.

BeforeAll {
    $script:raiz = Split-Path -Parent $PSScriptRoot
    . (Join-Path $raiz 'lib\ReadAloud.Core.ps1')
    . (Join-Path $raiz 'lib\ReadAloud.Translators.ps1')
    # Con la consola en UTF-8, la 5.1 antepone una marca BOM a la primera frase.
    # El servidor de Qwen la quita; este, de mentira, la contaria como texto.
    Disable-StdinPreamble
    $errores = $null
    $script:arbol = [Management.Automation.Language.Parser]::ParseFile((Join-Path $raiz 'read_aloud_daemon.ps1'), [ref]$null, [ref]$errores)
    foreach ($nombre in 'Close-QwenForTranslation', 'Test-QwenReady', 'Restore-QwenProcess', 'Test-QwenRoom', 'Test-QwenRam', 'Get-SynthKey') {
        $f = $arbol.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $nombre }, $true)
        . ([scriptblock]::Create($f.Extent.Text))
    }
    function Write-SynthLog { param($Message) }

    $script:servidor = Join-Path $TestDrive 'servidor.ps1'
    # Avisa a los CargaMs, y termina lo que le mandaron antes de cerrarse.
    [IO.File]::WriteAllText($servidor, @'
param([int]$CargaMs, [string]$Listo, [string]$Clave, [string]$Salida)
Start-Sleep -Milliseconds $CargaMs
if ($Listo) { [IO.File]::WriteAllText($Listo, $Clave) }
while ($null -ne ($linea = [Console]::In.ReadLine())) {
    Start-Sleep -Milliseconds 700
    [IO.File]::AppendAllText($Salida, "hecho $linea;")
}
[IO.File]::AppendAllText($Salida, 'fin')
'@)
    function New-Servidor {
        param([int]$CargaMs = 0, [string]$Listo = $cfg.Qwen.ReadyFile, [string]$Clave = ([guid]::NewGuid().ToString('N')))
        $salida = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $i = New-Object Diagnostics.ProcessStartInfo 'powershell.exe'
        $i.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$servidor`" -CargaMs $CargaMs -Listo `"$Listo`" -Clave $Clave -Salida `"$salida`""
        $i.UseShellExecute = $false; $i.CreateNoWindow = $true; $i.RedirectStandardInput = $true
        $p = [Diagnostics.Process]::Start($i)
        [void]$abiertos.Add($p)
        return @{ Process = $p; Writer = $p.StandardInput; Key = $Clave; Out = $salida }
    }
    function Wait-Listo { $r = [Diagnostics.Stopwatch]::StartNew(); while (-not (Test-QwenReady) -and $r.Elapsed.TotalSeconds -lt 20) { Start-Sleep -Milliseconds 50 }; Test-QwenReady | Should -BeTrue }
}

Describe 'Ceder la tarjeta con el servidor de la voz en cada estado' {
    BeforeEach {
        $script:abiertos = New-Object Collections.ArrayList
        $cfg = @{ Qwen = @{ ReadyFile = (Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))); Reopen = $true; BusyFile = ''; ReopenFreeGB = 6; MinRamMB = 2400 }; Engines = @{ es = 'qwen' } }
        $processes = @{}
        # La RAM del equipo que corre las pruebas no decide.
        $script:ram = 8000.0
        function Get-RamAvailableMiB { $script:ram }
    }
    AfterEach { foreach ($p in $abiertos) { if (-not $p.HasExited) { $p.Kill() }; $p.Dispose() } }

    It 'cargada: termina la frase que tenia y se cierra sola' {
        $s = New-Servidor; $processes['qwen'] = $s
        Wait-Listo
        $s.Writer.WriteLine('frase')
        Close-QwenForTranslation
        $s.Process.WaitForExit(15000) | Should -BeTrue
        [IO.File]::ReadAllText($s.Out) | Should -Be 'hecho frase;fin'
        $s.Process.ExitCode | Should -Be 0
    }

    It 'sin aviso todavia: se cierra ya, y solo ella' {
        $ajeno = New-Servidor -Listo ''
        $s = New-Servidor -CargaMs 60000; $processes['qwen'] = $s
        Close-QwenForTranslation
        $s.Process.WaitForExit(5000) | Should -BeTrue
        $ajeno.Process.HasExited | Should -BeFalse
        $processes.ContainsKey('qwen') | Should -BeFalse
    }

    It 'con el aviso de un servidor anterior: sigue contando como que carga' {
        $viejo = New-Servidor
        $s = New-Servidor -CargaMs 60000; $processes['qwen'] = $viejo
        Wait-Listo
        $processes['qwen'] = $s
        Test-QwenReady | Should -BeFalse -Because 'el aviso es del anterior'
        Close-QwenForTranslation
        $s.Process.WaitForExit(5000) | Should -BeTrue
        $viejo.Process.HasExited | Should -BeFalse
    }

    It 'el aviso llega justo despues de cerrarla: no queda como lista' {
        $s = New-Servidor -CargaMs 60000; $processes['qwen'] = $s
        Close-QwenForTranslation
        [IO.File]::WriteAllText($cfg.Qwen.ReadyFile, $s.Key)
        Test-QwenReady | Should -BeFalse
        $processes['qwen'] = New-Servidor -CargaMs 60000
        Test-QwenReady | Should -BeFalse
    }

    It 'un aviso vacio, a medias o que no se puede leer no vale' {
        $s = New-Servidor -CargaMs 60000; $processes['qwen'] = $s
        foreach ($texto in '', $s.Key.Substring(0, 9), 'otra') {
            [IO.File]::WriteAllText($cfg.Qwen.ReadyFile, $texto)
            Test-QwenReady | Should -BeFalse
        }
        [IO.File]::WriteAllText($cfg.Qwen.ReadyFile, $s.Key)
        $f = [IO.File]::Open($cfg.Qwen.ReadyFile, 'Open', 'ReadWrite', 'None')
        try { Test-QwenReady | Should -BeFalse } finally { $f.Dispose() }
        Test-QwenReady | Should -BeTrue
        Test-ReadyMark -Path $cfg.Qwen.ReadyFile -Key '' | Should -BeFalse
    }

    It 'la cesion solo se atiende entre dos grupos, nunca mientras genera' {
        # Una frase en curso se espera en Invoke-SynthBatch, en el mismo hilo.
        $llamadas = @($arbol.FindAll({ param($n) $n -is [Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Close-QwenForTranslation' }, $true))
        $llamadas.Count | Should -Be 1
        $p = $llamadas[0].Parent
        while ($null -ne $p -and $p -isnot [Management.Automation.Language.FunctionDefinitionAst]) { $p = $p.Parent }
        $p | Should -BeNullOrEmpty -Because 'se llama en el bucle, no dentro de una funcion'
    }

    It 'una lectura no abre la voz si no cabe en la tarjeta: <Libre> GB' -TestCases @(
        @{ Libre = 0.3; Abre = $false }
        @{ Libre = 1.4; Abre = $false }
        @{ Libre = 3.9; Abre = $false }
        @{ Libre = 4.1; Abre = $true }
        @{ Libre = 0.0; Abre = $true }
        @{ Libre = [double]::MaxValue; Abre = $true }
    ) {
        # 0.0 es que nvidia-smi no contesto; MaxValue, que no esta.
        param($Libre, $Abre)
        $qwenWatch = @{ LastExit = 3; Failures = 0; Next = [DateTime]::UtcNow; Room = $true; RoomUntil = [DateTime]::MinValue }
        $sync = @{ QwenHold = $false; Stopping = $false }
        $cfg.Qwen.WaitSeconds = 0
        $script:piperReason = ''; $script:abiertas = 0; $script:miradas = 0
        function Test-GpuBusyFile { param($BusyFile) $false }
        function Get-NvidiaFreeGB { $script:miradas++; $Libre }
        function Get-BasicKey { param($Lang) $Lang }
        function Get-PiperProcess { param($Lang, $Key) $script:abiertas++; $processes['qwen'] = New-Servidor -Listo ''; $processes['qwen'] }
        1..3 | ForEach-Object { Get-SynthKey -Lang 'es' | Should -Be 'es' }
        $piperReason | Should -Be $(if ($Abre) { 'qwen_cargando' } else { 'tarjeta_llena' })
        ($abiertas -gt 0) | Should -Be $Abre
        $miradas | Should -Be 1 -Because 'mirar la tarjeta cuesta 100 ms y no se repite en cada frase'
        # Se habia cerrado por falta de uso: esta lectura la pidio, y al haber
        # sitio se abre sola.
        if (-not $Abre) {
            $qwenIdleExit = 3; $Libre = 7.0
            function New-QwenProcess { @{ Nuevo = $true } }
            Restore-QwenProcess
            $processes['qwen'].Nuevo | Should -BeTrue
        }
        $processes.Clear()
    }

    It 'con <Ram> MB de RAM libre, con espera <Espera>, la lectura <Que>' -TestCases @(
        @{ Ram = 1400.0; Espera = $false; Abre = $false; Que = 'usa la basica' }
        @{ Ram = 2399.0; Espera = $false; Abre = $false; Que = 'usa la basica' }
        @{ Ram = 2400.0; Espera = $false; Abre = $true; Que = 'abre la propia' }
        @{ Ram = 2799.0; Espera = $true; Abre = $false; Que = 'sigue con la basica' }
        @{ Ram = 2800.0; Espera = $true; Abre = $true; Que = 'abre la propia' }
        @{ Ram = 0.0; Espera = $false; Abre = $false; Que = 'usa la basica (no se pudo leer)' }
    ) {
        param($Ram, $Espera, $Abre)
        $qwenWatch = @{ LastExit = 3; Failures = 0; Next = [DateTime]::UtcNow; Room = $true; RoomUntil = [DateTime]::MinValue }
        $sync = @{ QwenHold = $false; Stopping = $false; VoiceRamWait = $Espera }
        $cfg.Qwen.WaitSeconds = 0
        $script:ram = $Ram; $script:abiertas = 0; $script:avisos = 0
        function Test-GpuBusyFile { param($BusyFile) $false }
        function Get-NvidiaFreeGB { 7.0 }
        function Get-BasicKey { param($Lang) $Lang }
        function Write-SynthLog { param($Message) if ($Message -match 'RAM') { $script:avisos++ } }
        function Get-PiperProcess { param($Lang, $Key) $script:abiertas++; $processes['qwen'] = New-Servidor -Listo ''; $processes['qwen'] }
        1..4 | ForEach-Object { Get-SynthKey -Lang 'es' | Should -Be 'es' }
        $piperReason | Should -Be $(if ($Abre) { 'qwen_cargando' } else { 'ram_justa' })
        ($abiertas -gt 0) | Should -Be $Abre
        $sync.VoiceRamWait | Should -Be (-not $Abre)
        $avisos | Should -Be $(if ($Espera -eq (-not $Abre)) { 0 } else { 1 }) -Because 'el registro lo dice una vez por cambio'
        if (-not $Abre) {
            # En reposo se carga sola, pero solo con margen de sobra.
            $qwenIdleExit = 3
            function New-QwenProcess { @{ Nuevo = $true } }
            $script:ram = 2700.0; Restore-QwenProcess
            $processes.Count | Should -Be 0
            $script:ram = 2900.0; Restore-QwenProcess
            $processes['qwen'].Nuevo | Should -BeTrue
            $sync.VoiceRamWait | Should -BeFalse
        }
        $processes.Clear()
    }

    It 'una voz ya cargada no se cierra ni se deja de usar por falta de RAM' {
        $qwenWatch = @{ LastExit = $null; Failures = 0; Next = [DateTime]::UtcNow; Room = $true; RoomUntil = [DateTime]::MinValue }
        $sync = @{ QwenHold = $false; Stopping = $false; VoiceRamWait = $false }
        function Test-GpuBusyFile { param($BusyFile) $false }
        $processes['qwen'] = New-Servidor
        Wait-Listo
        $script:ram = 300.0
        Get-SynthKey -Lang 'es' | Should -Be 'qwen'
        Restore-QwenProcess
        $processes['qwen'].Process.HasExited | Should -BeFalse
    }

    It 'con QwenMinFreeRamMB en 0 no hay limite de RAM' {
        Test-RamForVoice -FreeMiB 100 -NeedMiB 0 -Blocked $true | Should -BeTrue
    }

    It 'si el traductor pide la tarjeta mientras se mira la memoria, la voz no se abre' {
        $qwenWatch = @{ LastExit = $null; Failures = 0; Next = [DateTime]::UtcNow }
        $qwenIdleExit = 3
        $sync = @{ QwenHold = $false }
        function Test-GpuBusyFile { param($BusyFile) $false }
        function Get-NvidiaFreeGB { $sync.QwenHold = $pide; 8.0 }
        function New-QwenProcess { @{ Nuevo = $true } }
        foreach ($pide in $true, $false) {
            $sync.QwenHold = $false; $processes.Clear()
            Restore-QwenProcess
            $processes.ContainsKey('qwen') | Should -Be (-not $pide)
        }
    }
}
