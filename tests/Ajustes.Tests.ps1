#
# Ajustes.Tests.ps1
# El panel de ajustes de la 1.5.2: sus paginas, la
# guia de uso, la guia para crear tu voz y Reiniciar Yomika-Voice (tambien en
# la bandeja). Se lee el XAML como XML, sin abrir ninguna ventana.

BeforeAll {
    $raiz = Split-Path -Parent $PSScriptRoot
    $script:ajTexto = [IO.File]::ReadAllText((Join-Path $raiz 'lib\ReadAloud.Settings.ps1'), [Text.Encoding]::UTF8)
    $script:daemonTexto = [IO.File]::ReadAllText((Join-Path $raiz 'read_aloud_daemon.ps1'), [Text.Encoding]::UTF8)
    $xaml = [regex]::Match($script:ajTexto, "(?s)\`$xamlAjustes = @'\r?\n(.*?)\r?\n'@").Groups[1].Value
    $script:doc = New-Object Xml.XmlDocument
    $script:doc.LoadXml($xaml)
    $script:ns = New-Object Xml.XmlNamespaceManager($script:doc.NameTable)
    $script:ns.AddNamespace('w', 'http://schemas.microsoft.com/winfx/2006/xaml/presentation')
    $script:ns.AddNamespace('x', 'http://schemas.microsoft.com/winfx/2006/xaml')

    function Get-Nodo {
        param([string]$Nombre)
        return $script:doc.SelectSingleNode("//*[@x:Name='$Nombre']", $script:ns)
    }
    function Get-Nombres {
        param($Nodo)
        return @($Nodo.SelectNodes('.//*[@x:Name]', $script:ns) | ForEach-Object { $_.GetAttribute('Name', 'http://schemas.microsoft.com/winfx/2006/xaml') })
    }
}

Describe 'Las paginas de la ventana' {
    It 'el XAML del panel es XML valido' {
        $script:doc.DocumentElement.LocalName | Should -Be 'Window'
    }

    It 'ya no hay opciones avanzadas aparte: cada una va en su pagina (1.7.0)' {
        $script:ajTexto | Should -Not -Match 'ShowAdvancedSettings|Update-Avanzadas|AvanzadoVoz'
        $equipo = Get-Nodo 'PagEquipo'
        foreach ($x in 'RendimientoFila', 'MinutosFila', 'TradPrioridadFila', 'TradModeloFila', 'TradDondeFila', 'BtnMedir') { Get-Nombres $equipo | Should -Contain $x }
    }

    It 'las voces de cada idioma van a la vista, con su nota, y no hay un motor global' {
        foreach ($n in 'BtnAgregarIdioma', 'IdiomasNuevos', 'IdiomasFilas', 'MotorNota') { Get-Nodo $n | Should -Not -BeNullOrEmpty -Because $n }
        $script:doc.SelectNodes("//*[@Tag='Motor']", $script:ns).Count | Should -Be 0
    }
}

Describe 'La marca del texto pequeno de una traduccion (1.5.3)' {
    It 'Automatico, Siempre o Nunca, guardado en TranslateMarkOther y aplicado al momento' {
        $tags = @($script:doc.SelectNodes("//w:ComboBox[@Tag='TradMarca']/w:ComboBoxItem", $script:ns) | ForEach-Object { $_.GetAttribute('Tag') })
        $tags | Should -Be @('auto', 'always', 'never')
        $script:ajTexto | Should -Match "TradMarca\s+= @\{ Clave = 'TranslateMarkOther'"
        $script:ajTexto | Should -Match '(?s)TradMarca.*?\$p\.Mark = \$null.*?Update-Highlight -Force'
    }

    It 'va con la traduccion y por defecto es Siempre (1.5.4)' {
        Get-Nombres (Get-Nodo 'PagTraduccion') | Should -Contain 'TradMarcaFila'
        . (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib\ReadAloud.Core.ps1')
        (Get-ReadAloudSettings -Paths @{ SettingsFile = ''; LocalSettingsFile = ''; UserSettingsFile = (Join-Path $TestDrive 'no.json') }).TranslateMarkOther | Should -BeExactly 'always'
    }

    It 'el panel marca con el color de acento, por partes, y la marca avanza con la palabra' {
        $f = [regex]::Match($script:daemonTexto, '(?s)function Update-PairHighlight \{.*?\n\}').Value
        $f | Should -Match 'Get-PairMarkMode -Setting \$ajuste'
        $f | Should -Match 'Get-MarkIndex -Lengths \$largos'
        $f | Should -Match '\$colores\.Encendido'
        $f | Should -Not -Match '\$colores\.Fondo'
        $g = [regex]::Match($script:daemonTexto, '(?s)function Update-WordHighlight \{.*?\n\}').Value
        $g | Should -Match 'Update-PairHighlight -Current \$i'
        $script:daemonTexto | Should -Match 'Get-MarkSegments -Text \$Text'
    }
}

Describe 'Las guias y Reiniciar' {
    It 'Ajustes tiene Crea tu propia voz, Guia de uso y Reiniciar Yomika-Voice, cada uno con su clic' {
        foreach ($b in 'BtnVozPropia', 'BtnGuia', 'BtnReiniciar') {
            Get-Nodo $b | Should -Not -BeNullOrEmpty -Because $b
            $script:ajTexto | Should -Match ('\$aj\.' + $b + '\.Add_Click')
        }
        $script:ajTexto | Should -Match "Get-DocUrl -Name 'voz-personalizada\.md'"
        $script:ajTexto | Should -Match "Get-DocUrl -Name 'guia\.md'"
    }

    It 'la bandeja tiene la guia de uso y Reiniciar, antes de Salir' {
        $script:daemonTexto | Should -Match "Restart-Lector -Motivo 'la bandeja'"
        $script:daemonTexto.IndexOf("Restart-Lector -Motivo 'la bandeja'") | Should -BeLessThan $script:daemonTexto.IndexOf("Salir de Yomika-Voice'")
        $script:daemonTexto | Should -Match "Get-DocUrl -Name 'guia\.md'"
    }

    It 'al reiniciar se guardan los eventos y se quita el icono de la bandeja antes de salir' {
        $f = [regex]::Match($script:ajTexto, '(?s)function Restart-Lector \{.*?\n\}').Value
        $f.IndexOf('Write-PendingEventLog') | Should -BeGreaterThan 0
        $f.IndexOf('$script:tray.Dispose()') | Should -BeGreaterThan 0
        $f.IndexOf('$script:tray.Dispose()') | Should -BeLessThan $f.IndexOf('[Environment]::Exit(0)')
        $f | Should -Match "'-EsperarA', \`$PID"
    }

    It 'Get-DocUrl da la guia en GitHub' {
        . (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib\ReadAloud.Update.ps1')
        Get-DocUrl -Name 'guia.md' | Should -BeExactly 'https://github.com/DuqueOM/yomika-voice/blob/main/docs/guia.md'
    }

    It 'Get-DocUrl da la guia inglesa con la interfaz en ingles' {
        $lib = Join-Path (Split-Path -Parent $PSScriptRoot) 'lib'
        . (Join-Path $lib 'ReadAloud.Update.ps1')
        . (Join-Path $lib 'ReadAloud.Strings.ps1')
        try {
            Set-UiLanguage 'en'
            Get-DocUrl -Name 'guia.md' | Should -BeLike '*/docs/guide.md'
            Get-DocUrl -Name 'voz-personalizada.md' | Should -BeLike '*/docs/voz-personalizada.md'
        } finally { Set-UiLanguage 'es' }
        Get-DocUrl -Name 'guia.md' | Should -BeLike '*/docs/guia.md'
    }

    It 'cada guia tiene su version en ingles y sus enlaces existen' {
        $docs = Join-Path (Split-Path -Parent $PSScriptRoot) 'docs'
        $pares = @{ guia = 'guide'; referencia = 'reference'; configuracion = 'settings'; idiomas = 'languages'; traduccion = 'translation'; problemas = 'troubleshooting'; privacidad = 'privacy' }
        foreach ($es in $pares.Keys) {
            foreach ($nombre in $es, $pares[$es]) {
                $texto = [IO.File]::ReadAllText((Join-Path $docs "$nombre.md"), [Text.Encoding]::UTF8)
                foreach ($m in [regex]::Matches($texto, '\]\(((?!https?:|mailto:)[^)#\s]+)(#[^)]*)?\)')) {
                    Test-Path -LiteralPath (Join-Path $docs $m.Groups[1].Value) | Should -BeTrue -Because "$nombre.md enlaza $($m.Groups[1].Value)"
                }
            }
        }
    }

    It 'las dos guias existen, y la guia de uso enlaza solo a lo que hay' {
        $docs = Join-Path (Split-Path -Parent $PSScriptRoot) 'docs'
        Test-Path -LiteralPath (Join-Path $docs 'guia.md') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $docs 'voz-personalizada.md') | Should -BeTrue
        $guia = [IO.File]::ReadAllText((Join-Path $docs 'guia.md'), [Text.Encoding]::UTF8)
        foreach ($m in [regex]::Matches($guia, '\]\(((?!https?:)[^)#]+)(#[^)]*)?\)|src="((?!https?:)[^"]+)"')) {
            $rel = $(if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[3].Value })
            Test-Path -LiteralPath (Join-Path $docs $rel) | Should -BeTrue -Because $rel
        }
    }
}

Describe 'Arreglos de la 1.5.6 vistos en pantalla' {
    # Se comprueban sobre el codigo: ninguna ventana se abre en las pruebas.
    It 'los WAV de cada lector llevan su PID, para que dos lectores no se pisen en tmp' {
        $script:daemonTexto | Should -Match "ra_\{0\}_\{1\}_\{2:d4\}\.wav' -f \`$PID, \`$generation, \`$index"
    }

    It 'el boton "..." actua al pulsar y no queda la guarda de tiempo de la apertura' {
        $script:daemonTexto | Should -Match '<Button x:Name="BtnMore" ClickMode="Press"'
        $script:daemonTexto | Should -Not -Match 'morePopupCerrada'
    }

    It 'Ajustes se esconde al perder el foco, salvo mientras hay un cuadro de dialogo suyo' {
        $script:ajTexto | Should -Match '(?s)\$ajustesVentana\.Add_Deactivated\(\{.*?-not \$script:dialogoAjustesAbierto.*?\$ajustesVentana\.Hide\(\)'
        $f = [regex]::Match($script:ajTexto, '(?s)function Invoke-SettingsDialog \{.*?\n\}').Value
        $f.IndexOf('$script:dialogoAjustesAbierto = $true') | Should -BeGreaterThan 0
        # La marca se baja siempre, aunque el cuadro falle.
        $f | Should -Match '(?s)try \{ & \$Show \} finally \{ \$script:dialogoAjustesAbierto = \$false \}'
    }

    It 'todo cuadro de dialogo de Ajustes pasa por Invoke-SettingsDialog' {
        # Uno que no pase haria que Ajustes se escondiera al abrirlo.
        $lineas = $script:ajTexto -split "\r?\n"
        $sueltos = @()
        for ($i = 0; $i -lt $lineas.Count; $i++) {
            if ($lineas[$i] -match 'ShowDialog\(|MessageBox\]::Show\(' -and $lineas[$i] -notmatch 'Invoke-SettingsDialog') {
                $sueltos += ('{0}: {1}' -f ($i + 1), $lineas[$i].Trim())
            }
        }
        $sueltos | Should -BeNullOrEmpty -Because ($sueltos -join "`n")
    }

    It 'un clic en el reproductor, fuera de la tuerca, esconde Ajustes' {
        $script:ajTexto | Should -Match '(?s)\$window\.Add_PreviewMouseDown\(\{.*?-not \$ui\.BtnSettings\.IsMouseOver.*?\$ajustesVentana\.Hide\(\)'
    }
}
