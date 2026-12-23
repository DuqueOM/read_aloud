# Cuanto tarda en empezar una lectura segun el largo del texto, y cuanto deja de
# responder la ventana. Suena (muy bajo). App: copia de tools\copia_aislada.ps1.
# Para cada largo: pide la lectura, sigue hasta que el plan esta completo (o
# -Tope s), la detiene y mira cuanto tarda en cerrarse y en borrar sus audios.
#   ventana      a la vista (ms desde la orden, visto desde fuera)
#   primer_lote  los primeros fragmentos salieron hacia la voz
#   audio        el primer audio esta listo
#   suena        primer avance del reloj del reproductor
#   plan         todo el texto partido en fragmentos
#   bloqueo      lo mas que tardo la ventana en contestar
#   detener      de la orden a la ventana cerrada y sin WAV
param([Parameter(Mandatory)][string]$App, [int[]]$Chars = @(5000), [double]$Volume = 0.03, [int]$Tope = 45, [string]$Out = '')
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\..\tools\prueba_acotada.ps1')
Assert-BoundedTest
. (Join-Path $App 'copia_aislada.ps1')
$falta = Get-IsolationGap -App $App
if ($falta.Count) { throw "La copia no esta aislada: $($falta -join ', ')" }
. "$App\lib\ReadAloud.Core.ps1"
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public static class Ventana {
  delegate bool Cada(IntPtr h, IntPtr p);
  [DllImport("user32.dll")] static extern bool EnumWindows(Cada c, IntPtr p);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out R r);
  [DllImport("user32.dll")] static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr a, IntPtr b, uint f, uint ms, out IntPtr r);
  struct R { public int L, T, D, B; }
  public static IntPtr Buscar(int pid) { IntPtr s = IntPtr.Zero; EnumWindows((h, p) => { uint q; GetWindowThreadProcessId(h, out q); R r; if (q == pid && IsWindowVisible(h) && GetWindowRect(h, out r) && r.D - r.L > 150 && r.B - r.T > 30) { s = h; return false; } return true; }, IntPtr.Zero); return s; }
  public static bool Visible(IntPtr h) { return IsWindowVisible(h); }
  public static double Contesta(IntPtr h) { var c = System.Diagnostics.Stopwatch.StartNew(); IntPtr r; SendMessageTimeout(h, 0, IntPtr.Zero, IntPtr.Zero, 0, 30000, out r); return c.Elapsed.TotalMilliseconds; }
}
'@
$p = Get-ReadAloudPaths; $run = $p.RuntimeDir
Remove-Item "$run\eventos_*", "$run\daemon.log", "$run\ajustes.json" -ErrorAction SilentlyContinue
Get-ChildItem $p.TmpDir -File -Recurse -ErrorAction SilentlyContinue | Remove-Item
@{ Speed = 1.0; Volume = $Volume; TextPanel = $true } | ConvertTo-Json | Set-Content -LiteralPath $p.StateFile -Encoding UTF8
function Send($b) { if ((Send-ReadAloudCommand -PipeName $p.PipeName -Command $b -TimeoutMs 8000) -ne 'ok') { throw "sin respuesta a $($b.cmd)" } }
$script:leido = 0L; $script:todos = New-Object System.Collections.Generic.List[object]
function Events {
    foreach ($f in Get-ChildItem $run -Filter 'eventos_*' | Select-Object -First 1) {
        $s = [IO.File]::Open($f.FullName, 'Open', 'Read', 'ReadWrite')
        try { $s.Position = $script:leido; $b = New-Object byte[] ($s.Length - $s.Position); $n = $s.Read($b, 0, $b.Length) } finally { $s.Dispose() }
        $x = $(if ($n) { [Array]::LastIndexOf($b, [byte]10, $n - 1) } else { -1 }); if ($x -lt 0) { continue }
        $script:leido += $x + 1
        foreach ($l in ([Text.Encoding]::UTF8.GetString($b, 0, $x) -split "`r?`n")) { if ($l -and $l -notmatch '"tipo":"fragmento"') { $script:todos.Add(($l | ConvertFrom-Json)) } elseif ($l) { $script:audios++ } }
    }
}
function Get-Texto([int]$Largo) {
    $quien = 'el farero', 'la maestra', 'un viajero', 'la ingeniera', 'el panadero', 'una vecina', 'el cartero'; $hace = 'reviso', 'anoto', 'comparo', 'explico', 'ordeno', 'midio'; $que = 'los mapas de la costa', 'las cuentas del taller', 'el horario de los trenes', 'las semillas del huerto', 'los libros de la sala'; $cuando = 'antes de la lluvia', 'al final de la tarde', 'durante el invierno', 'cuando abrio el mercado'
    $sb = New-Object Text.StringBuilder
    for ($i = 0; $sb.Length -lt $Largo; $i++) { [void]$sb.Append("En la jornada $($i + 1) de $Largo, $($quien[$i % 7]) $($hace[$i % 6]) $($que[$i % 5]) $($cuando[$i % 4]) y despues conto a los demas lo que habia encontrado." + $(if ($i % 5 -eq 4) { "`n`n" } else { ' ' })) }
    $sb.ToString()
}
$d = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$App\read_aloud_daemon.ps1`"" -PassThru -WindowStyle Hidden
$filas = New-Object System.Collections.Generic.List[object]
try {
    $r = [Diagnostics.Stopwatch]::StartNew()
    while (!(Test-Path "\\.\pipe\$($p.PipeName)")) { Assert-BoundedTest; if ($r.Elapsed.TotalSeconds -gt 30) { throw 'no abrio su tuberia' }; Start-Sleep -Milliseconds 100 }
    Start-Sleep 4
    Send @{ cmd = 'speak'; text = 'Prueba de arranque, para que todo quede cargado antes de medir.' }; Start-Sleep 3; Send @{ cmd = 'stop' }; Start-Sleep 1
    foreach ($largo in $Chars) {
        $texto = Get-Texto $largo; Events; $script:todos.Clear(); $script:audios = 0
        $h = [IntPtr]::Zero; $ventana = $null; $bloqueo = 0.0; $listos = $null
        $c = [Diagnostics.Stopwatch]::StartNew(); Send @{ cmd = 'speak'; text = $texto }
        while ($c.Elapsed.TotalSeconds -lt $Tope) {
            Assert-BoundedTest
            if ($h -eq [IntPtr]::Zero) { $h = [Ventana]::Buscar($d.Id); if ($h -ne [IntPtr]::Zero) { $ventana = $c.ElapsedMilliseconds } }
            else { $ms = [Ventana]::Contesta($h); if ($ms -gt $bloqueo) { $bloqueo = $ms } }
            Events
            $audio = @($script:todos | Where-Object { $_.tipo -eq 'espera' -and $_.clase -eq 'arranque' })
            if ($audio.Count -and $null -eq $listos) { $listos = $script:audios; $sono = $c.ElapsedMilliseconds }
            if ($audio.Count -and @($script:todos | Where-Object tipo -eq 'lectura').Count -and $c.ElapsedMilliseconds -gt $sono + 1500) { break }
            Start-Sleep -Milliseconds 15
        }
        $mem = [int]((Get-Process -Id $d.Id).PrivateMemorySize64 / 1MB)
        $q = [Diagnostics.Stopwatch]::StartNew(); Send @{ cmd = 'stop' }
        while ([Ventana]::Visible($h) -and $q.Elapsed.TotalSeconds -lt 20) { Start-Sleep -Milliseconds 10 }; $cerrada = $q.ElapsedMilliseconds
        while (@([IO.Directory]::GetFiles($p.TmpDir, 'ra_*.wav')).Count -and $q.Elapsed.TotalSeconds -lt 20) { Start-Sleep -Milliseconds 10 }; $limpio = $q.ElapsedMilliseconds
        Start-Sleep -Milliseconds 600; Events
        $l = @($script:todos | Where-Object tipo -eq 'lectura')[0]; $f = @($script:todos | Where-Object tipo -eq 'fin')[-1]
        $filas.Add([pscustomobject]@{ caracteres = $texto.Length; fragmentos = $l.fragmentos; ventana = $ventana; primer_lote = $l.primer_lote_ms; audio = $audio[0].ms; suena = $f.primer_avance_ms
            plan = $l.plan_ms; listos_al_sonar = $listos; bloqueo = [int]$bloqueo; detener = $cerrada; limpio = $limpio; lector_mib = $mem })
        Start-Sleep 1
    }
} catch { "FALLO: $_ $($_.InvocationInfo.ScriptLineNumber)" }
finally {
    try { Send @{ cmd = 'quit' } } catch { "quit: $_" }
    if (!$d.WaitForExit(15000)) { & taskkill.exe /PID $d.Id /T /F | Out-Null; 'cierre forzado' }
    $filas | Format-Table -AutoSize | Out-String -Width 220
    $err = @(Select-String -LiteralPath "$run\daemon.log" -Pattern 'Error no controlado|Fallo ' -ErrorAction SilentlyContinue); "errores en el registro: $($err.Count)"; $err | Select-Object -First 3 | ForEach-Object { $_.Line }
    if ($Out) { $filas | Export-Csv -LiteralPath $Out -NoTypeInformation -Encoding UTF8 }
}
