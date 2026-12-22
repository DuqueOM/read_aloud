# Conexiones del lector y la voz propia de Qwen en Windows, por proceso, desde
# que arrancan hasta que se cierran. Solo mira: no cambia la red ni pide permisos
# de administrador. Un sondeo cada 50 ms puede no ver un intento mas breve y no
# ve que nombres pide cada proceso (los resuelve un servicio comun de Windows).
param([Parameter(Mandatory)][string]$App)
$ErrorActionPreference = 'Stop'
. (Join-Path $App 'lib\ReadAloud.Core.ps1')
Add-Type @'
using System; using System.Collections.Generic; using System.Net; using System.Runtime.InteropServices;
public static class Red {
  [DllImport("iphlpapi.dll")] static extern uint GetExtendedTcpTable(IntPtr t, ref int n, bool o, int af, int c, uint r);
  [DllImport("iphlpapi.dll")] static extern uint GetExtendedUdpTable(IntPtr t, ref int n, bool o, int af, int c, uint r);
  static int I(IntPtr p, int o) { return Marshal.ReadInt32(p, o); }
  static int Port(IntPtr p, int o) { return (Marshal.ReadByte(p, o) << 8) | Marshal.ReadByte(p, o + 1); }
  static string Ip(IntPtr p, int o, int n) { var b = new byte[n]; for (int i = 0; i < n; i++) b[i] = Marshal.ReadByte(p, o + i); return new IPAddress(b).ToString(); }
  // Filas "pid|protocolo|remoto": TCP con destino (sin los que solo escuchan) y UDP abiertos.
  public static List<string> Mira() { var r = new List<string>();
    foreach (int af in new[] { 2, 23 }) {
      int n = 0; GetExtendedTcpTable(IntPtr.Zero, ref n, false, af, 5, 0); n += 8192; IntPtr t = Marshal.AllocHGlobal(n);
      try { if (GetExtendedTcpTable(t, ref n, false, af, 5, 0) == 0) { int c = I(t, 0), w = af == 2 ? 24 : 56; for (int i = 0; i < c; i++) { IntPtr f = t + 4 + i * w;
        int st = af == 2 ? I(f, 0) : I(f, 48); if (st == 2) continue; int pid = af == 2 ? I(f, 20) : I(f, 52);
        r.Add(pid + "|tcp|" + (af == 2 ? Ip(f, 12, 4) + ":" + Port(f, 16) : Ip(f, 24, 16) + ":" + Port(f, 44))); } } } finally { Marshal.FreeHGlobal(t); }
      n = 0; GetExtendedUdpTable(IntPtr.Zero, ref n, false, af, 1, 0); n += 8192; t = Marshal.AllocHGlobal(n);
      try { if (GetExtendedUdpTable(t, ref n, false, af, 1, 0) == 0) { int c = I(t, 0), w = af == 2 ? 12 : 28; for (int i = 0; i < c; i++) { IntPtr f = t + 4 + i * w;
        r.Add((af == 2 ? I(f, 8) : I(f, 24)) + "|udp|abierto"); } } } finally { Marshal.FreeHGlobal(t); } }
    return r; } }
'@
$run = "$App\read_aloud_piper\runtime"
$pipe = [regex]::Match([IO.File]::ReadAllText("$App\lib\ReadAloud.Core.ps1"), "'(read_aloud_pipe_[^']+)'").Groups[1].Value
if (!$pipe) { throw 'La copia no tiene una tuberia propia' }
$visto = @{}; $de = @{}; $script:sondeos = 0; $script:prox = [DateTime]::MinValue
function Look { if ([DateTime]::UtcNow -ge $script:prox) { $script:prox = [DateTime]::UtcNow.AddMilliseconds(1500)
        foreach ($p in Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, Name) { if ($p.ProcessId -eq $PID -or $p.ProcessId -eq $d.Id -or $de.ContainsKey([int]$p.ParentProcessId)) { $de[[int]$p.ProcessId] = $p.Name } } }
    foreach ($f in [Red]::Mira()) { $c = $f -split '\|', 2; $id = [int]$c[0]; $visto["$id|$($c[1])"] = 1 + $visto["$id|$($c[1])"] }; $script:sondeos++ }
function Watch([scriptblock]$Hasta, [double]$S) { $r = [Diagnostics.Stopwatch]::StartNew(); while ($r.Elapsed.TotalSeconds -lt $S) { Look; if (& $Hasta) { return }; Start-Sleep -Milliseconds 30 } }
# Control: la sonda tiene que ver una conexion local de este mismo proceso.
$d = @{ Id = -1 }; $l = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0); $l.Start(); $k = New-Object Net.Sockets.TcpClient; $k.Connect('127.0.0.1', $l.LocalEndpoint.Port); Look; $k.Close(); $l.Stop()
"control visto: $([bool]@($visto.Keys | Where-Object { $_ -like "$PID|tcp|127.0.0.1*" }).Count)"
Remove-Item "$run\qwen.listo" -ErrorAction SilentlyContinue
$d = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$App\read_aloud_daemon.ps1`"" -PassThru -WindowStyle Hidden
try {
    Watch { Test-Path "$run\qwen.listo" } 90; "voz cargada: $(Test-Path "$run\qwen.listo")"
    [void](Send-ReadAloudCommand -PipeName $pipe -TimeoutMs 5000 -Command @{ cmd = 'speak'; text = 'Esta frase la lee la voz propia. La segunda tambien, con otras palabras. Y aqui termina.' })
    Watch { $false } 14
}
finally { [void](Send-ReadAloudCommand -PipeName $pipe -Command @{ cmd = 'quit' } -TimeoutMs 5000); Watch { $d.HasExited } 15; if (!$d.HasExited) { & taskkill.exe /PID $d.Id /T /F | Out-Null } }
"sondeos: $script:sondeos; procesos del lector: " + (($de.GetEnumerator() | Where-Object { $_.Key -ne $PID } | Group-Object Value | ForEach-Object { "$($_.Name) x$($_.Count)" }) -join ', ')
$fuera = @($visto.Keys | Where-Object { $de.ContainsKey([int]($_ -split '\|')[0]) -and ($_ -split '\|')[0] -ne "$PID" })
$ext = @($fuera | Where-Object { $_ -notmatch 'tcp\|(127\.|::1|0\.0\.0\.0|:::)' })
"conexiones locales: $($fuera.Count - $ext.Count); hacia fuera o UDP: $($ext.Count)"
$ext | ForEach-Object { $c = $_ -split '\|'; "   $($de[[int]$c[0]]) $($c[1]) $($c[2])" }
