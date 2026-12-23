# Clics y teclas de verdad sobre el reproductor de una copia aislada: la tuerca,
# clics seguidos, clic fuera (en una ventana de esta prueba), la X y el recorrido
# con Tab. Mueve el raton unos segundos, asi que espera a que nadie use el equipo
# (-Idle s) y para si la ventana de delante deja de ser suya. Volumen 0.
# App: copia de tools\copia_aislada.ps1.
param([Parameter(Mandatory)][string]$App, [int]$Idle = 60, [int]$WaitMinutes = 1)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\..\tools\prueba_acotada.ps1')
Assert-BoundedTest
$App = (Resolve-Path -LiteralPath $App).Path
. (Join-Path $App 'copia_aislada.ps1')
$falta = Get-IsolationGap -App $App
if ($falta.Count) { throw "La copia no esta aislada: $($falta -join ', ')" }
. "$App\lib\ReadAloud.Core.ps1"
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public static class Mano {
  [StructLayout(LayoutKind.Sequential)] struct L { public uint c, t; }
  [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref L l);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] static extern void mouse_event(uint f, int x, int y, uint d, UIntPtr e);
  [DllImport("user32.dll")] static extern void keybd_event(byte k, byte s, uint f, UIntPtr e);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(P p);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint p);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  struct P { public int X, Y; }
  public static double Quieto() { var l = new L { c = 8 }; GetLastInputInfo(ref l); return unchecked((uint)Environment.TickCount - l.t) / 1000.0; }
  public static uint Delante() { uint p; GetWindowThreadProcessId(GetForegroundWindow(), out p); return p; }
  public static bool Clic(int x, int y, uint pid) { uint q; GetWindowThreadProcessId(WindowFromPoint(new P { X = x, Y = y }), out q); if (q != pid) return false; SetCursorPos(x, y); System.Threading.Thread.Sleep(15); mouse_event(2, 0, 0, 0, UIntPtr.Zero); mouse_event(4, 0, 0, 0, UIntPtr.Zero); return true; }
  public static void Tecla(byte k) { keybd_event(k, 0, 0, UIntPtr.Zero); keybd_event(k, 0, 2, UIntPtr.Zero); }
}
'@
[void][Mano]::SetProcessDPIAware()
$p = Get-ReadAloudPaths; $run = $p.RuntimeDir
@{ PlayerAutoClose = $false } | ConvertTo-Json | Set-Content -LiteralPath "$run\ajustes.json" -Encoding UTF8
@{ Speed = 1.0; Volume = 0.0; TextPanel = $false } | ConvertTo-Json | Set-Content -LiteralPath $p.StateFile -Encoding UTF8
function Send($b) { if ((Send-ReadAloudCommand -PipeName $p.PipeName -Command $b -TimeoutMs 8000) -ne 'ok') { throw "sin respuesta a $($b.cmd)" } }
function Wait([scriptblock]$q, [double]$s) { $r = [Diagnostics.Stopwatch]::StartNew(); while ($r.Elapsed.TotalSeconds -lt $s) { if (& $q) { return $true }; Start-Sleep -Milliseconds 80 }; return $false }
$r = [Diagnostics.Stopwatch]::StartNew()
while ([Mano]::Quieto() -lt $Idle) { if ($r.Elapsed.TotalMinutes -gt $WaitMinutes) { 'NO EJECUTADA: el equipo esta en uso'; exit 3 }; Start-Sleep 2 }
$raton = [Windows.Forms.Cursor]::Position
$ui = [Windows.Automation.AutomationElement]; $arbol = [Windows.Automation.TreeScope]
function Cond($prop, $v) { New-Object Windows.Automation.PropertyCondition($prop, $v) }
function Ventanas { @($ui::RootElement.FindAll($arbol::Children, (Cond $ui::ProcessIdProperty $d.Id)) | Where-Object { -not $_.Current.IsOffscreen }) }
function Ajustes { Ventanas | Where-Object { $_.Current.Name -match 'Ajustes|Settings' } | Select-Object -First 1 }
function Buscar($id) { foreach ($v in Ventanas) { $e = $v.FindFirst($arbol::Descendants, (Cond $ui::AutomationIdProperty $id)); if ($e) { return $e } } }
function Clic($e, [string]$que) { $b = $e.Current.BoundingRectangle; if (-not [Mano]::Clic([int]($b.X + $b.Width / 2), [int]($b.Y + $b.Height / 2), $d.Id)) { throw "$que quedo tapado" } }
function Paso([string]$que, [bool]$ok) { '{0}  {1}' -f $(if ($ok) { 'BIEN ' } else { 'MAL  ' }), $que }
$d = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$App\read_aloud_daemon.ps1`"" -PassThru -WindowStyle Hidden
$fuera = New-Object Windows.Forms.Form -Property @{ Text = 'Prueba de Read Aloud'; Width = 260; Height = 120; StartPosition = 'Manual'; Location = (New-Object Drawing.Point(40, 40)); TopMost = $true; ShowInTaskbar = $false }
try {
    if (!(Wait { Test-Path "\\.\pipe\$($p.PipeName)" } 30)) { throw 'no abrio su tuberia' }
    Start-Sleep 2; Send @{ cmd = 'speak'; text = ('La maestra anoto las cuentas del taller y despues conto a los demas lo que habia encontrado. ' * 12) }; Start-Sleep 2
    $tuerca = Buscar 'BtnSettings'; if (!$tuerca) { throw 'no encuentro la tuerca' }
    Clic $tuerca 'la tuerca'; Paso 'la tuerca abre Ajustes' (Wait { Ajustes } 3)
    Start-Sleep -Milliseconds 500; Clic $tuerca 'la tuerca'; Start-Sleep -Milliseconds 900; Paso 'la tuerca con Ajustes a la vista los cierra, y no vuelven' (!(Ajustes))
    1..9 | ForEach-Object { Clic $tuerca 'la tuerca'; Start-Sleep -Milliseconds 120 }; Start-Sleep -Milliseconds 900; Paso '9 clics seguidos (impares): abiertos' ([bool](Ajustes))
    $fuera.Show(); [Windows.Forms.Application]::DoEvents(); $b = $fuera.RectangleToScreen($fuera.ClientRectangle)
    if (-not [Mano]::Clic($b.X + 40, $b.Y + 40, $PID)) { throw 'la ventana de prueba quedo tapada' }; [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 700; [Windows.Forms.Application]::DoEvents()
    Paso 'un clic fuera cierra Ajustes' (!(Ajustes)); Paso 'y el reproductor sigue' ([bool](Buscar 'BtnSettings'))
    $fuera.Hide(); Clic (Buscar 'BtnSettings') 'la tuerca'; [void](Wait { Ajustes } 3); Start-Sleep -Milliseconds 400
    $vistos = New-Object System.Collections.Generic.List[string]; $sin = 0
    foreach ($k in 1..70) {
        if ([Mano]::Delante() -ne $d.Id) { 'recorrido cortado: otra ventana paso delante'; break }
        [Mano]::Tecla(9); Start-Sleep -Milliseconds 45
        $e = $ui::FocusedElement; if ($e.Current.ProcessId -ne $d.Id) { continue }
        $n = '{0} [{1}]' -f $e.Current.Name, $e.Current.ControlType.ProgrammaticName.Replace('ControlType.', ''); if (!$e.Current.Name) { $sin++ }
        if ($vistos.Count -gt 5 -and $n -eq $vistos[0]) { 'el recorrido vuelve al principio'; break }
        $vistos.Add($n)
    }
    "Tab: $($vistos.Count) paradas, $sin sin nombre: $(($vistos | Select-Object -First 16) -join ' > ')"
    if ([Mano]::Delante() -eq $d.Id) { [Mano]::Tecla(27); Start-Sleep -Milliseconds 600; Paso 'Escape cierra Ajustes' (!(Ajustes)) }
    $x = Buscar 'BtnClose'; Clic $x 'la X'; Paso 'la X cierra el reproductor' (Wait { !(Buscar 'BtnClose') } 3)
} catch { "FALLO: $_ $($_.InvocationInfo.ScriptLineNumber)" }
finally {
    [void][Mano]::SetCursorPos($raton.X, $raton.Y); $fuera.Dispose()
    try { Send @{ cmd = 'quit' } } catch { "quit: $_" }
    if (!$d.WaitForExit(15000)) { & taskkill.exe /PID $d.Id /T /F | Out-Null; 'cierre forzado' }
}
