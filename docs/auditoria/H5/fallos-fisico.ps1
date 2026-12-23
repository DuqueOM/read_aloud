# Poco disco (simulado) y voz de Piper detenida de verdad (su proceso se
# suspende), con un lector real en una copia aislada. Nunca llena el disco: la
# copia lee el espacio libre de runtime\libre.txt (ver -Prepare).
#   disco     Completa: sobra, 400 MB, 100 MB y otra vez sobra
#   relevo    suspendido: Detener, y otra lectura
#   salir     suspendido: cerrar el lector
#   solo      suspendido a mitad de una lectura, sin tocar nada (unos 125 s)
param([Parameter(Mandatory)][string]$App, [ValidateSet('disco', 'relevo', 'salir', 'solo')][string]$Case = 'disco', [switch]$Prepare)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\..\tools\prueba_acotada.ps1')
Assert-BoundedTest
$App = (Resolve-Path -LiteralPath $App).Path
. (Join-Path $App 'copia_aislada.ps1')
$falta = Get-IsolationGap -App $App
if ($falta.Count) { throw "La copia no esta aislada: $($falta -join ', ')" }
if ($Prepare) {
    $f = "$App\lib\ReadAloud.Player.ps1"
    if ([IO.File]::ReadAllText($f) -notmatch 'libre\.txt') {
        [IO.File]::AppendAllText($f, "`r`nfunction Get-FreeMiB { param([string]`$Path) try { [double][IO.File]::ReadAllText('$App\read_aloud_piper\runtime\libre.txt') } catch { -1.0 } }`r`n")
    }
}
. "$App\lib\ReadAloud.Core.ps1"
$p = Get-ReadAloudPaths; $run = $p.RuntimeDir; $log = "$run\daemon.log"
Remove-Item "$run\eventos_*", $log -ErrorAction SilentlyContinue
Get-ChildItem $p.TmpDir -File -Recurse -ErrorAction SilentlyContinue | Remove-Item
function Set-Libre([int]$MiB) { [IO.File]::WriteAllText("$run\libre.txt", "$MiB") }
@{ ReadAhead = 'full' } | ConvertTo-Json | Set-Content -LiteralPath "$run\ajustes.json" -Encoding UTF8
@{ Speed = 1.0; Volume = 0.0; TextPanel = $false } | ConvertTo-Json | Set-Content -LiteralPath $p.StateFile -Encoding UTF8
Add-Type -Namespace Lab -Name Nt -MemberDefinition '[DllImport("ntdll.dll")] public static extern int NtSuspendProcess(IntPtr h);'
function Send($b) { if ((Send-ReadAloudCommand -PipeName $p.PipeName -Command $b -TimeoutMs 8000) -ne 'ok') { throw "sin respuesta a $($b.cmd)" } }
function Events { foreach ($f in Get-ChildItem $run -Filter 'eventos_*') { $s = New-Object IO.StreamReader([IO.File]::Open($f.FullName, 'Open', 'Read', 'ReadWrite')); try { $s.ReadToEnd() -split "`r?`n" | Where-Object { $_ -match '\}$' } | ForEach-Object { $_ | ConvertFrom-Json } } finally { $s.Dispose() } } }
function Ready([int]$g = 0) { @(Events | Where-Object { $_.tipo -eq 'fragmento' -and $_.ok -and (!$g -or $_.lectura -eq $g) }).Count }
function Wait([scriptblock]$q, [double]$s) { $r = [Diagnostics.Stopwatch]::StartNew(); while ($r.Elapsed.TotalSeconds -lt $s) { if (& $q) { return $true }; Start-Sleep -Milliseconds 100 }; return $false }
function Piper { @(Get-CimInstance Win32_Process -Filter "Name='piper.exe'" | Where-Object { $_.ExecutablePath -like "$App\*" }) }
function Stop-Voice { $v = Piper; if (!$v) { throw 'no hay voz que suspender' }; foreach ($x in $v) { $h = [Diagnostics.Process]::GetProcessById($x.ProcessId); [void][Lab.Nt]::NtSuspendProcess($h.Handle); "piper $($x.ProcessId) suspendido" } }
function Disk { $w = Get-ChildItem $p.TmpDir -Filter '*.wav' -Recurse; $c = @($w | Where-Object { $_.DirectoryName -like '*cache' }); "$(($w.Count - $c.Count)) audios y $($c.Count) guardados, $([Math]::Round(($w | Measure-Object Length -Sum).Sum / 1MB, 1)) MB" }
$texto = (0..259 | ForEach-Object { "En la jornada $($_ + 1), la maestra anoto las cuentas del taller y despues conto a los demas lo que habia encontrado. " }) -join ''
Set-Libre 100000
$d = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$App\read_aloud_daemon.ps1`"" -PassThru -WindowStyle Hidden
try {
    if (!(Wait { Test-Path "\\.\pipe\$($p.PipeName)" } 30)) { throw 'no abrio su tuberia' }
    Start-Sleep 3
    Send @{ cmd = 'speak'; text = $texto }
    [void](Wait { (Ready) -ge 12 } 20)
    $r = [Diagnostics.Stopwatch]::StartNew()
    if ($Case -eq 'disco') {
        "sobra: $(Ready) fragmentos, $(Disk)"
        Set-Libre 400; Start-Sleep 2; $a = Ready; Start-Sleep 8; "400 MB: de $a a $(Ready) fragmentos en 8 s, $(Disk)"
        Set-Libre 100; Start-Sleep 2; $a = Ready; Start-Sleep 5; "100 MB: de $a a $(Ready) fragmentos en 5 s"
        Send @{ cmd = 'forward' }; Send @{ cmd = 'forward' }; Send @{ cmd = 'forward' }; Send @{ cmd = 'forward' }; Start-Sleep 5
        "100 MB, tras adelantar a lo pendiente: $(Ready) fragmentos"
        $a = Ready; $r.Restart(); Set-Libre 100000; [void](Wait { (Ready) -gt $a } 15); "vuelve el sitio: sigue a los $($r.ElapsedMilliseconds) ms"
        Start-Sleep 4; "sobra: $(Ready) fragmentos, $(Disk)"
    } else {
        Stop-Voice; Start-Sleep 1
        if ($Case -eq 'relevo') {
            $r.Restart(); Send @{ cmd = 'stop' }; "Detener respondio a los $($r.ElapsedMilliseconds) ms"
            $r.Restart(); Send @{ cmd = 'speak'; text = 'Otra lectura distinta, para saber cuanto tarda en llegar la voz.' }; [void](Wait { @(Events | Where-Object { $_.tipo -eq 'fragmento' -and $_.ok })[-1].lectura -ge 2 } 40)
            "la lectura nueva tuvo voz a los $($r.ElapsedMilliseconds) ms"
        } elseif ($Case -eq 'solo') {
            $a = Ready; [void](Wait { (Ready) -gt $a } 150); "la misma lectura siguio sola a los $([Math]::Round($r.Elapsed.TotalSeconds)) s"
        } else { 'se cierra con la voz suspendida' }
    }
} catch { "FALLO: $_ $($_.InvocationInfo.ScriptLineNumber)" }
finally {
    $r = [Diagnostics.Stopwatch]::StartNew()
    try { Send @{ cmd = 'quit' } } catch { "quit: $_" }
    if (!$d.WaitForExit(20000)) { & taskkill.exe /PID $d.Id /T /F | Out-Null; 'cierre forzado' }
    "cerro en $($r.ElapsedMilliseconds) ms; procesos de voz vivos: $(@(Piper).Count)"
    Get-Content $log -Encoding UTF8 | Where-Object { $_ -match 'disco|Generacion ant|responde|Fallo|rror' } | Select-Object -Last 14
}
