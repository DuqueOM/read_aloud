# Fallo del audio continuo provocado en un momento elegido, con ventana, voz y
# salida reales. Suena (bajo). App: copia desechable con su propia tuberia; se le
# agrega un fallo que se dispara una vez. Keep: captura y frases, para
# lector-cobertura.py.
param([Parameter(Mandatory)][string]$App, [Parameter(Mandatory)][string]$Keep, [Parameter(Mandatory)][string]$Capture,
    [ValidateSet('medio', 'pausa', 'salto', 'despues')][string]$Case = 'medio', [double]$Volume = 0.05)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\..\tools\prueba_acotada.ps1')
Assert-BoundedTest
$texto = 'Avanzamos en cuatro hitos y corregimos varios fallos que aparecieron durante la semana pasada en el equipo. Despues revisamos los resultados con calma, uno por uno. La reunion termino antes de lo previsto.'
Remove-Item $Keep -Recurse -Force -ErrorAction SilentlyContinue; [void](New-Item -ItemType Directory $Keep)
$run = "$App\read_aloud_piper\runtime"; $tmp = "$App\read_aloud_piper\tmp"; $falla = "$App\falla"
$core = [IO.File]::ReadAllText("$App\lib\ReadAloud.Core.ps1")
$pipe = [regex]::Match($core, "'(read_aloud_pipe_[^']+)'").Groups[1].Value
if (!$pipe) { throw 'La copia no tiene una tuberia propia' }
$cs = [IO.File]::ReadAllText("$App\lib\ReadAloud.Audio.cs")
if ($cs -notmatch 'fallo provocado') {
    $punto = [regex]'(?<=\n)                    if \(t == null \|\| !play \|\| end\)'
    if ($punto.Matches($cs).Count -ne 1) { throw 'El motor de audio cambio: revisar donde se provoca el fallo' }
    $cs = $punto.Replace($cs, ("                    if (!roto && File.Exists(@""{0}"")) {{ roto = true; throw new UnauthorizedAccessException(""fallo provocado""); }}`r`n" -f $falla) + '$0')
    $cs = $cs.Replace('        public int Reopens {', "        static bool roto;`r`n        public int Reopens {")
    [IO.File]::WriteAllText("$App\lib\ReadAloud.Audio.cs", $cs)
}
. "$App\lib\ReadAloud.Core.ps1"
Remove-Item $falla, "$run\eventos_*", "$run\daemon.log" -ErrorAction SilentlyContinue
Get-ChildItem "$tmp\cache" -File -Recurse -ErrorAction SilentlyContinue | Remove-Item
[void](New-Item -ItemType Directory -Force $run); '{"PanelOnShow":"recordar"}' | Set-Content -Encoding UTF8 "$run\ajustes.json"
@{ Speed = 1.0; Volume = $Volume; TextPanel = $true } | ConvertTo-Json | Set-Content -LiteralPath (Get-ReadAloudPaths).StateFile -Encoding UTF8
function Send($b) { if ((Send-ReadAloudCommand -PipeName $pipe -Command $b -TimeoutMs 3000) -ne 'ok') { throw "sin respuesta a $($b.cmd)" } }
function Read-Events { foreach ($f in Get-ChildItem $run -Filter 'eventos_*') { $s = New-Object IO.StreamReader([IO.File]::Open($f.FullName, 'Open', 'Read', 'ReadWrite')); try { while ($null -ne ($l = $s.ReadLine())) { if ($l) { $l | ConvertFrom-Json } } } finally { $s.Dispose() } } }
$ps = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$i = New-Object Diagnostics.ProcessStartInfo $Capture, "`"$ps`" -NoProfile -ExecutionPolicy Bypass -STA -File `"$App\read_aloud_daemon.ps1`""
$i.EnvironmentVariables['CAPTURA_WAV'] = "$Keep\captura.wav"; $i.UseShellExecute = $false; $i.CreateNoWindow = $true
$d = [Diagnostics.Process]::Start($i)
# Segundos desde el primer sonido, y que se hace.
$plan = @(switch ($Case) { 'medio' { '1.8 falla' } 'pausa' { '1.8 toggle'; '2.8 falla'; '6 toggle' } 'salto' { '1.8 next falla' } 'despues' { '1.2 falla'; '2.6 toggle'; '4.6 toggle'; '6 next'; '7.5 back' } })
try {
    $c = [Diagnostics.Stopwatch]::StartNew(); while (!(Test-Path "\\.\pipe\$pipe") -and $c.Elapsed.TotalSeconds -lt 40) { Start-Sleep -Milliseconds 200 }
    Start-Sleep 5; Send @{ cmd = 'speak'; text = $texto }; $c.Reset(); $k = 0; $r = [Diagnostics.Stopwatch]::StartNew()
    while ($r.Elapsed.TotalSeconds -lt 45) {
        $e = @(Read-Events)
        if (@($e | Where-Object tipo -eq 'fin').Count) { break }
        if (!$c.IsRunning -and @($e | Where-Object tipo -eq 'espera').Count) { $c.Start() }
        Get-ChildItem $tmp -Filter 'ra_*.wav' | ForEach-Object { $to = "$Keep\$($_.Name)"; if (!(Test-Path $to) -or (Get-Item $to).Length -ne $_.Length) { Copy-Item $_.FullName $to -ErrorAction SilentlyContinue } }
        if ($k -lt $plan.Count) { $o = $plan[$k] -split ' '
            if ($c.Elapsed.TotalSeconds -ge [double]::Parse($o[0], [Globalization.CultureInfo]::InvariantCulture)) { foreach ($x in $o[1..9]) { if ($x -eq 'falla') { [IO.File]::WriteAllText($falla, '') } else { Send @{ cmd = $x } } }; $k++ } }
        Start-Sleep -Milliseconds 40
    }
    Start-Sleep -Milliseconds 700
} finally { try { Send @{ cmd = 'quit' } } catch { "$_" }; if (!$d.WaitForExit(15000)) { & taskkill.exe /PID $d.Id /T /F | Out-Null; 'cierre forzado' } }
foreach ($e in Read-Events) { switch ($e.tipo) { 'accion' { "$($e.accion) $($e.origen) en $($e.posicion_s) s" } 'fin' { "fin: $($e.motivo), salida $($e.salida), reaperturas $($e.reaperturas), primer avance $($e.primer_avance_ms) ms" } } }
Select-String -Path "$run\daemon.log" -Pattern 'Audio continuo:' | ForEach-Object { $_.Line }
