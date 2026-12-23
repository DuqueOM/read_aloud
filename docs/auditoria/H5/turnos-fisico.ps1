# Turnos reales de la tarjeta: voz propia, Hy-MT2 7B y un paso pesado simulado
# (un proceso dormido que deja la marca; no entrena). Suena bajo. -App es una
# copia aislada con las dos cosas activas y -Busy, su propia marca de ocupada.
param([Parameter(Mandatory)][string]$App, [Parameter(Mandatory)][string]$Busy, [string]$Cases = 'normal,cancela,dos,recarga,cae,marca')
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\..\tools\prueba_acotada.ps1')
Assert-BoundedTest
. (Join-Path $App 'lib\ReadAloud.Core.ps1')
$run = "$App\read_aloud_piper\runtime"; $log = "$run\daemon.log"
$pipe = [regex]::Match([IO.File]::ReadAllText("$App\lib\ReadAloud.Core.ps1"), "'(read_aloud_pipe_[^']+)'").Groups[1].Value
if (!$pipe) { throw 'La copia no tiene una tuberia propia' }
New-Item -ItemType Directory -Force $run, "$App\read_aloud_piper\tmp" | Out-Null
@{ Speed = 1.5; Volume = 0.06; TextPanel = $true } | ConvertTo-Json | Set-Content -LiteralPath (Get-ReadAloudPaths).StateFile -Encoding UTF8
function Send($Body) { if ((Send-ReadAloudCommand -PipeName $pipe -Command $Body -TimeoutMs 8000) -ne 'ok') { throw "Sin respuesta a $($Body.cmd)" } }
function Lines { if (!(Test-Path $log)) { return @() }; $s = New-Object IO.StreamReader([IO.File]::Open($log, 'Open', 'Read', 'ReadWrite')); try { @($s.ReadToEnd() -split "`r?`n" | Where-Object { $_ }) } finally { $s.Dispose() } }
function Wait([scriptblock]$Que, [double]$S) { $r = [Diagnostics.Stopwatch]::StartNew(); while ($r.Elapsed.TotalSeconds -lt $S) { Assert-BoundedTest; if (& $Que) { return [Math]::Round($r.Elapsed.TotalSeconds, 1) }; Start-Sleep -Milliseconds 100 }; return -1 }
function Hits([int]$N, [string]$Re) { @(Lines | Select-Object -Skip $N | Where-Object { $_ -match $Re }).Count }
function Voice([double]$S = 90) { Wait { Test-Path "$run\qwen.listo" } $S }
$chico = 'The museum opens at nine. Tickets cost ten dollars. Children under six enter for free.'
$otro = 'The library closes at eight. Members can borrow five books. Late returns pay a small fee.'
$largo = (1..14 | ForEach-Object { "Paragraph $_ describes how the river changes during the year. In winter the water rises and covers the lower path. People then walk along the old stone wall." }) -join "`n`n"
$smi = Start-Process nvidia-smi -ArgumentList '--query-gpu=memory.used', '--format=csv,noheader,nounits', '-lms', '250' -RedirectStandardOutput "$run\smi.txt" -PassThru -WindowStyle Hidden
$script:desde = 0; $falso = $null
function Peak { $s = New-Object IO.StreamReader([IO.File]::Open("$run\smi.txt", 'Open', 'Read', 'ReadWrite'))
    try { $v = @($s.ReadToEnd() -split '\s+' | Where-Object { $_ } | Select-Object -Skip $script:desde | ForEach-Object { [int]$_ }) } finally { $s.Dispose() }
    $script:desde += $v.Count; ($v | Measure-Object -Maximum).Maximum }
Remove-Item "$run\qwen.listo" -ErrorAction SilentlyContinue # de una prueba anterior
$d = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$App\read_aloud_daemon.ps1`"" -PassThru -WindowStyle Hidden
try {
    [void](Wait { Test-Path "\\.\pipe\$pipe" } 40)
    "voz propia lista en $(Voice 120) s; memoria maxima $(Peak) MiB"
    $lista = $Cases -split ','
    foreach ($c in $lista) {
        "--- $c"; $n = (Lines).Count
        switch ($c) {
            'normal' {
                Send @{ cmd = 'speak'; text = 'El museo abre a las nueve. La entrada cuesta diez pesos.' }; [void](Wait { (Hits $n 'Esperas de la lectura') } 40)
                Send @{ cmd = 'translate-read'; text = $chico }; [void](Wait { (Hits $n 'Esperas de la lectura') -ge 2 } 90)
                Send @{ cmd = 'translate-read'; text = $otro }; [void](Wait { (Hits $n 'Esperas de la lectura') -ge 3 } 60)
            }
            'cancela' {
                # Textos propios de cada caso: uno repetido sale de la memoria y no abre el modelo.
                Send @{ cmd = 'translate-read'; text = 'The bakery sells fresh bread every morning. Coffee is free on Mondays.' }; Start-Sleep 3; Send @{ cmd = 'stop' }
                "la voz se devuelve a los $(Wait { Hits $n 'Vuelve la voz propia' } 40) s de parar"
            }
            'dos' {
                Send @{ cmd = 'translate-read'; text = 'The train leaves at six. Seats are numbered and the doors close early.' }; Start-Sleep 3
                Send @{ cmd = 'translate-read'; text = 'The garden has forty trees. Visitors may pick one apple each.' }
                [void](Wait { Hits $n '\(terminada\)' } 90); "cargas del modelo: $(Hits $n 'Traductor hymt2-7b listo')"
            }
            'recarga' {
                # Otra traduccion mientras la voz propia vuelve a cargar.
                Send @{ cmd = 'translate-read'; text = 'The museum shop sells maps. The oldest one was printed in 1890.' }; Start-Sleep 3; Send @{ cmd = 'stop' }
                [void](Wait { Hits $n 'Vuelve la voz propia' } 20); Start-Sleep 5
                Send @{ cmd = 'translate-read'; text = 'The ferry crosses the bay twice a day. Bring a warm jacket.' }; [void](Wait { Hits $n '\(terminada\)' } 90)
            }
            'cae' {
                Send @{ cmd = 'translate-read'; text = $largo }; [void](Wait { Hits $n 'Traductor hymt2-7b listo' } 90); Start-Sleep 1
                Get-CimInstance Win32_Process -Filter "Name='llama-server.exe'" | Where-Object { $_.ParentProcessId -eq $d.Id } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force; 'traductor cerrado a la fuerza' }
                [void](Wait { Hits $n 'Traduccion \d+ lista' } 60); Start-Sleep 7
                "vuelve a mitad de la lectura: $([bool](Hits $n 'Vuelve la voz'))"
                Send @{ cmd = 'stop' }; "la voz se devuelve a los $(Wait { Hits $n 'Vuelve la voz propia' } 30) s de terminar la lectura"
            }
            'marca' {
                Send @{ cmd = 'translate-read'; text = $largo }; [void](Wait { Hits $n 'Traductor hymt2-7b listo' } 90); Start-Sleep 1
                $falso = Start-Process powershell.exe -ArgumentList '-NoProfile', '-Command', 'Start-Sleep 120' -PassThru -WindowStyle Hidden
                [IO.File]::WriteAllText($Busy, [string]$falso.Id)
                "suelta la tarjeta a los $(Wait { Hits $n 'cede la tarjeta' } 30) s de la marca"
                [void](Wait { Hits $n 'Traduccion \d+ lista' } 60); [void](Peak); Start-Sleep 6; "con la marca puesta, memoria $(Peak) MiB"
                Send @{ cmd = 'stop' }; Stop-Process -Id $falso.Id -Force; Remove-Item -LiteralPath $Busy
                "al soltar la marca, el traductor vuelve a los $(Wait { (Hits $n 'Traductor hymt2-7b listo') -ge 2 } 60) s"
            }
        }
        "memoria maxima $(Peak) MiB"
        Lines | Select-Object -Skip $n | Where-Object { $_ -match 'Traduc|oz propia|Espera de audio|cede|error|fallo' } | ForEach-Object { '   ' + $_.Substring(11) }
        if ($c -ne $lista[-1]) { Send @{ cmd = 'translate-voice' }; "voz propia lista otra vez en $(Voice 90) s" }
    }
}
finally {
    if ($falso) { Stop-Process -Id $falso.Id -Force -ErrorAction SilentlyContinue }
    Remove-Item -LiteralPath $Busy -ErrorAction SilentlyContinue
    try { Send @{ cmd = 'quit' } } catch { "quit: $_" }
    if (!$d.WaitForExit(20000)) { & taskkill.exe /PID $d.Id /T /F | Out-Null; 'FALLA cierre forzado' }
    Stop-Process -Id $smi.Id -Force -ErrorAction SilentlyContinue
    Start-Sleep 2
    $q = @(Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like "*$App*" -and $_.Name -match 'python|llama|piper|powershell' -and $_.CommandLine -notlike '*turnos-fisico*' })
    "procesos que quedan: $($q.Count)"; 'memoria al final: ' + (& nvidia-smi --query-gpu=memory.used --format=csv,noheader)
}
