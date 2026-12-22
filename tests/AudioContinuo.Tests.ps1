#
# AudioContinuo.Tests.ps1
# Las comprobaciones del H3 que no necesitan un dispositivo de audio: el motor
# continuo (cinta, velocidad y orden), su integracion en el residente y las del
# respaldo con archivos. Cada una va en su proceso, con la misma edicion.
#
# Todo el archivo es ASCII.

Describe 'Comprobaciones de audio del H3 sin dispositivo' {
    BeforeAll {
        $script:casosH3 = (Resolve-Path (Join-Path $PSScriptRoot '..\docs\auditoria\S3')).Path
        $script:edicion = (Get-Process -Id $PID).Path
    }

    It '<_> termina sin fallos' -ForEach @('continuo-local', 'continuo-panel', 'fallo-simulado', 'respaldo-local', 'pausa-panel', 'reserva-panel', 'pausa-actualizacion') {
        $antes = $env:POWERSHELL_TELEMETRY_OPTOUT
        $env:POWERSHELL_TELEMETRY_OPTOUT = '1'
        try {
            $salida = & $script:edicion -NoProfile -ExecutionPolicy Bypass -File (Join-Path $script:casosH3 "$_.ps1") 2>&1
            $codigo = $LASTEXITCODE
        }
        finally { $env:POWERSHELL_TELEMETRY_OPTOUT = $antes }
        $codigo | Should -Be 0 -Because ($salida -join "`n")
        ($salida -join "`n") | Should -Match 'OK'
    }

    It 'el audio continuo sale activado, tambien con el settings.psd1 de otra version' {
        . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Core.ps1')
        (Import-PowerShellDataFile (Join-Path $PSScriptRoot '..\config\settings.psd1')).ContinuousAudio | Should -BeTrue
        # Al actualizar se conserva el settings.psd1 de la persona, sin la clave.
        $raiz = Join-Path $TestDrive 'vieja'
        New-Item -ItemType Directory -Force (Join-Path $raiz 'config') | Out-Null
        Set-Content -LiteralPath (Join-Path $raiz 'config\settings.psd1') -Value '@{ SkipSeconds = 5 }'
        $p = Get-ReadAloudPaths
        $p.SettingsFile = Join-Path $raiz 'config\settings.psd1'
        (Get-ReadAloudSettings -Paths $p).ContinuousAudio | Should -BeTrue
    }
}
