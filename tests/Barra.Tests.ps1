#
# Barra.Tests.ps1
# La barra del reproductor angosta (1.5.6): el reparto (Get-PlayerBarLayout) y
# la ventana de verdad, con el XAML y las funciones de read_aloud_daemon.ps1,
# dibujada sin mostrarla.
#
# Todo el archivo es ASCII.

BeforeAll {
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Player.ps1')
}

Describe 'Get-PlayerBarLayout' {
    BeforeAll {
        # Anchos como los de una traduccion: etiqueta, botones de la izquierda
        # y de la derecha, y la derecha con el menu.
        $script:b = @{ Badge = 90; Left = 162; Right = 180; RightCompact = 88 }
        # Posicion en una fila: margen 8 + barra + margen 8 + reloj 86.
        $script:natural = 90 + 162 + 8 + 170 + 8 + 86 + 180
        $script:justo = 90 + 162 + 8 + 100 + 8 + 86 + 180
    }

    It 'sin ancho pedido, el natural: una fila con la barra de posicion de 170' {
        $l = Get-PlayerBarLayout @b
        $l.Width | Should -Be $natural
        $l.NaturalWidth | Should -Be $natural
        $l.Rows | Should -Be 1
        $l.Overflow | Should -BeFalse
    }

    It 'mas ancha, sigue en una fila con ese ancho' {
        $l = Get-PlayerBarLayout -Width 900 @b
        $l.Width | Should -Be 900
        $l.Rows | Should -Be 1
    }

    It 'primero se achica la barra de posicion: una fila hasta que mide 100' {
        (Get-PlayerBarLayout -Width $justo @b).Rows | Should -Be 1
        (Get-PlayerBarLayout -Width ($justo - 1) @b).Rows | Should -Be 2
    }

    It 'en dos filas se ven todos los botones mientras caben' {
        $l = Get-PlayerBarLayout -Width 342 @b
        $l.Rows | Should -Be 2
        $l.Overflow | Should -BeFalse
    }

    It 'si no caben, los menos usados pasan al menu' {
        $l = Get-PlayerBarLayout -Width 341 @b
        $l.Rows | Should -Be 2
        $l.Overflow | Should -BeTrue
    }

    It 'nunca menos que lo mas angosto que cabe' {
        $l = Get-PlayerBarLayout -Width 100 @b
        $l.MinWidth | Should -Be (90 + 100 + 8 + 86)
        $l.Width | Should -Be $l.MinWidth
        $l.Overflow | Should -BeTrue
    }

    It 'el minimo tambien puede venir de la fila de los botones' {
        $l = Get-PlayerBarLayout -Width 10 -Badge 20 -Left 250 -Right 180 -RightCompact 88
        $l.MinWidth | Should -Be 338
    }

    It 'la pantalla limita el ancho, pero el minimo manda' {
        (Get-PlayerBarLayout -MaxWidth 600 @b).Width | Should -Be 600
        (Get-PlayerBarLayout -Width 1200 -MaxWidth 600 @b).Width | Should -Be 600
        (Get-PlayerBarLayout -MaxWidth 100 @b).Width | Should -Be 284
    }

    It 'sin nada que esconder no hay menu' {
        $l = Get-PlayerBarLayout -Width 10 -Badge 20 -Left 300 -Right 100 -RightCompact 100
        $l.Overflow | Should -BeFalse
        $l.MinWidth | Should -Be 400
    }
}

Describe 'La ventana del reproductor, dibujada sin mostrarla' {
    BeforeAll {
        Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml
        $raiz = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
        . (Join-Path $raiz 'lib\ReadAloud.Strings.ps1')
        . (Join-Path $raiz 'lib\ReadAloud.Theme.ps1')
        . (Join-Path $raiz 'lib\ReadAloud.Translate.ps1')

        $ruta = Join-Path $raiz 'read_aloud_daemon.ps1'
        $script:daemon = [IO.File]::ReadAllText($ruta, [Text.Encoding]::UTF8)
        $errores = $null
        $ast = [Management.Automation.Language.Parser]::ParseFile($ruta, [ref]$null, [ref]$errores)

        function Get-Asignacion {
            param([string]$Nombre)
            $ast.Find({ param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq $Nombre }, $true).Extent.Text
        }
        foreach ($nombre in @('New-Brush', 'Get-BarControlsWidth', 'Update-BarLayout', 'Update-MoreMenu', 'Resize-TextPanel',
                              'Update-ModeBadge', 'Update-TranslateButtons', 'Update-PinButton')) {
            $f = $ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $nombre }, $true)
            Invoke-Expression $f.Extent.Text
        }
        function Test-TranslatorsInstalled { return $true }
        function Set-PlayerPosition { }

        Set-UiLanguage 'es'
        Invoke-Expression (Get-Asignacion '$xaml')
        $x = ConvertTo-DynamicXaml -Xaml (Add-AutomationNames (Convert-XamlLanguage $xaml))
        $script:window = [Windows.Markup.XamlReader]::Load([Xml.XmlReader]::Create((New-Object IO.StringReader($x))))
        $script:ui = @{}
        foreach ($m in [regex]::Matches($x, 'x:Name="([A-Za-z0-9_]+)"')) {
            $o = $window.FindName($m.Groups[1].Value)
            if ($null -ne $o) { $script:ui[$m.Groups[1].Value] = $o }
        }
        $script:paleta = Get-ThemePalette -Mode 'dark' -Accent 'green'
        Set-ThemeResources -Resources $window.Resources -Palette $script:paleta
        $conversorColor = New-Object Windows.Media.BrushConverter
        Invoke-Expression (Get-Asignacion '$colorTema')
        Invoke-Expression (Get-Asignacion '$colores')
        $script:colores = $colores
        $script:idiomasConVoz = @('es', 'en')

        # Las opciones del menu pulsan su boton: el bucle del daemon, tal cual.
        $bucle = $ast.Find({ param($n) $n -is [Management.Automation.Language.ForEachStatementAst] -and $n.Extent.Text -match 'RaiseEvent\(\$clic\)' -and $n.Extent.Text -match 'MoreSettings' }, $true)
        Invoke-Expression $bucle.Extent.Text

        function Invoke-Disposicion {
            $r = $window.Content
            $infinito = New-Object Windows.Size([double]::PositiveInfinity, [double]::PositiveInfinity)
            for ($i = 0; $i -lt 3; $i++) {
                $r.InvalidateMeasure()
                $r.Measure($infinito)
                $r.Arrange((New-Object Windows.Rect(0, 0, $r.DesiredSize.Width, $r.DesiredSize.Height)))
                $r.UpdateLayout()
                $cuadro = New-Object Windows.Threading.DispatcherFrame
                [void][Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke(
                    [Windows.Threading.DispatcherPriority]::Background, [Action]{ $cuadro.Continue = $false })
                [Windows.Threading.Dispatcher]::PushFrame($cuadro)
            }
        }

        function Set-Escenario {
            # Ventana: ancho de la ventana al 100 % (la barra mas 22); 0, natural.
            param([switch]$Traduccion, [double]$Ventana = 0, [switch]$Panel, [switch]$Subtitulos)
            $script:settings = @{ Translate = $true; PlayerAutoClose = $true; PlayerAutoCloseTranslation = $true; TranslateSubtitles = [bool]$Subtitulos }
            $t = $null
            if ($Traduccion) { $t = [pscustomobject]@{ Started = $true; Failed = $false; Source = 'en'; Target = 'es' } }
            $script:state = [pscustomobject]@{ Translation = $t; Chunks = @(1); Requested = 'Auto' }
            $script:panelAncho = $(if ($Ventana -gt 0) { $Ventana - 22 } else { 0 })
            $script:panelVisible = [bool]$Panel
            $ui.TextPanel.Visibility = $(if ($Panel) { 'Visible' } else { 'Collapsed' })
            $script:barLayout = $null
            Update-ModeBadge
            Update-TranslateButtons
            Invoke-Disposicion
        }

        function Get-BotonesVisibles {
            foreach ($n in @('BtnBack', 'BtnPlay', 'BtnFwd', 'BtnSpeed', 'BtnVolume', 'BtnTranslate', 'BtnCopyTranslation',
                             'BtnSubtitles', 'BtnText', 'BtnSettings', 'BtnPin', 'BtnMore', 'BtnClose')) {
                $e = $ui[$n]
                $ver = $true
                for ($q = $e; $q -and $q -ne $ui.Bar; $q = [Windows.Media.VisualTreeHelper]::GetParent($q)) {
                    if ($q.Visibility -ne 'Visible') { $ver = $false }
                }
                if ($ver) { $e }
            }
        }
    }

    It '<Modo> en <Ventana> px: <Filas> fila(s), menu <Menu>, y ningun boton fuera ni achicado' -ForEach @(
        @{ Modo = 'lectura'; Ventana = 360; Filas = 2; Menu = $false }
        @{ Modo = 'lectura'; Ventana = 385; Filas = 2; Menu = $false }
        @{ Modo = 'lectura'; Ventana = 480; Filas = 2; Menu = $false }
        @{ Modo = 'lectura'; Ventana = 700; Filas = 1; Menu = $false }
        @{ Modo = 'lectura'; Ventana = 900; Filas = 1; Menu = $false }
        @{ Modo = 'traduccion'; Ventana = 360; Filas = 2; Menu = $true }
        @{ Modo = 'traduccion'; Ventana = 385; Filas = 2; Menu = $false }
        @{ Modo = 'traduccion'; Ventana = 480; Filas = 2; Menu = $false }
        @{ Modo = 'traduccion'; Ventana = 700; Filas = 1; Menu = $false }
        @{ Modo = 'traduccion'; Ventana = 900; Filas = 1; Menu = $false }
    ) {
        Set-Escenario -Traduccion:($Modo -eq 'traduccion') -Ventana $Ventana
        $window.Content.ActualWidth | Should -Be $Ventana
        $script:barLayout.Rows | Should -Be $Filas
        $script:barLayout.Overflow | Should -Be $Menu
        $ui.BtnMore.Visibility | Should -Be $(if ($Menu) { 'Visible' } else { 'Collapsed' })
        $cajas = @()
        foreach ($b in Get-BotonesVisibles) {
            $p = $b.TransformToAncestor($ui.Bar).Transform((New-Object Windows.Point(0, 0)))
            $b.ActualWidth | Should -Be $b.Width -Because $b.Name
            $p.X | Should -BeGreaterThan -0.5 -Because $b.Name
            ($p.X + $b.ActualWidth) | Should -BeLessThan ($ui.Bar.ActualWidth + 0.5) -Because $b.Name
            foreach ($c in $cajas) {
                $encima = ($p.X -lt $c.R - 0.5) -and ($c.X -lt $p.X + $b.ActualWidth - 0.5) -and ($p.Y -lt $c.B - 0.5) -and ($c.Y -lt $p.Y + $b.ActualHeight - 0.5)
                $encima | Should -BeFalse -Because "$($b.Name) sobre $($c.N)"
            }
            $cajas += @{ N = $b.Name; X = $p.X; Y = $p.Y; R = $p.X + $b.ActualWidth; B = $p.Y + $b.ActualHeight }
        }
        # La barra de posicion nunca desaparece.
        $ui.SeekArea.ActualWidth | Should -BeGreaterThan 99
    }

    It 'sin ancho elegido, mide su natural en una fila' {
        Set-Escenario
        $script:barLayout.Rows | Should -Be 1
        $ui.SeekArea.ActualWidth | Should -BeGreaterThan 169
    }

    It 'en lo mas angosto mide 360 px o menos, leyendo y traduciendo' {
        foreach ($t in $false, $true) {
            Set-Escenario -Traduccion:$t -Ventana 100
            $window.Content.ActualWidth | Should -BeLessThan 361
        }
    }

    It 'el panel de texto, abierto, mide lo mismo que la barra' {
        foreach ($ancho in 360, 900) {
            Set-Escenario -Ventana $ancho -Panel
            $ui.TextPanel.ActualWidth | Should -Be $ui.Bar.ActualWidth
        }
    }

    It 'arrastrar un lado con el panel cerrado cambia el ancho y no toca el alto' {
        $script:window = $window
        Set-Escenario -Ventana 700
        $script:panelAlto = 0.0
        $script:ancla = @{ Right = 1000.0; Bottom = 700.0 }
        Resize-TextPanel -Izquierda 200
        $script:panelAncho | Should -Be 478
        $script:panelAlto | Should -Be 0
        Invoke-Disposicion
        $script:barLayout.Rows | Should -Be 2
        Resize-TextPanel -Arriba -50
        $script:panelAlto | Should -Be 0
        $script:panelAncho | Should -Be 478
        Invoke-Disposicion
        Resize-TextPanel -Izquierda 5000
        $script:panelAncho | Should -Be $script:barLayout.MinWidth
    }

    It 'los avisos que ocupan el sitio de la barra de posicion caben enteros en su ancho natural (<_>)' -ForEach 'es', 'en' {
        Set-UiLanguage $_
        try {
            foreach ($aviso in 'Preparando el audio...', 'Traduciendo...', 'Fallo el audio: pulsa reproducir') {
                $t = New-Object Windows.Controls.TextBlock -Property @{ Text = (T $aviso); FontFamily = 'Segoe UI'; FontSize = 11 }
                $t.Measure((New-Object Windows.Size(9999, 99)))
                $t.DesiredSize.Width | Should -BeLessOrEqual 170 -Because $t.Text
            }
        } finally { Set-UiLanguage 'es' }
    }

    It 'el menu ofrece lo que no cupo, con su estado, y cada opcion pulsa su boton' {
        Set-Escenario -Traduccion -Subtitulos -Ventana 360
        Update-MoreMenu
        $ui.MoreCopy.Visibility | Should -Be 'Visible'
        $ui.MoreSubtitles.Visibility | Should -Be 'Visible'
        $ui.MoreSubtitlesIcon.Foreground | Should -Be $colores.Encendido
        $script:pulsado = 0
        $ui.BtnSettings.Add_Click({ $script:pulsado++ })
        $ui.MoreSettings.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        $script:pulsado | Should -Be 1

        Set-Escenario -Ventana 100
        Update-MoreMenu
        $ui.MoreCopy.Visibility | Should -Be 'Collapsed'
        $ui.MoreSubtitles.Visibility | Should -Be 'Collapsed'
        $ui.MorePin.Visibility | Should -Be 'Visible'
    }
}

Describe 'El ancho del reproductor en el daemon y en los ajustes' {
    BeforeAll {
        $script:d = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\read_aloud_daemon.ps1'), [Text.Encoding]::UTF8)
        $script:a = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\lib\ReadAloud.Settings.ps1'), [Text.Encoding]::UTF8)
    }

    It 'se guarda y se lee de player.json y se reparte al arrancar' {
        $d | Should -Match '\$estado\.PanelWidth = \$script:panelAncho'
        $d | Should -Match "(?s)'PanelWidth'\) \{ \`$script:panelAncho = .{0,200}?Update-BarLayout"
    }

    It 'se reparte otra vez al cambiar la etiqueta, los botones o la escala' {
        foreach ($f in 'Update-ModeBadge', 'Update-TranslateButtons') {
            [regex]::Match($d, "(?s)function $f \{.*?\r?\n\}").Value | Should -Match 'Update-BarLayout' -Because $f
        }
        [regex]::Match($a, '(?s)function Update-PlayerLayout \{.*?\r?\n\}').Value | Should -Match 'Update-BarLayout'
    }

    It 'nadie le pone un ancho propio al panel de texto' {
        $d | Should -Not -Match '\$ui\.TextPanel\.Width\s*='
        $a | Should -Not -Match '\$ui\.TextPanel\.Width\s*='
    }

    It 'la barra de lo ya generado mide lo que la de posicion' {
        $d | Should -Match '\$ui\.BufferBar\.Width = if \(\$state\.Total -gt 0\) \{\s+\$ui\.SeekArea\.ActualWidth \* '
    }
}
