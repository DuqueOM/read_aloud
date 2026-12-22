#Requires -Version 5.1
# Install-VcRuntime (setup.ps1) con dobles: no descarga nada, no pide permisos y
# no cambia el equipo. El permiso denegado y el equipo sin escritorio llegan
# igual: Start-Process lanza un error de Windows.

BeforeAll {
    $texto = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'setup.ps1')) -replace "`r`n", "`n"
    $funcion = [regex]::Match($texto, '(?s)\nfunction Install-VcRuntime \{.*?\n\}').Value
    $funcion | Should -Not -BeNullOrEmpty
    . ([scriptblock]::Create($funcion))
    function Test-VcRuntime { }
    function Get-RemoteFile { param($Url, $Destination) }
    $vcRedistUrl = 'https://ejemplo.invalid/vc.exe'
}

Describe 'Install-VcRuntime' {
    BeforeEach {
        $anterior = $env:TEMP
        $env:TEMP = $TestDrive
        $script:instalador = Join-Path $TestDrive 'vc_redist.x64.exe'
        $script:dicho = New-Object Collections.ArrayList
        Mock Write-Host { [void]$script:dicho.Add([string]$Object) }
        Mock Test-VcRuntime { $false }
        Mock Get-RemoteFile { [IO.File]::WriteAllText($Destination, 'x') }
        Mock Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'Valid'; SignerCertificate = [pscustomobject]@{ Subject = 'CN=Microsoft Corporation' } } }
        Mock Start-Process { [pscustomobject]@{ ExitCode = 0 } }
    }
    AfterEach {
        $env:TEMP = $anterior
        Test-Path -LiteralPath $script:instalador | Should -BeFalse -Because 'el instalador descargado no se deja en la carpeta temporal'
    }

    It 'si ya esta, no descarga ni pide permiso' {
        Mock Test-VcRuntime { $true }
        Install-VcRuntime
        Should -Invoke Get-RemoteFile -Times 0
        Should -Invoke Start-Process -Times 0
    }

    It 'si falta, pide permiso a Windows y no se salta la pregunta' {
        Install-VcRuntime
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $Verb -eq 'RunAs' }
    }

    It 'con <Caso>, avisa que hacer a mano y deja seguir la instalacion' -ForEach @(
        @{ Caso = 'el permiso denegado'; Codigo = 1223 }
        @{ Caso = 'un equipo sin escritorio'; Codigo = 1459 }
    ) {
        Mock Start-Process { throw (New-Object ComponentModel.Win32Exception $Codigo) }
        { Install-VcRuntime } | Should -Not -Throw
        ($script:dicho -join "`n") | Should -Match 'no se pudo ejecutar'
        ($script:dicho -join "`n") | Should -Match 'https://aka\.ms/vs/17/release/vc_redist'
        Should -Invoke Start-Process -Times 1 -Exactly
    }

    It 'no ejecuta un archivo con <Caso>' -ForEach @(
        @{ Caso = 'la firma rota'; Estado = 'HashMismatch'; Firmante = 'CN=Microsoft Corporation' }
        @{ Caso = 'la firma de otro'; Estado = 'Valid'; Firmante = 'CN=Otra empresa' }
    ) {
        Mock Get-AuthenticodeSignature { [pscustomobject]@{ Status = $Estado; SignerCertificate = [pscustomobject]@{ Subject = $Firmante } } }
        { Install-VcRuntime } | Should -Throw '*no esta firmado por Microsoft*'
        Should -Invoke Start-Process -Times 0
    }

    It 'el codigo <Codigo> avisa: <Avisa>' -ForEach @(
        @{ Codigo = 0; Avisa = $false }
        @{ Codigo = 3010; Avisa = $false }
        @{ Codigo = 1603; Avisa = $true }
    ) {
        Mock Start-Process { [pscustomobject]@{ ExitCode = $Codigo } }
        Install-VcRuntime
        (($script:dicho -join "`n") -match 'termino con el codigo') | Should -Be $Avisa
    }
}
