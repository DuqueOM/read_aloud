#
# ReadAloud.PlayerBar.ps1
# Como se acomoda la barra de controles del reproductor segun su ancho. La
# barra (read_aloud_daemon.ps1, x:Name="Bar") es un Grid de 15 columnas: los
# botones de la izquierda en las columnas 0 a 5, la posicion (estrella) en la
# 6, la hora en la 7 y los de la derecha en la 8 a 14.
#
#   Una fila: todo en la fila 0.
#   Dos filas: la posicion arriba (fila 0, de lado a lado) con la hora a la
#     derecha; los botones abajo (fila 1), sin achicarse.
#   Menu: en dos filas, pero copiar, subtitulos, ajustes y alfiler van al
#     menu "..." (MasPopup). Solo cuando ni los botones caben.
#
# Solo ASCII: se carga tambien desde Windows PowerShell 5.1.

# Medidas en pixeles de diseno (sin la escala del reproductor), con los botones
# de traduccion visibles, que es el caso mas ancho. Las midio
# tools\medir_barra.ps1: la barra en una fila, en dos filas, y en dos filas con
# el menu. El ancho minimo de la ventana es el de la barra con menu mas 22 px
# (el borde y el relleno de Root).
$script:RA_BarNaturalAncho = 557.0
$script:RA_BarDosFilasAncho = 455.0
$script:RA_BarMenuAncho = 363.0
$script:RA_PlayerMinAncho = 385.0

function Set-BarLayout {
    # Coloca los controles de la barra. $Items: nombre -> control (Lang, Back,
    # Play, Fwd, Speed, Volume, Seek, Time, Translate, Copy, Subtitles, Text,
    # Settings, Pin, Close). $Filas: 1 o 2. $Menu: copiar, subtitulos, ajustes
    # y alfiler pasan a $MasPanel, y $BtnMore aparece.
    param(
        $Bar,
        [hashtable]$Items,
        [int]$Filas,
        [bool]$Menu,
        $MasPanel,
        $BtnMore
    )

    $Bar.RowDefinitions.Clear()
    $numFilas = $(if ($Filas -ge 2) { 2 } else { 1 })
    for ($f = 0; $f -lt $numFilas; $f++) {
        $fila = New-Object Windows.Controls.RowDefinition
        $fila.Height = [Windows.GridLength]::Auto
        [void]$Bar.RowDefinitions.Add($fila)
    }

    # Lo del menu: fuera de la barra cuando hay menu, de vuelta cuando no.
    foreach ($nombre in @('Copy', 'Subtitles', 'Settings', 'Pin')) {
        $control = $Items[$nombre]
        if ($null -eq $control) { continue }
        if ($Menu) {
            if ($control.Parent -ne $MasPanel) {
                if ($control.Parent -eq $Bar) { [void]$Bar.Children.Remove($control) }
                [void]$MasPanel.Children.Add($control)
            }
        } elseif ($control.Parent -ne $Bar) {
            [void]$MasPanel.Children.Remove($control)
            [void]$Bar.Children.Add($control)
        }
    }

    $posiciones = @{}
    foreach ($n in @('Lang', 'Back', 'Play', 'Fwd', 'Speed', 'Volume')) { $posiciones[$n] = @(0, $script:RA_BarIzquierda[$n], 1) }
    if ($Filas -ge 2) {
        # La posicion ocupa toda la fila de arriba y deja a la derecha el hueco de
        # la hora (86 px mas 8 de margen): la hora va encima del mismo ancho.
        $posiciones['Seek'] = @(0, 0, 15)
        $posiciones['Time'] = @(0, 0, 15)
        foreach ($n in @('Lang', 'Back', 'Play', 'Fwd', 'Speed', 'Volume')) { $posiciones[$n] = @(1, $script:RA_BarIzquierda[$n], 1) }
        if ($Menu) {
            $posiciones['Translate'] = @(1, 8, 1)
            $posiciones['Text'] = @(1, 9, 1)
            $posiciones['Close'] = @(1, 11, 1)
        } else {
            $posiciones['Translate'] = @(1, 8, 1)
            $posiciones['Copy'] = @(1, 9, 1)
            $posiciones['Subtitles'] = @(1, 10, 1)
            $posiciones['Text'] = @(1, 11, 1)
            $posiciones['Settings'] = @(1, 12, 1)
            $posiciones['Pin'] = @(1, 13, 1)
            $posiciones['Close'] = @(1, 14, 1)
        }
    } else {
        $posiciones['Seek'] = @(0, 6, 1)
        $posiciones['Time'] = @(0, 7, 1)
        $posiciones['Translate'] = @(0, 8, 1)
        $posiciones['Copy'] = @(0, 9, 1)
        $posiciones['Subtitles'] = @(0, 10, 1)
        $posiciones['Text'] = @(0, 11, 1)
        $posiciones['Settings'] = @(0, 12, 1)
        $posiciones['Pin'] = @(0, 13, 1)
        $posiciones['Close'] = @(0, 14, 1)
    }

    foreach ($n in $posiciones.Keys) {
        $control = $Items[$n]
        if ($null -eq $control -or $control.Parent -ne $Bar) { continue }
        $p = $posiciones[$n]
        [Windows.Controls.Grid]::SetRow($control, [int]$p[0])
        [Windows.Controls.Grid]::SetColumn($control, [int]$p[1])
        [Windows.Controls.Grid]::SetColumnSpan($control, [int]$p[2])
    }
    if ($null -ne $Items['Seek']) {
        # Dos filas: la posicion termina donde empieza la hora (86 px y 8 de margen).
        $Items['Seek'].Margin = $(if ($Filas -ge 2) { [Windows.Thickness]::new(8, 0, 94, 0) } else { [Windows.Thickness]::new(8, 0, 8, 0) })
    }
    if ($null -ne $Items['Time']) {
        $Items['Time'].HorizontalAlignment = $(if ($Filas -ge 2) { 'Right' } else { 'Left' })
    }

    if ($null -ne $BtnMore) {
        $BtnMore.Visibility = $(if ($Menu) { 'Visible' } else { 'Collapsed' })
        [Windows.Controls.Grid]::SetRow($BtnMore, $(if ($Menu) { 1 } else { 0 }))
        [Windows.Controls.Grid]::SetColumn($BtnMore, 10)
    }
}

# Columnas de la mitad izquierda: las mismas en las dos disposiciones.
$script:RA_BarIzquierda = @{ Lang = 0; Back = 1; Play = 2; Fwd = 3; Speed = 4; Volume = 5 }

function Get-BarLayoutFor {
    # Cual disposicion toca para un ancho de barra (pixeles de diseno).
    param([double]$Ancho)

    return Get-PlayerLayout -Ancho $Ancho -AnchoUnaFila $script:RA_BarNaturalAncho `
        -AnchoBotones $script:RA_BarDosFilasAncho -AnchoBotonesCompactos $script:RA_BarMenuAncho
}
