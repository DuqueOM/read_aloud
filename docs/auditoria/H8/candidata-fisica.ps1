# Una candidata portatil de principio a fin, como la usa una persona: abre y
# cierra con sus propios accesos .vbs, lee, traduce, pausa, salta y cancela.
# Suena bajo. -App es una copia desechable del paquete, con su propia tuberia y
# mutex. -Usual es la instalacion habitual: solo se mira que nada cambie en ella.
param([Parameter(Mandatory)][string]$App, [string]$Usual, [double]$Volume = 0.08)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\..\tools\prueba_acotada.ps1')
Assert-BoundedTest
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
. (Join-Path $App 'lib\ReadAloud.Core.ps1')
$base = Join-Path $App 'read_aloud_piper'; $run = "$base\runtime"; $tmp = "$base\tmp"
$pipe = [regex]::Match([IO.File]::ReadAllText("$App\lib\ReadAloud.Core.ps1"), "'(read_aloud_pipe_[^']+)'").Groups[1].Value
$mutex = [regex]::Match([IO.File]::ReadAllText("$App\read_aloud_daemon.ps1"), 'Global\\(read_aloud_daemon_[a-z0-9_]+)').Groups[1].Value
if (!$pipe -or $mutex -eq 'read_aloud_daemon_v2') { throw 'La copia no tiene tuberia y mutex propios' }
"tuberia $pipe, mutex $mutex"
$mal = 0
function Check([string]$Que, [bool]$Ok, [string]$Dato = '') { if (!$Ok) { $script:mal++ }; '{0} {1} {2}' -f $(if ($Ok) { 'OK   ' } else { 'FALLA' }), $Que, $Dato }
function Wait([scriptblock]$Que, [double]$S) { $r = [Diagnostics.Stopwatch]::StartNew(); while ($r.Elapsed.TotalSeconds -lt $S) { Assert-BoundedTest; if (& $Que) { return $true }; Start-Sleep -Milliseconds 40 }; return $false }
function Send($Body) { if ((Send-ReadAloudCommand -PipeName $pipe -Command $Body -TimeoutMs 5000) -ne 'ok') { throw "Sin respuesta a $($Body.cmd)" } }
function Read-Events { foreach ($f in Get-ChildItem $run -Filter 'eventos_*' -ErrorAction SilentlyContinue) {
    $s = New-Object IO.StreamReader([IO.File]::Open($f.FullName, 'Open', 'Read', 'ReadWrite'))
    try { while ($null -ne ($l = $s.ReadLine())) { if ($l) { $l | ConvertFrom-Json } } } finally { $s.Dispose() } } }
function Count([string]$Tipo) { @(Read-Events | Where-Object { $_.tipo -eq $Tipo }).Count }
function Mine { @(Get-CimInstance Win32_Process | Where-Object { $_.ProcessId -ne $PID -and ($_.ExecutablePath -like "$App\*" -or $_.CommandLine -like "*$App\read_aloud_daemon.ps1*") }) }
function Prep { $d = Mine | Where-Object { $_.CommandLine -like '*read_aloud_daemon.ps1*' } | Select-Object -First 1; if (!$d) { return $false }
    $a = [Windows.Automation.AutomationElement]
    foreach ($w in $a::RootElement.FindAll('Children', (New-Object Windows.Automation.PropertyCondition($a::ProcessIdProperty, [int]$d.ProcessId)))) {
        $e = $w.FindFirst('Subtree', (New-Object Windows.Automation.PropertyCondition($a::AutomationIdProperty, 'PrepNotice'))); if ($e -and !$e.Current.IsOffscreen) { return $true } }
    return $false }
function Snap { if (!$Usual) { return '' }
    $s = foreach ($d in "$Usual\read_aloud_piper\runtime", "$Usual\read_aloud_piper\tmp", "$Usual\config", "$env:APPDATA\translateLocally", "$env:LOCALAPPDATA\Read Aloud", "$env:APPDATA\Read Aloud") {
        Get-ChildItem -LiteralPath $d -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { '{0}|{1}|{2}' -f $_.FullName, $_.Length, $_.LastWriteTimeUtc.Ticks } }
    return ($s -join "`n") }
function Open-App { $r = [Diagnostics.Stopwatch]::StartNew(); & "$env:SystemRoot\System32\wscript.exe" //B "$App\iniciar_read_aloud.vbs"
    $ok = Wait { Test-Path "\\.\pipe\$pipe" } 60; Check 'abre con su acceso' $ok ('{0:N1} s' -f $r.Elapsed.TotalSeconds) }
function Close-App { $r = [Diagnostics.Stopwatch]::StartNew(); Start-Process "$env:SystemRoot\System32\wscript.exe" -ArgumentList '//B', "`"$App\cerrar_read_aloud.vbs`"" -Wait
    $ok = Wait { (Mine).Count -eq 0 } 15; Check 'cierra sin dejar procesos' $ok ('{0:N1} s, quedan {1}' -f $r.Elapsed.TotalSeconds, (Mine).Count)
    Check 'la tuberia desaparece' (!(Test-Path "\\.\pipe\$pipe"))
    $presos = @(Get-ChildItem $base -Recurse -File | Where-Object { try { [IO.File]::Open($_.FullName, 'Open', 'ReadWrite', 'None').Dispose(); $false } catch { $true } })
    Check 'ningun archivo queda bloqueado' ($presos.Count -eq 0) "$($presos.Count)"
    $wav = @(Get-ChildItem $tmp -Filter 'ra_*.wav' -ErrorAction SilentlyContinue).Count; Check 'sin audio temporal' ($wav -eq 0) "$wav" }
function Ended { @(Read-Events | Where-Object { $_.tipo -eq 'fin' -and $_.motivo -eq 'terminada' }) }
function Read-It([string]$Que, $Body, [double]$S = 60) { $f = @(Ended).Count; $r = [Diagnostics.Stopwatch]::StartNew(); Send $Body
    # Una lectura detenida antes tambien deja un 'fin': solo vale la terminada.
    $fin = Wait { @(Ended).Count -gt $f } $S; $u = Ended | Select-Object -Last 1
    Check $Que $fin ('{0:N1} s, {1}' -f $r.Elapsed.TotalSeconds, ($u | ConvertTo-Json -Compress)); Check '  sin aviso de preparacion al terminar' (!(Prep)) }

$es = 'La primera frase comprueba el inicio. La segunda tiene tildes: camión, ñandú y corazón. Aquí termina.'
$en = 'The first sentence checks the start. The second one has a number, 25 percent. This is the end.'
$largo = ('Esta lectura es larga para poder pausarla y saltar. ' * 12).Trim()
$antes = Snap
try {
    '--- primer arranque'
    New-Item -ItemType Directory -Force $run, $tmp | Out-Null
    @{ Speed = 1.5; Volume = $Volume; TextPanel = $true } | ConvertTo-Json | Set-Content -LiteralPath (Get-ReadAloudPaths).StateFile -Encoding UTF8
    Open-App
    Read-It 'lee en espanol' @{ cmd = 'speak'; text = $es }
    Read-It 'lee en ingles' @{ cmd = 'speak'; text = $en }
    Read-It 'traduce y lee' @{ cmd = 'translate-read'; text = $en }
    '--- pausa, salto y cancelacion'
    Send @{ cmd = 'speak'; text = $largo }; Start-Sleep 4
    $f = Count 'fin'; Send @{ cmd = 'toggle' }; Start-Sleep 6; Check 'en pausa no termina ni avanza' ((Count 'fin') -eq $f)
    Send @{ cmd = 'toggle' }; Start-Sleep 1; foreach ($c in 'next', 'next', 'back', 'prev') { Send @{ cmd = $c }; Start-Sleep -Milliseconds 700 }
    Check 'sigue leyendo tras los saltos' ((Count 'fin') -eq $f)
    $r = [Diagnostics.Stopwatch]::StartNew(); Send @{ cmd = 'stop' }
    $ok = Wait { @(Get-ChildItem $tmp -Filter 'ra_*.wav').Count -eq 0 } 5; Check 'detener corta y borra su audio' $ok ('{0:N0} ms' -f $r.Elapsed.TotalMilliseconds)
    foreach ($i in 1..5) { Send @{ cmd = 'speak'; text = $largo }; Send @{ cmd = 'stop' } }
    Send @{ cmd = 'translate-read'; text = $en }; Send @{ cmd = 'stop' }
    Read-It 'cancelar enseguida seis veces no estorba a la siguiente' @{ cmd = 'speak'; text = $es }
    Close-App
    '--- segunda apertura'
    Open-App
    Read-It 'lee otra vez, con lo guardado' @{ cmd = 'speak'; text = $es }
    $v = Get-Content -Raw (Get-ReadAloudPaths).StateFile | ConvertFrom-Json; Check 'conserva velocidad y volumen' ($v.Speed -eq 1.5 -and $v.Volume -eq $Volume) "$($v.Speed) y $($v.Volume)"
    '--- cierre a mitad de una lectura'
    Send @{ cmd = 'speak'; text = $largo }; Start-Sleep 3
    Close-App
}
finally { foreach ($p in Mine) { "queda $($p.Name) $($p.ProcessId): se cierra"; Stop-Process -Id $p.ProcessId -Force } }
Check 'la instalacion y el perfil habituales no cambian' ((Snap) -eq $antes) $(if ($Usual) { "$(($antes -split "`n").Count) archivos" } else { 'sin comprobar' })
$log = @(Get-ChildItem $run -Filter '*.log' | Get-Content -Encoding UTF8 | Where-Object { $_ -match 'error|fallo|excep' }); "lineas de error en el registro: $($log.Count)"; $log | Select-Object -First 8
"fallos: $mal"; exit $mal
