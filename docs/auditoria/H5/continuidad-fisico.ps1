# Lectura seguida con una modalidad de Generacion anticipada: esperas, cuanto
# hay por delante, que voz leyo y que no quede nada tras Detener. Suena (bajo).
# App: copia de tools\copia_aislada.ps1. Dentro de tools\prueba_acotada.ps1.
param([Parameter(Mandatory)][string]$App, [string]$Mode = 'demand', [int]$Play = 45, [double]$Speed = 1.0, [double]$Volume = 0.04, [int]$Sentences = 120, [switch]$Card)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\..\tools\prueba_acotada.ps1')
Assert-BoundedTest
. (Join-Path $App 'copia_aislada.ps1')
$falta = Get-IsolationGap -App $App
if ($falta.Count) { throw "La copia no esta aislada: $($falta -join ', ')" }
. "$App\lib\ReadAloud.Core.ps1"
$p = Get-ReadAloudPaths; $run = $p.RuntimeDir
Remove-Item "$run\eventos_*", "$run\daemon.log", "$run\qwen.listo" -ErrorAction SilentlyContinue
Get-ChildItem $p.TmpDir -File -Recurse -ErrorAction SilentlyContinue | Remove-Item
@{ ReadAhead = $Mode } | ConvertTo-Json | Set-Content -LiteralPath "$run\ajustes.json" -Encoding UTF8
@{ Speed = $Speed; Volume = $Volume; TextPanel = $true } | ConvertTo-Json | Set-Content -LiteralPath $p.StateFile -Encoding UTF8
function Send($b) { if ((Send-ReadAloudCommand -PipeName $p.PipeName -Command $b -TimeoutMs 8000) -ne 'ok') { throw "sin respuesta a $($b.cmd)" } }
function Get-Eventos {
    foreach ($f in Get-ChildItem $run -Filter 'eventos_*') {
        $s = New-Object IO.StreamReader([IO.File]::Open($f.FullName, 'Open', 'Read', 'ReadWrite'))
        try { $s.ReadToEnd() -split "`r?`n" | Where-Object { $_.EndsWith('}') } | ForEach-Object { $_ | ConvertFrom-Json } } finally { $s.Dispose() }
    }
}
$quien = 'el farero', 'la maestra', 'un viajero', 'la ingeniera', 'el panadero', 'una vecina', 'el cartero'; $que = 'los mapas de la costa', 'las cuentas del taller', 'el horario de los trenes', 'las semillas del huerto', 'los libros de la sala'
$texto = (0..($Sentences - 1) | ForEach-Object { "En la jornada $($_ + 1), $($quien[$_ % 7]) reviso $($que[$_ % 5]) y despues conto a los demas lo que habia encontrado." + $(if ($_ % 5 -eq 4) { "`n`n" } else { ' ' }) }) -join ''
$d = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$App\read_aloud_daemon.ps1`"" -PassThru -WindowStyle Hidden
try {
    $r = [Diagnostics.Stopwatch]::StartNew()
    while (!(Test-Path "\\.\pipe\$($p.PipeName)")) { if ($r.Elapsed.TotalSeconds -gt 30) { throw 'no abrio su tuberia' }; Assert-BoundedTest; Start-Sleep -Milliseconds 100 }
    if ($Card) { while (!(Test-Path "$run\qwen.listo")) { if ($r.Elapsed.TotalSeconds -gt 75) { throw 'la voz de la tarjeta no cargo' }; Assert-BoundedTest; Start-Sleep -Milliseconds 100 } } else { Start-Sleep 3 }
    Send @{ cmd = 'speak'; text = $texto }
    $r.Restart(); while ($r.Elapsed.TotalSeconds -lt $Play) { Assert-BoundedTest; Start-Sleep -Milliseconds 500 }
    $todos = @(Get-Eventos); Send @{ cmd = 'stop' }; Start-Sleep 2
    $antes = @(Get-Eventos | Where-Object tipo -eq 'fragmento').Count; Start-Sleep 3
    $f = @($todos | Where-Object { $_.tipo -eq 'fragmento' -and $_.ok }); $e = @($todos | Where-Object tipo -eq 'espera')
    $audio = ($f | Measure-Object audio_s -Sum).Sum
    "modalidad $Mode a ${Speed}x, $Play s: $($f.Count) fragmentos, $([Math]::Round($audio)) s de audio, unos $([Math]::Round($audio - $Play * $Speed)) por delante"
    "voces: $(($f | Group-Object motor | ForEach-Object { "$($_.Name) $($_.Count)" }) -join ', '); esperas: $(($e | ForEach-Object { "$($_.clase) $($_.ms) ms" }) -join ', ')"
    "tras Detener: $(@(Get-Eventos | Where-Object tipo -eq 'fragmento').Count - $antes) fragmentos nuevos"
} catch { "FALLO: $_ $($_.InvocationInfo.ScriptLineNumber)" }
finally {
    try { Send @{ cmd = 'quit' } } catch { "quit: $_" }
    if (!$d.WaitForExit(15000)) { & taskkill.exe /PID $d.Id /T /F | Out-Null; 'cierre forzado' }
}
