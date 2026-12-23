#
# VentanaAjustes.Tests.ps1
# La ventana de Ajustes por categorias (1.7.0), cargada de verdad pero sin
# abrirla (VentanaAjustes.ps1): las opciones de la 1.6.1 siguen todas, guardan
# lo mismo y se aplican igual; las paginas, el buscador y las filas que
# dependen del equipo. Solo ASCII.

BeforeDiscovery {
    # Los grupos de opciones de la ventana de la 1.6.1, con sus valores. No se
    # cambia al agregar opciones: es lo que no se puede perder.
    $script:grupos161 = @(
        @{ Grupo = 'IdiomaUI'; Clave = 'Language'; Valores = @('auto', 'es', 'en'); Aplica = 'Restart-Lector' }
        @{ Grupo = 'Tema'; Clave = 'Theme'; Valores = @('system', 'dark', 'light'); Aplica = 'Set-AppTheme' }
        @{ Grupo = 'Acento'; Clave = 'Accent'; Valores = @('yomika', 'green', 'blue', 'purple', 'pink', 'orange', 'red', 'teal', 'yellow'); Aplica = 'Set-AppTheme' }
        @{ Grupo = 'Escala'; Clave = 'PlayerScale'; Valores = @(0.9, 1.0, 1.15, 1.3, 1.5); Aplica = 'Set-PlayerScale' }
        @{ Grupo = 'Panel'; Clave = 'PanelOnShow'; Valores = @('recordar', 'abierto', 'cerrado') }
        @{ Grupo = 'Palabra'; Clave = 'HighlightWord'; Valores = @($true, $false); Aplica = 'Clear-WordHighlight' }
        @{ Grupo = 'Principal'; Clave = 'MainLanguage'; Valores = @('auto', 'es', 'en') }
        @{ Grupo = 'Segundo'; Clave = 'SecondLanguage'; Valores = @('auto', 'es', 'en') }
        @{ Grupo = 'Rendimiento'; Clave = 'Performance'; Valores = @('rapido', 'ahorro') }
        @{ Grupo = 'EsperaQwen'; Clave = 'QwenLoadWaitSeconds'; Valores = @(6.0, 120.0) }
        @{ Grupo = 'Minutos'; Clave = 'SaverIdleMinutes'; Valores = @(2.0, 5.0, 10.0, 30.0) }
        @{ Grupo = 'Cerrar'; Clave = 'PlayerAutoClose'; Valores = @($true, $false); Aplica = 'Update-PinButton' }
        @{ Grupo = 'CerrarTrad'; Clave = 'PlayerAutoCloseTranslation'; Valores = @($true, $false); Aplica = 'Update-PinButton' }
        @{ Grupo = 'Salto'; Clave = 'SkipSeconds'; Valores = @(5.0, 10.0, 15.0, 30.0) }
        @{ Grupo = 'Idioma'; Clave = 'FallbackLanguage'; Valores = @('es', 'en') }
        @{ Grupo = 'Traducir'; Clave = 'Translate'; Valores = @($true, $false); Aplica = 'Update-TranslateButtons' }
        @{ Grupo = 'TradCalidad'; Clave = 'TranslateQuality'; Valores = @('auto', 'basic', 'high') }
        @{ Grupo = 'TradPrioridad'; Clave = 'TranslatePriority'; Valores = @('auto', 'voice', 'translation') }
        @{ Grupo = 'TradVuelta'; Clave = 'TranslateAutoReturn'; Valores = @($true, $false) }
        @{ Grupo = 'TradMinutos'; Clave = 'TranslateReturnMinutes'; Valores = @(5.0, 10.0, 15.0, 30.0) }
        @{ Grupo = 'TradPractica'; Clave = 'TranslateSubtitles'; Valores = @($true, $false) }
        @{ Grupo = 'TradMarca'; Clave = 'TranslateMarkOther'; Valores = @('auto', 'always', 'never'); Aplica = 'Update-Highlight' }
        @{ Grupo = 'VozBasica'; Clave = 'BasicVoice'; Valores = @('auto', 'kokoro', 'piper') }
        @{ Grupo = 'DicPanel'; Clave = 'DictionaryPanel'; Valores = @($true, $false) }
        @{ Grupo = 'DicMostrar'; Clave = 'DictionaryShow'; Valores = @('both', 'definition', 'translation') }
        @{ Grupo = 'DicPropio'; Clave = 'DictionaryOwnLanguage'; Valores = @($true, $false) }
        @{ Grupo = 'TradModelo'; Clave = 'TranslateModel'; Valores = @('', 'hymt2-1.8b', 'hymt2-7b') }
        @{ Grupo = 'TradDonde'; Clave = 'TranslateDevice'; Valores = @('auto', 'gpu', 'cpu') }
        @{ Grupo = 'ActualizarSolo'; Clave = 'UpdateAuto'; Valores = @($true, $false) }
        @{ Grupo = 'AvisoUpdate'; Clave = 'UpdateCheck'; Valores = @($true, $false) }
        @{ Grupo = 'DicIdioma'; Clave = ''; Valores = @('es', 'en') }
        @{ Grupo = 'DicMotor'; Clave = ''; Valores = @('piper', 'qwen') })
}

BeforeAll {
    # WPF pide un hilo STA: el pwsh de la CI lo es, y powershell.exe tambien.
    . (Join-Path $PSScriptRoot 'VentanaAjustes.ps1') -Datos (Join-Path $TestDrive 'datos')

    function Set-Opcion {
        # Elige un valor como lo haria un clic.
        param([string]$Grupo, $Valor)
        $control = $script:controlesAjuste[$Grupo]
        if ($control -is [Windows.Controls.CheckBox]) { $control.IsChecked = $Valor; return }
        foreach ($o in $control.Items) {
            if (Test-MismoValor $Valor (ConvertTo-ValorAjuste ([string]$o.Tag) $gruposAjustes[$Grupo].Tipo)) { $control.SelectedItem = $o; return }
        }
        throw "El grupo $Grupo no tiene la opcion $Valor"
    }
    function Get-FilasALaVista {
        # Los nombres de las filas que se verian ahora.
        foreach ($p in $script:paginas.Values) {
            if ($p.Panel.Visibility -ne 'Visible') { continue }
            foreach ($f in @(Get-FilasDePagina $p.Panel)) {
                if ($f -is [Windows.Controls.HeaderedContentControl] -and $f.Visibility -eq 'Visible' -and [string]$f.Tag -ne 'oculta') { [string]$f.Header }
            }
        }
    }
}

Describe 'Las opciones de la 1.6.1' {
    It '<Grupo> guarda <Clave> con los mismos valores y lo aplica' -ForEach $grupos161 {
        # Dos vueltas: en la primera, elegir lo que ya estaba no guarda nada.
        $vuelta = 0
        foreach ($valor in $Valores + $Valores) {
            $script:llamadas.Clear()
            Set-Opcion -Grupo $Grupo -Valor $valor
            if ($Clave -and ($vuelta++) -ge $Valores.Count) {
                Test-MismoValor $settings[$Clave] $valor | Should -BeTrue -Because "$Grupo = $valor"
                $guardado = (Get-Content -Raw -LiteralPath $paths.UserSettingsFile | ConvertFrom-Json).$Clave
                Test-MismoValor $guardado $valor | Should -BeTrue -Because "$Clave en ajustes.json"
                $guardado -is [bool] | Should -Be ($valor -is [bool])
            }
        }
        if ($Aplica) { ($script:llamadas -join "`n") | Should -Match $Aplica }
    }

    # 29 de la 1.6.1, "Leer tablas y diagramas" (1.7.1) y los dos de la
    # revision de la traduccion y la generacion anticipada (1.11.0).
    It 'no sobra ningun control sin ajuste ni ningun ajuste sin control' {
        foreach ($g in $gruposAjustes.Keys) { $script:controlesAjuste.ContainsKey($g) | Should -BeTrue -Because $g }
        $gruposAjustes.Count | Should -Be (34 + 3)
    }

    It 'leer tablas y diagramas guarda ReadTables' {
        Set-Opcion 'Tablas' $true
        $settings.ReadTables | Should -BeTrue
        Set-Opcion 'Tablas' $false
        $settings.ReadTables | Should -BeFalse
    }

    It 'la generacion anticipada guarda ReadAhead, se aplica ya y dice que prepara' {
        foreach ($par in @(@('demand', 30, '30 segundos'), @('limited', 180, '3 minutos'), @('balanced', 900, '15 minutos'), @('full', 0, 'texto entero'))) {
            Set-Opcion 'Anticipada' $par[0]
            $settings.ReadAhead | Should -Be $par[0]
            $state.Ahead.Policy.Seconds | Should -Be $par[1]
            $aj.AnticipadaNota.Text | Should -Match $par[2]
        }
        (Get-Content -Raw -LiteralPath $paths.UserSettingsFile | ConvertFrom-Json).ReadAhead | Should -Be 'full'
        # El perfil Equipo limitado solo decide en Automatica.
        Set-Opcion 'Perfil' 'limited'
        $aj.AnticipadaNota.Text | Should -Match 'texto entero'
        Set-Opcion 'Anticipada' 'auto'
        $aj.AnticipadaNota.Text | Should -Match '3 minutos por delante.*equipo limitado'
        Set-Opcion 'Perfil' 'auto'
    }

    It 'la tuerca con Ajustes a la vista la cierra y no la vuelve a abrir' {
        Mock Show-SettingsWindow { }
        # Al pulsar, el reproductor se activa y Ajustes se cierra; luego llega el clic.
        $script:ajustesOcultaDesde.Restart()
        Set-SettingsButtonDown $true
        Invoke-SettingsButton
        Should -Invoke Show-SettingsWindow -Times 0 -Exactly
        # El clic siguiente la abre, aunque sea enseguida.
        Set-SettingsButtonDown $true
        $script:ajustesOcultaDesde.Reset()
        Set-SettingsButtonDown $true
        Invoke-SettingsButton
        Should -Invoke Show-SettingsWindow -Times 1 -Exactly
        # Cerrada con un clic en otra parte del reproductor, la tuerca la abre.
        $script:ajustesOcultaDesde.Restart()
        Set-SettingsButtonDown $false
        Invoke-SettingsButton
        Should -Invoke Show-SettingsWindow -Times 2 -Exactly
    }

    It 'el perfil manda sobre unos ajustes sin borrarlos, y vuelven con Automatico' {
        $ruta = Join-Path $paths.RuntimeDir 'ajustes.json'
        Set-Opcion 'TradCalidad' 'high'
        Set-Opcion 'Perfil' 'limited'
        $translateConfig.Quality | Should -Be 'basic'
        $translateConfig.Where | Should -Be 'cpu'
        $translateConfig.GpuAllowed | Should -BeFalse
        $aj.TradCalidadFila.IsEnabled | Should -BeFalse
        $aj.PerfilNota.Text | Should -Match 'este perfil no usa la tarjeta'
        ([IO.File]::ReadAllText($ruta) | ConvertFrom-Json).TranslateQuality | Should -Be 'high'
        ([IO.File]::ReadAllText($ruta) | ConvertFrom-Json).DeviceProfile | Should -Be 'limited'
        Set-Opcion 'Perfil' 'auto'
        $translateConfig.Quality | Should -Be 'high'
        $aj.TradCalidadFila.IsEnabled | Should -BeTrue
        Set-Opcion 'TradCalidad' 'auto'
    }

    It 'Maximo dice lo que cuesta y pide un si; con No queda el perfil de antes' {
        $sync.TranslateStatus = @{ Preview = @{ Id = 'hymt2-7b'; Voice = 'piper'; Where = 'gpu'; Blocked = $null
                GpuFreeMiB = 2048.0; RamAvailableMiB = 9216.0; Cost = @{ GpuMiB = 6554.0; RamMiB = 2355.0; Suspends = $true } } }
        $script:preguntas = New-Object System.Collections.Generic.List[string]
        $script:respuesta = 'No'
        function Show-MaximumQuestion { param([string]$Texto) $script:preguntas.Add($Texto); return $script:respuesta }
        Set-Opcion 'Perfil' 'maximum'
        $settings.DeviceProfile | Should -Be 'auto'
        [string]$script:controlesAjuste.Perfil.SelectedItem.Tag | Should -Be 'auto'
        $preguntas[0] | Should -Match ('hasta {0:N1} GB \(ahora hay {1:N1} libres\)' -f 6.4, 2.0)
        $preguntas[0] | Should -Match 'Tu voz puede cerrarse'
        $preguntas[0] | Should -Match 'No cierra ninguno de tus programas'
        $script:respuesta = 'Yes'
        Set-Opcion 'Perfil' 'maximum'
        $settings.DeviceProfile | Should -Be 'maximum'
        $translateConfig.Quality | Should -Be 'high'
        Set-Opcion 'Perfil' 'auto'
        $preguntas.Count | Should -Be 2
    }

    It 'la nota dice con que se traduce y por que no con algo mejor (<Kind>)' -ForEach @(
        @{ Kind = 'room'; Dice = 'Hy-MT2 7B no cabe ahora: necesita' }
        @{ Kind = 'busy'; Dice = 'Hy-MT2 7B espera: otro paso' }
        @{ Kind = 'nogpu'; Dice = 'Hy-MT2 7B necesita una tarjeta NVIDIA' }
    ) {
        $settings.Translate = $true
        $sync.TranslateStatus = @{ Preview = @{ Id = 'bergamot'; Voice = 'piper'; Where = 'cpu'; Blocked = @{ Id = 'hymt2-7b'; Where = 'gpu'; Kind = $Kind; NeedMiB = 5923.0; HaveMiB = -200.0 } } }
        Update-PerfilNota
        $aj.PerfilNota.Text | Should -Match 'Bergamot, en el procesador'
        $aj.PerfilNota.Text | Should -Match $Dice
    }

    It 'la muestra se pide y se para con el mismo boton, y dice que voz suena' {
        $aj.BtnMuestra.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        $script:llamadas | Should -Contain 'Start-VoiceSample '
        Update-MuestraNota 'suena' 'piper' $true
        $aj.BtnMuestra.Content | Should -Be 'Parar'
        [Windows.Automation.AutomationProperties]::GetHelpText($aj.BtnMuestra) | Should -Match 'Suena Piper.*la muestra no la carga'
        Update-MuestraNota 'fin'
        $aj.BtnMuestra.Content | Should -Be 'Escuchar'
    }

    It 'el modo subtitulos guarda tambien el ajuste viejo, y los del traductor pasan a su hilo' {
        Set-Opcion 'TradPractica' $false; Set-Opcion 'TradPractica' $true
        $settings.TranslatePractice | Should -BeTrue
        Set-Opcion 'TradCalidad' 'basic'; $translateConfig.Quality | Should -BeExactly 'basic'
        Set-Opcion 'TradMinutos' 15.0; $translateConfig.ReturnMinutes | Should -Be 15
        Set-Opcion 'EsperaQwen' 120.0; $synthConfig.Qwen.WaitSeconds | Should -Be 120
        Set-Opcion 'DicMotor' 'qwen'; $script:dicMotor | Should -BeExactly 'qwen'
        Set-Opcion 'DicMotor' 'piper'
    }

    It 'los deslizadores guardan lo suyo' {
        $aj.Fuente.Value = 17; $settings.TextFontSize | Should -Be 17
        $aj.Opacidad.Value = 0.6; $settings.PlayerOpacity | Should -Be 0.6
        $aj.PausaFrase.Value = 0.5; $settings.SentenceSilence | Should -Be 0.5
        $aj.PausaParrafo.Value = 0.8; $settings.PauseParagraph | Should -Be 0.8
        $aj.PanelAlto.Value = 300; $script:panelAlto | Should -Be 300
        $aj.PanelAncho.Value = 900; $script:panelAncho | Should -Be 900
    }

    It 'un cambio desde el reproductor se ve en su control sin guardarse otra vez' {
        $settings.PlayerAutoClose = $false; Sync-OpcionesAjuste -Grupo 'Cerrar'
        $script:controlesAjuste.Cerrar.IsChecked | Should -BeFalse
        $script:llamadas.Clear()
        $settings.PlayerAutoClose = $true; Sync-OpcionesAjuste -Grupo 'Cerrar'
        $script:controlesAjuste.Cerrar.IsChecked | Should -BeTrue
        $script:llamadas | Should -BeNullOrEmpty
    }

    It 'los botones de la 1.6.1 siguen todos' {
        foreach ($b in 'BtnAgregarIdioma', 'BtnAgregarVoz', 'BtnCrearVoz', 'BtnVozGrabacion', 'BtnVozModelo', 'BtnVozCrear', 'BtnVozPropia', 'BtnVozRapida', 'BtnMedir',
            'BtnAnkiCambiar', 'BtnAnkiAbrir', 'BtnTerminoProbar', 'BtnTerminoGuardar', 'BtnTerminoQuitar', 'BtnAtajosRestablecer', 'BtnNotice', 'BtnDiagnostico',
            'BtnActualizar', 'BtnGitHub', 'BtnGuia', 'BtnReiniciar', 'BtnInstalarUpdate', 'Restablecer') { $aj[$b] | Should -Not -BeNullOrEmpty -Because $b }
    }

    It 'un ajustes.json con ShowAdvancedSettings, que ya no existe, se lee sin problema' {
        $d = Join-Path $TestDrive 'viejo.json'
        Set-Content -LiteralPath $d -Value '{ "ShowAdvancedSettings": true, "Theme": "light", "SkipSeconds": 15 }'
        $a = Get-ReadAloudSettings -Paths @{ SettingsFile = ''; LocalSettingsFile = ''; UserSettingsFile = $d }
        $a.Theme | Should -BeExactly 'light'
        $a.SkipSeconds | Should -Be 15
    }
}

Describe 'Paginas y menu' {
    It 'nueve categorias, cada una con su pagina' {
        @($aj.Menu.Children | ForEach-Object { $_.Tag }) | Should -Be @('apariencia', 'idiomas', 'lectura', 'traduccion', 'diccionario', 'pronunciacion', 'atajos', 'equipo', 'acerca')
        foreach ($b in $aj.Menu.Children) {
            $b.IsChecked = $true
            $script:paginaActual | Should -BeExactly $b.Tag
            @($script:paginas.Values | Where-Object { $_.Panel.Visibility -eq 'Visible' } | ForEach-Object { $_.Id }) | Should -Be @($b.Tag)
            $aj.PaginaTitulo.Text | Should -BeExactly $b.Content
        }
    }

    It 'una subpagina vuelve a su categoria' {
        Show-PaginaIdioma 'en'
        $aj.PaginaTitulo.Text | Should -BeExactly 'English'
        $aj.BtnVolver.Visibility | Should -Be 'Visible'
        ($aj.Menu.Children | Where-Object { $_.IsChecked }).Tag | Should -BeExactly 'idiomas'
        $aj.BtnVolver.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        $script:paginaActual | Should -BeExactly 'idiomas'
    }

    It 'una fila con flecha se abre pulsando en cualquier parte, y una normal no hace nada' {
        function Send-Clic($Elemento) {
            $e = New-Object Windows.Input.MouseButtonEventArgs([Windows.Input.Mouse]::PrimaryDevice, 0, [Windows.Input.MouseButton]::Left)
            $e.RoutedEvent = [Windows.Input.Mouse]::MouseUpEvent
            $Elemento.RaiseEvent($e)
        }
        Show-Pagina 'equipo'
        Send-Clic $aj.MedirFila
        $script:paginaActual | Should -BeExactly 'equipo'
        Send-Clic $aj.DescargasFila
        $script:paginaActual | Should -BeExactly 'descargas'
        Show-Pagina 'idiomas'
        $filas = @(Get-NodosAjuste $aj.PagIdiomas | Where-Object { $_ -is [Windows.Controls.HeaderedContentControl] -and $_.Content -is [Windows.Controls.Button] -and $_.Content.Style -eq $ajustesVentana.FindResource('Abre') })
        $filas.Count | Should -BeGreaterOrEqual 3
        foreach ($f in $filas) { $f.Style | Should -Be $ajustesVentana.FindResource('FilaAbre') -Because $f.Header }
        Send-Clic $filas[0]
        $script:paginaActual | Should -BeExactly 'idioma'
    }

    It 'un titulo sin filas a la vista no se ve' {
        Update-TraduccionPanel
        Show-Pagina 'equipo'
        $titulos = @($aj.PagEquipo.Children | Where-Object { $_ -is [Windows.Controls.TextBlock] -and $_.Visibility -eq 'Visible' } | ForEach-Object { $_.Text })
        $titulos | Should -Contain 'Las voces'
        $titulos | Should -Not -Contain 'El traductor'
    }

    It 'lo apagado se atenua una sola vez, en su estilo: dos veces casi no se lee' {
        $antes = $settings.TranslateAutoReturn
        try {
            $settings.TranslateAutoReturn = $false
            Update-CrearVoz; Update-TraduccionPanel; Show-Pagina 'descargas'
            $aj.BtnVozCrear.IsEnabled | Should -BeFalse
            $aj.TradMinutosFila.IsEnabled | Should -BeFalse
            foreach ($n in @(Get-NodosAjuste $aj.Paginas)) {
                if ($n -is [Windows.Controls.Control]) { $n.Opacity | Should -Be 1 -Because "$($n.GetType().Name) $($n.Name) $($n.Header)" }
            }
        } finally { $settings.TranslateAutoReturn = $antes; Update-TraduccionPanel }
    }

    It 'los avisos se anuncian al cambiar, y solo si estan a la vista' {
        foreach ($n in 'PerfilNota', 'AnticipadaNota', 'TradGlosarioEstado') { [string][Windows.Automation.AutomationProperties]::GetLiveSetting($aj[$n]) | Should -Be 'Polite' }
        $script:dichos = 0
        Mock Send-LiveRegion { $script:dichos++ }
        $antes = $aj.AnticipadaNota.Text
        $aj.AnticipadaNota.Text = 'otra cosa'
        $script:dichos | Should -Be 1
        $aj.AnticipadaNota.Text = 'otra cosa'
        $script:dichos | Should -Be 1
        $aj.AnticipadaNota.Text = $antes
    }

    It 'el lector pide la accesibilidad nueva antes de cargar WPF: sin ella no se anuncia nada' {
        $codigo = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'read_aloud_daemon.ps1'))
        $pide = $codigo.IndexOf("[AppContext]::SetSwitch('Switch.UseLegacyAccessibilityFeatures', `$false)")
        $pide | Should -BeGreaterThan 0
        $pide | Should -BeLessThan $codigo.IndexOf('Add-Type')
    }

    It 'cada control tiene nombre para los lectores de pantalla' {
        # Los botones de cada pieza toman su nombre al mirar su estado.
        Show-Pagina 'descargas'
        foreach ($n in @(Get-NodosAjuste $aj.Paginas)) {
            if ($n -is [Windows.Controls.ComboBox] -or $n -is [Windows.Controls.CheckBox] -or $n -is [Windows.Controls.Slider] -or $n -is [Windows.Controls.TextBox] -or
                ($n -is [Windows.Controls.Button] -and [string]$n.Content -notmatch '\w{2}')) {
                [Windows.Automation.AutomationProperties]::GetName($n) | Should -Not -BeNullOrEmpty -Because "$($n.GetType().Name) $($n.Name) $($n.Tag)"
            }
        }
    }
}

Describe 'El buscador' {
    AfterEach { $aj.Busqueda.Text = '' }

    It 'encuentra sin tildes ni mayusculas, en cualquier pagina' {
        $aj.Busqueda.Text = 'PARRAFOS'
        Get-FilasALaVista | Should -Contain ('Pausa entre p{0}rrafos' -f [char]0xE1)
        $aj.PagLectura.Visibility | Should -Be 'Visible'
        $aj.PagApariencia.Visibility | Should -Be 'Collapsed'
    }

    It 'encuentra por la explicacion, por las opciones y por varias palabras' {
        $aj.Busqueda.Text = 'turquesa'; Get-FilasALaVista | Should -Be @('Color de acento')
        $aj.Busqueda.Text = 'sha-256 version'; Get-FilasALaVista | Should -Contain 'Actualizar solo'
        $aj.Busqueda.Text = 'reproductor ancho'; Get-FilasALaVista | Should -Be @('Ancho del reproductor')
    }

    It 'no ensena lo que este equipo no puede usar' {
        Update-TraduccionPanel
        $aj.Busqueda.Text = 'prioridad'
        Get-FilasALaVista | Should -BeNullOrEmpty
        $aj.SinResultados.Visibility | Should -Be 'Visible'
    }

    It 'al borrar la busqueda vuelve a la pagina de antes, entera' {
        Show-Pagina 'lectura'
        $antes = @(Get-FilasALaVista)
        $aj.Busqueda.Text = 'tema'
        $aj.Busqueda.Text = ''
        $script:paginaActual | Should -BeExactly 'lectura'
        Get-FilasALaVista | Should -Be $antes
    }

    It 'cada opcion se encuentra por su nombre' {
        foreach ($p in @($script:paginas.Values | Where-Object { $_.Id -notin 'idioma', 'crearvoz' })) {
            foreach ($f in @(Get-FilasDePagina $p.Panel)) {
                if ($f -isnot [Windows.Controls.HeaderedContentControl] -or $f.Visibility -ne 'Visible') { continue }
                $nombre = [string]$f.Header
                $aj.Busqueda.Text = $nombre
                Get-FilasALaVista | Should -Contain $nombre
            }
        }
    }
}

Describe 'Descargas y reparacion' {
    BeforeAll {
        # Sin preguntas ni setup.ps1 de verdad: se anota lo que pediria.
        function Invoke-SettingsDialog { param($Show) $script:preguntas.Add($pregunta); return $script:contesta }
        function Start-SetupDePieza { param([string[]]$Arguments, [string]$Avance, [string]$DownloadId) $script:pedidos.Add($Arguments -join ' '); return $script:proceso }
        function Set-Avance { param([string[]]$Lineas) [IO.File]::WriteAllLines((Join-Path $paths.RuntimeDir 'avance_pieza.txt'), $Lineas) }
        function Get-Ayuda { param([string]$Id) return [Windows.Automation.AutomationProperties]::GetHelpText($script:filasDePiezas[$Id].Fila) }
        $script:buenEquipo = @{ RamGB = 31.8; Avx2 = $true; VramGB = 8.0; FolderBytes = [long]0 }
    }
    BeforeEach {
        $script:preguntas = New-Object System.Collections.Generic.List[string]
        $script:pedidos = New-Object System.Collections.Generic.List[string]
        $script:contesta = 'Yes'
        $script:proceso = [pscustomobject]@{ HasExited = $false; Id = 0 }
        $script:limitesEquipo = $buenEquipo
        $script:piezaEnMarcha = $null; $script:idiomaEnMarcha = $null
        if (Test-Path -LiteralPath $paths.TranslateDir) { Remove-Item -LiteralPath $paths.TranslateDir -Recurse -Force }
        Set-AvanceDePieza ''
        Show-Pagina 'descargas'
    }
    AfterAll { $script:piezaEnMarcha = $null; $script:idiomaEnMarcha = $null; $script:piezaTimer.Stop(); $script:limitesEquipo = $null; Show-Pagina 'lectura' }

    It 'cada pieza dice si esta, cuanto baja y de donde' {
        Get-Ayuda 'high' | Should -Match '^Sin instalar . 1[.,]17 GB de github\.com y huggingface\.co$'
        Get-Ayuda '7b' | Should -Match '4[.,]66 GB'
        Get-Ayuda 'dictionary' | Should -Match '^Sin instalar . 22 MB de '
        $script:filasDePiezas.high.Bajar.Content | Should -BeExactly 'Descargar'
        $script:filasDePiezas.high.Quitar.Visibility | Should -Be 'Collapsed'
        Get-Ayuda 'qwen' | Should -Match '^Sin instalar'
    }

    It 'lo que el equipo no puede usar sale apagado y con el motivo' {
        $script:limitesEquipo = @{ RamGB = 31.8; Avx2 = $true; VramGB = 4.0; FolderBytes = [long]0 }
        Update-Descargas
        $script:filasDePiezas['7b'].Bajar.IsEnabled | Should -BeFalse
        Get-Ayuda '7b' | Should -Match 'Pide una tarjeta NVIDIA de 8 GB'
        $script:filasDePiezas.high.Bajar.IsEnabled | Should -BeTrue
        $script:limitesEquipo = @{ RamGB = 7.8; Avx2 = $true; VramGB = 8.0; FolderBytes = [long]0 }
        Update-Descargas
        $script:filasDePiezas.high.Bajar.IsEnabled | Should -BeFalse
        Get-Ayuda 'high' | Should -Match 'tiene 8 GB de RAM y hacen falta 12'
    }

    It 'antes de bajar dice nombre, tamano, origen y licencia; con No, no hace nada' {
        $script:contesta = 'No'
        Start-Pieza -Id 'high' -Accion 'bajar'
        $script:preguntas[0] | Should -Match 'Hy-MT2 1\.8B.*1[.,]17 GB de github\.com y huggingface\.co\. Licencia: Apache 2\.0'
        $script:pedidos.Count | Should -Be 0
        $script:idiomaEnMarcha | Should -BeNullOrEmpty
    }

    It 'baja con setup.ps1, cuenta la pieza entera y, al terminar, avisa al hilo de traduccion' {
        $job = $null; while ($sync.TranslateJobs.TryDequeue([ref]$job)) { }
        Start-Pieza -Id 'high' -Accion 'bajar'
        $script:pedidos | Should -Be @('-Component high')
        $script:filasDePiezas.high.Bajar.IsEnabled | Should -BeFalse
        $aj.BtnReparar.IsEnabled | Should -BeFalse
        # Una sola cosa a la vez.
        Start-Pieza -Id 'basic' -Accion 'bajar'
        $script:pedidos.Count | Should -Be 1

        Set-Avance 'estado=trabajando', 'detalle=llama.zip', 'bajado_kb=38000', 'total_kb=38274'
        Update-AvanceDePieza
        [Math]::Round($aj.AvanceBarra.Value) | Should -Be 3
        Set-Avance 'estado=trabajando', 'detalle=modelo.gguf', 'bajado_kb=553264', 'total_kb=1106524'
        Update-AvanceDePieza
        $aj.AvanceBarra.Value | Should -BeGreaterThan 51
        $aj.AvanceTexto.Text | Should -Match '^Bajando .*\(Hy-MT2 1\.8B\): 60\d MB de 1[.,]17 GB$'
        $aj.BtnAvanceCancelar.Visibility | Should -Be 'Visible'

        Set-Avance 'estado=fin', 'codigo=0', 'error='
        $script:proceso.HasExited = $true
        Update-AvanceDePieza
        $aj.AvanceTexto.Text | Should -Match '^Listo: '
        $aj.AvanceFila.Visibility | Should -Be 'Collapsed'
        $script:idiomaEnMarcha | Should -BeNullOrEmpty
        $script:filasDePiezas.high.Bajar.IsEnabled | Should -BeTrue
        [void]$sync.TranslateJobs.TryDequeue([ref]$job)
        $job.Kind | Should -BeExactly 'reload'
    }

    It 'si falla, dice por que; si el proceso muere sin terminar, tambien' {
        Start-Pieza -Id 'basic' -Accion 'bajar'
        Set-Avance 'estado=fin', 'codigo=1', 'error=sin espacio en el disco'
        $script:proceso.HasExited = $true
        Update-AvanceDePieza
        $aj.AvanceTexto.Text | Should -BeExactly 'No se pudo: sin espacio en el disco'
        $script:proceso = [pscustomobject]@{ HasExited = $false; Id = 0 }
        Start-Pieza -Id 'basic' -Accion 'bajar'
        Set-Avance 'estado=trabajando'
        $script:proceso.HasExited = $true
        Update-AvanceDePieza
        $aj.AvanceTexto.Text | Should -Match '^No se pudo: .*setup\.log'
    }

    It 'cancelar cierra setup.ps1 y borra lo que estaba a medias' {
        $script:proceso = Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -PassThru -ArgumentList '-NoProfile', '-Command', 'Start-Sleep 60'
        Start-Pieza -Id 'high' -Accion 'bajar'
        $medias = Join-Path $paths.TranslateDir ('_descarga_' + $script:piezaEnMarcha.DownloadId + '_0a1b2c3d')
        [void](New-Item -ItemType Directory -Path $medias -Force)
        Stop-Pieza
        $script:proceso.WaitForExit(10000) | Should -BeTrue
        Update-AvanceDePieza
        $aj.AvanceTexto.Text | Should -Match '^Cancelado'
        Test-Path -LiteralPath $medias | Should -BeFalse
        $script:idiomaEnMarcha | Should -BeNullOrEmpty
    }

    It 'quitar pregunta, descarga los traductores de la memoria y no se puede cancelar' {
        $exe = Join-Path $paths.TranslateDir 'translateLocally\translateLocally.exe'
        [void](New-Item -ItemType Directory -Path (Split-Path -Parent $exe) -Force)
        Set-Content -LiteralPath $exe -Value 'x'
        Update-Descargas
        $script:filasDePiezas.basic.Quitar.Visibility | Should -Be 'Visible'
        $script:filasDePiezas.basic.Bajar.Content | Should -BeExactly 'Completar'
        $job = $null; while ($sync.TranslateJobs.TryDequeue([ref]$job)) { }
        Start-Pieza -Id 'basic' -Accion 'quitar'
        $script:preguntas[0] | Should -Match 'Papelera'
        $script:pedidos | Should -Be @('-RemoveComponent basic')
        [void]$sync.TranslateJobs.TryDequeue([ref]$job)
        $job.Kind | Should -BeExactly 'unload'
        $aj.BtnAvanceCancelar.Visibility | Should -Be 'Collapsed'
    }

    It 'comprobar dice cuantas descargas se hicieron de nuevo' {
        foreach ($caso in @{ N = 0; Dice = 'bien' }, @{ N = 2; Dice = ': 2\.$' }) {
            $script:proceso = [pscustomobject]@{ HasExited = $true; Id = 0 }
            Start-Pieza -Accion 'reparar'
            $script:pedidos[$script:pedidos.Count - 1] | Should -BeExactly '-Repair'
            Set-Avance 'estado=fin', 'codigo=0', ('reparados=' + $caso.N)
            Update-AvanceDePieza
            $aj.AvanceTexto.Text | Should -Match $caso.Dice
        }
    }

    It 'Ctrl+clic sin el diccionario dice que falta y lleva a las descargas' {
        Get-AvisoSinDiccionario | Should -Match 'instalado\. Son 22 MB\.$'
        $daemon = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'read_aloud_daemon.ps1'), [Text.Encoding]::UTF8)
        $vista = [regex]::Match($daemon, '(?s)function Show-DictionaryView \{.*?\n\}').Value
        $vista | Should -Match "DictPopup\.IsOpen = \`$false; Show-SettingsWindow -Mostrar -Pagina 'descargas'"
        # Antes, sin el diccionario, Ctrl+clic no abria nada.
        $daemon | Should -Match 'ModifierKeys\]::Control\) -and \[bool\]\$settings\.DictionaryPanel\)'
        $ajustesVentana.IsVisible | Should -BeFalse
    }

    It 'actualizar a mano se aplica sin esperar, y lo que ya se bajo solo pide reiniciar' {
        function Get-LatestRelease { @{ tag_name = $etiqueta; html_url = ''; body = 'Novedades'; assets = @(@{ name = 'Yomika-Voice-Setup-99.0.0.exe'; browser_download_url = 'https://github.com/x.exe'; size = 1MB }, @{ name = 'Yomika-Voice-Setup-99.0.0.exe.sha256'; browser_download_url = 'https://github.com/x.sha256'; size = 90 }) } }
        function Get-AutoUpdateKind { 'git' }
        $clic = New-Object Windows.RoutedEventArgs ([Windows.Controls.Button]::ClickEvent)

        $etiqueta = 'v99.0.0'; $versionActual = Get-ReadAloudVersion -Root $paths.Root
        Search-Updates
        $aj.BtnInstalarUpdate.Visibility | Should -Be 'Visible'
        $script:llamadas.Clear()
        $aj.BtnInstalarUpdate.RaiseEvent($clic)
        ($script:llamadas -join "`n") | Should -Match 'Start-AutoUpdate -Release .* -Manual'
        $aj.ActualizarNota.Text | Should -Match 'se reinicia solo'

        # El disco ya tiene la ultima, pero lo que corre es la anterior.
        $etiqueta = 'v' + $versionActual; $versionActual = '1.0.0'
        Search-Updates
        $aj.BtnInstalarUpdate.Content | Should -Be 'Reiniciar ahora'
        $script:llamadas.Clear()
        $aj.BtnInstalarUpdate.RaiseEvent($clic)
        ($script:llamadas -join "`n") | Should -Match '(?s)Set-ActualizacionPedida.*Restart-Lector'
        $script:faltaReiniciar = $false; Set-ActualizarNota ''; $aj.BtnInstalarUpdate.Visibility = 'Collapsed'
    }

    It 'la actualizacion automatica espera a que termine' {
        $daemon = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'read_aloud_daemon.ps1'), [Text.Encoding]::UTF8)
        $daemon | Should -Match '-SettingsOpen \(\$ajustesAbiertos -or \$null -ne \$script:idiomaEnMarcha\)'
        $daemon | Should -Match "'reload' \{"
    }
}

Describe 'La pagina de un idioma' {
    BeforeAll {
        foreach ($v in 'es_ES-davefx-medium', 'es_MX-claude-high') {
            Set-Content -LiteralPath (Join-Path $paths.VoicesDir "$v.onnx") -Value 'x'
            Set-Content -LiteralPath (Join-Path $paths.VoicesDir "$v.onnx.json") -Value '{}'
            Set-Content -LiteralPath (Join-Path $paths.VoicesDir "$v.agregada") -Value ''
        }
        Show-PaginaIdioma 'es'
        $script:lista = @($aj.PagIdioma.Children)[1].Content
    }

    It 'trae las voces instaladas y dice cual es cada una' {
        $lista.Items.Count | Should -Be 2
        foreach ($o in $lista.Items) { [string]$o.Content | Should -Match '\(b.sica\)$' }
    }

    It 'elegir una voz la guarda con su motor' {
        $otra = @($lista.Items | Where-Object { -not [object]::ReferenceEquals($_, $lista.SelectedItem) })[0]
        $lista.SelectedItem = $otra
        'piper:' + $settings.VoiceEs | Should -BeExactly $otra.Tag.Key
        $settings.EngineEs | Should -BeExactly 'piper'
    }

    It 'el espanol no se puede quitar y el ingles si' {
        Show-PaginaIdioma 'es'
        @($aj.PagIdioma.Children | ForEach-Object { [string]$_.Header }) | Should -Not -Contain 'Quitar este idioma'
        Show-PaginaIdioma 'en'
        @($aj.PagIdioma.Children | ForEach-Object { [string]$_.Header }) | Should -Contain 'Quitar este idioma'
    }
}

Describe 'Teclado, foco, avisos y recortes en un escritorio aparte' {
    # En otro escritorio de Windows, que no se ve ni recibe el teclado de nadie.
    # Las tres a la vez: cada una tarda medio minuto.
    BeforeAll {
        $guion = (Resolve-Path (Join-Path $PSScriptRoot '..\docs\auditoria\H5\teclado-aislado.ps1')).Path
        $script:corridas = @(foreach ($caso in @('es', '1.0'), @('en', '1.5'), @('es', '1.25')) {
            $i = New-Object Diagnostics.ProcessStartInfo (Get-Process -Id $PID).Path
            $i.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Idioma {1} -Escala {2}' -f $guion, $caso[0], $caso[1]
            $i.UseShellExecute = $false; $i.CreateNoWindow = $true; $i.RedirectStandardOutput = $true
            $i.EnvironmentVariables['POWERSHELL_TELEMETRY_OPTOUT'] = '1'
            $p = [Diagnostics.Process]::Start($i)
            @{ Caso = $caso -join ' '; P = $p; Texto = $p.StandardOutput.ReadToEndAsync() }
        })
    }

    It 'sin fallos en <_>' -ForEach @('es 1.0', 'en 1.5', 'es 1.25') {
        $caso = $_
        $c = $script:corridas | Where-Object { $_.Caso -eq $caso }
        $texto = $c.Texto.Result
        $c.P.WaitForExit()
        $texto | Should -Match 'OK \d+ controles'
        $c.P.ExitCode | Should -Be 0 -Because $texto
    }
}
