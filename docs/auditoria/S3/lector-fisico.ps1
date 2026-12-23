# El lector completo de una copia portatil: ventana, voz y dispositivo reales.
# Suena. Con -Capture (Captura.exe) guarda en Keep\captura.wav lo que recibe
# Windows; el lector va como hijo directo, porque a un nieto no lo oye.
param([Parameter(Mandatory)][string]$App, [Parameter(Mandatory)][string]$Text, [Parameter(Mandatory)][string]$Keep,
    [ValidateSet('seguido', 'pausa', 'salto', 'velocidad', 'traduce', 'traduce-pausa', 'traduce-vuelve', 'rapido')][string]$Case = 'seguido',
    [double]$Speed = 1.0, [double]$Volume = 0.15, [double]$Hold = 62, [int]$Limit = 150, [int]$Times = 1, [int]$Warm = 6, [double]$At = 0, [double]$Gap = 4, [switch]$Wpf, [string]$Capture, [string]$Then)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\..\tools\prueba_acotada.ps1')
Assert-BoundedTest
$run = Join-Path $App 'read_aloud_piper\runtime'; $tmp = Join-Path $App 'read_aloud_piper\tmp'
. (Join-Path $App 'lib\ReadAloud.Core.ps1')
$pipe = [regex]::Match([IO.File]::ReadAllText((Join-Path $App 'lib\ReadAloud.Core.ps1')), "'(read_aloud_pipe_[^']+)'").Groups[1].Value
if (!$pipe) { throw 'La copia no tiene una tuberia propia' }
New-Item -ItemType Directory -Force $Keep | Out-Null
Get-ChildItem $run -Filter 'eventos_*' | Remove-Item
Get-ChildItem "$tmp\cache" -File -Recurse -ErrorAction SilentlyContinue | Remove-Item
$c = [Globalization.CultureInfo]::InvariantCulture
$own = @{ ContinuousAudio = !$Wpf; PanelOnShow = 'recordar' }
$own | ConvertTo-Json | Set-Content -Encoding UTF8 (Join-Path $run 'ajustes.json')
$paths = Get-ReadAloudPaths
@{ Speed = $Speed; Volume = $Volume; TextPanel = $true } | ConvertTo-Json | Set-Content -LiteralPath $paths.StateFile -Encoding UTF8
function Send($Body) { if ((Send-ReadAloudCommand -PipeName $pipe -Command $Body -TimeoutMs 3000) -ne 'ok') { throw "Sin respuesta a $($Body.cmd)" } }
function Read-Events { foreach ($f in Get-ChildItem $run -Filter 'eventos_*') {
    $s = New-Object IO.StreamReader([IO.File]::Open($f.FullName, 'Open', 'Read', 'ReadWrite'))
    try { while ($null -ne ($l = $s.ReadLine())) { if ($l) { $l | ConvertFrom-Json } } } finally { $s.Dispose() } } }
function Save-Wavs { Get-ChildItem $tmp -Filter 'ra_*.wav' | ForEach-Object {
    $to = Join-Path $Keep $_.Name; if (!(Test-Path $to) -or (Get-Item $to).Length -ne $_.Length) { Copy-Item $_.FullName $to -ErrorAction SilentlyContinue } } }
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$line = "-NoProfile -ExecutionPolicy Bypass -STA -File `"$App\read_aloud_daemon.ps1`""
$info = New-Object Diagnostics.ProcessStartInfo($ps, $line)
if ($Capture) { $info.FileName = $Capture; $info.Arguments = "`"$ps`" $line"; $info.EnvironmentVariables['CAPTURA_WAV'] = (Join-Path $Keep 'captura.wav'); $info.EnvironmentVariables['CAPTURA_WAV2'] = (Join-Path $Keep 'captura2.wav') }
$info.UseShellExecute = $false; $info.CreateNoWindow = $true
$d = [Diagnostics.Process]::Start($info)
$clock = [Diagnostics.Stopwatch]::StartNew(); $done = $false; $step = 0; $mark = 0.0; $sent = 1
try {
    while (!(Test-Path "\\.\pipe\$pipe") -and $clock.Elapsed.TotalSeconds -lt 40) { Start-Sleep -Milliseconds 200 }
    Start-Sleep $Warm # carga de las voces (Qwen, unos 40 s)
    $body = [IO.File]::ReadAllText($Text, [Text.Encoding]::UTF8)
    Send @{ cmd = $(if ($Case -like 'traduce*') { 'translate-read' } else { 'speak' }); text = $body }
    "orden_ms=$($clock.ElapsedMilliseconds)"; $clock.Restart()
    while ($clock.Elapsed.TotalSeconds -lt $Limit) {
        Assert-BoundedTest
        Save-Wavs; $t = $clock.Elapsed.TotalSeconds
        $at = $(if ($At) { $At } elseif ($Case -like 'traduce*') { 9 } else { 5 })
        if ($Case -like '*pausa') {
            if ($step -eq 0 -and $t -gt $at) { Send @{ cmd = 'toggle' }; $mark = $t; $step = 1 }
            elseif ($step -eq 1 -and $t -gt $mark + $Hold) { Send @{ cmd = 'toggle' }; $step = 2 }
        }
        elseif ($Case -eq 'salto') { if ($step -lt 6 -and $t -gt 4 + $step * 1.5) { Send @{ cmd = @('next', 'prev', 'back', 'next', 'next', 'back')[$step] }; $step++ } }
        elseif ($Case -eq 'velocidad') { if ($step -lt 4 -and $t -gt 4 + $step * 2.5) { Send @{ cmd = @('faster', 'faster', 'slower', 'slower')[$step] }; $step++ } }
        elseif ($Case -eq 'rapido') { if ($step -lt 20 -and $t -gt 4 + $step * 0.25) { Send @{ cmd = 'toggle' }; $step++ } }
        $ends = @(Read-Events | Where-Object { $_.tipo -eq 'fin' }).Count
        if ($ends -ge $Times) { $done = $true; break }
        if ($Case -eq 'traduce-vuelve' -and $ends -eq 1 -and $sent -eq 1) {
            # Devuelve la tarjeta a la voz propia y lee otro texto con ella.
            Send @{ cmd = 'translate-voice' }; Start-Sleep $Hold
            Send @{ cmd = 'speak'; text = [IO.File]::ReadAllText($Then, [Text.Encoding]::UTF8) }; $sent++
        }
        elseif ($ends -ge $sent) { Start-Sleep -Milliseconds ([int]($Gap * 1000)); Send @{ cmd = 'speak'; text = $body }; $sent++ }
        if ($d.HasExited) { throw 'El lector se cerro solo' }
        Start-Sleep -Milliseconds 100
    }
    Save-Wavs; Start-Sleep -Milliseconds 700
}
finally {
    try { Send @{ cmd = 'quit' } } catch { "quit: $_" }
    if (!$d.WaitForExit(15000)) { & taskkill.exe /PID $d.Id /T /F | Out-Null; 'cierre forzado' }
    Read-Events | Where-Object { $_.tipo -in 'inicio', 'lectura', 'espera', 'accion', 'fin', 'error', 'traduccion' } | ForEach-Object { $_ | ConvertTo-Json -Compress -Depth 5 }
}
if (!$done) { 'FALLA no termino'; exit 1 }
"OK caso=$Case wpf=$Wpf velocidad=$Speed"
