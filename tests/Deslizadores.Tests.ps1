#
# Deslizadores.Tests.ps1
# Los deslizadores del reproductor y del panel de ajustes, leídos del XAML de
# read_aloud_daemon.ps1 y lib\ReadAloud.Settings.ps1. Sin IsMoveToPointEnabled,
# un clic en la pista movía el valor un paso grande (LargeChange, 1 por
# defecto) en vez de llevarlo al punto: en una pausa de 0 a 1 s, cada clic lo
# mandaba a un extremo.

BeforeDiscovery {
    $raiz = Split-Path -Parent $PSScriptRoot
    $deslizadores = foreach ($archivo in @('read_aloud_daemon.ps1', 'lib\ReadAloud.Settings.ps1')) {
        $texto = Get-Content -LiteralPath (Join-Path $raiz $archivo) -Raw -Encoding UTF8
        foreach ($m in [regex]::Matches($texto, '<Slider\s[^>]*>')) {
            $atributos = @{}
            foreach ($a in [regex]::Matches($m.Value, '([\w:.]+)="([^"]*)"')) { $atributos[$a.Groups[1].Value] = $a.Groups[2].Value }
            @{ Archivo = $archivo; Nombre = $atributos['x:Name']; Atributos = $atributos }
        }
    }
    $delPanel = @($deslizadores | Where-Object { $_.Archivo -like 'lib*' })
}

Describe 'El deslizador <Nombre> (<Archivo>)' -ForEach $deslizadores {
    It 'lleva el valor al punto donde se hace clic' {
        $Atributos['IsMoveToPointEnabled'] | Should -Be 'True'
    }

    It 'no salta más de un cuarto del recorrido con RePág o AvPág' {
        $inv = [Globalization.CultureInfo]::InvariantCulture
        $minimo = $(if ($Atributos.ContainsKey('Minimum')) { [double]::Parse($Atributos['Minimum'], $inv) } else { 0.0 })
        $maximo = [double]::Parse($Atributos['Maximum'], $inv)
        # 1 es el valor por defecto de WPF.
        $paso = $(if ($Atributos.ContainsKey('LargeChange')) { [double]::Parse($Atributos['LargeChange'], $inv) } else { 1.0 })
        $paso | Should -BeLessOrEqual (($maximo - $minimo) / 4)
    }
}

Describe 'Arrastrar desde la pista en el panel de ajustes' {
    BeforeAll {
        $texto = Get-Content -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib\ReadAloud.Settings.ps1') -Raw -Encoding UTF8
        $bucle = [regex]::Match($texto, 'foreach \(\$deslizador in @\(([^)]*)\)\) \{\s*Enable-SliderTrackDrag \$deslizador').Groups[1].Value
    }

    It 'pasa por Enable-SliderTrackDrag el deslizador <Nombre>' -ForEach $delPanel {
        $bucle | Should -Match ('\$aj\.' + $Nombre + '\b')
    }
}

Describe 'La barra de desplazamiento responde al clic (<Archivo>, 1.6.1)' -ForEach @(
    @{ Archivo = 'read_aloud_daemon.ps1' }
    @{ Archivo = 'lib\ReadAloud.Settings.ps1' }
) {
    # La plantilla solo tenía el pulgar: un clic por encima o por debajo no hacía nada.
    BeforeAll {
        Add-Type -AssemblyName PresentationFramework
        $texto = Get-Content -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) $Archivo) -Raw -Encoding UTF8
        $estilos = [regex]::Match($texto, '(?s)(?:<Style x:Key="TramoBarra"(?:(?!<Style ).)*)?<Style TargetType="ScrollBar">.*?</ControlTemplate>\s*</Setter\.Value>\s*</Setter>\s*</Style>').Value
        if (-not $estilos) { throw 'no se encontró el estilo de la barra' }
        $xaml = '<Grid xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"><Grid.Resources>' + $estilos +
            '</Grid.Resources><ScrollViewer VerticalScrollBarVisibility="Auto"><Border Height="1000"/></ScrollViewer></Grid>'
        $rejilla = [Windows.Markup.XamlReader]::Parse($xaml)
        $rejilla.Measure((New-Object Windows.Size 200, 100))
        $rejilla.Arrange((New-Object Windows.Rect 0, 0, 200, 100))
        $rejilla.UpdateLayout()
        $script:visor = $rejilla.Children[0]

        function Find-Visual {
            param($Nodo, [string]$Tipo)
            for ($i = 0; $i -lt [Windows.Media.VisualTreeHelper]::GetChildrenCount($Nodo); $i++) {
                $hijo = [Windows.Media.VisualTreeHelper]::GetChild($Nodo, $i)
                if ($hijo.GetType().Name -eq $Tipo) { $hijo }
                Find-Visual -Nodo $hijo -Tipo $Tipo
            }
        }
        $script:pista = @(Find-Visual -Nodo $script:visor -Tipo 'Track' | Where-Object { $_.Orientation -eq 'Vertical' })[0]
    }

    It 'debajo del pulgar baja una página y encima la sube' {
        $script:pista.IncreaseRepeatButton.ActualHeight | Should -BeGreaterThan 10
        $script:pista.IncreaseRepeatButton.Command.Execute($null, $script:pista.IncreaseRepeatButton)
        $script:visor.UpdateLayout()
        $script:visor.VerticalOffset | Should -Be 100
        $script:pista.DecreaseRepeatButton.ActualHeight | Should -BeGreaterThan 1
        $script:pista.DecreaseRepeatButton.Command.Execute($null, $script:pista.DecreaseRepeatButton)
        $script:visor.UpdateLayout()
        $script:visor.VerticalOffset | Should -Be 0
    }

    It 'el tramo vacío recibe el clic (fondo transparente, no nulo)' {
        $punto = New-Object Windows.Point ($script:pista.IncreaseRepeatButton.ActualWidth / 2), ($script:pista.IncreaseRepeatButton.ActualHeight / 2)
        [Windows.Media.VisualTreeHelper]::HitTest($script:pista.IncreaseRepeatButton, $punto) | Should -Not -BeNullOrEmpty
    }
}
