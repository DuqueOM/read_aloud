# Detener mientras todavia se generan frases: despues no debe sonar, generarse ni
# reanudarse nada. Suena (bajo). App: copia de tools\copia_aislada.ps1.
# Cada vuelta para en otro momento; la ultima para estando en pausa. Al final
# lee otra frase, para ver que la voz sigue viva.
param([Parameter(Mandatory)][string]$App, [double[]]$At = @(0.4, 1.5, 3), [double]$Watch = 6, [double]$Volume = 0.04, [switch]$Card)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\..\tools\prueba_acotada.ps1')
Assert-BoundedTest
. (Join-Path $App 'copia_aislada.ps1')
$falta = Get-IsolationGap -App $App
if ($falta.Count) { throw "La copia no esta aislada: $($falta -join ', ')" }
. "$App\lib\ReadAloud.Core.ps1"
$p = Get-ReadAloudPaths; $run = $p.RuntimeDir; $log = "$run\daemon.log"
Remove-Item "$run\eventos_*", $log, "$run\ajustes.json", "$run\qwen.listo" -ErrorAction SilentlyContinue
Get-ChildItem $p.TmpDir -File -Recurse -ErrorAction SilentlyContinue | Remove-Item
@{ Speed = 1.0; Volume = $Volume; TextPanel = $true } | ConvertTo-Json | Set-Content -LiteralPath $p.StateFile -Encoding UTF8
function Send($b) { if ((Send-ReadAloudCommand -PipeName $p.PipeName -Command $b -TimeoutMs 8000) -ne 'ok') { throw "sin respuesta a $($b.cmd)" } }
function Read-Shared([string]$f) { if (!(Test-Path $f)) { return }; $s = New-Object IO.StreamReader([IO.File]::Open($f, 'Open', 'Read', 'ReadWrite')); try { $s.ReadToEnd() -split "`r?`n" | Where-Object { $_ } } finally { $s.Dispose() } }
function Events { foreach ($f in Get-ChildItem $run -Filter 'eventos_*') { Read-Shared $f.FullName | ForEach-Object { $_ | ConvertFrom-Json } } }
function Wait([scriptblock]$q, [double]$s) { $r = [Diagnostics.Stopwatch]::StartNew(); while ($r.Elapsed.TotalSeconds -lt $s) { Assert-BoundedTest; if (& $q) { return $true }; Start-Sleep -Milliseconds 40 }; return $false }
function Cpu { $all = @(Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, KernelModeTime, UserModeTime); $ids = @($d.Id); do { $n = $ids.Count; $ids = @($all | Where-Object { $ids -contains $_.ProcessId -or $ids -contains $_.ParentProcessId } | ForEach-Object { $_.ProcessId } | Select-Object -Unique) } while ($ids.Count -ne $n); (($all | Where-Object { $ids -contains $_.ProcessId } | ForEach-Object { $_.KernelModeTime + $_.UserModeTime }) | Measure-Object -Sum).Sum / 1e7 }
$d = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$App\read_aloud_daemon.ps1`"" -PassThru -WindowStyle Hidden
$mal = 0
try {
    if (!(Wait { Test-Path "\\.\pipe\$($p.PipeName)" } 30)) { throw 'no abrio su tuberia' }
    if ($Card) { if (!(Wait { Test-Path "$run\qwen.listo" } 75)) { throw 'la voz de la tarjeta no cargo' } } else { Start-Sleep 5 }
    $v = 0
    foreach ($a in @($At) + 'pausa') {
        # Texto distinto en cada vuelta: nada sale de la cache.
        $v++; $texto = (1..12 | ForEach-Object { "Vuelta $v, parte $($_): el barco dejo el puerto antes del amanecer y siguio la costa hasta el faro. Nadie en cubierta hablaba todavia." }) -join ' '
        $e = @(Events).Count; Send @{ cmd = 'speak'; text = $texto }
        if ($a -eq 'pausa') { [void](Wait { @(Events | Select-Object -Skip $e | Where-Object tipo -eq 'espera').Count } 20); Start-Sleep -Milliseconds 700; Send @{ cmd = 'toggle' }; Start-Sleep -Milliseconds 400 }
        else { Start-Sleep -Milliseconds ([int]($a * 1000)) }
        $r = [Diagnostics.Stopwatch]::StartNew(); Send @{ cmd = 'stop' }; $orden = $r.ElapsedMilliseconds; $paro = Get-Date
        # Un segundo para que termine lo que ya iba saliendo; despues, nada. Se
        # mira la hora del evento: al registro puede llegar mas tarde.
        Start-Sleep 1; $l1 = @(Read-Shared $log).Count; $c1 = Cpu
        Start-Sleep -Milliseconds ([int]($Watch * 1000)); $c2 = Cpu
        $tarde = @(Events | Select-Object -Skip $e | Where-Object { $_.tipo -in 'grupo', 'espera', 'inicio', 'lectura' -and [datetime]$_.t -gt $paro.AddSeconds(1) })
        $wav = @(Get-ChildItem $p.TmpDir -Filter 'ra_*.wav').Count
        if ($tarde.Count -or $wav) { $mal++ }
        $x = @(Events | Select-Object -Skip $e)
        "parar a $a`: orden $orden ms; grupos antes $(@($x | Where-Object tipo -eq 'grupo').Count); tras 1 s: grupos o lecturas $($tarde.Count), WAV sueltos $wav, CPU $([Math]::Round(($c2 - $c1) / $Watch * 100)) % de un nucleo"
        $s1 = @(Read-Shared $log | Select-Object -Skip $l1); if ($s1.Count) { $s1 | ForEach-Object { '   ' + $_ } }
    }
    $e = @(Events).Count; Send @{ cmd = 'speak'; text = 'Despues de parar, esta frase se lee entera.' }
    $ok = Wait { @(Events | Select-Object -Skip $e | Where-Object tipo -eq 'fin').Count } 30
    $f = @(Events | Where-Object tipo -eq 'fin')[-1]; "lectura siguiente: $($f.motivo), con $((@(Events | Where-Object tipo -eq 'grupo')[-1]).motor), primer avance $($f.primer_avance_ms) ms"
    if (!$ok -or $f.motivo -ne 'terminada') { $mal++ }
} finally { try { Send @{ cmd = 'quit' } } catch { "quit: $_" }; if (!$d.WaitForExit(15000)) { & taskkill.exe /PID $d.Id /T /F | Out-Null; 'cierre forzado' } }
"vueltas con algo despues de parar: $mal"
