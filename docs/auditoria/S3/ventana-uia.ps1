# La ventana real de una copia portatil, manejada con UI Automation por su
# numero de proceso: no mueve el raton ni toca otras ventanas. Suena bajo.
# Con -Slow, una voz que tarda en arrancar: exige ver el aviso de preparacion.
# Los ajustes toman el foco un momento, como cuando los abre una persona.
param([Parameter(Mandatory)][string]$App, [Parameter(Mandatory)][string]$Text, [Parameter(Mandatory)][string]$Keep,
    [double]$PanelWidth = 0, [double]$Scale = 1, [int]$Warm = 6, [switch]$Slow)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing
Add-Type -ReferencedAssemblies System.Drawing @'
using System; using System.Drawing; using System.Runtime.InteropServices;
public static class Foto {
  [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr w, IntPtr dc, uint f);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr w, out R r);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr w);
  struct R { public int L, T, Ri, B; }
  public static void Guarda(IntPtr w, string p) { R r; GetWindowRect(w, out r);
    using (var b = new Bitmap(Math.Max(1, r.Ri - r.L), Math.Max(1, r.B - r.T))) using (var g = Graphics.FromImage(b)) {
      var d = g.GetHdc(); PrintWindow(w, d, 2); g.ReleaseHdc(d); b.Save(p); } }
}
'@
$run = Join-Path $App 'read_aloud_piper\runtime'
. (Join-Path $App 'lib\ReadAloud.Core.ps1')
$pipe = [regex]::Match([IO.File]::ReadAllText((Join-Path $App 'lib\ReadAloud.Core.ps1')), "'(read_aloud_pipe_[^']+)'").Groups[1].Value
if (!$pipe) { throw 'La copia no tiene una tuberia propia' }
New-Item -ItemType Directory -Force $Keep | Out-Null
Get-ChildItem $run -Filter 'eventos_*' | Remove-Item
Get-ChildItem (Join-Path $App 'read_aloud_piper\tmp\cache') -File -Recurse -ErrorAction SilentlyContinue | Remove-Item
@{ ContinuousAudio = $true; PanelOnShow = 'recordar'; PlayerScale = $Scale } | ConvertTo-Json | Set-Content -Encoding UTF8 (Join-Path $run 'ajustes.json')
$st = @{ Speed = 1.0; Volume = 0.1; TextPanel = $true }
if ($PanelWidth) { $st.PanelWidth = $PanelWidth }
$st | ConvertTo-Json | Set-Content -LiteralPath (Get-ReadAloudPaths).StateFile -Encoding UTF8
function Send($Body) { if ((Send-ReadAloudCommand -PipeName $pipe -Command $Body -TimeoutMs 5000) -ne 'ok') { throw "Sin respuesta a $($Body.cmd)" } }
$A = [Windows.Automation.AutomationElement]; $T = [Windows.Automation.TreeScope]
$mal = 0
function Check([string]$Que, [bool]$Ok, [string]$Dato = '') { if (!$Ok) { $script:mal++ }; "{0}  {1} {2}" -f $(if ($Ok) { 'OK   ' } else { 'FALLA' }), $Que, $Dato }
function Wins { $A::RootElement.FindAll($T::Children, (New-Object Windows.Automation.PropertyCondition($A::ProcessIdProperty, $d.Id))) }
function El([string]$Id) {
    # Solo lo que esta a la vista: lo oculto sale del arbol.
    foreach ($w in Wins) { $e = $w.FindFirst($T::Subtree, (New-Object Windows.Automation.PropertyCondition($A::AutomationIdProperty, $Id)))
        if ($e -and !$e.Current.IsOffscreen) { return $e } } }
function Wait([scriptblock]$Que, [double]$S = 4) { $r = [Diagnostics.Stopwatch]::StartNew(); while ($r.Elapsed.TotalSeconds -lt $S) { if (& $Que) { return $true }; Start-Sleep -Milliseconds 40 }; return $false }
function Press([string]$Id) { $e = El $Id; if (!$e) { throw "No esta a la vista: $Id" }; $e.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke() }
function Shot([string]$N) { $i = 0; foreach ($w in Wins) { if ($w.Current.BoundingRectangle.Width -gt 40) { [Foto]::Guarda([IntPtr]$w.Current.NativeWindowHandle, (Join-Path $Keep "$N-$i.png")); $i++ } } }
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$info = New-Object Diagnostics.ProcessStartInfo($ps, "-NoProfile -ExecutionPolicy Bypass -STA -File `"$App\read_aloud_daemon.ps1`"")
$info.UseShellExecute = $false; $info.CreateNoWindow = $true
$d = [Diagnostics.Process]::Start($info); $clock = [Diagnostics.Stopwatch]::StartNew()
try {
    [void](Wait { Test-Path "\\.\pipe\$pipe" } 40); Start-Sleep $Warm
    $body = [IO.File]::ReadAllText($Text, [Text.Encoding]::UTF8)
    Send @{ cmd = 'speak'; text = $body }
    Check 'la ventana aparece con la orden' (Wait { El 'BtnPlay' } 6)
    $visto = Wait { El 'PrepNotice' } 3
    if ($Slow) { Check 'el aviso de preparacion sale' $visto $(if ($visto) { '"' + (El 'PrepNotice').Current.Name + '"' }); Shot 'aviso' }
    Check 'el aviso de preparacion se va al empezar' (Wait { !(El 'PrepNotice') } 60) "(salio: $visto)"
    Start-Sleep -Milliseconds 400; Shot 'barra'
    foreach ($id in 'BtnBack', 'BtnFwd', 'BtnPlay', 'BtnSpeed', 'BtnVolume', 'BtnMore', 'BtnClose') {
        $e = El $id
        if ($e) { $b = $e.Current.BoundingRectangle; $v = $null; foreach ($w in Wins) { if ($w.Current.BoundingRectangle.Contains($b)) { $v = $w } }
            Check "$id cabe en la ventana" ($null -ne $v) ("{0:0}x{1:0}" -f $b.Width, $b.Height) }
        else { "       $id no esta a la vista" } }
    if (El 'BtnMore') {
        Press 'BtnMore'; Check 'el menu ... se abre' (Wait { El 'MoreSettings' }); Shot 'menu'
        Press 'BtnMore'; Check 'el menu ... se cierra' (Wait { !(El 'MoreSettings') })
        foreach ($n in 1..15) { Press 'BtnMore' }
        Check 'tras 15 pulsaciones seguidas queda abierto' (Wait { El 'MoreSettings' })
        Press 'MoreSettings'; Check 'Ajustes se abre desde el menu' (Wait { El 'Cerrar' })
        Check 'y el menu se cierra' (Wait { !(El 'MoreSettings') })
    } else { Press 'BtnSettings'; Check 'Ajustes se abre con la tuerca' (Wait { El 'Cerrar' }) }
    Shot 'ajustes'
    # El control de ancho de Ajustes cambia la barra en vivo, de un extremo a otro.
    # Con el equipo cargado, los controles tardan algo mas que el marco.
    $r0 = [Diagnostics.Stopwatch]::StartNew(); Check 'el control de ancho aparece' (Wait { El 'PanelAncho' } 10) ('{0} ms' -f $r0.ElapsedMilliseconds)
    $r = (El 'PanelAncho').GetCurrentPattern([Windows.Automation.RangeValuePattern]::Pattern); $lim = $r.Current
    $antes = $lim.Value; $mide = @()
    foreach ($v in $lim.Minimum, $lim.Maximum, $lim.Minimum, $antes) { $r.SetValue($v); Start-Sleep -Milliseconds 250
        $v1 = $null; foreach ($w in Wins) { if ($w.FindFirst($T::Subtree, (New-Object Windows.Automation.PropertyCondition($A::AutomationIdProperty, 'BtnPlay')))) { $v1 = $w.Current.BoundingRectangle } }
        $mide += [int]$v1.Width; $x = El 'BtnClose'; if (!$x -or !$v1.Contains($x.Current.BoundingRectangle)) { $script:mal++; "FALLA  con ancho $v la X queda fuera" } }
    Check 'el ancho cambia en vivo y vuelve' ($mide[1] -gt $mide[0] -and $mide[2] -eq $mide[0]) "($mide px)"
    Press 'Cerrar'; Check 'la X cierra Ajustes' (Wait { !(El 'Cerrar') })
    foreach ($n in 1..8) { Send @{ cmd = 'settings' }; if (!(Wait { El 'Cerrar' })) { $script:mal++; "FALLA  Ajustes no abre en la vuelta $n" }; Press 'Cerrar'; if (!(Wait { !(El 'Cerrar') })) { $script:mal++; "FALLA  Ajustes no cierra en la vuelta $n" } }
    'OK     8 vueltas de abrir y cerrar Ajustes'
    $antes = [Foto]::GetForegroundWindow()
    Send @{ cmd = 'settings' }; $abierto = Wait { El 'Cerrar' }; Start-Sleep -Milliseconds 300
    if ([Foto]::GetForegroundWindow() -ne $antes -and [Foto]::SetForegroundWindow($antes)) { Check 'al pasar a otra ventana, Ajustes se cierra' ($abierto -and (Wait { !(El 'Cerrar') })) }
    else { "       sin comprobar: Windows no dejo cambiar de ventana"; if (El 'Cerrar') { Press 'Cerrar' } }
    foreach ($n in 1..20) { if (El 'BtnPlay') { Press 'BtnPlay' } }
    Check 'tras 20 pulsaciones de reproducir la ventana responde' ($null -ne (El 'BtnPlay'))
    foreach ($n in 1..6) { Press 'BtnFwd' }; foreach ($n in 1..6) { if (El 'BtnBack') { Press 'BtnBack' } }
    Check 'el aviso no se queda tras los saltos' (Wait { !(El 'PrepNotice') } 20)
    $anchos = foreach ($n in 1..3) { Send @{ cmd = 'panel' }; Start-Sleep -Milliseconds 350; $b = (El 'BtnPlay'); if ($b) { [int]$b.Current.BoundingRectangle.Width } }
    Check 'mostrar y ocultar el texto conserva los botones' (@($anchos | Select-Object -Unique).Count -eq 1) "($anchos)"
    foreach ($n in 1..8) { Send @{ cmd = 'speak'; text = "Prueba corta numero $n." } }
    Check 'ocho lecturas seguidas no bloquean el aviso' (Wait { !(El 'PrepNotice') } 60)
    Check 'se cierra sola al terminar' (Wait { !(El 'BtnPlay') } 40)
    Send @{ cmd = 'speak'; text = $body }; [void](Wait { El 'BtnClose' } 6); Press 'BtnClose'
    Check 'la X detiene y oculta' (Wait { !(El 'BtnPlay') } 6)
    if ($Slow) { Send @{ cmd = 'speak'; text = "Otra prueba distinta. $body" }; [void](Wait { El 'PrepNotice' } 4); Press 'BtnClose'
        Check 'la X durante la preparacion oculta la ventana' (Wait { !(El 'BtnPlay') } 6) }
    Start-Sleep 2; Check 'y no vuelve sola' (!(El 'BtnPlay'))
    Check 'el proceso sigue vivo' (!$d.HasExited)
}
catch { $mal++; "FALLA  $_ (linea $($_.InvocationInfo.ScriptLineNumber))" }
finally {
    try { Send @{ cmd = 'quit' } } catch { "quit: $_" }
    if (!$d.WaitForExit(15000)) { & taskkill.exe /PID $d.Id /T /F | Out-Null; $mal++; 'FALLA  cierre forzado' }
}
"{0} fallos, {1:0} s" -f $mal, $clock.Elapsed.TotalSeconds
exit [int]($mal -gt 0)
