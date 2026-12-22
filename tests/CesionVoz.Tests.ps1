# El cierre de la voz propia para dejarle la tarjeta al traductor, con procesos
# de verdad que hacen de servidor: cargan un rato, avisan que estan listos y
# atienden su entrada. No carga modelos ni usa la tarjeta.

BeforeAll {
    $script:raiz = Split-Path -Parent $PSScriptRoot
    . (Join-Path $raiz 'lib\ReadAloud.Core.ps1')
    $errores = $null
    $script:arbol = [Management.Automation.Language.Parser]::ParseFile((Join-Path $raiz 'read_aloud_daemon.ps1'), [ref]$null, [ref]$errores)
    foreach ($nombre in 'Close-QwenForTranslation', 'Test-QwenReady', 'Restore-QwenProcess', 'Test-QwenRoom', 'Get-SynthKey') {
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
        $cfg = @{ Qwen = @{ ReadyFile = (Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))); Reopen = $true; BusyFile = ''; ReopenFreeGB = 6 }; Engines = @{ es = 'qwen' } }
        $processes = @{}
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
