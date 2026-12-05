#
# medir_barra.ps1
# Mide y dibuja la barra de controles del reproductor sin abrirlo: carga el
# XAML de read_aloud_daemon.ps1 en este proceso (sin mostrar ninguna ventana),
# aplica la disposicion de lib\ReadAloud.PlayerBar.ps1 a cada ancho y guarda
# una imagen PNG de cada uno. Tambien dice el ancho de cada disposicion, que
# son las medidas de Get-BarLayoutFor (RA_Bar*Ancho).
#
#   powershell -STA -NoProfile -ExecutionPolicy Bypass -File tools\medir_barra.ps1
#   ... -Salida <carpeta>            Donde guardar las imagenes (por defecto, %TEMP%\barra_png)
#   ... -Traduciendo                 Con los botones de traduccion visibles (el caso mas ancho)
#
# No toca el lector ni los ajustes: solo lee el XAML.

param(
    [string]$Salida = (Join-Path $env:TEMP 'barra_png'),
    [double[]]$Anchos = @(360, 480, 700, 900),
    [switch]$Traduciendo,
    [switch]$SinImagen
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml

$raiz = Split-Path -Parent $PSScriptRoot
. (Join-Path $raiz 'lib\ReadAloud.Player.ps1')
. (Join-Path $raiz 'lib\ReadAloud.PlayerBar.ps1')

$texto = Get-Content -LiteralPath (Join-Path $raiz 'read_aloud_daemon.ps1') -Raw -Encoding UTF8
$coincide = [regex]::Match($texto, "(?s)\`$xaml = @'\r?\n(.*?)\r?\n'@")
if (-not $coincide.Success) { throw 'No encuentro el XAML en read_aloud_daemon.ps1' }
$win = [Windows.Markup.XamlReader]::Parse($coincide.Groups[1].Value)

$nombres = @{
    Lang = 'LangBadge'; Back = 'BtnBack'; Play = 'BtnPlay'; Fwd = 'BtnFwd'; Speed = 'BtnSpeed'; Volume = 'BtnVolume'
    Seek = 'SeekHost'; Time = 'TimeLabel'; Translate = 'BtnTranslate'; Copy = 'BtnCopyTranslation'
    Subtitles = 'BtnSubtitles'; Text = 'BtnText'; Settings = 'BtnSettings'; Pin = 'BtnPin'; Close = 'BtnClose'
}
$items = @{}
foreach ($k in $nombres.Keys) { $items[$k] = $win.FindName($nombres[$k]) }
$bar = $win.FindName('Bar')
$masPanel = $win.FindName('MasPanel')
$btnMore = $win.FindName('BtnMore')

if ($Traduciendo) {
    foreach ($n in @('BtnTranslate', 'BtnCopyTranslation', 'BtnSubtitles')) { $win.FindName($n).Visibility = 'Visible' }
}

function Get-Hueco {
    # Hueco, en pixeles de diseno, entre el borde derecho de la posicion (SeekHost)
    # y el izquierdo de la hora (TimeLabel), medido sobre la barra ya dibujada.
    $seek = $win.FindName('SeekHost')
    $hora = $win.FindName('TimeLabel')
    $rs = $seek.TransformToAncestor($bar).TransformBounds((New-Object Windows.Rect(0, 0, $seek.ActualWidth, $seek.ActualHeight)))
    $rt = $hora.TransformToAncestor($bar).TransformBounds((New-Object Windows.Rect(0, 0, $hora.ActualWidth, $hora.ActualHeight)))
    return [Math]::Round($rt.Left - $rs.Right, 1)
}

function Set-Disposicion {
    param([int]$Filas, [bool]$Menu)
    Set-BarLayout -Bar $bar -Items $items -Filas $Filas -Menu $Menu -MasPanel $masPanel -BtnMore $btnMore
}

function Get-AnchoDeseado {
    # El ancho que pide la barra con todo su contenido, sin limite.
    param([int]$Filas, [bool]$Menu)
    Set-Disposicion -Filas $Filas -Menu $Menu
    $bar.Measure((New-Object Windows.Size([double]::PositiveInfinity, [double]::PositiveInfinity)))
    return [Math]::Round($bar.DesiredSize.Width, 1)
}

# Las medidas de las tres disposiciones (con los botones de traduccion, si se pide).
$unaFila = Get-AnchoDeseado -Filas 1 -Menu $false
$dosFilas = Get-AnchoDeseado -Filas 2 -Menu $false
$menu = Get-AnchoDeseado -Filas 2 -Menu $true
"Medidas (px de diseno, traduccion visible: $([bool]$Traduciendo)):"
"  una fila (natural): $unaFila"
"  dos filas, botones completos: $dosFilas"
"  dos filas con menu: $menu"

New-Item -ItemType Directory -Path $Salida -Force | Out-Null
$sufijo = $(if ($Traduciendo) { '_traduciendo' } else { '' })
foreach ($ancho in $Anchos) {
    $win.SizeToContent = 'Height'
    $win.Width = $ancho
    $win.Measure((New-Object Windows.Size($ancho, 4000)))
    $win.Arrange((New-Object Windows.Rect(0, 0, $ancho, $win.DesiredSize.Height)))
    $win.UpdateLayout()
    # Dos pasadas: el ancho de la barra llega con el primer UpdateLayout tras cambiar la ventana.
    $win.UpdateLayout()
    # El disponible es el de la ventana menos el borde y el relleno de Root (22 px).
    $r = Get-BarLayoutFor -Ancho ($ancho - 22)
    Set-Disposicion -Filas $r.Filas -Menu ([bool]$r.Menu)
    $win.Measure((New-Object Windows.Size($ancho, 4000)))
    $alto = [Math]::Max(60, [Math]::Max($win.DesiredSize.Height, $bar.DesiredSize.Height + 40))
    $win.Arrange((New-Object Windows.Rect(0, 0, $ancho, $alto)))
    $win.UpdateLayout()

    $win.Content.Measure((New-Object Windows.Size($ancho, $alto)))
    $win.Content.Arrange((New-Object Windows.Rect(0, 0, $ancho, $alto)))
    $win.UpdateLayout()
    $hueco = Get-Hueco
    "HUECO;{0};{1};{2};{3}" -f [int]$ancho, [bool]$Traduciendo, $r.Filas, $hueco
    if ($SinImagen) { continue }

    $mapa = New-Object Windows.Media.Imaging.RenderTargetBitmap([int][Math]::Ceiling($ancho * 2), [int][Math]::Ceiling($alto * 2), 192, 192, [Windows.Media.PixelFormats]::Pbgra32)
    $fondo = New-Object Windows.Media.DrawingVisual
    $ctx = $fondo.RenderOpen()
    $ctx.DrawRectangle([Windows.Media.Brushes]::Gray, $null, (New-Object Windows.Rect(0, 0, $ancho, $alto)))
    $ctx.Close()
    $mapa.Render($fondo)
    $win.Content.Measure((New-Object Windows.Size($ancho, $alto)))
    $win.Content.Arrange((New-Object Windows.Rect(0, 0, $ancho, $alto)))
    $mapa.Render($win.Content)

    $codificador = New-Object Windows.Media.Imaging.PngBitmapEncoder
    [void]$codificador.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($mapa))
    $archivo = Join-Path $Salida ('barra_{0}px{1}.png' -f [int]$ancho, $sufijo)
    $flujo = [IO.File]::Create($archivo)
    $codificador.Save($flujo)
    $flujo.Close()
    "{0} px -> {1} filas, menu={2}, barra={3} px, imagen: {4}" -f $ancho, $r.Filas, $r.Menu, [Math]::Round($bar.ActualWidth, 1), $archivo
}
