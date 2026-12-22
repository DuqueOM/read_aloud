# Traduccion real con un perfil: textos sinteticos iguales para todos, ventana,
# voz, traductores y tarjeta de verdad. Suena (bajo). App: copia de
# tools\copia_aislada.ps1 con las ordenes lab-perfil y lab-nota.
#   medir    un arranque limpio: en -> es (frio), es -> en y en -> es (caliente),
#            cancelar y devolver la tarjeta a la voz
#   cambios  un solo proceso que pasa por los cuatro perfiles desde Ajustes, con
#            el No y el Si de Maximo
#   falta    otro programa ocupa -Fill MiB de la tarjeta (sin marca)
#   vuelve   lo mismo, pero lee con la voz propia, suelta la tarjeta a los 35 s y
#            espera a que la voz vuelva
param([Parameter(Mandatory)][string]$App, [ValidateSet('medir', 'cambios', 'falta', 'vuelve')][string]$Mode = 'medir',
    [ValidateSet('auto', 'limited', 'balanced', 'maximum')][string]$Profile = 'auto', [int]$Fill = 0, [double]$Volume = 0.04, [string]$Out = '')
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\..\tools\prueba_acotada.ps1')
Assert-BoundedTest
. (Join-Path $App 'copia_aislada.ps1')
$falta = Get-IsolationGap -App $App
if ($falta.Count) { throw "La copia no esta aislada: $($falta -join ', ')" }
. "$App\lib\ReadAloud.Core.ps1"
$p = Get-ReadAloudPaths; $pipe = $p.PipeName; $run = $p.RuntimeDir; $log = "$run\daemon.log"
$enEs = "The old lighthouse was built in 1890 to guide the fishing boats. Every evening a keeper climbed ninety steps to light the lamp.`n`nToday the light works on its own, but the town still opens the tower on Sundays. Visitors can see the whole bay from the top."
$esEn = "La biblioteca del barrio abre a las nueve de la manana. Cada persona puede llevarse cinco libros durante dos semanas.`n`nLos viernes hay una lectura en voz alta para los ninos. Al final, cada uno cuenta que parte le gusto mas."
$enEs2 = "The night train leaves the coast at ten and reaches the mountains before dawn. Most travelers sleep until the first tunnel.`n`nBreakfast is served at six. Coffee and warm bread are included in the ticket."
$largo = (1..14 | ForEach-Object { "Chapter $_ explains how the valley changes with the seasons. In spring the river grows and covers the lower fields. Farmers then move the animals to the hills." }) -join "`n`n"
Remove-Item "$run\eventos_*", $log, "$run\qwen.listo", "$run\qwen.log", "$run\ajustes.json" -ErrorAction SilentlyContinue
Get-ChildItem $p.TmpDir -File -Recurse -ErrorAction SilentlyContinue | Remove-Item
@{ DeviceProfile = $(if ($Mode -eq 'cambios') { 'auto' } else { $Profile }); Language = 'es' } | ConvertTo-Json | Set-Content -LiteralPath $p.UserSettingsFile -Encoding UTF8
@{ Speed = 1.0; Volume = $Volume; TextPanel = $true } | ConvertTo-Json | Set-Content -LiteralPath $p.StateFile -Encoding UTF8
function Send($b) { if ((Send-ReadAloudCommand -PipeName $pipe -Command $b -TimeoutMs 8000) -ne 'ok') { throw "sin respuesta a $($b.cmd)" } }
function Read-Shared([string]$f) { if (!(Test-Path $f)) { return @() }; $s = New-Object IO.StreamReader([IO.File]::Open($f, 'Open', 'Read', 'ReadWrite')); try { @($s.ReadToEnd() -split "`r?`n" | Where-Object { $_ }) } finally { $s.Dispose() } }
function Lines { Read-Shared $log }
function Events { foreach ($f in Get-ChildItem $run -Filter 'eventos_*') { Read-Shared $f.FullName | ForEach-Object { $_ | ConvertFrom-Json } } }
function Wait([scriptblock]$q, [double]$s) { $r = [Diagnostics.Stopwatch]::StartNew(); while ($r.Elapsed.TotalSeconds -lt $s) { Assert-BoundedTest; if (& $q) { return [Math]::Round($r.Elapsed.TotalSeconds, 1) }; Start-Sleep -Milliseconds 60 }; return -1 }
# Memoria: la tarjeta entera cada 250 ms, y la privada del lector con sus hijos.
$smi = Start-Process nvidia-smi -ArgumentList '--query-gpu=memory.used', '--format=csv,noheader,nounits', '-lms', '250' -RedirectStandardOutput "$run\smi.txt" -PassThru -WindowStyle Hidden
Start-Sleep -Milliseconds 700; $base = [int](Read-Shared "$run\smi.txt")[-1]; $script:desde = 0
function Peak { $v = @(Read-Shared "$run\smi.txt" | Select-Object -Skip $script:desde | ForEach-Object { [int]$_ }); $script:desde += $v.Count; [int]($v | Measure-Object -Maximum).Maximum }
function Tree { $all = @(Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, Name, PrivatePageCount); $ids = @($d.Id); do { $n = $ids.Count; $ids = @($all | Where-Object { $ids -contains $_.ProcessId -or $ids -contains $_.ParentProcessId } | ForEach-Object { $_.ProcessId } | Select-Object -Unique) } while ($ids.Count -ne $n); $all | Where-Object { $ids -contains $_.ProcessId } }
function Ram { [int]((Tree | Measure-Object PrivatePageCount -Sum).Sum / 1MB) }
function Free { [int]((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1KB) }
$filas = New-Object System.Collections.Generic.List[object]
function Translate([string]$Que, [string]$Texto) {
    # Pide, espera la traduccion entera y el primer sonido, y para.
    $n = (Lines).Count; $e = @(Events | Where-Object tipo -eq 'fin').Count; [void](Peak); $libre = Free
    Send @{ cmd = 'translate-read'; text = $Texto }
    $ok = Wait { @(Lines | Select-Object -Skip $n | Where-Object { $_ -match 'Traduccion \d+ lista con' }).Count -and @(Lines | Select-Object -Skip $n | Where-Object { $_ -match 'Espera de audio' }).Count } 60
    $ram = Ram; Start-Sleep -Milliseconds 1300; Send @{ cmd = 'stop' }
    [void](Wait { @(Events | Where-Object tipo -eq 'fin').Count -gt $e } 6)
    $l = @(Lines | Select-Object -Skip $n); $f = @(Events | Where-Object tipo -eq 'fin')[-1]
    $x = [regex]::Match(($l -match 'lista con' | Select-Object -First 1), 'lista con (\S+): .*la primera en ([\d.,]+) s y todo en ([\d.,]+) s')
    $lee = @(Events | Where-Object { $_.tipo -eq 'grupo' -and $_.lectura -eq $f.lectura } | ForEach-Object { $_.motor } | Select-Object -Unique) -join '+'
    $o = [pscustomobject]@{ perfil = $script:actual; caso = $Que; ruta = $x.Groups[1].Value; voz = $lee; sonido_s = $(if ($null -eq $f.primer_avance_ms) { 'sin medir' } else { [Math]::Round($f.primer_avance_ms / 1000, 2) }); parte1_s = $x.Groups[2].Value; total_s = $x.Groups[3].Value; vram = (Peak); ram_lector = $ram; ram_libre = $libre; espera = $ok }
    $filas.Add($o); $o | Format-Table -HideTableHeaders | Out-String -Width 220 | ForEach-Object { $_.Trim() }
}
function Voice([double]$s = 75) { Wait { Test-Path "$run\qwen.listo" } $s }
# translateLocally guarda sus hilos en una clave comun a todas las copias: se
# deja como estaba.
$clave = 'HKCU:\Software\translateLocally\translateLocally'; $hilosAntes = (Get-ItemProperty $clave -ErrorAction SilentlyContinue).cpu_cores
$lleno = $null; $script:actual = $Profile
if ($Fill) {
    $py = "import torch,time;x=torch.zeros($Fill*1048576,dtype=torch.uint8,device='cuda');print('ok',flush=True);time.sleep(150)"
    $lleno = Start-Process "$App\voz\.venv_qwen\Scripts\python.exe" -ArgumentList '-B', '-c', "`"$py`"" -PassThru -WindowStyle Hidden -RedirectStandardOutput "$run\lleno.txt"
    "otro programa ocupa la tarjeta a los $(Wait { (Read-Shared "$run\lleno.txt") -match 'ok' } 40) s; en uso $(Peak) MiB"
}
$d = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$App\read_aloud_daemon.ps1`"" -PassThru -WindowStyle Hidden
try {
    if ((Wait { Test-Path "\\.\pipe\$pipe" } 30) -lt 0) { throw 'no abrio su tuberia' }
    $m = $null; if ([Threading.Mutex]::TryOpenExisting('Global\read_aloud_daemon_v2', [ref]$m)) { $m.Dispose(); 'el lector habitual esta abierto' } else { 'mutex habitual: libre' }
    "$Mode $Profile; tarjeta al empezar $base MiB; RAM libre $(Free) MiB"
    $conVoz = $Profile -ne 'limited' -and $Mode -notin 'falta', 'vuelve'
    if ($conVoz) { "voz lista a los $(Voice) s; tarjeta $(Peak) MiB; lector $(Ram) MiB" } else { Start-Sleep 5 }
    if ($Mode -eq 'vuelve') {
        function Read-Out([string]$Texto) {
            # Lee, espera a que termine y dice con que voz y cuanto tardo.
            $n = @(Events).Count; Send @{ cmd = 'speak'; text = $Texto }
            [void](Wait { @(Events | Select-Object -Skip $n | Where-Object tipo -eq 'fin').Count } 25)
            $x = @(Events | Select-Object -Skip $n); $f = @($x | Where-Object tipo -eq 'fin')[-1]
            "$([Math]::Round($reloj.Elapsed.TotalSeconds)) s: $($f.motivo) con $((@($x | Where-Object tipo -eq 'grupo' | ForEach-Object { $_.motor }) | Select-Object -Unique) -join '+'), primer avance $($f.primer_avance_ms) ms; tarjeta $(Peak) MiB, lector $(Ram) MiB, RAM libre $(Free) MiB"
        }
        $reloj = [Diagnostics.Stopwatch]::StartNew()
        Read-Out 'Esta frase se lee con la tarjeta llena.'
        [void](Wait { (Test-Path "$run\qwen.listo") -or $reloj.Elapsed.TotalSeconds -gt 30 } 32); "voz cargada: $(Test-Path "$run\qwen.listo")"
        Read-Out 'La segunda frase se lee igual de llena.'
        if ($lleno) { & taskkill.exe /PID $lleno.Id /T /F | Out-Null; $lleno = $null; "$([Math]::Round($reloj.Elapsed.TotalSeconds)) s: el otro programa suelta la tarjeta" }
        Read-Out 'La tercera frase se lee con la tarjeta libre.'
        "voz lista a los $(Voice 45) s mas"
        Read-Out 'La cuarta frase ya puede usar la voz de la tarjeta.'
        (Lines) -match 'Qwen|tarjeta' | ForEach-Object { '   ' + $_.Substring(11) }
    } elseif ($Mode -ne 'cambios') {
        Translate 'en-es frio' $enEs
        Translate 'es-en caliente' $esEn
        Translate 'en-es caliente' $enEs2
        if ($Mode -eq 'medir') {
            $n = (Lines).Count; Send @{ cmd = 'translate-read'; text = $largo }; Start-Sleep -Milliseconds 900; Send @{ cmd = 'stop' }; Start-Sleep 4
            'cancelar: ' + ((Lines | Select-Object -Skip $n | Where-Object { $_ -match 'ya no se|lista con' } | ForEach-Object { $_.Substring(11) }) -join ' / ')
            if ($conVoz) {
                $n = (Lines).Count; $r = [Diagnostics.Stopwatch]::StartNew(); Send @{ cmd = 'translate-voice' }; [void](Wait { !(Test-Path "$run\qwen.listo") } 1.5)
                "la voz vuelve a los $(Voice 60) s; tarjeta $(Peak) MiB"
                Send @{ cmd = 'speak'; text = 'La voz de la tarjeta lee otra vez esta frase de prueba.' }; [void](Wait { @(Events | Where-Object { $_.tipo -eq 'grupo' }).Count -and (Lines | Select-Object -Skip $n | Where-Object { $_ -match 'Espera de audio' }) } 25); Start-Sleep 1
                $u = @(Events | Where-Object tipo -eq 'grupo')[-1]; "lee con $($u.motor) $($u.motivo)"; Send @{ cmd = 'stop' }
            }
        }
    } else {
        Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
        Add-Type -Namespace Lab -Name Boton -MemberDefinition '[DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);'
        $uia = [Windows.Automation.AutomationElement]; $arbol = [Windows.Automation.TreeScope]
        function Answer([string]$Id) {
            # Pulsa el boton del aviso de Maximo (6 = Si, 7 = No) y devuelve su texto.
            $c = New-Object Windows.Automation.AndCondition((New-Object Windows.Automation.PropertyCondition($uia::ProcessIdProperty, $d.Id)), (New-Object Windows.Automation.PropertyCondition($uia::ClassNameProperty, '#32770')))
            $script:w = $null; [void](Wait { $script:w = $uia::RootElement.FindFirst($arbol::Descendants, $c); $null -ne $script:w } 10)
            if ($null -eq $script:w) { return 'NO SALIO EL AVISO' }
            $t = @($script:w.FindAll($arbol::Descendants, (New-Object Windows.Automation.PropertyCondition($uia::ControlTypeProperty, [Windows.Automation.ControlType]::Text))) | ForEach-Object { $_.Current.Name }) -join ' '
[void][Lab.Boton]::PostMessage([IntPtr]$script:w.Current.NativeWindowHandle, 0x111, [IntPtr][int]$Id, [IntPtr]::Zero); return ($t -replace '\s+', ' ')
        }
        function Note { $n = (Lines).Count; Send @{ cmd = 'lab-nota' }; [void](Wait { @(Lines | Select-Object -Skip $n) -match 'NOTA' } 5); @(Lines | Select-Object -Skip $n) -match 'NOTA' | ForEach-Object { '   ' + $_.Substring(11) } }
        function Change([string]$a) { $script:actual = $a; "--- $a"; Send @{ cmd = 'lab-perfil'; id = $a } }
        Translate 'en-es' $enEs
        Change 'limited'; "la tarjeta queda libre a los $(Wait { [int](Read-Shared "$run\smi.txt")[-1] -lt $base + 400 } 20) s"; Start-Sleep 1; Translate 'es-en' $esEn; Note
        Change 'balanced'; "voz lista a los $(Voice 60) s"; Translate 'en-es' $enEs2; Note
        Send @{ cmd = 'settings' }; Start-Sleep 1
        Change 'maximum'; 'aviso: ' + (Answer '7'); Start-Sleep 1; Note
        Change 'maximum'; [void](Answer '6'); Start-Sleep 1; Translate 'es-en' "$esEn Despues todos vuelven a casa."; Note
        Change 'auto'; Translate 'en-es' "$enEs2 The return trip takes nine hours."; Note
    }
} catch { "FALLO: $_ $($_.InvocationInfo.ScriptLineNumber)" }
finally {
    $hijos = @(Tree | Where-Object { $_.ProcessId -ne $d.Id } | ForEach-Object { $_.ProcessId })
    try { Send @{ cmd = 'quit' } } catch { "quit: $_" }
    if (!$d.WaitForExit(15000)) { & taskkill.exe /PID $d.Id /T /F | Out-Null; 'cierre forzado' }
    if ($null -ne $hilosAntes) { Set-ItemProperty $clave cpu_cores ([int]$hilosAntes) -Type DWord }
    if ($lleno) { & taskkill.exe /PID $lleno.Id /T /F | Out-Null }
    Start-Sleep 1; "procesos propios que quedan: $(@($hijos | Where-Object { Get-Process -Id $_ -ErrorAction SilentlyContinue }).Count); tarjeta $((Read-Shared "$run\smi.txt")[-1]) MiB; atajos registrados: $(@(Lines) -match 'Atajo ' | Measure-Object | ForEach-Object Count)"
    Stop-Process -Id $smi.Id -Force -ErrorAction SilentlyContinue
    Lines | Where-Object { $_ -match 'No cabe|se elige|cede|cedio|Vuelve|cerrado|fallo|rror' } | ForEach-Object { '   ' + $_.Substring(11, [Math]::Min(200, $_.Length - 11)) }
    if ($Out) { $filas | Export-Csv -LiteralPath $Out -Append -NoTypeInformation -Encoding UTF8 }
}
