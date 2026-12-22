# Que oiria un lector de pantalla: escucha por UI Automation los avisos de una
# copia aislada con poco disco simulado (preparada con fallos-fisico.ps1
# -Prepare). No sustituye la prueba de una persona con Narrador. Volumen 0.
param([Parameter(Mandatory)][string]$App)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\..\tools\prueba_acotada.ps1')
Assert-BoundedTest
$App = (Resolve-Path -LiteralPath $App).Path
. (Join-Path $App 'copia_aislada.ps1')
$falta = Get-IsolationGap -App $App
if ($falta.Count) { throw "La copia no esta aislada: $($falta -join ', ')" }
. "$App\lib\ReadAloud.Core.ps1"
Add-Type -ReferencedAssemblies UIAutomationClient, UIAutomationTypes, WindowsBase -TypeDefinition @'
using System; using System.Collections.Generic; using System.Windows.Automation;
public static class Oido { public static List<string> Dichos = new List<string>();
  public static void Escuchar(int pid) { Automation.AddAutomationEventHandler(AutomationElementIdentifiers.LiveRegionChangedEvent, AutomationElement.RootElement, TreeScope.Subtree,
    (o, e) => { try { var x = (AutomationElement)o; if (x.Current.ProcessId == pid) lock (Dichos) Dichos.Add(DateTime.Now.ToString("HH:mm:ss.f ") + x.Current.Name); } catch { } }); } }
'@
$p = Get-ReadAloudPaths; $run = $p.RuntimeDir
Remove-Item "$run\daemon.log" -ErrorAction SilentlyContinue; Get-ChildItem $p.TmpDir -File -Recurse -ErrorAction SilentlyContinue | Remove-Item
[IO.File]::WriteAllText("$run\libre.txt", '100000')
@{ PlayerAutoClose = $false } | ConvertTo-Json | Set-Content -LiteralPath "$run\ajustes.json" -Encoding UTF8
@{ Speed = 1.0; Volume = 0.0; TextPanel = $false } | ConvertTo-Json | Set-Content -LiteralPath $p.StateFile -Encoding UTF8
function Send($b) { if ((Send-ReadAloudCommand -PipeName $p.PipeName -Command $b -TimeoutMs 8000) -ne 'ok') { throw "sin respuesta a $($b.cmd)" } }
$d = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$App\read_aloud_daemon.ps1`"" -PassThru -WindowStyle Hidden
try {
    $r = [Diagnostics.Stopwatch]::StartNew(); while (!(Test-Path "\\.\pipe\$($p.PipeName)")) { if ($r.Elapsed.TotalSeconds -gt 30) { throw 'no abrio su tuberia' }; Start-Sleep -Milliseconds 100 }
    Start-Sleep 3; [Oido]::Escuchar($d.Id)
    Send @{ cmd = 'speak'; text = (0..59 | ForEach-Object { "En la jornada $_, la maestra anoto las cuentas del taller y despues conto a los demas lo que habia encontrado." }) -join ' ' }
    Start-Sleep 2; [IO.File]::WriteAllText("$run\libre.txt", '100'); Start-Sleep 2; 1..12 | ForEach-Object { Send @{ cmd = 'forward' } }; Start-Sleep 4
    [IO.File]::WriteAllText("$run\libre.txt", '100000'); Start-Sleep 4
    "avisos: $([Oido]::Dichos.Count)"; [Oido]::Dichos
} catch { "FALLO: $_" }
finally { try { Send @{ cmd = 'quit' } } catch { "quit: $_" }; if (!$d.WaitForExit(15000)) { & taskkill.exe /PID $d.Id /T /F | Out-Null; 'cierre forzado' } }
[Environment]::Exit(0)
