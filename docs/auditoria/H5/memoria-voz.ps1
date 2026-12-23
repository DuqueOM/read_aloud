# Memoria del servidor de la voz propia, solo, sin lector: al cargar, en un grupo,
# en reposo y al cerrar. Lanzar con tools\prueba_acotada.ps1. No suena nada.
#   Voice   carpeta de una voz de prueba    Models  carpeta de modelos (HF_HOME)
param([Parameter(Mandatory)][string]$Python, [Parameter(Mandatory)][string]$Voice, [Parameter(Mandatory)][string]$Models, [Parameter(Mandatory)][string]$Work, [switch]$Import)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\..\tools\prueba_acotada.ps1')
Assert-BoundedTest
[void](New-Item -ItemType Directory -Force $Work); Remove-Item "$Work\*.txt", "$Work\*.wav", "$Work\listo" -ErrorAction SilentlyContinue
$raiz = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$reloj = [Diagnostics.Stopwatch]::StartNew(); $filas = New-Object System.Collections.Generic.List[object]
$i = New-Object Diagnostics.ProcessStartInfo($Python, $(if ($Import) { '-c "import torch, transformers, qwen_tts, time; print(1, flush=True); torch.zeros(1).cuda(); print(2, flush=True); time.sleep(4)"' } else { "`"$raiz\lib\servidor_qwen.py`" --voz `"$Voice`" --hf-home `"$Models`" --registro `"$Work\registro.txt`" --silencio 0.2 --inactivo 5 --lote 8 --listo `"$Work\listo`" --clave x" }))
$i.UseShellExecute = $false; $i.RedirectStandardInput = $true; $i.RedirectStandardOutput = $true; $i.CreateNoWindow = $true; $i.WorkingDirectory = "$raiz\lib"
$p = [Diagnostics.Process]::Start($i); $script:hijo = $null
function Sample([string]$Fase) {
    if (!$script:hijo) { $c = Get-CimInstance Win32_Process -Filter "ParentProcessId=$($p.Id) and Name='python.exe'" | Select-Object -First 1; if ($c) { $script:hijo = [Diagnostics.Process]::GetProcessById($c.ProcessId) } }
    if (!$script:hijo) { return }
    $h = $script:hijo; try { $h.Refresh(); $os = Get-CimInstance Win32_OperatingSystem -Property FreePhysicalMemory, FreeVirtualMemory
        $filas.Add([pscustomobject]@{ s = [Math]::Round($reloj.Elapsed.TotalSeconds, 1); fase = $Fase; comprometida = [int]($h.PrivateMemorySize64 / 1MB); residente = [int]($h.WorkingSet64 / 1MB); libre_equipo = [int]($os.FreePhysicalMemory / 1KB); compromiso_libre = [int]($os.FreeVirtualMemory / 1KB) }) } catch { }
}
function Gpu([string]$Fase) {
    try { $m = Get-Counter "\GPU Process Memory(pid_$($script:hijo.Id)_*)\Dedicated Usage", "\GPU Process Memory(pid_$($script:hijo.Id)_*)\Shared Usage", "\Process(python*)\Working Set - Private", "\Process(python*)\ID Process" -ErrorAction Stop
        $v = @{ d = 0; c = 0 }; foreach ($x in $m.CounterSamples) { if ($x.Path -like '*dedicated*') { $v.d += $x.CookedValue } elseif ($x.Path -like '*shared usage*') { $v.c += $x.CookedValue } }
        $n = ($m.CounterSamples | Where-Object { $_.Path -like '*id process' -and $_.CookedValue -eq $script:hijo.Id }).InstanceName
        $w = ($m.CounterSamples | Where-Object { $_.Path -like '*working set - private' -and $_.InstanceName -eq $n } | Select-Object -First 1).CookedValue
        "{0}: tarjeta dedicada {1:N0} MiB, compartida {2:N0} MiB, residente privada {3:N0} MiB" -f $Fase, ($v.d / 1MB), ($v.c / 1MB), ($w / 1MB) } catch { "$Fase`: sin contadores ($($_.Exception.Message))" }
}
try {
    if ($Import) {
        $l = $p.StandardOutput.ReadLineAsync(); while (!$l.Wait(150)) { Sample 'importar' }; $l = $p.StandardOutput.ReadLineAsync(); while (!$l.Wait(150)) { Sample 'abrir CUDA' }; Sample 'CUDA abierta'; Gpu 'CUDA abierta, sin modelo'
    } else {
        while (!(Test-Path "$Work\listo") -and $reloj.Elapsed.TotalSeconds -lt 75 -and !$p.HasExited) { Assert-BoundedTest; Sample 'cargar'; Start-Sleep -Milliseconds 150 }
        if (!(Test-Path "$Work\listo")) { throw 'no cargo' }
        Sample 'lista'; Gpu 'lista'
        $w = New-Object IO.StreamWriter($p.StandardInput.BaseStream, (New-Object Text.UTF8Encoding($false))); $w.AutoFlush = $true
        foreach ($g in 1..2) {
            $w.WriteLine((ConvertTo-Json -Compress -InputObject @(foreach ($n in 1..3) { @{ text = "La maestra anoto las cuentas del taller numero $n y conto a los demas lo que habia encontrado."; output_file = "$Work\$g$n.wav"; lang = 'es'; grupo = "g$g"; turno = "t$g"; bloque = $n - 1 } })))
            foreach ($n in 1..3) { $l = $p.StandardOutput.ReadLineAsync(); while (!$l.Wait(200)) { Assert-BoundedTest; Sample "grupo $g" } }
        }
        Start-Sleep 2; Sample 'reposo'; Gpu 'reposo'; $w.Close(); $r = $reloj.Elapsed.TotalSeconds; [void]$p.WaitForExit(15000); "cerro en $([Math]::Round($reloj.Elapsed.TotalSeconds - $r, 1)) s"
        Start-Sleep 1; "libre del equipo despues: $([int]((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1KB)) MB"
    }
} catch { "FALLO: $_" }
finally {
    if (!$p.HasExited) { if ($script:hijo) { try { $script:hijo.Kill() } catch { } }; try { $p.Kill() } catch { } }
    $filas | Export-Csv "$Work\memoria.csv" -NoTypeInformation -Encoding UTF8
    foreach ($g in $filas | Group-Object fase) { $a = $g.Group; '{0,-14} {1,5:N1}-{2,-5:N1} s  comprometida max {3,6}  residente max {4,6}  libre min {5,6}' -f $g.Name, $a[0].s, $a[-1].s, ($a.comprometida | Measure-Object -Maximum).Maximum, ($a.residente | Measure-Object -Maximum).Maximum, ($a.libre_equipo | Measure-Object -Minimum).Minimum }
    $n = [Math]::Max(1, [int]($filas.Count / 24)); for ($k = 0; $k -lt $filas.Count; $k += $n) { $f = $filas[$k]; "$($f.s);$($f.fase);$($f.comprometida);$($f.residente);$($f.libre_equipo)" }
    if (Test-Path "$Work\registro.txt") { Get-Content "$Work\registro.txt" -Encoding UTF8 | Select-Object -Last 8 }
}
