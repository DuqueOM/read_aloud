# Temas de color del reproductor y del panel de ajustes: sistema, oscuro o
# claro, mas un color de acento.
#
# Los dos XAML estan escritos con los colores del tema oscuro. Para el claro, y
# para los acentos, no se duplican: Convert-XamlTheme sustituye esos colores
# (una sola pasada) por los del tema elegido antes de cargar la ventana. Todo
# lo de aqui es texto en, texto fuera, y se prueba con Pester.
#
# Solo ASCII: el archivo se carga tambien desde Windows PowerShell 5.1.

# Acentos: Text se ve sobre fondo oscuro, TextLight sobre claro, Base es el
# color pleno (relleno de pastillas, fader) y Soft el texto sobre el relleno.
# yomika es el de fabrica: los colores del icono. Es el unico que cambia tambien
# los fondos (Fondos) y las marcas de lectura (Frase y Palabra).
$script:RA_Accents = [ordered]@{
    yomika = @{ Label = 'Yomika';   Text = '#38BDF8'; TextLight = '#0369A1'; Base = '#818CF8'; BaseLight = '#6366F1'; Soft = '#E0E7FF'; SoftLight = '#312E81'
        Frase = '#66818CF8'; Palabra = '#B3DB2777'
        Fondos = @{ dark = @{ Panel = '131730'; Text = '1C2140'; Velo = 'A5B4FC' }; light = @{ Panel = 'F5F6FD'; Text = 'FFFFFF'; Velo = '1E1B4B' } } }
    green  = @{ Label = 'Verde';    Text = '#9AE6B4'; TextLight = '#1E7A4D'; Base = '#4ADE80'; BaseLight = '#16A34A'; Soft = '#C6F6D5'; SoftLight = '#14532D' }
    blue   = @{ Label = 'Azul';     Text = '#93C5FD'; TextLight = '#1D4ED8'; Base = '#60A5FA'; BaseLight = '#2563EB'; Soft = '#DBEAFE'; SoftLight = '#1E3A8A' }
    purple = @{ Label = 'Violeta';  Text = '#D8B4FE'; TextLight = '#7E22CE'; Base = '#A855F7'; BaseLight = '#9333EA'; Soft = '#F3E8FF'; SoftLight = '#581C87' }
    pink   = @{ Label = 'Rosa';     Text = '#F9A8D4'; TextLight = '#BE185D'; Base = '#EC4899'; BaseLight = '#DB2777'; Soft = '#FCE7F3'; SoftLight = '#831843' }
    orange = @{ Label = 'Naranja';  Text = '#FDBA74'; TextLight = '#B83C0A'; Base = '#F97316'; BaseLight = '#EA580C'; Soft = '#FFEDD5'; SoftLight = '#7C2D12' }
    red    = @{ Label = 'Rojo';     Text = '#FCA5A5'; TextLight = '#B91C1C'; Base = '#EF4444'; BaseLight = '#DC2626'; Soft = '#FEE2E2'; SoftLight = '#7F1D1D' }
    teal   = @{ Label = 'Turquesa'; Text = '#5EEAD4'; TextLight = '#0F766E'; Base = '#14B8A6'; BaseLight = '#0D9488'; Soft = '#CCFBF1'; SoftLight = '#134E4A' }
    yellow = @{ Label = 'Amarillo'; Text = '#FDE68A'; TextLight = '#945806'; Base = '#EAB308'; BaseLight = '#CA8A04'; Soft = '#FEF9C3'; SoftLight = '#713F12' }
}

function Get-ThemeAccents {
    return $script:RA_Accents
}

function Resolve-ThemeMode {
    # 'system' sigue a Windows; cualquier otra cosa que no sea 'light' es oscuro.
    param([string]$Mode, [bool]$SystemLight = $false)

    switch ($Mode.Trim().ToLowerInvariant()) {
        'light' { return 'light' }
        'system' { if ($SystemLight) { return 'light' } else { return 'dark' } }
        default { return 'dark' }
    }
}

function Test-SystemLightTheme {
    # Windows guarda 1 en AppsUseLightTheme cuando las aplicaciones usan el tema claro.
    try {
        $v = (Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name 'AppsUseLightTheme' -ErrorAction Stop).AppsUseLightTheme
        return ($v -eq 1)
    } catch {
        return $false
    }
}

function Get-ThemePalette {
    # Los colores del tema en una tabla. Con modo oscuro y acento verde son
    # exactamente los que estan escritos en el XAML.
    param([string]$Mode = 'dark', [string]$Accent = 'yomika')

    $a = $script:RA_Accents[$Accent.Trim().ToLowerInvariant()]
    if ($null -eq $a) { $a = $script:RA_Accents['yomika'] }
    $light = ($Mode -eq 'light')
    $fondo = $(if ($light) { @{ Panel = 'F6F6F8'; Text = 'FFFFFF'; Velo = '000000' } } else { @{ Panel = '1B1B1F'; Text = '26262B'; Velo = 'FFFFFF' } })
    if ($a.Fondos) { $fondo = $a.Fondos[$(if ($light) { 'light' } else { 'dark' })] }
    $frase = $(if ($a.Frase) { $a.Frase } else { '#663B82F6' })
    # La palabra que se lee, dentro de la frase: el mismo azul, mas fuerte (1.5.1).
    $palabra = $(if ($a.Palabra) { $a.Palabra } else { '#B33B82F6' })

    if ($light) {
        return @{
            Mode = 'light'
            PanelBg = "#F2$($fondo.Panel)"; PopupBg = "#F8$($fondo.Panel)"; SettingsBg = "#F7$($fondo.Panel)"; TextPanelBg = "#FF$($fondo.Text)"
            Text1 = '#1F1F24'; Text2 = '#2A2A30'; Text3 = '#33333A'; Text4 = '#4A4A52'
            TextDim = '#6E6E78'; TextNote = '#5C5C66'; TextCurrent = '#000000'; TextOnButton = '#1F1F24'
            Overlay = $fondo.Velo
            AccentText = $a.TextLight; AccentBase = $a.BaseLight; AccentSoft = $a.SoftLight; Frase = $frase; Palabra = $palabra
            Warning = '#B45309'
        }
    }
    return @{
        Mode = 'dark'
        PanelBg = "#F2$($fondo.Panel)"; PopupBg = "#F8$($fondo.Panel)"; SettingsBg = "#F7$($fondo.Panel)"; TextPanelBg = "#FF$($fondo.Text)"
        Text1 = '#E6E6EA'; Text2 = '#D8D8DC'; Text3 = '#D0D0D6'; Text4 = '#C8C8CC'
        TextDim = '#8E8E97'; TextNote = '#9C9CA6'; TextCurrent = '#FFFFFF'; TextOnButton = 'White'
        Overlay = $fondo.Velo
        AccentText = $a.Text; AccentBase = $a.Base; AccentSoft = $a.Soft; Frase = $frase; Palabra = $palabra
        Warning = '#F6C177'
    }
}

function Get-ThemeColorMap {
    # Color escrito en el XAML (tema oscuro, acento verde) -> color del tema.
    param($Palette)

    $m = @{}
    $m['#F21B1B1F'] = $Palette.PanelBg
    $m['#F81B1B1F'] = $Palette.PopupBg
    $m['#F71B1B1F'] = $Palette.SettingsBg
    $m['#FF26262B'] = $Palette.TextPanelBg
    $m['#E6E6EA'] = $Palette.Text1
    $m['#D8D8DC'] = $Palette.Text2
    $m['#D0D0D6'] = $Palette.Text3
    $m['#C8C8CC'] = $Palette.Text4
    $m['#7C7C84'] = $Palette.TextDim
    $m['#8A8A94'] = $Palette.TextNote
    $m['#B8B8BF'] = $(if ($Palette.Mode -eq 'light') { '#484852' } else { '#B8B8BF' })
    $m['#FFFFFF'] = $Palette.TextCurrent
    $m['#F6C177'] = $Palette.Warning
    $m['#9AE6B4'] = $Palette.AccentText
    $m['#C6F6D5'] = $Palette.AccentSoft

    # Los velos translucidos (blanco sobre oscuro) pasan a negro sobre claro,
    # con la misma transparencia.
    foreach ($alpha in '14', '26', '2E', '33', '3A', '4D', '55', '80') {
        $m["#${alpha}FFFFFF"] = "#$alpha$($Palette.Overlay)"
    }

    # El relleno de la pastilla elegida: el verde de fabrica con transparencia.
    $base = $Palette.AccentBase.TrimStart('#')
    $m['#334ADE80'] = "#33$base"
    $m['#8C4ADE80'] = "#8C$base"
    return $m
}

function Convert-XamlTheme {
    # Una sola pasada: el resultado de una sustitucion no vuelve a sustituirse.
    param([string]$Xaml, $Palette)

    $map = Get-ThemeColorMap $Palette

    $text = [regex]::Replace($Xaml, '#[0-9A-Fa-f]{6,8}\b', [Text.RegularExpressions.MatchEvaluator]{
        param($match)
        $key = $match.Value.ToUpperInvariant()
        if ($map.ContainsKey($key)) { return $map[$key] }
        return $match.Value
    })

    # Los textos de los botones del reproductor estan escritos con "White".
    $text = [regex]::Replace($text, '(Foreground|Fill)="White"', ('$1="' + $Palette.TextOnButton + '"'))
    return $text
}

function Get-RuntimeColors {
    # Los colores que el programa pone por codigo (texto leido, por leer...).
    param($Palette)

    return @{
        Pendiente = $Palette.Text3
        Leido     = $Palette.TextDim
        Actual    = $Palette.TextCurrent
        Fondo     = $Palette.Frase
        Palabra   = $Palette.Palabra
        Encendido = $Palette.AccentText
        Apagado   = $Palette.Text4
        Texto     = $Palette.Text2
        Elegido   = '#2E' + $Palette.Overlay
    }
}

function ConvertTo-DynamicXaml {
    # Para cambiar de tema con la ventana abierta: cada color del tema escrito
    # en el XAML pasa a ser un recurso dinamico ({DynamicResource T_...}) y se
    # agrega al diccionario de la ventana con su valor de fabrica. Despues
    # Set-ThemeResources cambia el valor de esos recursos y la ventana se
    # repinta sola. Los colores que no son del tema se dejan como estan.
    param([string]$Xaml)

    $map = Get-ThemeColorMap (Get-ThemePalette -Mode 'dark' -Accent 'green')
    $keys = @{}

    $text = [regex]::Replace($Xaml, '(?<=")#[0-9A-Fa-f]{6,8}(?=")', [Text.RegularExpressions.MatchEvaluator]{
        param($match)
        $hex = $match.Value.ToUpperInvariant()
        if ($map.ContainsKey($hex)) {
            $keys[$hex] = $true
            return '{DynamicResource T_' + $hex.TrimStart('#') + '}'
        }
        return $match.Value
    })

    $text = [regex]::Replace($text, '(Foreground|Fill)="White"', [Text.RegularExpressions.MatchEvaluator]{
        param($match)
        return $match.Groups[1].Value + '="{DynamicResource T_White}"'
    })

    $brushes = New-Object System.Collections.Generic.List[string]
    foreach ($hex in $keys.Keys) {
        $brushes.Add(('    <SolidColorBrush x:Key="T_{0}" Color="{1}"/>' -f $hex.TrimStart('#'), $hex))
    }
    $brushes.Add('    <SolidColorBrush x:Key="T_White" Color="#FFFFFF"/>')

    return $text.Replace('<Window.Resources>', ('<Window.Resources>' + [Environment]::NewLine + ($brushes -join [Environment]::NewLine)))
}

function Set-ThemeResources {
    # Cambia el valor de los recursos T_... de una ventana por los del tema.
    param($Resources, $Palette)

    $map = Get-ThemeColorMap $Palette
    $convert = New-Object Windows.Media.BrushConverter
    foreach ($hex in $map.Keys) {
        $key = 'T_' + $hex.TrimStart('#')
        if ($Resources.Contains($key)) { $Resources[$key] = $convert.ConvertFromString($map[$hex]) }
    }
    if ($Resources.Contains('T_White')) {
        $white = $Palette.TextOnButton
        if ($white -eq 'White') { $white = '#FFFFFF' }
        $Resources['T_White'] = $convert.ConvertFromString($white)
    }
}

# --------------------------------------------------------------------------
# Lectores de pantalla. LiveSetting solo marca un texto: Narrador no lo dice si
# ademas no se le avisa de que cambio, y WPF no lo hace por su cuenta.
# --------------------------------------------------------------------------

function Send-LiveRegion {
    # Avisa de que cambio un texto que esta a la vista. Sin un lector de
    # pantalla escuchando no hace nada.
    param($Element)
    if (-not $Element.IsVisible -or -not $Element.Text) { return }
    if (-not [Windows.Automation.Peers.AutomationPeer]::ListenerExists('LiveRegionChanged')) { return }
    $par = [Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($Element)
    if ($null -ne $par) { $par.RaiseAutomationEvent('LiveRegionChanged') }
}

function Enable-LiveRegion {
    # Esos textos se anuncian al cambiar y al aparecer, sin mover el foco.
    param([object[]]$Element)
    $texto = [ComponentModel.DependencyPropertyDescriptor]::FromProperty([Windows.Controls.TextBlock]::TextProperty, [Windows.Controls.TextBlock])
    foreach ($e in $Element) {
        [Windows.Automation.AutomationProperties]::SetLiveSetting($e, 'Polite')
        $texto.AddValueChanged($e, { param($origen) Send-LiveRegion $origen })
        $e.Add_IsVisibleChanged({ param($origen) Send-LiveRegion $origen })
    }
}
