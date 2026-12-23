# Uso seguido de un mismo lector: lecturas nuevas y repetidas, saltos, pausas,
# velocidad, reemplazos, Ajustes, perfiles y una traduccion por vuelta. Tras cada
# vuelta, en reposo y con la basura recogida, mide lo que podria crecer. Volumen 0.
# App: copia de tools\copia_aislada.ps1 con las ordenes lab-perfil y lab-gc.
param([Parameter(Mandatory)][string]$App, [int]$Rounds = 20, [string]$Csv = '')
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\..\tools\prueba_acotada.ps1')
Assert-BoundedTest
$App = (Resolve-Path -LiteralPath $App).Path
. (Join-Path $App 'copia_aislada.ps1')
$falta = Get-IsolationGap -App $App
if ($falta.Count) { throw "La copia no esta aislada: $($falta -join ', ')" }
. "$App\lib\ReadAloud.Core.ps1"
$p = Get-ReadAloudPaths; $run = $p.RuntimeDir; $log = "$run\daemon.log"
Remove-Item "$run\eventos_*", $log, "$run\gc.txt" -ErrorAction SilentlyContinue
Get-ChildItem $p.TmpDir -File -Recurse -ErrorAction SilentlyContinue | Remove-Item
@{ PlayerAutoClose = $false } | ConvertTo-Json | Set-Content -LiteralPath "$run\ajustes.json" -Encoding UTF8
@{ Speed = 1.0; Volume = 0.0; TextPanel = $true } | ConvertTo-Json | Set-Content -LiteralPath $p.StateFile -Encoding UTF8
function Send($b) { if ((Send-ReadAloudCommand -PipeName $p.PipeName -Command $b -TimeoutMs 8000) -ne 'ok') { throw "sin respuesta a $($b.cmd)" } }
function Wait([scriptblock]$q, [double]$s) { $r = [Diagnostics.Stopwatch]::StartNew(); while ($r.Elapsed.TotalSeconds -lt $s) { Assert-BoundedTest; if (& $q) { return $true }; Start-Sleep -Milliseconds 60 }; return $false }
function Pause-Lab([int]$ms) { Start-Sleep -Milliseconds $ms }
function Text([int]$v, [int]$n) { (0..($n - 1) | ForEach-Object { "En la vuelta $v y la jornada $($_ + 1), la maestra anoto las cuentas del taller y despues conto a los demas lo que habia encontrado." + $(if ($_ % 5 -eq 4) { "`n`n" } else { ' ' }) }) -join '' }
function Sample([int]$v) {
    Remove-Item "$run\gc.txt" -ErrorAction SilentlyContinue; Send @{ cmd = 'lab-gc' }; [void](Wait { Test-Path "$run\gc.txt" } 5); Pause-Lab 150
    $d.Refresh(); $hijos = @(Get-CimInstance Win32_Process -Property ProcessId, Name, PrivatePageCount -Filter "ParentProcessId=$($d.Id)")
    [pscustomobject]@{ vuelta = $v; s = [int]$reloj.Elapsed.TotalSeconds; privada_mb = [Math]::Round($d.PrivateMemorySize64 / 1MB, 1); dotnet_mb = [Math]::Round([double][IO.File]::ReadAllText("$run\gc.txt") / 1MB, 1)
        handles = $d.HandleCount; hilos = $d.Threads.Count; hijos = $hijos.Count; hijos_mb = [int](($hijos | Measure-Object PrivatePageCount -Sum).Sum / 1MB)
        wav = @(Get-ChildItem $p.TmpDir -Filter 'ra_*.wav').Count; otros = @(Get-ChildItem $p.TmpDir -File | Where-Object { $_.Name -notlike 'ra_*' }).Count; guardado_mb = [Math]::Round((Get-ChildItem "$($p.TmpDir)\cache" -Filter '*.wav' -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum / 1MB, 1) }
}
$filas = New-Object System.Collections.Generic.List[object]
$d = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$App\read_aloud_daemon.ps1`"" -PassThru -WindowStyle Hidden
try {
    if (!(Wait { Test-Path "\\.\pipe\$($p.PipeName)" } 30)) { throw 'no abrio su tuberia' }
    Pause-Lab 3000; $reloj = [Diagnostics.Stopwatch]::StartNew(); $filas.Add((Sample 0))
    for ($v = 1; $v -le $Rounds; $v++) {
        Send @{ cmd = 'speak'; text = (Text $v 40) }; Pause-Lab 1200
        1..3 | ForEach-Object { Send @{ cmd = 'forward' }; Pause-Lab 120 }; Send @{ cmd = 'next' }; Pause-Lab 200; Send @{ cmd = 'prev' }; Pause-Lab 200
        Send @{ cmd = 'toggle' }; Send @{ cmd = 'forward' }; Send @{ cmd = 'back' }; Pause-Lab 300; Send @{ cmd = 'toggle' }
        Send @{ cmd = 'faster' }; Pause-Lab 300; Send @{ cmd = 'slower' }
        # Reemplazo sin detener, y la misma lectura otra vez (audio guardado).
        Send @{ cmd = 'speak'; text = "Reemplazo $v. $(Text $v 12)" }; Pause-Lab 700; Send @{ cmd = 'speak'; text = (Text $v 12) }; Pause-Lab 700
        Send @{ cmd = 'settings' }; Pause-Lab 200; Send @{ cmd = 'lab-perfil'; id = $(if ($v % 2) { 'limited' } else { 'auto' }) }; Pause-Lab 150; Send @{ cmd = 'settings' }
        Send @{ cmd = 'translate-read'; text = "The teacher wrote the accounts of workshop $v and then told the others what she had found. It was late." }; Pause-Lab 1800
        Send @{ cmd = 'panel' }; Send @{ cmd = 'panel' }; Send @{ cmd = 'stop' }; Pause-Lab 900
        $filas.Add((Sample $v))
    }
} catch { "FALLO: $_ $($_.InvocationInfo.ScriptLineNumber)" }
finally {
    try { Send @{ cmd = 'quit' } } catch { "quit: $_" }
    if (!$d.WaitForExit(15000)) { & taskkill.exe /PID $d.Id /T /F | Out-Null; 'cierre forzado' }
    $filas | Where-Object { $_.vuelta -le 2 -or $_.vuelta % [Math]::Max(1, [int]($Rounds / 10)) -eq 0 } | Format-Table -AutoSize | Out-String -Width 200
    # Crecimiento por vuelta en la segunda mitad (minimos cuadrados).
    $m = @($filas | Where-Object { $_.vuelta -gt $Rounds / 2 })
    if ($m.Count -gt 2) { foreach ($c in 'privada_mb', 'dotnet_mb', 'handles', 'hilos') { $mx = ($m.vuelta | Measure-Object -Average).Average; $my = ($m.$c | Measure-Object -Average).Average; $a = 0.0; $b = 0.0; foreach ($f in $m) { $a += ($f.vuelta - $mx) * ($f.$c - $my); $b += [Math]::Pow($f.vuelta - $mx, 2) }; "{0}: {1:N2} por vuelta" -f $c, ($a / $b) } }
    if ($Csv) { $filas | Export-Csv -LiteralPath $Csv -NoTypeInformation -Encoding UTF8 }
    "errores en el registro: $(@(Get-Content $log -Encoding UTF8 | Where-Object { $_ -match 'rror|xcep|Fallo' }).Count)"; Get-Content $log -Encoding UTF8 | Where-Object { $_ -match 'rror|xcep|Fallo' } | Select-Object -First 6
}
