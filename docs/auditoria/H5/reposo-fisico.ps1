# La voz propia en modo Ahorro: se cierra sola sin uso, devuelve la memoria y
# vuelve al pedir otra lectura. Volumen 0. App: copia de tools\copia_aislada.ps1
# con la voz propia.
param([Parameter(Mandatory)][string]$App, [double]$Minutes = 0.4)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\..\tools\prueba_acotada.ps1')
Assert-BoundedTest
$App = (Resolve-Path -LiteralPath $App).Path
. (Join-Path $App 'copia_aislada.ps1')
$falta = Get-IsolationGap -App $App
if ($falta.Count) { throw "La copia no esta aislada: $($falta -join ', ')" }
. "$App\lib\ReadAloud.Core.ps1"
$p = Get-ReadAloudPaths; $run = $p.RuntimeDir
Remove-Item "$run\eventos_*", "$run\daemon.log", "$run\qwen.listo" -ErrorAction SilentlyContinue
Get-ChildItem $p.TmpDir -File -Recurse -ErrorAction SilentlyContinue | Remove-Item
@{ Performance = 'ahorro'; SaverIdleMinutes = $Minutes; PlayerAutoClose = $false } | ConvertTo-Json | Set-Content -LiteralPath "$run\ajustes.json" -Encoding UTF8
@{ Speed = 1.0; Volume = 0.0; TextPanel = $false } | ConvertTo-Json | Set-Content -LiteralPath $p.StateFile -Encoding UTF8
function Send($b) { if ((Send-ReadAloudCommand -PipeName $p.PipeName -Command $b -TimeoutMs 8000) -ne 'ok') { throw "sin respuesta a $($b.cmd)" } }
function Wait([scriptblock]$q, [double]$s) { $r = [Diagnostics.Stopwatch]::StartNew(); while ($r.Elapsed.TotalSeconds -lt $s) { Assert-BoundedTest; if (& $q) { return '{0:N1} s' -f $r.Elapsed.TotalSeconds }; Start-Sleep -Milliseconds 200 }; return "NO en $s s" }
function Voz { @(Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, Name | Where-Object { $_.ParentProcessId -eq $d.Id -and $_.Name -eq 'python.exe' }).Count }
function Mide([string]$q) { '{0,-22} voz propia abierta {1}; tarjeta {2} MiB; RAM libre {3} MB' -f $q, ((Voz) -gt 0), (& nvidia-smi '--query-gpu=memory.used' '--format=csv,noheader,nounits' | Select-Object -First 1), [int]((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1KB) }
function Motores { $o = foreach ($f in Get-ChildItem $run -Filter 'eventos_*') { $s = New-Object IO.StreamReader([IO.File]::Open($f.FullName, 'Open', 'Read', 'ReadWrite')); try { $s.ReadToEnd() -split "`r?`n" | Where-Object { $_ -match '"tipo":"fragmento"' } } finally { $s.Dispose() } }; @($o | ForEach-Object { ($_ | ConvertFrom-Json).motor }) }
$d = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$App\read_aloud_daemon.ps1`"", '-NoWarmup' -PassThru -WindowStyle Hidden
try {
    "abre: $(Wait { Test-Path "\\.\pipe\$($p.PipeName)" } 30)"; Start-Sleep 3; Mide 'recien abierto'
    foreach ($v in 1, 2) {
        $n = @(Motores).Count; $r = [Diagnostics.Stopwatch]::StartNew(); Send @{ cmd = 'speak'; text = "La maestra anoto las cuentas del taller numero $v y despues conto a los demas lo que habia encontrado." }
        "lectura $v`: primer audio $(Wait { @(Motores).Count -gt $n } 60), motor $(@(Motores)[$n])"; "  voz propia lista: $(Wait { Test-Path "$run\qwen.listo" } 60)"; Mide "  tras la lectura $v"; Send @{ cmd = 'stop' }
        if ($v -eq 1) { "se cierra sin uso: $(Wait { (Voz) -eq 0 } 75)"; Start-Sleep 1; Mide 'cerrada' }
    }
} catch { "FALLO: $_ $($_.InvocationInfo.ScriptLineNumber)" }
finally { try { Send @{ cmd = 'quit' } } catch { "quit: $_" }; if (!$d.WaitForExit(15000)) { & taskkill.exe /PID $d.Id /T /F | Out-Null; 'cierre forzado' }; Get-Content "$run\daemon.log" | Where-Object { $_ -match 'Qwen|voz propia|Fallo' } | Select-Object -Last 8 }
