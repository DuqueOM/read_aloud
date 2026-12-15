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
        @{ Grupo = 'Acento'; Clave = 'Accent'; Valores = @('green', 'blue', 'purple', 'pink', 'orange', 'red', 'teal', 'yellow'); Aplica = 'Set-AppTheme' }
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
        @{ Grupo = 'DicPanel'; Clave = 'DictionaryPanel'; Valores = @($true, $false) }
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

    It 'no sobra ningun control sin ajuste ni ningun ajuste sin control' {
        foreach ($g in $gruposAjustes.Keys) { $script:controlesAjuste.ContainsKey($g) | Should -BeTrue -Because $g }
        $gruposAjustes.Count | Should -Be 29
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

    It 'un titulo sin filas a la vista no se ve' {
        Update-TraduccionPanel
        Show-Pagina 'equipo'
        $titulos = @($aj.PagEquipo.Children | Where-Object { $_ -is [Windows.Controls.TextBlock] -and $_.Visibility -eq 'Visible' } | ForEach-Object { $_.Text })
        $titulos | Should -Contain 'Las voces'
        $titulos | Should -Not -Contain 'El traductor'
    }

    It 'cada control tiene nombre para los lectores de pantalla' {
        foreach ($n in @(Get-NodosAjuste $aj.Paginas)) {
            if ($n -is [Windows.Controls.ComboBox] -or $n -is [Windows.Controls.CheckBox] -or $n -is [Windows.Controls.Slider] -or $n -is [Windows.Controls.TextBox] -or
                ($n -is [Windows.Controls.Button] -and $n.Name -ne 'BtnAgregarAlta' -and [string]$n.Content -notmatch '\w{2}')) {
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
        foreach ($p in @($script:paginas.Values | Where-Object { $_.Id -notin 'idioma', 'crearvoz' -and ($_.Id -ne 'descargas' -or $script:conDescargas) })) {
            foreach ($f in @(Get-FilasDePagina $p.Panel)) {
                if ($f -isnot [Windows.Controls.HeaderedContentControl] -or $f.Visibility -ne 'Visible') { continue }
                $nombre = [string]$f.Header
                $aj.Busqueda.Text = $nombre
                Get-FilasALaVista | Should -Contain $nombre
            }
        }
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
