# Un texto largo empieza a sonar con el principio preparado y el resto se
# prepara por tramos. Usa las funciones reales del residente y un panel de
# texto de verdad, sin ventana, voz ni audio.
BeforeAll {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    $raiz = Join-Path $PSScriptRoot '..'
    foreach ($l in 'Core', 'Languages', 'Text', 'Player', 'Events', 'Reading') { . (Join-Path $raiz "lib\ReadAloud.$l.ps1") }
    $errores = $null
    $arbol = [Management.Automation.Language.Parser]::ParseFile((Resolve-Path (Join-Path $raiz 'read_aloud_daemon.ps1')).Path, [ref]$null, [ref]$errores)
    if ($errores.Count) { throw $errores[0] }
    foreach ($n in 'Start-Speaking', 'Stop-Playback', 'Add-ReadingChunk', 'Request-ChunkRepair', 'Update-Offsets', 'Get-GlobalPosition', 'Start-AudioWait',
        'Invoke-Seek', 'Invoke-Skip', 'Invoke-SentenceStep', 'Get-ActivePosition', 'Start-Chunk', 'Start-FromChunk', 'Complete-Playback', 'New-PanelParagraph', 'Add-ChunkRun', 'Split-ChunkRun', 'Add-PanelChunk',
        'Build-TextPanel', 'Update-Highlight', 'Clear-WordHighlight', 'Update-WordHighlight', 'Get-RunTextOffset', 'Toggle-Playback', 'New-AudioWaitCounts') {
        $f = $arbol.Find({ param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $n }, $true)
        if (!$f) { throw "falta $n" }
        . ([scriptblock]::Create($f.Extent.Text))
    }
    $nodo = $arbol.Find({ param($x) $x -is [Management.Automation.Language.InvokeMemberExpressionAst] -and $x.Member.Value -eq 'add_MediaEnded' -and $x.Expression.Extent.Text -eq '$instancia' }, $true)
    $script:alTerminar = $nodo.Arguments[0].ScriptBlock.GetScriptBlock()

    function T([string]$x) { $x }
    foreach ($n in 'Write-DaemonLog', 'Write-ActionEvent', 'Register-SupportUse', 'Stop-VoiceSample', 'Stop-Settle', 'Suspend-Settle', 'Update-AudioOutput',
        'Update-TranslateButtons', 'Update-ModeBadge', 'Show-ReadingWindow', 'Hide-PlayerWindow', 'Set-PlayIcon', 'Complete-AudioWait', 'Show-ChunkInPanel',
        'Update-PairHighlight', 'Resume-ActivePlayer') { Set-Item "function:$n" {} }
    function Write-AudioWaitSummary { param([string]$Reason) $state.AudioWaits = $null; $script:finales.Add($Reason) }
    function Write-ReadingEvent { param($Text, $Requested, $Lang, $Pauses, $PlanMs, $Reused, $FirstBatchMs, $WindowMs, $Via, [switch]$Cut) $script:eventos.Add(@{ Fragmentos = $state.Chunks.Count; Cortado = [bool]$Cut; Via = $Via }) }
    function Reset-ReadingBar { $state.IsPlaying = $true }
    function Test-PlayerAutoClose { $false }
    function Find-Settle { }
    function Test-SettleNeeded { $false }
    function Get-ConfiguredPauses { Get-DefaultPauses }
    function Get-ReadingMs { 1 }
    function Get-SynthAudioEngine { 'piper' }
    function Get-ActivePlayer { $players[$state.Active] }
    function Get-IdlePlayer { $players[1 - $state.Active] }
    function Stop-UselessGroup { param([int]$Target = -1) }
    function New-Doble {
        $p = [pscustomobject]@{ Source = $null; Volume = 1.0; SpeedRatio = 1.0; Position = [timespan]::Zero }
        foreach ($m in 'Play', 'Pause', 'Stop', 'Close') { $p | Add-Member ScriptMethod $m { } }
        $p | Add-Member ScriptMethod Open { param($u) $this.Source = $u }
        return $p
    }
    $script:colores = @{ Pendiente = [Windows.Media.Brushes]::White; Actual = [Windows.Media.Brushes]::Blue; Leido = [Windows.Media.Brushes]::Gray
                         Fondo = [Windows.Media.Brushes]::Navy; Ninguno = [Windows.Media.Brushes]::Transparent; Palabra = [Windows.Media.Brushes]::Red }
    $script:fuente = 13
    $script:frases = 60
    $script:texto = (0..($frases - 1) | ForEach-Object { "En la jornada $($_ + 1), el farero anoto las cuentas del taller y despues las conto a los demas." + $(if ($_ % 5 -eq 4) { "`n`n" } else { ' ' }) }) -join ''

    function Reset-Lector {
        $script:finales = New-Object System.Collections.Generic.List[string]
        $script:eventos = New-Object System.Collections.Generic.List[object]
        $script:players = @((New-Doble), (New-Doble))
        $script:settled = @($null, $null)
        $script:pcmOutput = $false; $script:speed = 1.0; $script:volume = 1.0; $script:panelVisible = $true
        $script:preferredQwen = $null; $script:preferredKokoro = $false; $script:origenAccion = 'atajo'
        $script:invariant = [Globalization.CultureInfo]::InvariantCulture
        $script:engines = @{ es = 'piper'; en = 'piper' }
        $script:synthConfig = @{ AudioCache = @{ Minutes = 0 }; Kokoro = @{ Langs = @() }; SentenceSilence = '0.2' }
        $script:settings = @{ MinChunkChars = 25; FirstChunkChars = 70; MaxChunkChars = 180; FallbackLanguage = 'es'; HighlightWord = $true; SkipSeconds = 10; ReadAhead = 'full' }
        $script:perfil = @{ Id = 'auto'; Limited = $false }
        $script:paths = @{ TmpDir = (Join-Path $TestDrive 'tmp') }
        [void][IO.Directory]::CreateDirectory($paths.TmpDir)
        $script:sync = @{ Generation = 0; Priority = -1; PriorityGen = 0; PriorityJump = $false; AheadFloor = 0; AheadLimit = 2; TranslateWanted = 0
                          SynthSignal = (New-Object Threading.AutoResetEvent $false); SynthJobs = [Collections.Concurrent.ConcurrentQueue[object]]::new()
                          SynthDone = [Collections.Concurrent.ConcurrentQueue[object]]::new() }
        $script:ui = @{ TextView = (New-Object Windows.Controls.RichTextBox); LangBadge = @{ MinWidth = 0; ActualWidth = 1; Text = '' } }
        $script:runs = New-Object System.Collections.Generic.List[object]
        $script:wordMark = @{ Chunk = -1; Word = -1 }
        $script:state = [pscustomobject]@{ Generation = 0; Chunks = (New-Object System.Collections.Generic.List[object]); PlayIndex = -1; IsPlaying = $false; Active = 0
            PreloadIndex = -1; ActivePcm = $null; HighlightIndex = -1; IsSeeking = $false; PendingSeek = $null; Total = 0.0; ReadyDuration = 0.0; LastText = ''
            LastTextAt = [datetime]::MinValue; Requested = 'Auto'; Finished = $true; WaitingForNext = $false; WaitTarget = -1; WaitExtra = 0.0; AudioWait = $null; AudioWaits = $null
            Translation = $null; ReadingStart = $null; Plan = $null; Estimates = (New-ReadingEstimates); Ahead = (New-ReadAhead) }
    }
    function Step-Todo { $n = 0; while ($state.Plan) { Step-ReadingPlan; if (++$n -gt 5000) { throw 'no termina' } } }
    function Set-Listos([int[]]$Cuales) { foreach ($i in $Cuales) { $state.Chunks[$i].Ready = $true; $state.Chunks[$i].Duration = 6.0 }; $state.Estimates.Dirty = $true; Update-ReadingEstimates -Force }
    # Lo que hace el hilo de voz al encontrar una prioridad.
    function Get-Cola { $j = @($sync.SynthJobs.ToArray() | Where-Object { $_.Generation -eq $sync.Generation -and -not $state.Chunks[$_.Index].Ready } | ForEach-Object { [int]$_.Index }); @(Get-JobOrder -Pending $j -Priority $sync.Priority) }
    function Get-TextoPanel { ($ui.TextView.Document.Blocks | ForEach-Object { (New-Object Windows.Documents.TextRange($_.ContentStart, $_.ContentEnd)).Text }) -join "`n" }
}

Describe 'El plan de lectura por tramos' {
    It 'da los mismos fragmentos que entero, sin importar los tramos' {
        $t = "# Titulo`n`nUna frase. Otra frase corta. This is an English sentence with several words in it.`n`n| a | b |`n|---|---|`n| 1 | 10 000 metros |`n`n- uno`n- dos`n`n" + ('una lista larga, con comas y sin punto final, ' * 20)
        $entero = Build-SpeechPlan -Text $t
        foreach ($tramo in 1, 3) {
            $p = New-SpeechPlan -Text $t
            $vistos = New-Object System.Collections.Generic.List[string]
            while (!$p.Done) {
                $n = $p.Chunks.Count
                Step-SpeechPlan -Plan $p -MinChunks ($n + $tramo)
                # Lo que ya salio no cambia despues: se copia en el momento.
                for ($i = $n; $i -lt $p.Chunks.Count; $i++) { $c = $p.Chunks[$i]; $vistos.Add(($c.Lang, $c.Text, $c.Display, $c.Block, $c.Kind, $c.PauseAfter -join '|')) }
            }
            $vistos | Should -Be @($entero.Chunks | ForEach-Object { $_.Lang, $_.Text, $_.Display, $_.Block, $_.Kind, $_.PauseAfter -join '|' })
            $p.CharsDone | Should -Be $p.Chars
            $p.DocumentLang | Should -Be $entero.DocumentLang
        }
    }

    It 'un texto vacio termina sin fragmentos' {
        (Build-SpeechPlan -Text '').Chunks.Count | Should -Be 0
    }
}

Describe 'Empezar a leer un texto largo' {
    BeforeEach { Reset-Lector; Start-Speaking -Text $texto }
    AfterEach { $sync.SynthSignal.Dispose() }

    It 'arranca con los primeros fragmentos y prepara el resto despues, en orden y una sola vez' {
        $state.Chunks.Count | Should -BeGreaterOrEqual 12
        $state.Chunks.Count | Should -BeLessThan $frases
        $state.AudioWait.Kind | Should -Be 'arranque'
        $eventos.Count | Should -Be 0
        $previsto = $state.Total
        Step-Todo
        $entero = Build-SpeechPlan -Text $texto -Pauses (Get-DefaultPauses)
        @($state.Chunks | ForEach-Object { $_.Text }) | Should -Be @($entero.Chunks | ForEach-Object { $_.Text })
        @($state.Chunks | ForEach-Object { $_.PauseAfter }) | Should -Be @($entero.Chunks | ForEach-Object { $_.PauseAfter })
        @($sync.SynthJobs.ToArray() | ForEach-Object { $_.Index }) | Should -Be @(0..($entero.Chunks.Count - 1))
        # La duracion total ya se veia desde el principio.
        $previsto | Should -BeGreaterThan ($state.Total * 0.8)
        $previsto | Should -BeLessThan ($state.Total * 1.2)
        $eventos.Count | Should -Be 1
        $eventos[0].Fragmentos | Should -Be $entero.Chunks.Count
        $eventos[0].Cortado | Should -BeFalse
        $eventos[0].Via | Should -Be 'atajo'
    }

    It 'el panel acaba igual que armado de una vez' {
        Step-Todo
        $porTramos = Get-TextoPanel
        $runs.Count | Should -Be $state.Chunks.Count
        Build-TextPanel
        Get-TextoPanel | Should -Be $porTramos
        $ui.TextView.Document.Blocks.Count | Should -Be ($frases / 5)
    }

    It 'detener a mitad cancela lo que falta por preparar' {
        Step-ReadingPlan
        $n = $state.Chunks.Count
        Stop-Playback
        $state.Plan | Should -BeNullOrEmpty
        $state.Chunks.Count | Should -Be 0
        $eventos[0].Cortado | Should -BeTrue
        $eventos[0].Fragmentos | Should -Be $n
        Step-ReadingPlan
        $state.Chunks.Count | Should -Be 0
        @($sync.SynthJobs.ToArray() | Where-Object { $_.Generation -eq $sync.Generation }).Count | Should -Be 0
    }

    It 'otra lectura a mitad no recibe frases de la anterior' {
        Step-ReadingPlan
        Start-Speaking -Text 'Un texto nuevo y corto que se lee entero de una vez.'
        $state.Plan | Should -BeNullOrEmpty
        Step-ReadingPlan
        $state.Chunks.Count | Should -Be 1
        $state.Chunks[0].Text | Should -Match 'texto nuevo'
        $eventos.Count | Should -Be 2
    }

    It 'un error al preparar el resto no deja una lectura a medias' {
        Mock Step-SpeechPlan { throw 'roto' }
        { Step-ReadingPlan } | Should -Throw 'roto'
        $state.Plan | Should -BeNullOrEmpty
        $state.Chunks.Count | Should -Be 0
        $state.Finished | Should -BeTrue
    }

    It 'oir todo lo preparado no termina la lectura si falta texto' {
        $ultimo = $state.Chunks.Count - 1
        Set-Listos (0..$ultimo)
        Start-Chunk -Index $ultimo
        & $alTerminar (Get-ActivePlayer) $null
        $state.Finished | Should -BeFalse
        $state.WaitingForNext | Should -BeTrue
        $finales | Should -Not -Contain 'terminada'
        Step-Todo
        $state.WaitingForNext | Should -BeTrue
        $state.Chunks.Count | Should -BeGreaterThan ($ultimo + 1)
        # Y al final de verdad, si.
        $ultimo = $state.Chunks.Count - 1
        Set-Listos (0..$ultimo)
        Start-Chunk -Index $ultimo
        & $alTerminar (Get-ActivePlayer) $null
        $state.Finished | Should -BeTrue
        $finales[-1] | Should -Be 'terminada'
    }

    It 'si lo que faltaba no tenia nada que leer, la lectura termina' {
        $ultimo = $state.Chunks.Count - 1
        Set-Listos (0..$ultimo)
        Start-Chunk -Index $ultimo
        & $alTerminar (Get-ActivePlayer) $null
        $c = $state.Plan.Cursor
        $c.Units = $null; $c.Held = $null; $c.Block = $c.Blocks.Count
        Step-ReadingPlan
        $state.Finished | Should -BeTrue
        $finales[-1] | Should -Be 'terminada'
    }
}

Describe 'Saltar en un texto que aun se prepara' {
    BeforeEach { Reset-Lector; Start-Speaking -Text $texto; Set-Listos (0..3); Start-Chunk -Index 0 }
    AfterEach { $sync.SynthSignal.Dispose() }

    It 'mas alla de lo preparado: espera, muestra el destino y salta ahi (en pausa: <Pausa>)' -ForEach @(@{ Pausa = $false }, @{ Pausa = $true }) {
        if ($Pausa) { Toggle-Playback }
        $destino = $state.Total * 0.9
        Invoke-Seek -TargetSeconds $destino -Origen 'barra'
        $state.Plan.SeekTo | Should -Be $destino
        Get-GlobalPosition | Should -Be $destino
        $state.WaitingForNext | Should -BeTrue
        for ($n = 0; $state.Plan -and $null -ne $state.Plan.SeekTo; $n++) { Step-ReadingPlan }
        $state.WaitTarget | Should -BeGreaterThan 40
        $sync.Priority | Should -Be $state.WaitTarget
        $sync.PriorityJump | Should -BeTrue
        $state.IsPlaying | Should -Be (-not $Pausa)
        [Math]::Abs((Get-GlobalPosition) - $destino) | Should -BeLessThan 12
    }

    It 'otro salto a algo preparado cambia el destino' {
        Invoke-Seek -TargetSeconds ($state.Total * 0.9)
        Invoke-Seek -TargetSeconds 7
        $state.Plan.SeekTo | Should -BeNullOrEmpty
        $state.PlayIndex | Should -Be 1
        $state.WaitingForNext | Should -BeFalse
        Step-Todo
        $state.PlayIndex | Should -Be 1
    }

    It 'al final del todo salta a la ultima frase' {
        Invoke-Seek -TargetSeconds 1e6
        Step-Todo
        $state.WaitTarget | Should -Be ($state.Chunks.Count - 1)
    }

    It 'detener mientras espera el destino lo olvida' {
        Invoke-Seek -TargetSeconds ($state.Total * 0.9)
        Stop-Playback
        Get-GlobalPosition | Should -Be 0
        Step-ReadingPlan
        $state.Chunks.Count | Should -Be 0
    }
}

Describe 'Que audio se genera primero' {
    BeforeEach { Reset-Lector; Start-Speaking -Text $texto; Step-Todo; $sync.Priority = -1 }
    AfterEach { $sync.SynthSignal.Dispose() }

    It 'al volver de un salto, el hueco va antes que el resto del texto' {
        Set-Listos (0..5)
        Start-Chunk -Index 0
        Start-FromChunk -Index 40
        (Get-Cola)[0] | Should -Be 40
        Set-Listos (40..44)
        Start-FromChunk -Index 3
        $state.PlayIndex | Should -Be 3
        # Antes seguia por la 45 hasta el final, y la 6 quedaba la ultima.
        (Get-Cola)[0..2] | Should -Be @(6, 7, 8)
        $sync.PriorityJump | Should -BeFalse
    }

    It 'esperar la frase siguiente la pone la primera' {
        Set-Listos (0..5)
        Start-Chunk -Index 5
        & $alTerminar (Get-ActivePlayer) $null
        $state.AudioWait.Index | Should -Be 6
        (Get-Cola)[0] | Should -Be 6
        $sync.PriorityJump | Should -BeTrue
    }

    It 'rehacer un audio fallido no espera a que se genere todo lo demas' {
        Set-Listos (0..5)
        Start-Chunk -Index 0
        Request-ChunkRepair $state.Chunks[4]
        (Get-Cola)[0] | Should -Be 4
    }

    It 'no insiste con un audio que fallo dos veces' {
        Set-Listos (0..5)
        Start-Chunk -Index 5
        $state.Chunks[6].AudioFailed = $true
        Request-NextAudio
        $sync.Priority | Should -Be 7
    }
}

Describe 'El panel de un texto largo' {
    BeforeEach { Reset-Lector; Start-Speaking -Text $texto; Step-Todo }
    AfterEach { $sync.SynthSignal.Dispose() }

    It 'los colores tras avanzar y retroceder son los de repintarlo entero' {
        foreach ($i in 0, 1, 30, 12, 13, 59, 0) {
            $state.PlayIndex = $i
            Update-Highlight
            $asi = @($runs | ForEach-Object { "$($_.Run.Foreground) $($_.Run.Background)" }) -join ','
            $asi = $asi.Replace(' ,', " $($colores.Ninguno),") + $(if ($asi.EndsWith(' ')) { $colores.Ninguno })
            Update-Highlight -Force
            (@($runs | ForEach-Object { "$($_.Run.Foreground) $($_.Run.Background)" }) -join ',') | Should -Be $asi
        }
    }

    It 'solo parte en palabras la frase que suena, sin cambiar el texto' {
        $antes = Get-TextoPanel
        $runs[7].Run.Inlines.Count | Should -Be 1
        Set-Listos (7..7)
        $state.PlayIndex = 7; $state.Finished = $false
        Update-WordHighlight
        $wordMark.Chunk | Should -Be 7
        @($runs[7].Words).Count | Should -BeGreaterThan 10
        $runs[7].Words[0].Background | Should -Be $colores.Palabra
        @($runs[7].Run.Inlines | Where-Object { $_.Tag -ne 7 }).Count | Should -Be 0
        $runs[8].Run.Inlines.Count | Should -Be 1
        Get-TextoPanel | Should -Be $antes
        # El diccionario cuenta desde el principio de la frase.
        $w = $runs[7].Words[3]
        $d = [string]$state.Chunks[7].Display
        $d.Substring((Get-RunTextOffset -Run $w), $w.Text.Length) | Should -Be $w.Text
    }

    It 'no toca una frase con texto seleccionado hasta que se suelta' {
        Set-Listos (7..7)
        $state.PlayIndex = 7; $state.Finished = $false
        $ui.TextView.Selection.Select($runs[7].Run.ContentStart, $runs[7].Run.ContentEnd)
        $seleccion = $ui.TextView.Selection.Text
        Update-WordHighlight
        $runs[7].Run.Inlines.Count | Should -Be 1
        $ui.TextView.Selection.Text | Should -Be $seleccion
        $ui.TextView.Selection.Select($runs[7].Run.ContentStart, $runs[7].Run.ContentStart)
        Update-WordHighlight
        $runs[7].Run.Inlines.Count | Should -BeGreaterThan 10
    }
}

Describe 'Parar una lectura larga' {
    It 'borra sus audios y no los de otra lectura' {
        Reset-Lector
        Start-Speaking -Text $texto
        $g = $state.Generation
        foreach ($n in "ra_${PID}_${g}_0000.wav", "ra_${PID}_${g}_0003_r1.wav", "ra_${PID}_9${g}_0000.wav", 'otro.wav') { [IO.File]::WriteAllText((Join-Path $paths.TmpDir $n), 'x') }
        Stop-Playback
        @(Get-ChildItem $paths.TmpDir -Name | Sort-Object) | Should -Be @('otro.wav', "ra_${PID}_9${g}_0000.wav")
        $sync.SynthSignal.Dispose()
    }

    It 'las estimaciones no se rehacen en cada audio, pero si antes de saltar' {
        Reset-Lector
        Start-Speaking -Text $texto
        $state.Estimates.Dirty = $true
        $state.Estimates.Next = $state.Estimates.Clock.ElapsedMilliseconds + 60000
        Update-ReadingEstimates
        $state.Estimates.Dirty | Should -BeTrue
        Invoke-Seek -TargetSeconds 5
        $state.Estimates.Dirty | Should -BeFalse
        $sync.SynthSignal.Dispose()
    }
}

Describe 'Cuanto se prepara por delante' {
    BeforeAll {
        # Lo que hace el hilo de voz: genera lo que toca hasta que no le toca nada.
        function Step-Voz([int]$Como = 1000) {
            $hechos = New-Object System.Collections.Generic.List[int]
            while ($hechos.Count -lt $Como) {
                $cola = @($sync.SynthJobs.ToArray() | Where-Object { -not $state.Chunks[$_.Index].Ready })
                $i = $(if ($sync.Priority -ge 0) { $sync.Priority } else { Get-NextAllowedJob -Jobs $cola -Generation $sync.Generation -Floor $sync.AheadFloor -Limit $sync.AheadLimit })
                $sync.Priority = -1
                if ($i -lt 0) { break }
                $state.Chunks[$i].Ready = $true
                $hechos.Add($i)
                $state.Estimates.Dirty = $true; Update-ReadingEstimates -Force; Update-ReadAhead
            }
            return , $hechos.ToArray()
        }
        function Get-Delante { $s = 0.0; for ($i = $state.PlayIndex; $i -lt $state.Chunks.Count -and $state.Chunks[$i].Ready; $i++) { $s += $state.Chunks[$i].Duration }; $s }
        # Decide sin mirar este equipo: enchufado y con disco.
        Mock Update-ReadAheadPolicy { $state.Ahead.Policy = Get-ReadAheadPolicy -Mode $settings.ReadAhead -DeviceProfile $script:perfil; $state.Ahead.Next = [long]::MaxValue }
    }
    BeforeEach { Reset-Lector }
    AfterEach { $sync.SynthSignal.Dispose() }

    It '<Modo> con <Caso> prepara <Vale> (<Por>)' -ForEach @(
        @{ Modo = 'auto'; Caso = 'todo de sobra'; Vale = 'full'; Por = '' }
        @{ Modo = 'raro'; Caso = 'un valor desconocido'; Vale = 'full'; Por = '' }
        @{ Modo = ''; Caso = 'ajustes de antes'; Vale = 'full'; Por = '' }
        @{ Modo = 'auto'; Caso = 'bateria'; Bat = $true; Vale = 'balanced'; Por = 'battery' }
        @{ Modo = 'auto'; Caso = 'bateria y perfil Maximo'; Bat = $true; Perfil = @{ Id = 'maximum' }; Vale = 'full'; Por = '' }
        @{ Modo = 'auto'; Caso = 'un equipo limitado'; Perfil = @{ Id = 'limited'; Limited = $true }; Vale = 'limited'; Por = 'profile' }
        @{ Modo = 'auto'; Caso = 'un texto de 3 GB'; Falta = 3000; Vale = 'balanced'; Por = 'size' }
        @{ Modo = 'full'; Caso = 'bateria, equipo limitado y 3 GB'; Bat = $true; Perfil = @{ Id = 'limited'; Limited = $true }; Falta = 3000; Vale = 'full'; Por = '' }
        @{ Modo = 'full'; Caso = 'disco que no alcanza'; Libre = 2000; Falta = 1500; Vale = 'balanced'; Por = 'disk' }
        @{ Modo = 'full'; Caso = 'menos de 1 GB libre'; Libre = 900; Falta = 1; Vale = 'limited'; Por = 'disk' }
        @{ Modo = 'full'; Caso = 'menos de 512 MB libres'; Libre = 300; Falta = 1; Vale = 'demand'; Por = 'disk' }
        @{ Modo = 'demand'; Caso = 'disco que no alcanza'; Libre = 2000; Falta = 1500; Vale = 'demand'; Por = '' }
        @{ Modo = 'balanced'; Caso = 'todo de sobra'; Vale = 'balanced'; Por = '' }
        @{ Modo = 'limited'; Caso = 'bateria'; Bat = $true; Vale = 'limited'; Por = '' }
    ) {
        $libre = $(if ($null -ne $Libre) { $Libre } else { 500000 })
        $p = Get-ReadAheadPolicy -Mode $Modo -DeviceProfile $(if ($Perfil) { $Perfil } else { @{ Id = 'auto' } }) -OnBattery ([bool]$Bat) -FreeMiB $libre -NeedMiB ([double]$Falta)
        $p.Effective | Should -Be $Vale
        $p.Why | Should -Be $Por
    }

    It 'el audio cuenta lo que ocupa de verdad, con su copia guardada (<Seg> s, tope <Tope>)' -ForEach @(
        @{ Seg = 3600; Tope = 0; MiB = 165 }
        @{ Seg = 3600; Tope = 300; MiB = 330 }
        @{ Seg = 7200; Tope = 300; MiB = 630 }
        @{ Seg = 7200; Tope = -1; MiB = 659 }
        @{ Seg = -5; Tope = 300; MiB = 0 }
    ) {
        [Math]::Round((Get-AudioNeedMiB -Seconds $Seg -CacheMiB $Tope)) | Should -Be $MiB
    }

    It 'con <Libre> MB libres, lo que toca oir <Toca> y lo de mas adelante <Lejos>' -ForEach @(
        @{ Libre = -1; Toca = $true; Lejos = $true }
        @{ Libre = 5000; Toca = $true; Lejos = $true }
        @{ Libre = 517; Toca = $true; Lejos = $false }
        @{ Libre = 300; Toca = $true; Lejos = $false }
        @{ Libre = 260; Toca = $false; Lejos = $false }
        @{ Libre = 0; Toca = $false; Lejos = $false }
    ) {
        Test-AudioRoom -FreeMiB $Libre -NeedMiB 6 -Near $true | Should -Be $Toca
        Test-AudioRoom -FreeMiB $Libre -NeedMiB 6 -Near $false | Should -Be $Lejos
    }

    It 'si la voz propia espera RAM, el reproductor lo dice mientras se lee, y se quita solo' {
        Start-Speaking -Text $texto
        $sync.VoiceRamWait = $true
        Get-ReadAheadNotice | Should -Be '' -Because 'aun no suena la basica'
        $state.PlayIndex = 0; $state.Chunks[0].AlternateVoice = $true
        Get-ReadAheadNotice | Should -Match '^Poca memoria libre: lee la voz b.sica$'
        $state.Finished = $true
        Get-ReadAheadNotice | Should -Be ''
        $state.Finished = $false; $sync.VoiceRamWait = $false
        Get-ReadAheadNotice | Should -Be ''
    }

    It 'si la lectura espera a su voz, lo dice solo al quedarse sin audio: <Motivo>' -ForEach @(
        @{ Motivo = 'ram_justa'; Dice = 'memoria libre' }, @{ Motivo = 'cedida_al_traductor'; Dice = 'traducci' }, @{ Motivo = 'qwen_fallo'; Dice = 'vuelve a intentar' }
        @{ Motivo = 'qwen_cargando'; Dice = 'cargando' }, @{ Motivo = 'tarjeta_llena'; Dice = 'tarjeta' }, @{ Motivo = 'tarjeta_ocupada'; Dice = 'tarjeta' }
    ) {
        Start-Speaking -Text $texto
        $sync.VoiceWait = @{ Generation = $state.Generation; Reason = $Motivo }
        $state.WaitingForNext = $false
        Get-VoiceWaitNotice | Should -Be '' -Because 'lo ya generado sigue sonando'
        $state.WaitingForNext = $true
        Get-VoiceWaitNotice | Should -Match $Dice
        $sync.VoiceWait.Generation--
        Get-VoiceWaitNotice | Should -Be ''
        $sync.VoiceWait = $null
    }

    It 'si el disco para la voz, el reproductor lo dice, tambien en Automatica, y al volver el sitio lo quita' {
        Start-Speaking -Text $texto
        $sync.DiskWait = 'next'
        Get-ReadAheadNotice | Should -Match 'Sin espacio en el disco'
        $sync.DiskWait = 'ahead'
        Get-ReadAheadNotice | Should -Be ''
        $sync.DiskWait = ''
        Get-ReadAheadNotice | Should -Be ''
    }

    It 'con <Libre> MB libres copia lo guardado de golpe: <Copia>' -ForEach @(@{ Libre = 400.0; Copia = $false }, @{ Libre = 9000.0; Copia = $true }) {
        $script:copias = 0
        function Copy-AudioFromCache { $script:copias++; $true }
        function Get-SynthAudioKey { 'clave' }
        $script:synthConfig.AudioCache.Minutes = 10
        $paths.AudioCacheDir = $TestDrive
        $hay = $Libre
        Mock Get-FreeMiB { $hay }.GetNewClosure()
        Start-Speaking -Text $texto; Step-Todo
        $script:copias -gt 0 | Should -Be $Copia
    }

    It 'el hilo de voz mira el disco antes de sacar el trabajo y recorta lo guardado tambien trabajando' {
        $d = [IO.File]::ReadAllText((Join-Path $raiz 'read_aloud_daemon.ps1')) -replace "`r`n", "`n"
        $bucle = $d.Substring($d.IndexOf('    while (-not $sync.Stopping) {'))
        $mira = $bucle.IndexOf('$sinSitio = -not (Test-AudioRoom'); $saca = $bucle.IndexOf('$sync.SynthJobs.TryDequeue([ref]$job)')
        $mira | Should -BeGreaterThan 0
        $mira | Should -BeLessThan $saca
        $bucle.IndexOf('Clear-AudioCache') | Should -BeLessThan $saca
    }

    It 'sin saber el espacio libre no se restringe' {
        (Get-ReadAheadPolicy -Mode 'full' -FreeMiB -1 -NeedMiB 9000).Effective | Should -Be 'full'
    }

    It 'Completa lo genera todo, tambien en pausa' {
        Start-Speaking -Text $texto; Step-Todo; Update-ReadAhead
        [void](Step-Voz 1); Start-Chunk -Index 0; Toggle-Playback
        [void](Step-Voz)
        @($state.Chunks | Where-Object { -not $_.Ready }).Count | Should -Be 0
        $state.IsPlaying | Should -BeFalse
    }

    It '<Modo>: el tope va por delante de la posicion y se rellena al avanzar' -ForEach @(@{ Modo = 'demand'; Seg = 30 }, @{ Modo = 'limited'; Seg = 180 }) {
        $settings.ReadAhead = $Modo
        Start-Speaking -Text $texto; Step-Todo; Update-ReadAhead
        [void](Step-Voz); Start-Chunk -Index 0
        Get-Delante | Should -BeGreaterOrEqual $Seg
        Get-Delante | Should -BeLessThan ($Seg + 2 * 12)
        # Quieto o en pausa no crece.
        Toggle-Playback; Update-ReadAhead
        (Step-Voz).Count | Should -Be 0
        Toggle-Playback
        $tandas = New-Object System.Collections.Generic.List[int]
        $minimo = 1e9
        for ($i = 1; $i -lt 30; $i++) {
            Start-Chunk -Index $i; Update-ReadAhead
            $minimo = [Math]::Min($minimo, (Get-Delante))
            $n = (Step-Voz).Count
            if ($n) { $tandas.Add($n) }
            Get-Delante | Should -BeLessThan ($Seg + 2 * 12)
        }
        $minimo | Should -BeGreaterThan ($Seg * 0.6 - 12)
        # Por tandas, no una frase cada vez.
        ($tandas | Measure-Object -Average).Average | Should -BeGreaterThan 1.4
        # Lo ya oido sigue ahi.
        @(0..29 | Where-Object { -not $state.Chunks[$_].Ready }).Count | Should -Be 0
        Start-FromChunk -Index 2
        $state.PlayIndex | Should -Be 2
        $state.WaitingForNext | Should -BeFalse
    }

    It 'un salto a lo pendiente se genera ya, sigue desde ahi y no rellena lo que salto' {
        $settings.ReadAhead = 'demand'
        Start-Speaking -Text $texto; Step-Todo; Update-ReadAhead
        [void](Step-Voz); Start-Chunk -Index 0
        Start-FromChunk -Index 40
        $sync.AheadFloor | Should -Be 40
        $h = Step-Voz
        $h[0] | Should -Be 40
        @($h | Where-Object { $_ -lt 40 }).Count | Should -Be 0
        $state.Chunks[20].Ready | Should -BeFalse
        # Y volver a un hueco tambien.
        Start-FromChunk -Index 20
        (Step-Voz)[0..1] | Should -Be @(20, 21)
        $state.Chunks[36].Ready | Should -BeFalse
    }

    It 'al doble de velocidad cuenta lo que dura escuchado' {
        $settings.ReadAhead = 'demand'; $script:speed = 2.0
        Start-Speaking -Text $texto; Step-Todo; Update-ReadAhead
        [void](Step-Voz); $state.PlayIndex = 0
        Get-Delante | Should -BeGreaterOrEqual 60
    }

    It 'cambiar el ajuste vale para la lectura en curso, y Detener vuelve al principio' {
        $settings.ReadAhead = 'demand'
        Start-Speaking -Text $texto; Step-Todo; Update-ReadAhead
        [void](Step-Voz); Start-Chunk -Index 0
        $settings.ReadAhead = 'full'
        Reset-ReadAhead -Apply
        [void](Step-Voz)
        @($state.Chunks | Where-Object { -not $_.Ready }).Count | Should -Be 0
        Stop-Playback
        $sync.AheadLimit | Should -Be 2
    }

    It 'lo que quedo atras no detiene lo que falta por delante' {
        $j = @(3, 4, 50, 51, 52 | ForEach-Object { @{ Generation = 1; Index = $_ } })
        Test-JobTooFar -Job $j[0] -Generation 1 -Floor 50 -Limit 51 | Should -BeTrue
        Get-NextAllowedJob -Jobs $j -Generation 1 -Floor 50 -Limit 51 | Should -Be 50
        Get-NextAllowedJob -Jobs $j -Generation 1 -Floor 53 -Limit 60 | Should -Be -1
        # Ni la otra lectura ni el calentamiento esperan.
        Test-JobTooFar -Job @{ Generation = 0; Index = 99 } -Generation 1 -Floor 0 -Limit 2 | Should -BeFalse
        Test-JobTooFar -Job @{ Generation = 1; Index = -1 } -Generation 1 -Floor 0 -Limit 2 | Should -BeFalse
    }

    It 'avisa solo si Completa no se puede cumplir por el disco' {
        Start-Speaking -Text $texto
        $state.Ahead.Policy = Get-ReadAheadPolicy -Mode 'full' -FreeMiB 2000 -NeedMiB 1500
        Get-ReadAheadNotice | Should -Match 'se preparan 15 min por delante'
        $state.Ahead.Policy = Get-ReadAheadPolicy -Mode 'full' -FreeMiB 100 -NeedMiB 1500
        Get-ReadAheadNotice | Should -Match 'se preparan 30 s por delante'
        $state.Ahead.Policy = Get-ReadAheadPolicy -Mode 'auto' -FreeMiB 2000 -NeedMiB 1500
        Get-ReadAheadNotice | Should -Be ''
        $state.Ahead.Policy = Get-ReadAheadPolicy -Mode 'full' -FreeMiB 50000
        Get-ReadAheadNotice | Should -Be ''
    }
}

Describe 'Saltos seguidos y desde el final' {
    BeforeEach {
        Reset-Lector
        $settings.SkipSeconds = 5
        Start-Speaking -Text $texto; Step-Todo
    }
    AfterEach { $sync.SynthSignal.Dispose() }

    It 'pulsar varias veces avanza y retrocede aunque aun no haya audio (en pausa: <Pausa>)' -ForEach @(@{ Pausa = $false }, @{ Pausa = $true }) {
        $state.Chunks[0].Ready = $true; Start-Chunk -Index 0
        if ($Pausa) { Toggle-Playback }
        $dura = $state.Chunks[5].Duration
        $dura | Should -BeGreaterThan 5
        foreach ($k in 1..12) { Invoke-Skip -Direction 1 }
        $lejos = $state.WaitTarget
        ($state.Chunks[$lejos].Offset + $state.WaitExtra) | Should -BeGreaterThan 59
        ($state.Chunks[$lejos].Offset + $state.WaitExtra) | Should -BeLessThan 61
        foreach ($k in 1..6) { Invoke-Skip -Direction -1 }
        ($state.Chunks[$state.WaitTarget].Offset + $state.WaitExtra) | Should -BeLessThan 31
        $state.IsPlaying | Should -Be (-not $Pausa)
        # Con otro salto pendiente no se arrastra lo de antes.
        Start-FromChunk -Index 30
        $state.WaitExtra | Should -BeLessThan 0.1
    }

    It 'al llegar al final, volver atras y seguir lee desde ahi' {
        foreach ($c in $state.Chunks) { $c.Ready = $true }
        $ultimo = $state.Chunks.Count - 1
        Start-Chunk -Index $ultimo; Complete-Playback
        $state.Finished | Should -BeTrue
        foreach ($k in 1..4) { Invoke-Skip -Direction -1 }
        $state.Finished | Should -BeFalse
        $state.IsPlaying | Should -BeFalse
        $en = $state.PlayIndex
        $en | Should -BeLessThan $ultimo
        $en | Should -BeGreaterThan 0
        Toggle-Playback
        $state.PlayIndex | Should -Be $en
        $state.IsPlaying | Should -BeTrue
    }

    It 'al llegar al final, la frase anterior suena y despues sigue' {
        foreach ($c in $state.Chunks) { $c.Ready = $true }
        $ultimo = $state.Chunks.Count - 1
        Start-Chunk -Index $ultimo; Complete-Playback
        Invoke-SentenceStep -Direction -1
        $state.PlayIndex | Should -Be ($ultimo - 1)
        $state.IsPlaying | Should -BeTrue
        $state.Finished | Should -BeFalse
        & $alTerminar (Get-ActivePlayer) $null
        $state.PlayIndex | Should -Be $ultimo
    }
}
