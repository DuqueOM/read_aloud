# Protecciones de las pruebas pesadas: presupuesto de recursos y nada de grabar
# lo que suena en el equipo. La falta de recursos se simula con numeros; los topes
# de memoria y procesos se prueban de verdad con limites pequenos.

BeforeAll {
    $script:raiz = Split-Path -Parent $PSScriptRoot
    . (Join-Path $raiz 'tools\prueba_acotada.ps1')
    # Siempre la 5.1: lo que abre un pwsh de la tienda se sale del Job Object.
    $script:ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $script:bien = @{ RamMB = 6000; CommitMB = 12000; DiskMB = 90000; VramMB = 7000 }
    function New-Budget { param([hashtable]$Mas = @{}) $b = @{ MaxCommitMB = 600; MaxProcesses = 6; MinFreeRamMB = 1000; MinFreeCommitMB = 3000; MinFreeDiskMB = 4000; MinFreeVramMB = 0; NeedVramMB = 0 }; foreach ($k in $Mas.Keys) { $b[$k] = $Mas[$k] }; return $b }
    function Invoke-Caso {
        param([string]$Codigo, [hashtable]$Mas = @{}, [scriptblock]$Lector = { $script:bien }, [int]$Segundos = 40, [int]$Gracia = 2)
        $f = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '.ps1')
        [IO.File]::WriteAllText($f, $Codigo)
        return Invoke-BoundedTest -Command $ps, '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $f -Budget (New-Budget $Mas) -Reader $Lector -Seconds $Segundos -GraceSeconds $Gracia
    }
}

Describe 'Presupuesto de una prueba' {
    It 'dice que falta: <Falta>' -ForEach @(
        @{ Falta = 'RAM'; Libre = @{ RamMB = 900 } }, @{ Falta = 'memoria comprometida'; Libre = @{ CommitMB = 2900 } }, @{ Falta = 'disco'; Libre = @{ DiskMB = 100 } }
    ) {
        $f = $bien.Clone(); foreach ($k in $Libre.Keys) { $f[$k] = $Libre[$k] }
        $r = Get-BudgetGap -Free $f -Budget (New-Budget)
        $r.Count | Should -Be 1
        $r[0] | Should -BeLike "$Falta*"
    }
    It 'al empezar tiene que caber tambien lo que la prueba puede comprometer' {
        $f = $bien.Clone(); $f.CommitMB = 3500
        (Get-BudgetGap -Free $f -Budget (New-Budget)).Count | Should -Be 0
        (Get-BudgetGap -Free $f -Budget (New-Budget) -Starting).Count | Should -Be 1
    }
    It 'sin saber lo que queda en la tarjeta no empieza, pero no corta lo empezado' {
        $f = $bien.Clone(); $f.VramMB = -1; $b = New-Budget @{ MinFreeVramMB = 400; NeedVramMB = 5000 }
        (Get-BudgetGap -Free $f -Budget $b -Starting).Count | Should -Be 1
        (Get-BudgetGap -Free $f -Budget $b).Count | Should -Be 0
        $f.VramMB = 300
        (Get-BudgetGap -Free $f -Budget $b).Count | Should -Be 1
    }
    It 'sin recursos no lanza nada' {
        $marca = Join-Path $TestDrive 'lanzada'
        $r = Invoke-Caso "[IO.File]::WriteAllText('$marca', 'x')" -Lector { @{ RamMB = 10; CommitMB = 10; DiskMB = 10; VramMB = -1 } }
        $r.Code | Should -Be 65
        Test-Path $marca | Should -BeFalse
    }
    It 'conserva el codigo de salida y los argumentos con espacios y comillas' {
        $f = Join-Path $TestDrive 'con espacio.ps1'
        [IO.File]::WriteAllText($f, 'param($a, $b) if ($a -eq ''uno "dos" tres'' -and $b -eq ''C:\x y\'') { exit 7 } else { exit 8 }')
        (Invoke-BoundedTest -Command $ps, '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $f, 'uno "dos" tres', 'C:\x y\' -Budget (New-Budget) -Reader { $script:bien }).Code | Should -Be 7
    }
    It 'la reserva de mas falla en la prueba' {
        $r = Invoke-Caso 'try { $x = New-Object "byte[]" 900MB; exit 1 } catch { exit 3 }'
        $r.Code | Should -Be 3
    }
    It 'no deja abrir mas procesos que los previstos' {
        $r = Invoke-Caso '$n = 0; 1..6 | ForEach-Object { try { $p = Start-Process ping.exe -ArgumentList "-n 20 127.0.0.1" -WindowStyle Hidden -PassThru -ErrorAction Stop; Start-Sleep -Milliseconds 150; if ($p -and -not $p.HasExited) { $n++ } } catch { } }; exit $n' -Mas @{ MaxProcesses = 3 }
        $r.Code | Should -BeLessOrEqual 2
    }
    It 'avisa antes de cortar, y la prueba puede cerrar bien' {
        $n = @{ v = 0 }; $bien = $script:bien; $marca = Join-Path $TestDrive 'cerro'
        $c = ". '$raiz\tools\prueba_acotada.ps1'; try { while (`$true) { Assert-BoundedTest; Start-Sleep -Milliseconds 100 } } finally { [IO.File]::WriteAllText('$marca', 'x') }"
        $r = Invoke-Caso $c -Gracia 15 -Lector { $n.v++; if ($n.v -lt 4) { $bien } else { @{ RamMB = 200; CommitMB = 12000; DiskMB = 90000; VramMB = -1 } } }.GetNewClosure()
        $r.Code | Should -Be 66
        $r.Reason | Should -BeLike 'RAM*'
        Test-Path $marca | Should -BeTrue
    }
    It 'si no hace caso la cierra, con los procesos que abrio' {
        $id = Join-Path $TestDrive 'hijo'
        $r = Invoke-Caso "`$p = Start-Process ping.exe -ArgumentList '-n 60 127.0.0.1' -WindowStyle Hidden -PassThru; [IO.File]::WriteAllText('$id', `$p.Id); Start-Sleep 60" -Segundos 4 -Gracia 1
        $r.Code | Should -Be 66
        $r.Reason | Should -BeLike 'tiempo*'
        $h = Get-Process -Id ([int][IO.File]::ReadAllText($id)) -ErrorAction SilentlyContinue
        ($null -eq $h -or $h.HasExited -or $h.ProcessName -ne 'PING') | Should -BeTrue
    }
    It 'rechaza un programa de la tienda, que sacaria a sus procesos del presupuesto' {
        Mock Get-Command { [pscustomobject]@{ Source = 'C:\Program Files\WindowsApps\Algo\pwsh.exe' } } -ParameterFilter { $Name -eq 'pwsh.exe' }
        { Invoke-BoundedTest -Command 'pwsh.exe' -Budget (New-Budget) -Reader { $script:bien } } | Should -Throw '*tienda*'
        Test-LeavesJob $ps | Should -BeFalse
    }
    It 'un guion fisico no corre sin presupuesto' {
        if ([ReadAloudJob]::Bounded()) { Set-ItResult -Skipped -Because 'estas pruebas ya van dentro de un presupuesto'; return }
        { Assert-BoundedTest } | Should -Throw '*presupuesto*'
    }
}

Describe 'Guiones de docs\auditoria' {
    BeforeDiscovery {
        $aqui = Split-Path -Parent $PSScriptRoot
        $fisicos = @(Get-ChildItem (Join-Path $aqui 'docs\auditoria') -Recurse -File -Include '*-fisic*.ps1', 'inicio-senal.py' | ForEach-Object { @{ Nombre = $_.Name; Ruta = $_.FullName } })
    }
    It '<Nombre> exige el presupuesto' -ForEach $fisicos {
        [IO.File]::ReadAllText($Ruta) | Should -Match '(?m)^\s*(Assert-BoundedTest|exige_presupuesto\(\))'
    }
    It 'nada graba la salida del equipo, el microfono ni otro programa' {
        $prohibido = 'WithLoopbackCapture|WasapiLoopbackCapture|WasapiCapture|WaveInEvent|waveInOpen|AUDCLNT_STREAMFLAGS_LOOPBACK|ExcludeTargetProcessTree|sounddevice|soundcard|pyaudio|CAPTURA_SISTEMA'
        $malos = @(foreach ($d in 'docs', 'tools', 'lib', 'voz_personalizada', 'tests') {
                Get-ChildItem (Join-Path $raiz $d) -Recurse -File -Include '*.ps1', '*.py', '*.cs', '*.psm1' | Where-Object { $_.Name -ne 'PruebaAcotada.Tests.ps1' -and $_.FullName -notmatch '\\(obj|bin)\\' -and [IO.File]::ReadAllText($_.FullName) -match $prohibido } | ForEach-Object Name })
        $malos | Should -BeNullOrEmpty
    }
    It 'Captura solo oye al proceso que ella misma lanza' {
        $t = [IO.File]::ReadAllText((Join-Path $raiz 'docs\auditoria\S3\Captura\Program.cs'))
        $n = [regex]::Matches($t, 'new WasapiRecorderBuilder\(\)').Count
        $n | Should -BeGreaterThan 0
        [regex]::Matches($t, 'WithProcessLoopback\(\(uint\)Environment\.ProcessId, ProcessLoopbackMode\.IncludeTargetProcessTree\)').Count | Should -Be $n
    }
}
