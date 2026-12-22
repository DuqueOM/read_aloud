# Cambiar la generacion anticipada con una lectura en marcha: no debe reiniciar
# la voz, cambiar de motor, tirar audio preparado ni mover la posicion. Volumen 0.
# App: copia de tools\copia_aislada.ps1 con la orden lab-modo, que elige el valor
# en Ajustes y escribe 'fragmento posicion sonando' en runtime\lab.txt cada 20 ms.
param([Parameter(Mandatory)][string]$App, [switch]$Card, [int]$Hold = 6)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\..\tools\prueba_acotada.ps1')
Assert-BoundedTest
$App = (Resolve-Path -LiteralPath $App).Path
. (Join-Path $App 'copia_aislada.ps1')
$falta = Get-IsolationGap -App $App
if ($falta.Count) { throw "La copia no esta aislada: $($falta -join ', ')" }
. "$App\lib\ReadAloud.Core.ps1"
$p = Get-ReadAloudPaths; $run = $p.RuntimeDir
Remove-Item "$run\eventos_*", "$run\daemon.log", "$run\qwen.listo", "$run\lab.txt" -ErrorAction SilentlyContinue
Get-ChildItem $p.TmpDir -File -Recurse -ErrorAction SilentlyContinue | Remove-Item
@{ ReadAhead = 'demand'; PlayerAutoClose = $false } | ConvertTo-Json | Set-Content -LiteralPath "$run\ajustes.json" -Encoding UTF8
@{ Speed = 1.0; Volume = 0.0; TextPanel = $true } | ConvertTo-Json | Set-Content -LiteralPath $p.StateFile -Encoding UTF8
function Send($b) { if ((Send-ReadAloudCommand -PipeName $p.PipeName -Command $b -TimeoutMs 8000) -ne 'ok') { throw "sin respuesta a $($b.cmd)" } }
function Wait([scriptblock]$q, [double]$s) { $r = [Diagnostics.Stopwatch]::StartNew(); while ($r.Elapsed.TotalSeconds -lt $s) { Assert-BoundedTest; if (& $q) { return $true }; Start-Sleep -Milliseconds 60 }; return $false }
function Eventos { foreach ($f in Get-ChildItem $run -Filter 'eventos_*') { $s = New-Object IO.StreamReader([IO.File]::Open($f.FullName, 'Open', 'Read', 'ReadWrite')); try { foreach ($l in $s.ReadToEnd() -split "`r?`n") { if ($l -match '"tipo":"fragmento"') { try { $l | ConvertFrom-Json } catch { continue } } } } finally { $s.Dispose() } } }
function Lab { try { $x = [IO.File]::ReadAllText("$run\lab.txt") -split ' '; [pscustomobject]@{ i = [int]$x[0]; s = [double]::Parse($x[1], [Globalization.CultureInfo]::InvariantCulture); suena = $x[2] -eq 'True' } } catch { $null } }
# conhost y las sondas de tarjeta van y vienen; la voz es lo que importa.
function Voces { (@(Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, Name | Where-Object { $_.ParentProcessId -eq $d.Id -and $_.Name -match 'piper|python' } | ForEach-Object { "$($_.Name):$($_.ProcessId)" } | Sort-Object) -join ' ') }
$d = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$App\read_aloud_daemon.ps1`"", $(if ($Card) { '-NoWarmup' } else { '-Verbose:$false' }) -PassThru -WindowStyle Hidden
try {
    if (!(Wait { Test-Path "\\.\pipe\$($p.PipeName)" } 30)) { throw 'no abrio su tuberia' }
    if ($Card) { if (!(Wait { Test-Path "$run\qwen.listo" } 75)) { throw 'la voz de la tarjeta no cargo' } } else { Start-Sleep 4 }
    Send @{ cmd = 'speak'; text = (1..150 | ForEach-Object { "En la jornada $_, la maestra anoto las cuentas del taller y despues conto a los demas lo que habia encontrado." }) -join ' ' }
    Send @{ cmd = 'lab-modo'; id = 'demand' }; if (!(Wait { $x = Lab; $x -and $x.suena -and $x.s -gt 0.2 } 20)) { throw 'no empezo a sonar' }
    $voces = Voces; "voces: $voces"; $wavs = @{}
    foreach ($m in 'limited', 'balanced', 'full', 'auto', 'demand', 'auto') {
        $a = Lab; $r = [Diagnostics.Stopwatch]::StartNew(); Send @{ cmd = 'lab-modo'; id = $m }; $parado = 0
        while ($r.Elapsed.TotalSeconds -lt $Hold) { Assert-BoundedTest; $x = Lab; if ($x -and !$x.suena) { $parado++ }; Start-Sleep -Milliseconds 100 }
        $b = Lab; $hay = @(Get-ChildItem $p.TmpDir -Filter 'ra_*.wav' | ForEach-Object Name); $f = @(Eventos | Where-Object ok)
        $perdidos = @($wavs.Keys | Where-Object { $hay -notcontains $_ }).Count; $hay | ForEach-Object { $wavs[$_] = 1 }
        '{0,-9} listos {1,3}  motores {2}  del {3} al {4}, {5}{6}  audios borrados {7}  voces iguales {8}' -f $m, $f.Count, (($f | ForEach-Object motor | Sort-Object -Unique) -join '+'), $a.i, $b.i, $(if ($parado) { "sin sonar $parado de 100 ms" } else { 'sin cortes' }), '', $perdidos, ((Voces) -eq $voces)
        $voces = Voces
    }
    $rep = @(Eventos | Where-Object ok | Group-Object i | Where-Object Count -gt 1).Count; "fragmentos generados mas de una vez: $rep"
    Send @{ cmd = 'stop' }; Start-Sleep 2; "WAV sueltos tras Detener: $(@(Get-ChildItem $p.TmpDir -Filter 'ra_*.wav').Count)"
} catch { "FALLO: $_ $($_.InvocationInfo.ScriptLineNumber)" }
finally { try { Send @{ cmd = 'quit' } } catch { "quit: $_" }; if (!$d.WaitForExit(15000)) { & taskkill.exe /PID $d.Id /T /F | Out-Null; 'cierre forzado' } }
