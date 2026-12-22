# Una sola tarjeta para medir y para cargar, y la marca gpu_ocupada vista por el
# lector (docs\contrato-tarjeta.md). El otro extremo, en test_reserva.py. Los
# que dejan la marca son procesos dormidos: no entrenan ni usan la tarjeta.

BeforeAll {
    $script:raiz = Split-Path -Parent $PSScriptRoot
    . (Join-Path $raiz 'lib\ReadAloud.Core.ps1')
    . (Join-Path $raiz 'lib\ReadAloud.Translate.ps1')
    . (Join-Path $raiz 'lib\ReadAloud.Translators.ps1')
    $script:dos = @('0, GPU-aaaaaaaa-1111, NVIDIA GeForce RTX 5060, 8151', '1, GPU-bbbbbbbb-2222, NVIDIA GeForce RTX 5090, 24564')
    function New-SmiFalso {
        # Un nvidia-smi de mentira: la 0 con 7000 libres de 8151 y la 1, con 900 de 24564.
        $f = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '.cmd')
        [IO.File]::WriteAllText($f, (@('@echo off', 'echo %* | findstr /c:"uuid" >nul && (echo 0, GPU-aaaaaaaa-1111, NVIDIA GeForce RTX 5060, 8151& echo 1, GPU-bbbbbbbb-2222, NVIDIA GeForce RTX 5090, 24564& exit /b)',
            'if "%2"=="GPU-aaaaaaaa-1111" echo 7000, 1151, 8151', 'if "%2"=="GPU-bbbbbbbb-2222" echo 900, 23664, 24564') -join "`r`n") + "`r`n")
        return $f
    }
}

Describe 'Una sola tarjeta' {
    BeforeEach { $script:antes = $env:CUDA_VISIBLE_DEVICES; $env:CUDA_VISIBLE_DEVICES = $null; $script:gpuElegida = @{} }
    AfterEach { $env:CUDA_VISIBLE_DEVICES = $antes }

    It 'la de mas memoria total; si empatan, la primera' {
        (Select-NvidiaGpu -Lines $dos).Uuid | Should -Be 'GPU-bbbbbbbb-2222'
        (Select-NvidiaGpu -Lines @('0, GPU-aaaaaaaa, A, 8151', '1, GPU-bbbbbbbb, A, 8151')).Uuid | Should -Be 'GPU-aaaaaaaa'
    }

    It 'CUDA_VISIBLE_DEVICES=<Visible> da <Uuid>' -ForEach @(
        @{ Visible = '0'; Uuid = 'GPU-aaaaaaaa-1111' }
        @{ Visible = '1,0'; Uuid = 'GPU-bbbbbbbb-2222' }
        @{ Visible = 'GPU-aaaaaaaa'; Uuid = 'GPU-aaaaaaaa-1111' }
        @{ Visible = '-1'; Uuid = $null }
        @{ Visible = 'GPU-cccccccc'; Uuid = $null }
    ) {
        (Select-NvidiaGpu -Lines $dos -Visible $Visible).Uuid | Should -Be $Uuid
    }

    It 'sin lineas validas no hay tarjeta' {
        Select-NvidiaGpu -Lines @('NVIDIA-SMI has failed', '') | Should -BeNullOrEmpty
        (Get-NvidiaMemory -Smi '').FreeMiB | Should -Be -1
    }

    It 'la memoria libre de la otra tarjeta no cuenta' {
        $smi = New-SmiFalso
        $m = Get-NvidiaMemory -Smi $smi
        $m.TotalMiB | Should -Be 24564
        $m.FreeMiB | Should -Be 900
        $script:gpuElegida = @{}
        $env:CUDA_VISIBLE_DEVICES = 'GPU-aaaaaaaa-1111'
        (Get-NvidiaMemory -Smi $smi).FreeMiB | Should -Be 7000
    }

    It 'lo que suelta la voz propia no pasa de lo que hay en uso, y no se cuenta dos veces' {
        $t = @{ FileMiB = 4600; CacheMiB = 512 }
        $equipo = @{ GpuFreeMiB = 3000.0; GpuUsedMiB = 1000.0; GpuBusy = $false }
        $r = Test-TranslatorFits -Translator $t -Where 'gpu' -Device $equipo -Voice (New-VoiceState -Available $true -Loaded $true) -VoiceName 'piper'
        $r.HaveMiB | Should -Be 4000
        $r.Fits | Should -BeFalse
        # Ya cedida: su sitio sale en lo libre.
        $equipo = @{ GpuFreeMiB = 7000.0; GpuUsedMiB = 1000.0; GpuBusy = $false }
        (Test-TranslatorFits -Translator $t -Where 'gpu' -Device $equipo -Voice (New-VoiceState -Available $true -Loaded $false) -VoiceName 'piper').HaveMiB | Should -Be 7000
    }
}

Describe 'La marca gpu_ocupada vista por el lector' {
    BeforeEach {
        $script:marca = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:paso = Start-Process powershell.exe -ArgumentList '-NoProfile', '-Command', 'Start-Sleep 60' -PassThru -WindowStyle Hidden
    }
    AfterEach { if (-not $paso.HasExited) { $paso.Kill() }; $paso.Dispose() }

    It 'cuenta mientras viva quien la dejo; cancelado o caido, ya no' {
        [IO.File]::WriteAllText($marca, [string]$paso.Id)
        Test-GpuBusyFile -BusyFile $marca | Should -BeTrue
        $paso.Kill(); $paso.WaitForExit()
        Test-GpuBusyFile -BusyFile $marca | Should -BeFalse
        [IO.File]::Exists($marca) | Should -BeTrue
    }

    It 'la de un numero que ahora es de otro programa esta caducada' {
        [IO.File]::WriteAllText($marca, [string]$paso.Id)
        [IO.File]::SetLastWriteTimeUtc($marca, [DateTime]::UtcNow.AddHours(-2))
        Test-GpuBusyFile -BusyFile $marca | Should -BeFalse
    }

    It 'a medio escribir o sin permiso de lectura cuenta como ocupada' {
        [IO.File]::WriteAllText($marca, '')
        Test-GpuBusyFile -BusyFile $marca | Should -BeTrue
        [IO.File]::SetLastWriteTimeUtc($marca, [DateTime]::UtcNow.AddMinutes(-1))
        Test-GpuBusyFile -BusyFile $marca | Should -BeFalse
        [IO.File]::WriteAllText($marca, '999999')
        $f = [IO.File]::Open($marca, 'Open', 'ReadWrite', 'None')
        try { Test-GpuBusyFile -BusyFile $marca | Should -BeTrue } finally { $f.Dispose() }
        Test-GpuBusyFile -BusyFile $marca | Should -BeFalse
    }

    It 'sin marca, o con una que no es un numero, no' {
        Test-GpuBusyFile -BusyFile '' | Should -BeFalse
        Test-GpuBusyFile -BusyFile $marca | Should -BeFalse
        [IO.File]::WriteAllText($marca, 'abc')
        Test-GpuBusyFile -BusyFile $marca | Should -BeFalse
    }

    It 'con la marca puesta no cabe ningun traductor en la tarjeta' {
        [IO.File]::WriteAllText($marca, [string]$paso.Id)
        $equipo = Get-TranslateDeviceSnapshot -Smi (New-SmiFalso) -BusyFile $marca -PhysicalCores 4
        $equipo.GpuBusy | Should -BeTrue
        (Test-TranslatorFits -Translator @{ FileMiB = 1; CacheMiB = 1 } -Where 'gpu' -Device $equipo -Voice (New-VoiceState)).Fits | Should -BeFalse
    }
}
