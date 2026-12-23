#
# ReadAloud.Theme.Tests.ps1
# Temas de color (lib\ReadAloud.Theme.ps1): resolver el modo, la paleta y la
# sustitucion de colores en el XAML.

BeforeAll {
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Theme.ps1')
}

Describe 'Resolve-ThemeMode' {
    It '"<Modo>" con Windows claro=<Claro> da <Esperado>' -ForEach @(
        @{ Modo = 'light'; Claro = $false; Esperado = 'light' }
        @{ Modo = 'dark'; Claro = $true; Esperado = 'dark' }
        @{ Modo = 'system'; Claro = $true; Esperado = 'light' }
        @{ Modo = 'system'; Claro = $false; Esperado = 'dark' }
        @{ Modo = 'System '; Claro = $true; Esperado = 'light' }
        @{ Modo = 'cualquiera'; Claro = $true; Esperado = 'dark' }
    ) {
        Resolve-ThemeMode -Mode $Modo -SystemLight $Claro | Should -BeExactly $Esperado
    }
}

Describe 'Convert-XamlTheme' {
    It 'oscuro con acento verde deja el XAML tal cual' {
        $xaml = '<Border Background="#F21B1B1F" BorderBrush="#33FFFFFF"><TextBlock Foreground="#9AE6B4"/><Button Foreground="White"/></Border>'
        Convert-XamlTheme -Xaml $xaml -Palette (Get-ThemePalette -Mode 'dark' -Accent 'green') | Should -BeExactly $xaml
    }

    It 'claro cambia fondos, textos y velos translucidos' {
        $p = Get-ThemePalette -Mode 'light' -Accent 'green'
        $r = Convert-XamlTheme -Xaml '<A Background="#F21B1B1F" B="#33FFFFFF" C="#E6E6EA" Foreground="White"/>' -Palette $p
        $r | Should -BeExactly '<A Background="#F2F6F6F8" B="#33000000" C="#1F1F24" Foreground="#1F1F24"/>'
    }

    It 'el acento cambia el texto de acento y el relleno de la pastilla elegida' {
        $p = Get-ThemePalette -Mode 'dark' -Accent 'purple'
        $r = Convert-XamlTheme -Xaml '<A F="#9AE6B4" G="#334ADE80" H="#8C4ADE80" I="#C6F6D5"/>' -Palette $p
        $r | Should -BeExactly '<A F="#D8B4FE" G="#33A855F7" H="#8CA855F7" I="#F3E8FF"/>'
    }

    It 'es una sola pasada: lo sustituido no se vuelve a sustituir' {
        $p = Get-ThemePalette -Mode 'light' -Accent 'green'
        # El texto claro #1F1F24 no esta en el mapa; #D8D8DC -> #2A2A30 tampoco cambia otra vez.
        (Convert-XamlTheme -Xaml 'X="#D8D8DC"' -Palette $p) | Should -BeExactly 'X="#2A2A30"'
    }

    It 'no toca colores que no son del tema (sombras, azul del resaltado)' {
        $p = Get-ThemePalette -Mode 'light' -Accent 'red'
        $xaml = 'S="#000000" T="#66000000" U="#663B82F6"'
        Convert-XamlTheme -Xaml $xaml -Palette $p | Should -BeExactly $xaml
    }
}

Describe 'Acentos y colores en codigo' {
    It 'un acento desconocido cae en el de fabrica' {
        (Get-ThemePalette -Mode 'dark' -Accent 'nada').AccentText | Should -BeExactly '#38BDF8'
    }

    It 'los textos se leen: contraste de 4,5 o mas sobre la barra y el panel (<_>)' -ForEach 'dark', 'light' {
        function Get-Luz([string]$Hex) {
            $h = $Hex.Substring($Hex.Length - 6)
            $c = foreach ($i in 0, 2, 4) { $v = [Convert]::ToInt32($h.Substring($i, 2), 16) / 255; if ($v -le 0.03928) { $v / 12.92 } else { [Math]::Pow(($v + 0.055) / 1.055, 2.4) } }
            return 0.2126 * $c[0] + 0.7152 * $c[1] + 0.0722 * $c[2]
        }
        foreach ($acento in (Get-ThemeAccents).Keys) {
            $p = Get-ThemePalette -Mode $_ -Accent $acento
            foreach ($fondo in 'PanelBg', 'TextPanelBg') {
                foreach ($texto in 'Text1', 'Text2', 'Text3', 'Text4', 'TextDim', 'TextNote', 'TextCurrent', 'AccentText', 'Warning') {
                    $l = @((Get-Luz $p[$fondo]), (Get-Luz $p[$texto])) | Sort-Object -Descending
                    (($l[0] + 0.05) / ($l[1] + 0.05)) | Should -BeGreaterOrEqual 4.5 -Because "$texto sobre $fondo con $acento"
                }
            }
        }
    }

    It 'los nueve acentos tienen todos sus colores' {
        (Get-ThemeAccents).Count | Should -Be 9
        foreach ($k in (Get-ThemeAccents).Keys) {
            foreach ($campo in 'Text', 'TextLight', 'Base', 'BaseLight', 'Soft', 'SoftLight') {
                (Get-ThemeAccents)[$k][$campo] | Should -Match '^#[0-9A-F]{6}$'
            }
        }
    }

    It 'los colores de ejecucion siguen al tema' {
        (Get-RuntimeColors (Get-ThemePalette -Mode 'dark')).Actual | Should -BeExactly '#FFFFFF'
        (Get-RuntimeColors (Get-ThemePalette -Mode 'light')).Actual | Should -BeExactly '#000000'
        (Get-RuntimeColors (Get-ThemePalette -Mode 'light' -Accent 'green')).Elegido | Should -BeExactly '#2E000000'
        # La palabra que se lee: el azul de la frase, mas fuerte (1.5.1); con los
        # colores del icono, rosa sobre violeta.
        (Get-RuntimeColors (Get-ThemePalette -Mode 'dark' -Accent 'green')).Palabra | Should -BeExactly '#B33B82F6'
        (Get-RuntimeColors (Get-ThemePalette -Mode 'dark')).Palabra | Should -BeExactly '#B3DB2777'
    }

    It 'de fabrica van los colores del icono, y solo ese acento cambia los fondos' {
        (Import-PowerShellDataFile (Join-Path $PSScriptRoot '..\config\settings.psd1')).Accent | Should -BeExactly 'yomika'
        (Get-ThemePalette -Mode 'dark').PanelBg | Should -BeExactly '#F2131730'
        foreach ($k in @((Get-ThemeAccents).Keys | Where-Object { $_ -ne 'yomika' })) { (Get-ThemePalette -Mode 'dark' -Accent $k).PanelBg | Should -BeExactly '#F21B1B1F' }
    }

    It 'la palabra que se lee se distingue y se lee sobre su marca (<_>)' -ForEach 'dark', 'light' {
        function Get-Canales([string]$Hex) { $h = $Hex.Substring($Hex.Length - 6); foreach ($i in 0, 2, 4) { [Convert]::ToInt32($h.Substring($i, 2), 16) } }
        function Get-Mezcla($Encima, $Debajo) { $a = [Convert]::ToInt32($Encima.Substring(1, 2), 16) / 255; $e = Get-Canales $Encima; foreach ($i in 0..2) { $e[$i] * $a + $Debajo[$i] * (1 - $a) } }
        function Get-Luz($C) { $v = foreach ($x in $C) { $x /= 255; if ($x -le 0.03928) { $x / 12.92 } else { [Math]::Pow(($x + 0.055) / 1.055, 2.4) } }; 0.2126 * $v[0] + 0.7152 * $v[1] + 0.0722 * $v[2] }
        $p = Get-ThemePalette -Mode $_
        $frase = Get-Mezcla $p.Frase (Get-Canales $p.TextPanelBg)
        foreach ($fondo in @(, $frase), @(, (Get-Mezcla $p.Palabra $frase))) {
            $l = @((Get-Luz $fondo[0]), (Get-Luz (Get-Canales $p.TextCurrent))) | Sort-Object -Descending
            (($l[0] + 0.05) / ($l[1] + 0.05)) | Should -BeGreaterOrEqual 4.5
        }
    }
}

Describe 'Tema en tiempo real (recursos dinamicos)' {
    It 'ConvertTo-DynamicXaml cambia los colores del tema por recursos y agrega los pinceles' {
        $xaml = '<Window><Window.Resources><X/></Window.Resources><Border Background="#F21B1B1F" BorderBrush="#33FFFFFF"/><Button Foreground="White"/><DropShadowEffect Color="#000000"/></Window>'
        $r = ConvertTo-DynamicXaml -Xaml $xaml
        $r | Should -Match 'Background="\{DynamicResource T_F21B1B1F\}"'
        $r | Should -Match 'BorderBrush="\{DynamicResource T_33FFFFFF\}"'
        $r | Should -Match 'Foreground="\{DynamicResource T_White\}"'
        $r | Should -Match 'Color="#000000"'
        $r | Should -Match '<SolidColorBrush x:Key="T_F21B1B1F" Color="#F21B1B1F"/>'
        $r | Should -Match '<SolidColorBrush x:Key="T_White"'
    }

    It 'el resultado es XAML valido y Set-ThemeResources lo pinta del tema' {
        Add-Type -AssemblyName PresentationFramework
        $xaml = '<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"><Window.Resources><Style TargetType="Button"><Setter Property="Foreground" Value="#E6E6EA"/></Style></Window.Resources><Border x:Name="B" Background="#F21B1B1F"/></Window>'
        $dyn = ConvertTo-DynamicXaml -Xaml $xaml
        $w = [Windows.Markup.XamlReader]::Load([Xml.XmlReader]::Create((New-Object IO.StringReader($dyn))))
        Set-ThemeResources -Resources $w.Resources -Palette (Get-ThemePalette -Mode 'light' -Accent 'green')
        $w.FindName('B').Background.Color.ToString() | Should -BeExactly '#F2F6F6F8'
        Set-ThemeResources -Resources $w.Resources -Palette (Get-ThemePalette -Mode 'dark' -Accent 'green')
        $w.FindName('B').Background.Color.ToString() | Should -BeExactly '#F21B1B1F'
    }
}

Describe 'Icono de la app' {
    It 'trae los tamanos de la bandeja y de los accesos directos' {
        Add-Type -AssemblyName System.Drawing
        $f = Join-Path $PSScriptRoot '..\iconos\yomika-voice.ico'
        foreach ($t in 16, 20, 24, 32, 48) {
            $i = New-Object Drawing.Icon($f, $t, $t)
            try { $i.Width | Should -Be $t } finally { $i.Dispose() }
        }
    }
}
