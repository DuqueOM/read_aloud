# Teclado, foco, nombres, avisos, guardado y recortes de texto del reproductor y
# de Ajustes, en un escritorio de Windows aparte: no se ve, no recibe el raton ni
# el teclado de nadie y no le quita el foco a ninguna ventana. Carga las ventanas
# de verdad sin lector: ni tuberia, ni atajos, ni voz, ni audio.
#
# Es una simulacion: las teclas entran por WPF, no por el teclado, y la escala
# de Windows se imita (Dpi). No dice que oiria una persona con Narrador.
#   powershell -File teclado-aislado.ps1 [-Idioma en] [-Escala 1.5]
param([string]$Idioma = 'es', [double]$Escala = 1.0, [string]$Root = (Resolve-Path "$PSScriptRoot/../../..").Path, [string]$Dentro = '')
$ErrorActionPreference = 'Stop'
if (-not $Dentro) {
    Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public static class Aparte {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct SI { public int cb; public string r, desktop, title; public int x, y, xs, ys, xc, yc, fill, flags; public short show, r2; public IntPtr r3, i, o, e; }
  [StructLayout(LayoutKind.Sequential)] struct PI { public IntPtr p, t; public int pid, tid; }
  [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr CreateDesktopW(string n, IntPtr d, IntPtr m, int f, uint a, IntPtr s);
  [DllImport("user32.dll")] static extern bool CloseDesktop(IntPtr h);
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool CreateProcessW(string a, System.Text.StringBuilder c, IntPtr p, IntPtr t, bool h, uint f, IntPtr e, string d, ref SI s, out PI i);
  [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr h, uint ms);
  [DllImport("kernel32.dll")] static extern bool GetExitCodeProcess(IntPtr h, out int c);
  [DllImport("kernel32.dll")] static extern bool TerminateProcess(IntPtr h, uint c);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
  public static int Correr(string desktop, string cmd, uint ms) {
    IntPtr d = CreateDesktopW(desktop, IntPtr.Zero, IntPtr.Zero, 0, 0x10000000, IntPtr.Zero);
    if (d == IntPtr.Zero) throw new System.ComponentModel.Win32Exception();
    try {
      SI s = new SI(); s.cb = Marshal.SizeOf(typeof(SI)); s.desktop = "WinSta0\\" + desktop; PI i;
      if (!CreateProcessW(null, new System.Text.StringBuilder(cmd), IntPtr.Zero, IntPtr.Zero, false, 0x08000000, IntPtr.Zero, null, ref s, out i)) throw new System.ComponentModel.Win32Exception();
      int c = -1; if (WaitForSingleObject(i.p, ms) != 0) TerminateProcess(i.p, 9); WaitForSingleObject(i.p, 5000); GetExitCodeProcess(i.p, out c);
      CloseHandle(i.p); CloseHandle(i.t); return c;
    } finally { CloseDesktop(d); }
  }
}
'@
    $dir = Join-Path ([IO.Path]::GetTempPath()) ('ra-teclado-' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($dir)
    try {
        $orden = '"{0}" -NoProfile -ExecutionPolicy Bypass -STA -File "{1}" -Idioma {2} -Escala {3} -Root "{4}" -Dentro "{5}"' -f (Get-Process -Id $PID).Path, $PSCommandPath, $Idioma, $Escala.ToString([Globalization.CultureInfo]::InvariantCulture), $Root, $dir
        $codigo = [Aparte]::Correr('ra_prueba_' + $PID, $orden, 110000)
        if (Test-Path "$dir\salida.txt") { [IO.File]::ReadAllText("$dir\salida.txt").TrimEnd() }
        if ($codigo -ne 0) { "NO TERMINO BIEN: codigo $codigo" }
    } finally { [IO.Directory]::Delete($dir, $true) }
    exit $codigo
}

# ---- dentro del escritorio aparte ----
$lineas = New-Object Collections.Generic.List[string]
$script:checks = 0; $script:fallos = 0
function Paso([string]$Que, [bool]$Ok, [string]$Detalle = '') { $script:checks++; if (!$Ok) { $script:fallos++; $lineas.Add("MAL   $Que  $Detalle") } }
trap { $lineas.Add("ERROR $($_ | Out-String) $($_.ScriptStackTrace)"); [IO.File]::WriteAllLines("$Dentro\salida.txt", $lineas); [Environment]::Exit(2) }
[AppContext]::SetSwitch('Switch.UseLegacyAccessibilityFeatures', $false); [AppContext]::SetSwitch('Switch.UseLegacyAccessibilityFeatures.2', $false); [AppContext]::SetSwitch('Switch.UseLegacyAccessibilityFeatures.3', $false)
. "$Root\tests\VentanaAjustes.ps1" -Datos "$Dentro\datos" -Idioma $Idioma -Raiz $Root
$window.Close()

# El reproductor: su XAML, y del residente solo lo que toca a la ventana.
$errores = $null
$arbol = [Management.Automation.Language.Parser]::ParseFile("$Root\read_aloud_daemon.ps1", [ref]$null, [ref]$errores)
$codigo = $arbol.Extent.Text
$settings.Language = $Idioma; $settings.Theme = 'dark'
$a = $codigo.IndexOf('$xaml = @'''); $b = $codigo.IndexOf('# Opacidad: translucida en reposo')
. ([scriptblock]::Create($codigo.Substring($a, $b - $a)))
foreach ($n in 'Get-BarControlsWidth', 'Update-BarLayout', 'Update-MoreMenu', 'Update-VoiceNotice') {
    $f = $arbol.Find({ param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $n }, $true)
    if ($f) { . ([scriptblock]::Create($f.Extent.Text)) }
}
function Restore-PlayerCorner {}
function Save-PlayerState { $script:guardado++ }
function Write-ActionEvent {}
function Update-SettleForSpeed {}
function Find-Settle { param($Slot) return $null }
$script:panelAncho = 0.0; $script:barLayout = $null
$players = @([pscustomobject]@{ SpeedRatio = 1.0; Volume = 1.0 }, [pscustomobject]@{ SpeedRatio = 1.0; Volume = 1.0 })
$colores = @{ Encendido = [Windows.Media.Brushes]::LightGreen; Elegido = [Windows.Media.Brushes]::DimGray; Texto = [Windows.Media.Brushes]::White; Ninguno = [Windows.Media.Brushes]::Transparent }
# Los menus de velocidad, volumen y "...", con su codigo de verdad.
function Get-Trozo([string]$Desde, [string]$Hasta) {
    $i = $codigo.IndexOf($Desde); if ($i -lt 0) { throw "falta: $Desde" }
    $j = $codigo.IndexOf($Hasta, $i); if ($j -lt 0) { throw "falta: $Hasta" }
    return [scriptblock]::Create($codigo.Substring($i, $j - $i))
}
$speedSteps = @(0.5, 0.75, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0); $volumeSteps = @(0..20 | ForEach-Object { $_ / 20.0 })
$script:speed = 1.0; $script:volume = 1.0
. (Get-Trozo "function Set-PlaybackSpeedValue {" "# --------------------------------------------------------------------------`r`n# Estado de la lectura en curso.")
. (Get-Trozo '$ui.BtnSpeed.Add_Click({' '$ui.BtnText.Add_Click({')
. (Get-Trozo '# Los textos con tilde van aqui' '$ui.BtnClose.Add_Click({')
$ui.BtnSettings.Add_Click({ $script:tuerca++ })

function Espera([int]$Ms = 30) {
    $f = New-Object Windows.Threading.DispatcherFrame
    $t = New-Object Windows.Threading.DispatcherTimer; $t.Interval = [TimeSpan]::FromMilliseconds($Ms)
    $t.Add_Tick({ $t.Stop(); $f.Continue = $false }.GetNewClosure()); $t.Start(); [Windows.Threading.Dispatcher]::PushFrame($f)
}

# Windows apunta aqui cada tecla del teclado; las de esta prueba no pasan por el.
# Un Ctrl pulsado de verdad al arrancar se quedaria puesto en este hilo toda la
# prueba: la tecla se suelta en el otro escritorio.
Add-Type -Name Teclas -Namespace Aparte -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetKeyboardState(byte[] teclas);'
$sueltas = New-Object byte[] 256
$reciente = [Windows.Input.InputManager].GetProperty('MostRecentInputDevice', [Reflection.BindingFlags]'Instance, Public, NonPublic')
function Tecla([string]$K) {
    [void][Aparte.Teclas]::SetKeyboardState($sueltas)
    $reciente.SetValue([Windows.Input.InputManager]::Current, [Windows.Input.Keyboard]::PrimaryDevice, $null)
    # Como si llegara del teclado a la ventana que tiene el foco.
    # WPF saca de cada una la definitiva, si nadie la atendio.
    foreach ($ev in [Windows.Input.Keyboard]::PreviewKeyDownEvent, [Windows.Input.Keyboard]::PreviewKeyUpEvent) {
        # Soltarla va a donde este el foco entonces: pulsarla pudo moverlo.
        $f = [Windows.Input.Keyboard]::FocusedElement
        $En = $(if ($f) { [Windows.PresentationSource]::FromVisual($f) })
        if ($null -eq $En) { continue }
        $e = New-Object Windows.Input.KeyEventArgs([Windows.Input.Keyboard]::PrimaryDevice, $En, [Environment]::TickCount, [Windows.Input.Key]$K)
        $e.RoutedEvent = $ev; [void][Windows.Input.InputManager]::Current.ProcessInput($e)
    }
    Espera 15
}
# La marca del foco cuenta si al menos 40 puntos cambian de brillo con claridad.
Add-Type -TypeDefinition 'public static class Marca { public static bool Destaca(byte[] a, byte[] b) { int n = 0; for (int i = 0; i + 3 < a.Length && i + 3 < b.Length; i += 4) { int d = (a[i] + a[i + 1] * 6 + a[i + 2] * 3 - b[i] - b[i + 1] * 6 - b[i + 2] * 3) / 10; if (d > 60 || d < -60) n++; } return n >= 40; } }'
function Get-Visuales($V) { if ($V -is [Windows.UIElement] -and -not $V.IsVisible) { return }; $V; for ($i = 0; $i -lt [Windows.Media.VisualTreeHelper]::GetChildrenCount($V); $i++) { Get-Visuales ([Windows.Media.VisualTreeHelper]::GetChild($V, $i)) } }
function Get-NombreUia($E) { $par = [Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($E); if ($par) { $par.GetName() } }
function Get-Etiqueta($E) { if ($null -eq $E) { return '(nada)' }; '{0} {1} [{2}] {3}' -f $E.GetType().Name, $E.Name, (Get-NombreUia $E), $E.Tag }
function Get-Foto($Raiz) {
    $r = New-Object Windows.Media.Imaging.RenderTargetBitmap([int]$Raiz.ActualWidth, [int]$Raiz.ActualHeight, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
    $r.Render([Windows.Media.VisualTreeHelper]::GetChild($Raiz, 0)); return $r
}
function Get-Recorte($Foto, $E, $Raiz) {
    $o = $E.TranslatePoint((New-Object Windows.Point(0, 0)), $Raiz)
    $x = [int][Math]::Max(0, $o.X - 4); $y = [int][Math]::Max(0, $o.Y - 4)
    $w = [int][Math]::Min($Foto.PixelWidth - $x, $E.ActualWidth + 8); $h = [int][Math]::Min($Foto.PixelHeight - $y, $E.ActualHeight + 8)
    if ($w -le 0 -or $h -le 0) { return , ([byte[]]@()) }
    $b = New-Object 'byte[]' ($w * $h * 4); $Foto.CopyPixels((New-Object Windows.Int32Rect($x, $y, $w, $h)), $b, $w * 4, 0); return , $b
}
function Test-Vista($E, $Raiz) {
    # Entero dentro de lo que se ve: ni fuera de la ventana ni bajo el borde de la lista.
    $r = $E.TransformToAncestor($Raiz).TransformBounds((New-Object Windows.Rect(0, 0, $E.ActualWidth, $E.ActualHeight)))
    $p = [Windows.Media.VisualTreeHelper]::GetParent($E)
    while ($p -and $p -ne $Raiz) {
        if ($p -is [Windows.Controls.ScrollContentPresenter]) {
            $q = $p.TransformToAncestor($Raiz).TransformBounds((New-Object Windows.Rect(0, 0, $p.ActualWidth, $p.ActualHeight)))
            if ($r.Top -lt $q.Top - 1 -or $r.Bottom -gt $q.Bottom + 1) { return $false }
        }
        $p = [Windows.Media.VisualTreeHelper]::GetParent($p)
    }
    return $true
}
function Invoke-Recorrido($Raiz, [string]$Donde) {
    # Tab hasta volver al principio: a que se llega, en que orden, con que nombre.
    $esperados = @(Get-Visuales $Raiz | Where-Object { $_ -is [Windows.Controls.Control] -and $_.Focusable -and $_.IsEnabled -and $_.IsTabStop -and $_ -isnot [Windows.Window] -and $_ -isnot [Windows.Controls.Primitives.Thumb] })
    [void]$Raiz.Activate(); [Windows.Input.Keyboard]::ClearFocus(); $reciente.SetValue([Windows.Input.InputManager]::Current, [Windows.Input.Keyboard]::PrimaryDevice, $null); [void]$Raiz.MoveFocus((New-Object Windows.Input.TraversalRequest('First'))); Espera 20
    $vistos = New-Object Collections.Generic.List[object]; $mudos = @(); $tapados = @(); $sinMarca = @()
    while ($vistos.Count -lt 150) {
        $e = [Windows.Input.Keyboard]::FocusedElement
        if ($null -eq $e -or $vistos.Contains($e)) { break }
        $vistos.Add($e)
        if ([string]::IsNullOrWhiteSpace((Get-NombreUia $e))) { $mudos += Get-Etiqueta $e }
        if (-not (Test-Vista $e $Raiz)) { $tapados += Get-Etiqueta $e }
        $con = Get-Recorte (Get-Foto $Raiz) $e $Raiz
        Tecla 'Tab'
        $sin = Get-Recorte (Get-Foto $Raiz) $e $Raiz
        if ([Windows.Input.Keyboard]::FocusedElement -ne $e -and -not [Marca]::Destaca([byte[]]$con, [byte[]]$sin)) { $sinMarca += Get-Etiqueta $e }
    }
    # De una lista, Tab visita un elemento; a los demas se llega con flechas.
    $enLista = @($vistos | Where-Object { $_ -is [Windows.Controls.ListBoxItem] }).Count -gt 0
    $faltan = @($esperados | Where-Object { -not $vistos.Contains($_) -and -not ($enLista -and $_ -is [Windows.Controls.ListBoxItem]) } | ForEach-Object { Get-Etiqueta $_ })
    Paso "${Donde}: Tab llega a todo ($($vistos.Count) de $($esperados.Count))" ($vistos.Count -gt 0 -and $faltan.Count -eq 0) ($faltan -join ' | ')
    Paso "${Donde}: el recorrido vuelve al principio" ($vistos.Count -gt 0 -and [Windows.Input.Keyboard]::FocusedElement -eq $vistos[0]) (Get-Etiqueta ([Windows.Input.Keyboard]::FocusedElement))
    Paso "${Donde}: todo lo que recibe el foco tiene nombre" ($mudos.Count -eq 0) ($mudos -join ' | ')
    Paso "${Donde}: el control con el foco queda a la vista" ($tapados.Count -eq 0) ($tapados -join ' | ')
    Paso "${Donde}: se ve cual tiene el foco" ($sinMarca.Count -eq 0) ($sinMarca -join ' | ')
    return , $vistos
}
function Test-Recortes($Raiz, [string]$Donde) {
    $malos = @()
    foreach ($t in @(Get-Visuales $Raiz | Where-Object { $_ -is [Windows.Controls.TextBlock] -and $_.Text })) {
        $v = $t; $corta = $null -ne [Windows.Controls.Primitives.LayoutInformation]::GetLayoutClip($t)
        for ($k = 0; $k -lt 2 -and -not $corta; $k++) { $v = [Windows.Media.VisualTreeHelper]::GetParent($v); if ($v -is [Windows.Controls.ContentPresenter]) { $corta = $null -ne [Windows.Controls.Primitives.LayoutInformation]::GetLayoutClip($v) } }
        if (-not $corta -and $t.TextTrimming -ne 'None') {
            $c = New-Object Windows.Controls.TextBlock -Property @{ Text = $t.Text; FontFamily = $t.FontFamily; FontSize = $t.FontSize; FontWeight = $t.FontWeight }
            $c.Measure((New-Object Windows.Size([double]::PositiveInfinity, [double]::PositiveInfinity))); $corta = $c.DesiredSize.Width -gt $t.ActualWidth + 1
        }
        if ($corta) { $malos += '"{0}" ({1:N0} de ancho)' -f $t.Text, $t.ActualWidth }
    }
    Paso "${Donde}: ningun texto cortado" ($malos.Count -eq 0) ($malos -join ' | ')
}
function Set-Escala($Raiz) { [Windows.Media.VisualTreeHelper]::SetRootDpi($Raiz, (New-Object Windows.DpiScale($Escala, $Escala))) }

# ---- El reproductor ----
$window.Left = 100; $window.Top = 300
foreach ($n in 'BtnTranslate', 'BtnCopyTranslation', 'BtnSubtitles') { $ui[$n].Visibility = 'Visible' }
$window.Show(); if ($Escala -ne 1) { Set-Escala $window }; Update-BarLayout; Espera 80
Paso 'el reproductor no toma el foco al aparecer' (-not $window.IsActive)
$anchos = @(0.0, 470.0, 1.0)
foreach ($ancho in $anchos) {
    $script:panelAncho = $ancho; Update-BarLayout; Espera 40
    $que = "reproductor de $([int]$ui.Bar.Width)"
    [void](Invoke-Recorrido $window $que); Test-Recortes $window $que
}
# Los tres menus con el teclado: abrir, recorrer, elegir y cerrar.
function Abre($Boton) { [void]$window.Activate(); [void][Windows.Input.Keyboard]::Focus($Boton); Tecla 'Space'; Espera 330 }
Abre $ui.BtnSpeed
Paso 'Espacio abre las velocidades' $ui.SpeedPopup.IsOpen
Paso 'y el foco va a la que esta puesta' ([Windows.Input.Keyboard]::FocusedElement -is [Windows.Controls.Button] -and [Windows.Input.Keyboard]::FocusedElement.Tag -eq 1.0) (Get-Etiqueta ([Windows.Input.Keyboard]::FocusedElement))
Tecla 'Right'; Tecla 'Space'; Espera 250
Paso 'la flecha y Espacio eligen la siguiente, y se cierra' ($script:speed -eq 1.1 -and -not $ui.SpeedPopup.IsOpen) $script:speed
Paso 'el foco vuelve al boton' ([Windows.Input.Keyboard]::FocusedElement -eq $ui.BtnSpeed) (Get-Etiqueta ([Windows.Input.Keyboard]::FocusedElement))
Espera 330; Abre $ui.BtnVolume
Paso 'Espacio abre el volumen con el foco en el control' ($ui.VolumePopup.IsOpen -and [Windows.Input.Keyboard]::FocusedElement -eq $ui.VolumeFader) (Get-Etiqueta ([Windows.Input.Keyboard]::FocusedElement))
$script:guardado = 0
Tecla 'Down'; Tecla 'Down'
Paso 'la flecha baja el volumen de 5 en 5' ([Math]::Abs($script:volume - 0.9) -lt 0.001) $script:volume
Tecla 'Escape'; Espera 250
Paso 'Escape cierra el volumen, lo guarda y devuelve el foco' (-not $ui.VolumePopup.IsOpen -and $script:guardado -ge 1 -and [Windows.Input.Keyboard]::FocusedElement -eq $ui.BtnVolume) (Get-Etiqueta ([Windows.Input.Keyboard]::FocusedElement))
Abre $ui.BtnMore
Paso 'Espacio abre el menu "..." con el foco en su primera opcion' ($ui.MorePopup.IsOpen -and [Windows.Input.Keyboard]::FocusedElement -eq $ui.MoreCopy) (Get-Etiqueta ([Windows.Input.Keyboard]::FocusedElement))
Test-Recortes $ui.MorePopup.Child 'menu "..."'
Tecla 'Down'; Tecla 'Down'
Paso 'las flechas recorren el menu' ([Windows.Input.Keyboard]::FocusedElement -eq $ui.MoreSettings) (Get-Etiqueta ([Windows.Input.Keyboard]::FocusedElement))
Tecla 'Space'
Paso 'Espacio pulsa la opcion, una vez' ($script:tuerca -eq 1 -and -not $ui.MorePopup.IsOpen) $script:tuerca

# Un aviso se dice una vez al cambiar o aparecer, y nada mientras no cambia.
$script:dichos = New-Object Collections.Generic.List[string]
function Send-LiveRegion { param($Element) if ($Element.IsVisible -and $Element.Text) { $script:dichos.Add($Element.Text) } }
$script:voiceBackUntil = [DateTime]::MinValue; $script:voiceNoticeText = $null
$state.Chunks = @(@{ AlternateVoice = $true }); $state.Finished = $false; $state.PlayIndex = 0; $state.WaitingForNext = $false
foreach ($espera in $false, $true, $true, $true, $false, $false, $true) { $sync.VoiceRamWait = $espera; 1..5 | ForEach-Object { Update-VoiceNotice }; Espera 15 }
Paso 'el aviso de poca memoria se dice una vez cada vez que aparece' ($script:dichos.Count -eq 2) ($script:dichos -join ' | ')
Paso 'y esta a la vista' ($ui.VoiceNotice.IsVisible -and $ui.VoiceNoticeText.Text)
foreach ($texto in ('Poca memoria libre: lee la voz b{0}sica' -f [char]0xE1), 'Sin espacio en el disco: sigue en cuanto lo haya', 'Queda poco espacio en el disco: se preparan {0} min por delante') {
    $ui.VoiceNoticeText.Text = (T $texto) -f 45
    foreach ($ancho in $anchos) { $script:panelAncho = $ancho; Update-BarLayout; Espera 40; Test-Recortes $window "$($texto.Substring(0, 12))..., reproductor de $([int]$ui.Bar.Width)" }
}
# La lectura que espera a su voz: el aviso y su boton caben y se alcanzan.
$sync.VoiceRamWait = $false; $state.WaitingForNext = $true
foreach ($motivo in 'ram_justa', 'cedida_al_traductor', 'qwen_fallo', 'qwen_cargando', 'tarjeta_llena') {
    $sync.VoiceWait = @{ Generation = $state.Generation; Reason = $motivo }; Update-VoiceNotice
    foreach ($ancho in $anchos) { $script:panelAncho = $ancho; Update-BarLayout; Espera 40; Test-Recortes $window "espera por $motivo, reproductor de $([int]$ui.Bar.Width)" }
}
Paso 'el boton de seguir con la basica se ve y toma el foco' ($ui.BtnVoiceBasic.IsVisible -and [Windows.Input.Keyboard]::Focus($ui.BtnVoiceBasic) -eq $ui.BtnVoiceBasic) (Get-Etiqueta ([Windows.Input.Keyboard]::FocusedElement))
$sync.VoiceWait = $null; $state.WaitingForNext = $false; Update-VoiceNotice
Paso 'y se va al terminar la espera' (-not $ui.BtnVoiceBasic.IsVisible)
# El medidor de recortes ve uno puesto a proposito.
$era = $ui.BtnSpeed.Content; $ui.BtnSpeed.Content = 'demasiado largo'; Espera 30; $habia = $script:fallos; Test-Recortes $window 'a proposito'
if ($script:fallos -eq $habia + 1) { $script:fallos = $habia; $lineas.RemoveAt($lineas.Count - 1) } else { Paso 'el medidor ve un texto cortado' $false }
$ui.BtnSpeed.Content = $era
$window.Hide()

# ---- Ajustes ----
# Pantalla de 1366x768, la mas chica corriente, sin la barra de tareas.
$aj.Marco.Width = [Math]::Min(800, 1366 / $Escala - 40); $aj.Marco.Height = [Math]::Min(600, 728 / $Escala - 40)
Update-IdiomasVoces; Update-PerfilNota; Update-TraduccionPanel; Update-DiccionarioAjuste; Update-AtajosLista
$ajustesVentana.Show(); if ($Escala -ne 1) { Set-Escala $ajustesVentana }; [void]$ajustesVentana.Activate(); Espera 80
if ($Escala -ne 1) { Paso 'la escala imitada es la pedida' ([Windows.Media.VisualTreeHelper]::GetDpi($aj.Marco).DpiScaleX -eq $Escala) }
foreach ($pagina in @($script:paginas.Keys)) {
    Show-Pagina $pagina; Espera 30
    [void](Invoke-Recorrido $ajustesVentana "Ajustes, $pagina"); Test-Recortes $ajustesVentana "Ajustes, $pagina"
}
# Guardar con el teclado y volver a leer del disco.
Show-Pagina 'lectura'; Espera 30
$casilla = @(Get-Visuales $ajustesVentana | Where-Object { $_ -is [Windows.Controls.CheckBox] -and $_.IsEnabled })[0]
$antes = $casilla.IsChecked; [void][Windows.Input.Keyboard]::Focus($casilla); Tecla 'Space'
$clave = $gruposAjustes[[string]$casilla.Tag].Clave
Paso "Espacio cambia $clave y queda en el disco" ($casilla.IsChecked -ne $antes -and (Get-ReadAloudSettings -Paths $paths)[$clave] -eq $casilla.IsChecked)
Show-Pagina 'apariencia'; Espera 30
$lista = $script:controlesAjuste['Tema']; [void][Windows.Input.Keyboard]::Focus($lista); $era = $lista.SelectedIndex; Tecla $(if ($era -eq 0) { 'Down' } else { 'Up' })
Paso 'la flecha cambia el tema y queda en el disco' ($lista.SelectedIndex -ne $era -and (Get-ReadAloudSettings -Paths $paths).Theme -eq [string]$lista.SelectedItem.Tag)
[void][Windows.Input.Keyboard]::Focus($aj.Busqueda); $aj.Busqueda.Text = 'tema'; Espera 30; Tecla 'Escape'
Paso 'Escape borra la busqueda sin cerrar' ($aj.Busqueda.Text -eq '' -and $ajustesVentana.IsVisible)
Tecla 'Escape'
Paso 'y otra vez Escape cierra Ajustes' (-not $ajustesVentana.IsVisible)
$lineas.Add("$(if ($script:fallos) { "FALLAN $script:fallos de" } else { 'OK' }) $script:checks controles de teclado, idioma $Idioma, escala $Escala")
[IO.File]::WriteAllLines("$Dentro\salida.txt", $lineas)
[Environment]::Exit($(if ($script:fallos) { 1 } else { 0 }))
