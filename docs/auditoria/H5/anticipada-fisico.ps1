# Generacion anticipada con un documento sintetico largo: que se prepara durante
# una pausa, que cuesta y cuanto tardan los saltos. Suena (bajo). App: copia de
# tools\copia_aislada.ps1 con la orden lab-salto (Invoke-Seek a i, un fragmento).
# -Card: con la voz propia. -NoWarmup: sin abrir Piper de antemano (340 MB).
#   1. lee 2 s y pausa -Hold s, midiendo cada segundo
#   2. en pausa: salto a algo listo y a algo pendiente (del final); luego sigue
#   3. sonando: salto a algo listo y a algo pendiente
#   4. Detener, y que no quede trabajo ni audio
param([Parameter(Mandatory)][string]$App, [int]$Sentences = 240, [int]$Hold = 25, [double]$Volume = 0.04, [switch]$Card, [switch]$NoWarmup, [string]$Mode = 'auto', [string]$Out = '')
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\..\tools\prueba_acotada.ps1')
Assert-BoundedTest
. (Join-Path $App 'copia_aislada.ps1')
$falta = Get-IsolationGap -App $App
if ($falta.Count) { throw "La copia no esta aislada: $($falta -join ', ')" }
. "$App\lib\ReadAloud.Core.ps1"
$p = Get-ReadAloudPaths; $run = $p.RuntimeDir; $log = "$run\daemon.log"
Remove-Item "$run\eventos_*", $log, "$run\qwen.listo" -ErrorAction SilentlyContinue
Get-ChildItem $p.TmpDir -File -Recurse -ErrorAction SilentlyContinue | Remove-Item
@{ ReadAhead = $Mode } | ConvertTo-Json | Set-Content -LiteralPath "$run\ajustes.json" -Encoding UTF8
@{ Speed = 1.0; Volume = $Volume; TextPanel = $true } | ConvertTo-Json | Set-Content -LiteralPath $p.StateFile -Encoding UTF8
function Send($b) { if ((Send-ReadAloudCommand -PipeName $p.PipeName -Command $b -TimeoutMs 8000) -ne 'ok') { throw "sin respuesta a $($b.cmd)" } }
function Read-Shared([string]$f) { if (!(Test-Path $f)) { return }; $s = New-Object IO.StreamReader([IO.File]::Open($f, 'Open', 'Read', 'ReadWrite')); try { $s.ReadToEnd() -split "`r?`n" | Where-Object { $_ } } finally { $s.Dispose() } }
# Los eventos se leen una vez cada uno: con documentos largos son miles.
$script:vistos = @{}; $script:todos = New-Object System.Collections.Generic.List[object]
function Events {
    foreach ($f in Get-ChildItem $run -Filter 'eventos_*') {
        $s = [IO.File]::Open($f.FullName, 'Open', 'Read', 'ReadWrite')
        try { $s.Position = [long]$script:vistos[$f.Name]; $b = New-Object byte[] ($s.Length - $s.Position); $n = $s.Read($b, 0, $b.Length) } finally { $s.Dispose() }
        $x = [Array]::LastIndexOf($b, [byte]10, [Math]::Max(0, $n - 1)); if ($n -eq 0 -or $x -lt 0) { continue }
        $script:vistos[$f.Name] = [long]$script:vistos[$f.Name] + $x + 1
        foreach ($l in ([Text.Encoding]::UTF8.GetString($b, 0, $x) -split "`r?`n")) { if ($l) { $script:todos.Add(($l | ConvertFrom-Json)) } }
    }
    $script:todos
}
function Wait([scriptblock]$q, [double]$s) { $r = [Diagnostics.Stopwatch]::StartNew(); while ($r.Elapsed.TotalSeconds -lt $s) { Assert-BoundedTest; if (& $q) { return $true }; Start-Sleep -Milliseconds 40 }; return $false }
function Ready { $h = @{}; foreach ($e in Events) { if ($e.tipo -eq 'fragmento' -and $e.ok) { $h[[int]$e.i] = [double]$e.audio_s } }; return $h }
function Sample {
    $all = @(Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, Name, PrivatePageCount, KernelModeTime, UserModeTime); $ids = @($d.Id)
    do { $n = $ids.Count; $ids = @($all | Where-Object { $ids -contains $_.ProcessId -or $ids -contains $_.ParentProcessId } | ForEach-Object { $_.ProcessId } | Select-Object -Unique) } while ($ids.Count -ne $n)
    $t = @($all | Where-Object { $ids -contains $_.ProcessId }); $cpu = ($t | ForEach-Object { $_.KernelModeTime + $_.UserModeTime } | Measure-Object -Sum).Sum / 1e7
    $w = @(Get-ChildItem $p.TmpDir -Filter '*.wav' -Recurse -ErrorAction SilentlyContinue | Measure-Object Length -Sum); $r = Ready
    $g = @((Read-Shared "$run\smi.txt")[-1] -split ',\s*')
    [pscustomobject]@{ s = [Math]::Round($reloj.Elapsed.TotalSeconds, 1); listos = $r.Count; audio_s = [Math]::Round(($r.Values | Measure-Object -Sum).Sum, 1); cpu_s = [Math]::Round($cpu, 1)
        lector_mib = [int](($t | Where-Object { $_.ProcessId -eq $d.Id }).PrivatePageCount / 1MB); arbol_mib = [int](($t | Measure-Object PrivatePageCount -Sum).Sum / 1MB)
        libre_mib = [int]((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1KB); disco_mib = [Math]::Round($w[0].Sum / 1MB, 1); vram = [int]$g[0]; gpu_pct = [int]$g[1] }
}
function Jump([string]$Que, [int]$i) {
    # Latencia: de la orden al primer avance del audio en ese fragmento.
    $n = (Events).Count; $listo = (Ready).ContainsKey($i); $r = [Diagnostics.Stopwatch]::StartNew(); Send @{ cmd = 'lab-salto'; i = $i }
    $sono = -1; $gen = -1
    while ($r.Elapsed.TotalSeconds -lt 20) {
        if ($gen -lt 0 -and (Ready).ContainsKey($i)) { $gen = $r.ElapsedMilliseconds }
        $q = [regex]::Match((Read-Shared "$run\lab.txt") -join '', '^(\d+) (\S+) (\w+)$')
        if ($q.Success -and [int]$q.Groups[1].Value -eq $i -and [double]::Parse($q.Groups[2].Value, [Globalization.CultureInfo]::InvariantCulture) -gt 0.02) { $sono = $r.ElapsedMilliseconds; break }
        if ($Que -like '*pausa*' -and $r.ElapsedMilliseconds -gt 2500 -and $gen -ge 0) { break }
        Start-Sleep -Milliseconds 25
    }
    "salto $Que a $i`: estaba listo $listo; audio listo a los $gen ms; suena a los $sono ms"
}
# Frases distintas: nada sale de la cache.
$quien = 'el farero', 'la maestra', 'un viajero', 'la ingeniera', 'el panadero', 'una vecina', 'el cartero'; $hace = 'reviso', 'anoto', 'comparo', 'explico', 'ordeno', 'midio'; $que = 'los mapas de la costa', 'las cuentas del taller', 'el horario de los trenes', 'las semillas del huerto', 'los libros de la sala'; $cuando = 'antes de la lluvia', 'al final de la tarde', 'durante el invierno', 'cuando abrio el mercado'
$texto = (0..($Sentences - 1) | ForEach-Object { $f = "En la jornada $($_ + 1), $($quien[$_ % 7]) $($hace[$_ % 6]) $($que[$_ % 5]) $($cuando[$_ % 4]) y despues conto a los demas lo que habia encontrado."; if ($_ % 5 -eq 4) { "$f`n`n" } else { "$f " } }) -join ''
$smi = Start-Process nvidia-smi -ArgumentList '--query-gpu=memory.used,utilization.gpu', '--format=csv,noheader,nounits', '-lms', '500' -RedirectStandardOutput "$run\smi.txt" -PassThru -WindowStyle Hidden
$d = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$App\read_aloud_daemon.ps1`"", $(if ($NoWarmup) { '-NoWarmup' } else { '-Verbose:$false' }) -PassThru -WindowStyle Hidden
$filas = New-Object System.Collections.Generic.List[object]
try {
    if (!(Wait { Test-Path "\\.\pipe\$($p.PipeName)" } 30)) { throw 'no abrio su tuberia' }
    if ($Card) { if (!(Wait { Test-Path "$run\qwen.listo" } 75)) { throw 'la voz de la tarjeta no cargo' } } else { Start-Sleep 4 }
    Remove-Item "$run\lab.txt" -ErrorAction SilentlyContinue
    $reloj = [Diagnostics.Stopwatch]::StartNew(); $filas.Add((Sample)); Send @{ cmd = 'speak'; text = $texto }
    [void](Wait { @(Events | Where-Object tipo -eq 'espera').Count } 30); [void](Wait { @(Events | Where-Object tipo -eq 'lectura').Count } 30); Start-Sleep 2; Send @{ cmd = 'toggle' }; Start-Sleep -Milliseconds 300
    $total = [int]@(Events | Where-Object tipo -eq 'lectura')[-1].fragmentos
    "documento: $($texto.Length) caracteres, $total fragmentos; modalidad $Mode ($((Read-Shared $log) -match 'Generacion anticipada' | Select-Object -Last 1)); primera frase a los $(@(Events | Where-Object tipo -eq 'espera')[0].ms) ms"
    $fin = $reloj.Elapsed.TotalSeconds + $Hold; while ($reloj.Elapsed.TotalSeconds -lt $fin) { $filas.Add((Sample)); Start-Sleep -Milliseconds 700 }
    $a = $filas[1]; $b = $filas[-1]; $dt = $b.s - $a.s
    "en pausa $([Math]::Round($dt)) s: de $($a.listos) a $($b.listos) fragmentos ($($a.audio_s) a $($b.audio_s) s de audio); CPU $([Math]::Round(100 * ($b.cpu_s - $a.cpu_s) / $dt)) % de un nucleo"
    $filas | Where-Object { $filas.IndexOf($_) % 5 -eq 0 -or $_ -eq $b } | Format-Table -AutoSize | Out-String -Width 200
    $l = @((Ready).Keys | Sort-Object)
    if ($l.Count -lt $total) { $lejos = [Math]::Min($total - 1, $l[-1] + 30) } else { $lejos = -1; 'todo el documento quedo listo durante la pausa' }
    Jump 'en pausa' $l[-2]
    if ($lejos -ge 0) { Jump 'en pausa' $lejos }
    $q = Read-Shared "$run\lab.txt"; "sigue en pausa: $q"
    $r = [Diagnostics.Stopwatch]::StartNew(); Send @{ cmd = 'toggle' }; [void](Wait { (Read-Shared "$run\lab.txt") -match ' (0\.0[2-9]|0\.[1-9]|[1-9])\S* True' } 10); "al seguir suena a los $($r.ElapsedMilliseconds) ms: $(Read-Shared "$run\lab.txt")"
    Start-Sleep 1; Jump 'sonando' $l[1]; Start-Sleep 1
    $l = @((Ready).Keys | Sort-Object); $falta = @(0..($total - 1) | Where-Object { $l -notcontains $_ }); if ($falta.Count) { Jump 'sonando' $falta[[int]($falta.Count / 2)] }
    Start-Sleep 1; Send @{ cmd = 'stop' }; Start-Sleep 1; $c = Sample; Start-Sleep 4; $e = Sample; $filas.Add($c); $filas.Add($e)
    "tras Detener: $($e.listos - $c.listos) fragmentos nuevos, CPU $([Math]::Round(100 * ($e.cpu_s - $c.cpu_s) / ($e.s - $c.s))) %, tarjeta $($e.gpu_pct) %, $(@(Get-ChildItem $p.TmpDir -Filter 'ra_*.wav').Count) WAV sueltos, $($e.disco_mib) MiB en disco"
} catch { "FALLO: $_ $($_.InvocationInfo.ScriptLineNumber)" }
finally {
    try { Send @{ cmd = 'quit' } } catch { "quit: $_" }
    if (!$d.WaitForExit(15000)) { & taskkill.exe /PID $d.Id /T /F | Out-Null; 'cierre forzado' }
    Stop-Process -Id $smi.Id -Force -ErrorAction SilentlyContinue
    if ($Out) { $filas | Export-Csv -LiteralPath $Out -NoTypeInformation -Encoding UTF8 }
}
