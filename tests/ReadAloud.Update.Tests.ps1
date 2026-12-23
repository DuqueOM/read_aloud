#
# ReadAloud.Update.Tests.ps1
# Version, actualizaciones y diagnostico (lib\ReadAloud.Update.ps1), sin red.

BeforeAll {
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Update.ps1')
}

Describe 'Test-NewerVersion' {
    It '<Latest> frente a <Current>: <Esperado>' -ForEach @(
        @{ Current = '1.1.0'; Latest = 'v1.2.0'; Esperado = $true }
        @{ Current = '1.2.0'; Latest = 'v1.2.0'; Esperado = $false }
        @{ Current = '1.2.1'; Latest = 'v1.2.0'; Esperado = $false }
        @{ Current = '1.2.0-dev'; Latest = 'v1.2.0'; Esperado = $true }
        @{ Current = '1.2.0'; Latest = 'v1.2.0-dev'; Esperado = $false }
        @{ Current = '1.9.0'; Latest = 'v1.10.0'; Esperado = $true }
        @{ Current = '1.2.0'; Latest = 'basura'; Esperado = $false }
    ) {
        Test-NewerVersion -Current $Current -Latest $Latest | Should -Be $Esperado
    }
}

Describe 'Get-ReadAloudVersion' {
    It 'lee VERSION y, si falta, da 0.0.0' {
        Set-Content -LiteralPath (Join-Path $TestDrive 'VERSION') -Value "1.3.0-dev`r`n" -Encoding ASCII
        Get-ReadAloudVersion -Root $TestDrive | Should -BeExactly '1.3.0-dev'
        Get-ReadAloudVersion -Root (Join-Path $TestDrive 'nada') | Should -BeExactly '0.0.0'
    }
}

Describe 'Select-InstallerAsset' {
    It 'elige el instalador y su suma entre los archivos del release' {
        $release = [pscustomobject]@{ assets = @(
            [pscustomobject]@{ name = 'Source.zip'; browser_download_url = 'u0'; size = 1 }
            [pscustomobject]@{ name = 'Yomika-Voice-Setup-1.3.0.exe.sha256'; browser_download_url = 'u2'; size = 90 }
            [pscustomobject]@{ name = 'Yomika-Voice-Setup-1.3.0.exe'; browser_download_url = 'u1'; size = 2200000 }
        ) }
        $a = Select-InstallerAsset $release
        $a.Name | Should -BeExactly 'Yomika-Voice-Setup-1.3.0.exe'
        $a.Url | Should -BeExactly 'u1'
        $a.ShaUrl | Should -BeExactly 'u2'
    }

    It 'un release trae los dos nombres: cada version encuentra el suyo' {
        # La 1.11 y las anteriores solo aceptan ReadAloud-Setup-<version>.exe.
        $flujo = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\.github\workflows\release.yml'))
        $flujo | Should -Match "'\^Yomika-Voice-', 'ReadAloud-'"
        $release = [pscustomobject]@{ tag_name = 'v1.12.0'; assets = @(foreach ($n in 'Yomika-Voice', 'ReadAloud') { foreach ($x in '.exe', '.exe.sha256') {
            [pscustomobject]@{ name = "$n-Setup-1.12.0$x"; browser_download_url = $n; size = 1 } } }) }
        (Select-InstallerAsset $release).Name | Should -BeExactly 'Yomika-Voice-Setup-1.12.0.exe'
    }

    It 'sin instalador devuelve nulo' {
        Select-InstallerAsset ([pscustomobject]@{ assets = @() }) | Should -BeNullOrEmpty
    }
}

Describe 'Suma SHA-256' {
    It 'Get-ExpectedHash saca el hash del archivo .sha256' {
        $h = ('ab' * 32)
        Get-ExpectedHash "$h  Yomika-Voice-Setup-1.3.0.exe" | Should -BeExactly $h
        Get-ExpectedHash 'sin hash' | Should -BeExactly ''
    }

    It 'Test-FileHash acepta el hash correcto y rechaza otro o uno vacio' {
        $f = Join-Path $TestDrive 'a.bin'
        [IO.File]::WriteAllBytes($f, [byte[]](1, 2, 3))
        $real = (Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash
        Test-FileHash -Path $f -Expected $real | Should -BeTrue
        Test-FileHash -Path $f -Expected $real.ToLowerInvariant() | Should -BeTrue
        Test-FileHash -Path $f -Expected ('0' * 64) | Should -BeFalse
        Test-FileHash -Path $f -Expected '' | Should -BeFalse
    }
}

Describe 'Get-ReleaseNotesSummary' {
    It 'quita el formato y corta en el maximo de lineas' {
        $body = "## Added`n`n- **Uno** con ``codigo```n- Dos`n- Tres"
        $r = Get-ReleaseNotesSummary -Body $body -MaxLines 3
        $r | Should -BeExactly "Added`n- Uno con codigo`n- Dos"
    }
}

Describe 'Get-DiagnosticText' {
    It 'lleva version, motores y atajos, y no la ruta del usuario' {
        $report = @(
            [pscustomobject]@{ Action = 'read'; Text = 'Ctrl+Alt+V'; Active = $true; Reason = '' }
            [pscustomobject]@{ Action = 'stop'; Text = 'Ctrl+Shift+Q'; Active = $false; Reason = 'in-use' }
        )
        $t = Get-DiagnosticText -Version '1.2.0' -Engines @{ es = 'qwen'; en = 'piper' } -HotkeyReport $report `
            -LogTail @("error en $env:USERPROFILE\algo")
        $t | Should -Match 'Yomika-Voice 1.2.0'
        $t | Should -Match 'Motores: es=qwen, en=piper'
        $t | Should -Match 'stop: Ctrl\+Shift\+Q \(in-use\)'
        $t | Should -Not -Match ([regex]::Escape($env:USERPROFILE))
    }
}

Describe 'Calendario del aviso de versiones' {
    It 'Test-UpdateCheckDue: nunca consultado, hace <Horas> h, futuro' -ForEach @(
        @{ Ultima = $null; Horas = 0; Esperado = $true }
        @{ Ultima = '2026-11-07T10:00:00Z'; Horas = 2; Esperado = $false }
        @{ Ultima = '2026-11-06T10:00:00Z'; Horas = 25; Esperado = $true }
        @{ Ultima = '2026-11-08T10:00:00Z'; Horas = 0; Esperado = $true }
        @{ Ultima = 'basura'; Horas = 0; Esperado = $true }
    ) {
        $ahora = [datetime]::Parse('2026-11-07T12:00:00Z', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal)
        Test-UpdateCheckDue -LastCheckUtc $Ultima -NowUtc $ahora -Hours 24 | Should -Be $Esperado
    }

    It 'el estado se guarda y se lee, y un archivo roto da el estado vacio' {
        $f = Join-Path $TestDrive 'act.json'
        $s = Read-UpdateState -Path $f
        $s.LastCheckUtc | Should -BeNullOrEmpty
        $s.LastCheckUtc = [datetime]::UtcNow
        $s.NotifiedVersion = 'v9.9.9'
        Write-UpdateState -Path $f -State $s
        $r = Read-UpdateState -Path $f
        $r.NotifiedVersion | Should -BeExactly 'v9.9.9'
        [Math]::Abs(($r.LastCheckUtc - $s.LastCheckUtc).TotalSeconds) | Should -BeLessThan 2
        Set-Content -LiteralPath $f -Value '{ no es json'
        (Read-UpdateState -Path $f).NotifiedVersion | Should -BeExactly ''
    }
}

Describe 'Una estrella en GitHub, una sola vez' {
    BeforeEach {
        $script:archivoApoyo = Join-Path $TestDrive ('apoyo_' + [guid]::NewGuid().ToString('n') + '.json')
    }

    It 'sin archivo, nada de uso y nunca se mostro' {
        $e = Read-SupportState -Path $script:archivoApoyo
        $e.Uses | Should -Be 0
        @($e.Days).Count | Should -Be 0
        $e.Shown | Should -BeFalse
        Test-SupportPromptDue -State $e | Should -BeFalse
    }

    It 'no toca con muchas lecturas en un solo dia' {
        $e = Read-SupportState -Path $script:archivoApoyo
        $dia = [DateTime]'2026-11-30T10:00:00'
        for ($i = 0; $i -lt 40; $i++) { [void](Add-SupportUse -State $e -Now $dia) }
        $e.Uses | Should -Be 40
        @($e.Days).Count | Should -Be 1
        Test-SupportPromptDue -State $e | Should -BeFalse
    }

    It 'toca con 20 lecturas en 3 dias, y se guarda y se lee igual' {
        $e = Read-SupportState -Path $script:archivoApoyo
        foreach ($d in 0..2) { for ($i = 0; $i -lt 7; $i++) { [void](Add-SupportUse -State $e -Now ([DateTime]'2026-11-28').AddDays($d)) } }
        Test-SupportPromptDue -State $e | Should -BeTrue
        Write-SupportState -Path $script:archivoApoyo -State $e
        $otra = Read-SupportState -Path $script:archivoApoyo
        $otra.Uses | Should -Be 21
        @($otra.Days) | Should -Be @('2026-11-28', '2026-11-29', '2026-11-30')
        Test-SupportPromptDue -State $otra | Should -BeTrue
    }

    It 'despues de mostrarse no vuelve a tocar' {
        $e = @{ Uses = 100; Days = @('a', 'b', 'c'); Shown = $true }
        Test-SupportPromptDue -State $e | Should -BeFalse
        Write-SupportState -Path $script:archivoApoyo -State $e
        (Read-SupportState -Path $script:archivoApoyo).Shown | Should -BeTrue
    }

    It 'guarda como mucho diez dias' {
        $e = @{ Uses = 0; Days = @(); Shown = $false }
        foreach ($d in 0..14) { [void](Add-SupportUse -State $e -Now ([DateTime]'2026-11-01').AddDays($d)) }
        @($e.Days).Count | Should -Be 10
        @($e.Days)[9] | Should -Be '2026-11-15'
    }

    It 'un archivo roto se ignora' {
        [IO.File]::WriteAllText($script:archivoApoyo, '{ roto')
        (Read-SupportState -Path $script:archivoApoyo).Uses | Should -Be 0
    }

    It 'el clic abre la pagina del repositorio, el globo sale sin nada sonando y cada lectura cuenta' {
        Get-RepoUrl | Should -Be 'https://github.com/DuqueOM/yomika-voice'
        $d = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\read_aloud_daemon.ps1'), [Text.Encoding]::UTF8)
        $p = [regex]::Match($d, '(?s)function Step-SupportPrompt \{.*?\n\}').Value
        $p | Should -Match '\$state\.IsPlaying'
        $p | Should -Match '\$script:apoyo\.Shown = \$true'
        $p.IndexOf('Write-SupportState') | Should -BeLessThan $p.IndexOf('ShowBalloonTip')
        $d | Should -Match "(?s)Add_BalloonTipClicked\(\{\s+if \(\`$script:ultimoGlobo -eq 'apoyo'\) \{.*?Start-Process \(Get-RepoUrl\)"
        $s = [regex]::Match($d, '(?s)function Start-Speaking \{.*?\n\}').Value
        $s | Should -Match 'Register-SupportUse'
        $t = [regex]::Match($d, '(?s)function Start-TranslationRequest \{.*?\n\}').Value
        $t | Should -Match 'Register-SupportUse'
        $d | Should -Match '(?s)\$timer\.Add_Tick\(\{\s+Step-UpdateCheck\s+Step-AutoUpdate\s+Step-SupportPrompt'
    }
}
