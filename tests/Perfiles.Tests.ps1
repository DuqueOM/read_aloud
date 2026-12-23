# Los perfiles del equipo (docs\adr\0022): que decide cada uno y que se
# elegiria en equipos distintos. Las cifras de RAM y de tarjeta son simuladas:
# no dicen cuanto tarda ninguno de esos equipos. Tambien, la voz fija durante
# una lectura y la muestra corta, con dobles.

BeforeAll {
    $script:raiz = Split-Path -Parent $PSScriptRoot
    foreach ($m in 'Core', 'Translate', 'Player', 'Profiles') { . (Join-Path $raiz "lib\ReadAloud.$m.ps1") }
    $errores = $null
    $script:arbol = [Management.Automation.Language.Parser]::ParseFile((Join-Path $raiz 'read_aloud_daemon.ps1'), [ref]$null, [ref]$errores)
    foreach ($nombre in 'Get-ReadingKey', 'Get-VoiceWait', 'Set-ReadingRoute', 'Set-VoiceBackoff', 'Add-BackToQueue', 'Invoke-VoiceSample', 'Start-VoiceSample', 'Receive-VoiceSample', 'Stop-VoiceSample') {
        $f = $arbol.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $nombre }, $true)
        . ([scriptblock]::Create($f.Extent.Text))
    }
    # Los tamanos de los archivos que instala setup.ps1.
    $script:instalados = @(
        @{ Id = 'bergamot'; Engine = 'bergamot'; Quality = 2.57; CacheMiB = 0; FileMiB = 40 }
        @{ Id = 'hymt2-1.8b'; Engine = 'llama'; Quality = 3.515; CacheMiB = 256; FileMiB = 1080 }
        @{ Id = 'hymt2-7b'; Engine = 'llama'; Quality = 4.43; CacheMiB = 512; FileMiB = 4411 }
    )
    function Get-Eleccion {
        # Con que se traduciria con un perfil en un equipo.
        param([string]$Perfil, [double]$RamTotal, [double]$RamLibre, [int]$Nucleos, [double]$TarjetaLibre = -1, [double]$TarjetaUsada = 0, [bool]$Voz = $false, [bool]$Cargada = $Voz, [bool]$Ocupada = $false)
        $s = @{ BasicVoice = 'auto'; TranslateQuality = 'auto'; TranslatePriority = 'auto'; TranslateDevice = 'auto' }
        $p = Get-ProfilePolicy -Name $Perfil -RamTotalMiB $RamTotal -Processors $Nucleos -Settings $s
        $o = @{ Quality = (Get-ProfileValue $p $s 'TranslateQuality'); Priority = (Get-ProfileValue $p $s 'TranslatePriority'); Where = (Get-ProfileValue $p $s 'TranslateDevice'); SingleOwner = $p.SingleOwner; BestTranslator = $p.BestTranslator }
        $equipo = @{ RamAvailableMiB = $RamLibre; GpuFreeMiB = $TarjetaLibre; GpuUsedMiB = $TarjetaUsada; GpuBusy = $Ocupada; PhysicalCores = $Nucleos }
        $conVoz = $Voz -and $p.GpuAllowed
        return Select-TranslationCombo -Translators $instalados -Device $equipo -Voice (New-VoiceState -Available $conVoz -Loaded ($conVoz -and $Cargada)) -Options $o
    }
}

Describe 'Get-ProfilePolicy' {
    It 'Automatico en un equipo normal no manda sobre nada' {
        $p = Get-ProfilePolicy -Name 'auto' -RamTotalMiB 8192 -Processors 4 -Settings @{ TranslateQuality = 'auto' }
        $p.Overrides.Count | Should -Be 0
        $p.GpuAllowed | Should -BeTrue
        $p.Limited | Should -BeFalse
    }

    It 'Automatico en uno pequeno respeta lo que la persona eligio' {
        $p = Get-ProfilePolicy -Name 'auto' -RamTotalMiB 4096 -Processors 2 -Settings @{ TranslateQuality = 'high'; BasicVoice = 'auto' }
        $p.Limited | Should -BeTrue
        $p.MaxThreads | Should -Be 1
        $p.Overrides.ContainsKey('TranslateQuality') | Should -BeFalse
        $p.Overrides.BasicVoice | Should -Be 'piper'
    }

    It 'un valor que no existe es Automatico' {
        (Get-ProfilePolicy -Name 'turbo').Id | Should -Be 'auto'
        (Get-ProfilePolicy -Name '').Id | Should -Be 'auto'
    }

    It 'Equipo limitado no lee con la voz de la tarjeta, y no se olvida cual era' {
        $s = @{ EngineEs = 'qwen'; Performance = 'ahorro' }
        $p = Get-ProfilePolicy -Name 'limited' -RamTotalMiB 32768 -Processors 16 -Settings $s
        (Limit-VoiceToProfile -Policy $p -Voice @{ Engine = 'qwen'; VoiceId = 'mia' }).Engine | Should -Be 'piper'
        $s.EngineEs | Should -Be 'qwen'
        Get-ProfileValue $p $s 'Performance' | Should -Be 'ahorro'
    }
}

Describe 'Que se elige en cada equipo (simulado)' {
    It '<Perfil>, <Que>: <Combo>' -ForEach @(
        @{ Que = '2 nucleos y 4 GB'; Perfil = 'auto'; RamTotal = 4096; RamLibre = 1200; Nucleos = 2; Combo = 'piper+bergamot@cpu' }
        @{ Que = '2 nucleos y 4 GB'; Perfil = 'maximum'; RamTotal = 4096; RamLibre = 1200; Nucleos = 2; Combo = 'piper+bergamot@cpu' }
        @{ Que = '4 nucleos y 8 GB sin tarjeta'; Perfil = 'limited'; RamTotal = 8192; RamLibre = 5000; Nucleos = 4; Combo = 'piper+bergamot@cpu' }
        @{ Que = '4 nucleos y 8 GB sin tarjeta'; Perfil = 'maximum'; RamTotal = 8192; RamLibre = 5000; Nucleos = 4; Combo = 'piper+hymt2-1.8b@cpu' }
        @{ Que = '4 nucleos y 8 GB casi llenos'; Perfil = 'maximum'; RamTotal = 8192; RamLibre = 1500; Nucleos = 4; Combo = 'piper+bergamot@cpu' }
        @{ Que = 'tarjeta de 8 GB con la voz cargada'; Perfil = 'maximum'; RamTotal = 32768; RamLibre = 16000; Nucleos = 8; TarjetaLibre = 2000; TarjetaUsada = 6151; Voz = $true; Combo = 'piper+hymt2-7b@gpu' }
        @{ Que = 'tarjeta de 8 GB con la voz cargada y poca RAM'; Perfil = 'maximum'; RamTotal = 32768; RamLibre = 2000; Nucleos = 8; TarjetaLibre = 2000; TarjetaUsada = 6151; Voz = $true; Combo = 'piper+hymt2-7b@gpu' }
        @{ Que = 'tarjeta de 8 GB con la voz cargada'; Perfil = 'limited'; RamTotal = 32768; RamLibre = 16000; Nucleos = 8; TarjetaLibre = 2000; TarjetaUsada = 6151; Voz = $true; Combo = 'piper+bergamot@cpu' }
        @{ Que = 'tarjeta de 24 GB: caben los dos'; Perfil = 'maximum'; RamTotal = 32768; RamLibre = 16000; Nucleos = 8; TarjetaLibre = 18000; TarjetaUsada = 6151; Voz = $true; Combo = 'qwen+hymt2-7b@gpu' }
        @{ Que = 'sin tarjeta y con RAM para el 7B'; Perfil = 'maximum'; RamTotal = 65536; RamLibre = 40000; Nucleos = 8; Combo = 'piper+hymt2-7b@cpu' }
        @{ Que = 'tarjeta ocupada y con RAM para el 7B, que frena la voz propia'; Perfil = 'maximum'; RamTotal = 65536; RamLibre = 40000; Nucleos = 8; TarjetaLibre = 2000; TarjetaUsada = 6151; Voz = $true; Ocupada = $true; Combo = 'qwen+hymt2-1.8b@cpu' }
        @{ Que = 'tarjeta de 8 GB que usa el entrenador'; Perfil = 'maximum'; RamTotal = 16384; RamLibre = 4000; Nucleos = 8; TarjetaLibre = 7000; TarjetaUsada = 1151; Ocupada = $true; Combo = 'piper+hymt2-1.8b@cpu' }
        @{ Que = 'tarjeta de 8 GB sin poder leerla'; Perfil = 'maximum'; RamTotal = 16384; RamLibre = 4000; Nucleos = 8; TarjetaLibre = -1; Combo = 'piper+hymt2-1.8b@cpu' }
    ) {
        $a = @{} + $_; $a.Remove('Que'); $a.Remove('Combo')
        (Get-Eleccion @a).Combo.Id | Should -Be $Combo
    }

    It 'Equilibrado no pone dos modelos en la tarjeta ni cierra la voz, con <Libre> MiB libres' -ForEach @(@{ Libre = 2000 }, @{ Libre = 18000 }) {
        $c = (Get-Eleccion -Perfil 'balanced' -RamTotal 32768 -RamLibre 16000 -Nucleos 8 -TarjetaLibre $Libre -TarjetaUsada 6000 -Voz $true).Combo
        $c.Voice | Should -Be 'qwen'
        $c.Where | Should -Be 'cpu'
    }

    It 'ningun perfil elige algo que no cabe' {
        foreach ($perfil in 'auto', 'limited', 'balanced', 'maximum') { foreach ($ram in 1500, 3000, 6000, 12000, 24000) { foreach ($vram in -1, 500, 3000, 6500, 12000, 24000) { foreach ($voz in $false, $true) {
            if ($voz -and $vram -lt 0) { continue }
            $c = (Get-Eleccion -Perfil $perfil -RamTotal 32768 -RamLibre $ram -Nucleos 8 -TarjetaLibre $vram -TarjetaUsada 5500 -Voz $voz).Combo
            if (-not $c.Fits -and $c.Translator.Engine -ne 'bergamot') { throw "$perfil, $ram MiB de RAM y $vram de tarjeta: $($c.Id) no cabe" }
            if ($perfil -eq 'limited' -and $c.Where -eq 'gpu') { throw 'limited uso la tarjeta' }
        } } } }
    }

    It 'explica lo mejor que no cabe con sus cifras' {
        $v = Get-TranslationPreview (Get-Eleccion -Perfil 'maximum' -RamTotal 16384 -RamLibre 4000 -Nucleos 8 -TarjetaLibre 3000)
        $v.Id | Should -Be 'hymt2-1.8b'
        $v.Blocked.Id | Should -Be 'hymt2-7b'
        $v.Blocked.Kind | Should -Be 'room'
        $v.Blocked.NeedMiB | Should -BeGreaterThan $v.Blocked.HaveMiB
        (Get-TranslationPreview (Get-Eleccion -Perfil 'limited' -RamTotal 4096 -RamLibre 2500 -Nucleos 2)).Blocked | Should -BeNullOrEmpty
    }

    It 'no dice que no cabe el mismo traductor que ya eligio con otra voz' {
        $e = Get-Eleccion -Perfil 'maximum' -RamTotal 32768 -RamLibre 2000 -Nucleos 8 -TarjetaLibre 2000 -TarjetaUsada 6151 -Voz $true
        $v = Get-TranslationPreview $e
        $v.Id | Should -Be 'hymt2-7b'
        @($e.Candidates | Where-Object { $_.Translator.Id -eq 'hymt2-7b' -and -not $_.Fits }).Count | Should -BeGreaterThan 0
        $v.Blocked | Should -BeNullOrEmpty
    }

    It 'el coste de Maximo: turnos si no caben juntos, la suma si caben' {
        $voz = New-VoiceState -Available $true -Loaded $true
        $c = Get-ProfileCost -Translators $instalados -Voice $voz -GpuTotalMiB 8151
        $c.Suspends | Should -BeTrue
        $c.GpuMiB | Should -Be 6554
        $c = Get-ProfileCost -Translators $instalados -Voice $voz -GpuTotalMiB 24564
        $c.Suspends | Should -BeFalse
        $c.GpuMiB | Should -Be (6554 + 4411 + 512 + 400)
        $c = Get-ProfileCost -Translators $instalados -Voice (New-VoiceState) -GpuTotalMiB 0
        $c.GpuMiB | Should -Be 0
        $c.RamMiB | Should -Be 5514
    }
}

Describe 'La voz no cambia a mitad de una lectura' {
    BeforeEach {
        $cfg = @{ Engines = @{ es = 'qwen'; en = 'qwen' } }
        $sync = @{ RouteVersion = 0; Generation = 1; QwenHold = $false; VoiceBasic = ''; VoiceRamWait = $false; OwnVoiceGen = -1; Priority = -1; PriorityGen = 0 }
        $cfg.Qwen = @{ BusyFile = '' }
        $qwenCleanExits = @(0, 3, 4, 5)
        $qwenWatch = @{ Failures = 0; WaitUntil = [DateTime]::MinValue }
        $processes = @{ qwen = @{ Process = @{ HasExited = $false; ExitCode = 0 } } }
        $script:lista = $true; $script:cabe = $true; $script:ocupada = $false; $script:abre = 0
        function Test-GpuBusyFile { param($BusyFile) $ocupada }
        function Test-QwenReady { $processes.ContainsKey('qwen') -and $lista }
        function Test-QwenRoom { $cabe }
        function Write-SynthLog { param($Message) }
        function Get-PiperProcess { param($Lang, $Key) $script:abre++; $processes['qwen'] = @{ Process = @{ HasExited = $false; ExitCode = 0 } } }
        $script:rutaPropia = $false; $script:rutaDe = ''; $script:rutaBasica = ''; $script:piperReason = ''; $script:toca = 'qwen'
        function Get-BasicKey { param($Lang) $Lang }
        function Get-SynthKey { param($Lang) if ($toca -eq 'qwen') { $script:piperReason = ''; return 'qwen' }; $script:piperReason = $toca; return $Lang }
        function Get-Tramo {
            param([int]$Lectura, [int]$Indice, $Lang = 'es')
            $sync.Generation = $Lectura
            $k = Get-ReadingKey -Job @{ Generation = $Lectura; Index = $Indice; Lang = $Lang }
            if ($k -eq 'qwen') { $script:rutaPropia = $true }
            return $k
        }
        function Get-Espera { param([int]$Indice = 1, $Lang = 'es') Get-VoiceWait -Job @{ Generation = $sync.Generation; Index = $Indice; Lang = $Lang } }
    }

    It 'empieza con la basica porque la propia carga, y sigue asi hasta la lectura siguiente' {
        $script:toca = 'qwen_cargando'
        Get-Tramo 1 0 | Should -Be 'es'
        $script:toca = 'qwen'
        Get-Tramo 1 1 | Should -Be 'es'
        $piperReason | Should -Be 'qwen_cargando'
        Get-Tramo 1 2 'en' | Should -Be 'en'
        Get-Tramo 2 0 | Should -Be 'qwen'
    }

    It 'la que ya sono con la propia la espera: <Motivo>' -ForEach @(
        @{ Motivo = 'tarjeta_ocupada' }, @{ Motivo = 'cedida_al_traductor' }, @{ Motivo = 'ram_justa' }, @{ Motivo = 'tarjeta_llena' }, @{ Motivo = 'qwen_cargando' }
    ) {
        Get-Tramo 1 0 | Should -Be 'qwen'
        switch ($Motivo) {
            'tarjeta_ocupada' { $script:ocupada = $true }
            'cedida_al_traductor' { $sync.QwenHold = $true }
            'qwen_cargando' { $script:lista = $false }
            default { $processes.Clear(); $script:cabe = $false; $sync.VoiceRamWait = $Motivo -eq 'ram_justa' }
        }
        1..3 | ForEach-Object { Get-Espera | Should -Be $Motivo; Get-Tramo 1 1 | Should -Be 'espera' }
        $script:ocupada = $false; $sync.QwenHold = $false; $script:cabe = $true
        if (-not $processes.Count) { Get-Espera | Should -Be 'qwen_cargando' -Because 'se abre sola en cuanto cabe'; $abre | Should -Be 1 }
        $script:lista = $true
        Get-Espera | Should -Be ''
        Get-Tramo 1 1 | Should -Be 'qwen'
    }

    It 'si se cerro por falta de uso se abre otra vez, y no cuenta como fallo' {
        [void](Get-Tramo 1 0)
        $processes.qwen.Process = @{ HasExited = $true; ExitCode = 3 }
        $script:lista = $false
        Get-Espera | Should -Be 'qwen_cargando'
        $abre | Should -Be 1
        $qwenWatch.Failures | Should -Be 0
    }

    It 'si falla al cargar no se reabre sin parar: cada vez espera mas' {
        [void](Get-Tramo 1 0)
        foreach ($n in 1..3) {
            $processes.qwen = @{ Process = @{ HasExited = $true; ExitCode = 1 } }
            1..5 | ForEach-Object { Get-Espera | Should -Be 'qwen_fallo' }
            $qwenWatch.Failures | Should -Be $n
            ($qwenWatch.WaitUntil - [DateTime]::UtcNow).TotalSeconds | Should -BeGreaterThan (30 * [Math]::Pow(2, $n - 1) - 5)
            $qwenWatch.WaitUntil = [DateTime]::MinValue
        }
        $abre | Should -Be 0
    }

    It 'la persona puede seguir con la basica, solo en esa lectura' {
        [void](Get-Tramo 1 0)
        $sync.QwenHold = $true
        Get-Espera | Should -Not -Be ''
        $sync.VoiceBasic = '1/0'
        Get-Espera | Should -Be ''
        Get-Tramo 1 1 | Should -Be 'es'
        $piperReason | Should -Be 'elegida'
        $sync.QwenHold = $false
        Get-Tramo 1 2 | Should -Be 'es'
        Get-Tramo 2 0 | Should -Be 'qwen'
    }

    It 'no espera si se eligio otra voz, si es otra lectura ni para el idioma que no la usa' {
        [void](Get-Tramo 1 0)
        $sync.QwenHold = $true
        Get-VoiceWait -Job @{ Generation = 7; Index = 1; Lang = 'es' } | Should -Be ''
        Get-VoiceWait -Job $null | Should -Be ''
        $sync.RouteVersion++
        Get-Espera | Should -Be 'cedida_al_traductor' -Because 'un ajuste que no cambia la voz no la pierde'
        $cfg.Engines.es = 'piper'
        Get-Espera | Should -Be ''
        $sync.Generation = 2
        Get-Espera 0 'en' | Should -Be '' -Because 'esta lectura aun no sono'
    }

    It 'si empezo con audio guardado de la propia, la espera para seguir' {
        $sync.OwnVoiceGen = 1; $script:lista = $false
        Get-Tramo 1 5 | Should -Be 'espera'
        $sync.OwnVoiceGen = -1
        $script:toca = 'qwen_cargando'
        Get-Tramo 2 0 | Should -Be 'es' -Because 'sin nada sonado empieza enseguida con la basica'
    }

    It 'lo que no se genero vuelve a su sitio, sin pisar un salto ni traer otra lectura' {
        $sync.SynthJobs = New-Object 'Collections.Concurrent.ConcurrentQueue[object]'
        Add-BackToQueue @(@{ Generation = 1; Index = 6 }, @{ Generation = 1; Index = 5 }, @{ Generation = 0; Index = 2 })
        $sync.SynthJobs.Count | Should -Be 2
        $sync.Priority | Should -Be 5
        $sync.PriorityJump | Should -BeFalse
        $sync.Priority = 40; $sync.PriorityJump = $true
        Add-BackToQueue @{ Generation = 1; Index = 7 }
        $sync.Priority | Should -Be 40
        $sync.PriorityJump | Should -BeTrue
    }

    It 'un cambio pedido por la persona vale para la lectura en curso' {
        $script:toca = 'qwen_cargando'
        Get-Tramo 1 0 | Should -Be 'es'
        $script:toca = 'qwen'
        $sync.RouteVersion++
        Get-Tramo 1 1 | Should -Be 'qwen'
    }

    It 'el calentamiento no decide la voz de la lectura' {
        $script:toca = 'qwen_cargando'
        Get-Tramo 0 -1 | Should -Be 'es'
        $script:toca = 'qwen'
        Get-Tramo 0 0 | Should -Be 'qwen'
    }
}

Describe 'Detener una lectura' {
    BeforeAll {
        # Solo el trozo de Stop-Playback que suelta lo pendiente.
        $f = $arbol.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Stop-Playback' }, $true)
        $si = $f.Find({ param($n) $n -is [Management.Automation.Language.IfStatementAst] -and $n.Extent.Text -match 'Stop-UselessGroup' }, $true)
        $script:soltar = [scriptblock]::Create($si.Extent.Text)
        function Stop-UselessGroup { $script:cancelados += [int](Test-GroupUseless -Group $sync.SynthGroup -Generation $sync.Generation) }
    }

    It '<Reason>: cancela lo que se estaba generando (<Cancela>)' -ForEach @(
        @{ Reason = 'detenida'; Cancela = 1; Generacion = 4 }
        @{ Reason = 'salida'; Cancela = 1; Generacion = 4 }
        @{ Reason = 'reemplazada'; Cancela = 0; Generacion = 3 }
    ) {
        $script:cancelados = 0
        $sync = @{ Generation = 3; SynthGroup = @{ Generation = 3; Indexes = @(9, 10) } }
        $state = @{ Generation = 3 }
        . $soltar
        $cancelados | Should -Be $Cancela
        $sync.Generation | Should -Be $Generacion
        $state.Generation | Should -Be $Generacion
    }
}

Describe 'La muestra corta' {
    BeforeEach {
        $script:pasos = New-Object System.Collections.Generic.List[string]
        $script:muestra = $null
        $script:volume = 0.3
        $script:muestraPlayer = [pscustomobject]@{ Volume = 1.0 }
        $muestraPlayer | Add-Member ScriptMethod Open { param($u) $script:pasos.Add('abre') }
        $muestraPlayer | Add-Member ScriptMethod Play { $script:pasos.Add('suena') }
        $muestraPlayer | Add-Member ScriptMethod Close { $script:pasos.Add('cierra') }
        $state = @{ IsPlaying = $true; Position = 12.5 }
        $settings = @{ EngineEs = 'qwen'; DeviceProfile = 'auto' }
        $engines = @{ es = 'qwen' }
        $models = @{ es = 'voz' }
        $paths = @{ TmpDir = "$TestDrive" }
        $sync = @{ SampleJob = $null; SynthSignal = (New-Object Threading.AutoResetEvent($false)) }
        function Get-UiLanguage { 'es' }
        function Toggle-Playback { $state.IsPlaying = -not $state.IsPlaying; $script:pasos.Add($(if ($state.IsPlaying) { 'sigue' } else { 'pausa' })) }
        function Stop-UselessGroup { $script:pasos.Add('cancela') }
        function Update-MuestraNota { param($Estado, $Motor, $Suplente) $script:nota = "$Estado $Motor $Suplente".Trim() }
        function Set-Listo { [IO.File]::WriteAllText($muestra.Wav, 'x'); @{ Wav = $muestra.Wav; Ok = $true; Engine = 'piper' } }
    }

    It 'pausa la lectura solo al sonar, la retoma al terminar y no deja nada' {
        $antes = $settings | ConvertTo-Json
        Start-VoiceSample
        $state.IsPlaying | Should -BeTrue
        $sync.SampleJob.Text | Should -Match 'muestra corta'
        $d = Set-Listo
        Receive-VoiceSample $d
        $nota | Should -Be 'suena piper True'
        Stop-VoiceSample -Motivo 'fin'
        $pasos -join ' ' | Should -Be 'pausa abre suena cierra sigue'
        $state.Position | Should -Be 12.5
        Test-Path $d.Wav | Should -BeFalse
        $settings | ConvertTo-Json | Should -Be $antes
    }

    It 'pulsar otra vez la cancela mientras se genera, y lo que llegue tarde se borra' {
        Start-VoiceSample
        $d = Set-Listo
        Start-VoiceSample
        $sync.SampleJob | Should -BeNullOrEmpty
        [IO.File]::WriteAllText($d.Wav, 'x')
        Receive-VoiceSample $d
        $pasos -join ' ' | Should -Be 'cancela'
        Test-Path $d.Wav | Should -BeFalse
        $state.IsPlaying | Should -BeTrue
    }

    It 'si la persona ya hizo otra cosa con la lectura, no la retoma' {
        Start-VoiceSample
        Receive-VoiceSample (Set-Listo)
        Stop-VoiceSample -NoResume
        $state.IsPlaying | Should -BeFalse
    }

    It 'sin lectura, o en pausa, no arranca ninguna' {
        $state.IsPlaying = $false
        Start-VoiceSample
        Receive-VoiceSample (Set-Listo)
        Stop-VoiceSample -Motivo 'fin'
        $state.IsPlaying | Should -BeFalse
    }

    It 'si falla lo dice y la lectura no se entera' {
        Start-VoiceSample
        Receive-VoiceSample @{ Wav = $muestra.Wav; Ok = $false; Engine = 'piper' }
        $nota | Should -Be 'fallo'
        $pasos | Should -Not -Contain 'pausa'
    }

    It 'nunca carga la voz propia, y cierra lo que abrio (<Caso>)' -ForEach @(
        @{ Caso = 'sin cargar'; Lista = $false; Hold = $false; Ocupada = $false; Key = 'es' }
        @{ Caso = 'cedida'; Lista = $true; Hold = $true; Ocupada = $false; Key = 'es' }
        @{ Caso = 'tarjeta ocupada'; Lista = $true; Hold = $false; Ocupada = $true; Key = 'es' }
        @{ Caso = 'cargada'; Lista = $true; Hold = $false; Ocupada = $false; Key = 'qwen' }
    ) {
        $sync.QwenHold = $Hold
        $processes = @{ qwen = @{ Writer = (New-Object IO.StringWriter) } }
        $cfg = @{ Engines = @{ es = 'qwen' }; Qwen = @{ BusyFile = '' } }
        $lista = $Lista; $ocupada = $Ocupada
        function Test-QwenReady { $lista }
        function Test-GpuBusyFile { param($BusyFile) $ocupada }
        function Get-BasicKey { param($Lang) $Lang }
        function Invoke-SynthBatch { param($Key, $Batch, [switch]$Final) $script:usada = $Key; if (-not $processes.ContainsKey($Key)) { $processes[$Key] = @{ Writer = (New-Object IO.StringWriter) } } }
        Invoke-VoiceSample -Job @{ Sample = $true; Generation = -1; Index = -1; Lang = 'es'; Text = 'x'; Wav = 'x' }
        $usada | Should -Be $Key
        @($processes.Keys) | Should -Be @('qwen')
    }
}
