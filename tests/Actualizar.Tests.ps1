#
# Actualizar.Tests.ps1
# Actualizar solo (UpdateAuto, 1.5.4): como se actualiza cada copia (el
# instalador sin ventanas, o git en una copia del repositorio), cuando se
# aplica, el ajuste en el panel, el instalador que vuelve a abrir Yomika-Voice y
# Update-GitCheckout con repositorios de git de verdad en TestDrive.

BeforeAll {
    $raiz = Split-Path -Parent $PSScriptRoot
    . (Join-Path $raiz 'lib\ReadAloud.Update.ps1')
    $script:daemonA = [IO.File]::ReadAllText((Join-Path $raiz 'read_aloud_daemon.ps1'), [Text.Encoding]::UTF8)
    $script:ajA = [IO.File]::ReadAllText((Join-Path $raiz 'lib\ReadAloud.Settings.ps1'), [Text.Encoding]::UTF8)
    $script:issA = [IO.File]::ReadAllText((Join-Path $raiz 'instalador\read_aloud.iss'), [Text.Encoding]::UTF8)
    $script:hayGit = $null -ne (Get-Command git -ErrorAction SilentlyContinue)
}

Describe 'El archivo VERSION' {
    It 'tiene un numero de version: vacio, la app diria 0.0.0 y se actualizaria sin parar' {
        [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'VERSION')).Trim() | Should -Match '^\d+\.\d+\.\d+(-[0-9A-Za-z.]+)?$'
    }
}

Describe 'Como se actualiza cada copia' {
    It 'una carpeta con .git es una copia del repositorio; sin el, una instalacion' {
        $c = Join-Path $TestDrive 'copia'; New-Item -ItemType Directory -Path (Join-Path $c '.git') -Force | Out-Null
        $i = Join-Path $TestDrive 'instalada'; New-Item -ItemType Directory -Path $i -Force | Out-Null
        Get-AutoUpdateKind -Root $c | Should -BeExactly 'git'
        Get-AutoUpdateKind -Root $i | Should -BeExactly 'installer'
        # Un worktree tiene .git como archivo.
        $w = Join-Path $TestDrive 'worktree'; New-Item -ItemType Directory -Path $w -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $w '.git'), 'gitdir: x')
        Get-AutoUpdateKind -Root $w | Should -BeExactly 'git'
    }

    It 'el instalador corre sin ventanas, sin reiniciar Windows y avisado de que es automatico' {
        $a = Get-SilentInstallArguments
        foreach ($x in '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/AUTOACTUALIZAR=1') { $a | Should -Match ([regex]::Escape($x)) }
    }

    It 'se aplica solo sin nada sonando, sin traduccion a medias, con los ajustes cerrados y tras un minuto' {
        Test-ReadyToApplyUpdate -IsPlaying $false -TranslationBusy $false -SettingsOpen $false -IdleSeconds 61 | Should -BeTrue
        Test-ReadyToApplyUpdate -IsPlaying $true -TranslationBusy $false -SettingsOpen $false -IdleSeconds 600 | Should -BeFalse
        Test-ReadyToApplyUpdate -IsPlaying $false -TranslationBusy $true -SettingsOpen $false -IdleSeconds 600 | Should -BeFalse
        Test-ReadyToApplyUpdate -IsPlaying $false -TranslationBusy $false -SettingsOpen $true -IdleSeconds 600 | Should -BeFalse
        Test-ReadyToApplyUpdate -IsPlaying $false -TranslationBusy $false -SettingsOpen $false -IdleSeconds 30 | Should -BeFalse
    }

    It 'pedida a mano se aplica enseguida, salvo que se este instalando algo' {
        $no = @{ IsPlaying = $true; TranslationBusy = $true; SettingsOpen = $true; IdleSeconds = 0 }
        Test-ReadyToApplyUpdate @no | Should -BeFalse
        Test-ReadyToApplyUpdate @no -Manual $true | Should -BeTrue
        Test-ReadyToApplyUpdate @no -Manual $true -Installing $true | Should -BeFalse
    }

    It 'actualizaciones.json guarda que se pidio a mano, para abrir Acerca de al volver' {
        $p = Join-Path $TestDrive 'manual.json'
        Write-UpdateState -Path $p -State @{ LastRunVersion = '1.7.1'; ShowAbout = $true }
        (Read-UpdateState -Path $p).ShowAbout | Should -BeTrue
        Write-UpdateState -Path $p -State @{ LastRunVersion = '1.7.1' }
        (Read-UpdateState -Path $p).ShowAbout | Should -BeFalse
        $script:daemonA | Should -Match "(?s)\`$script:estadoActualizaciones\.ShowAbout = \`$false.*?Show-SettingsWindow -Mostrar -Pagina 'acerca'"
    }

    It 'actualizaciones.json guarda la version con la que arranco la vez anterior' {
        $p = Join-Path $TestDrive 'actualizaciones.json'
        Write-UpdateState -Path $p -State @{ LastCheckUtc = [DateTime]::UtcNow; NotifiedVersion = 'v1.5.3'; LastRunVersion = '1.5.3' }
        (Read-UpdateState -Path $p).LastRunVersion | Should -BeExactly '1.5.3'
        (Read-UpdateState -Path (Join-Path $TestDrive 'no.json')).LastRunVersion | Should -BeExactly ''
    }

    It 'el instalador se intenta como mucho dos veces por version; una version nueva empieza de cero' {
        $e = @{ LastCheckUtc = $null; NotifiedVersion = ''; LastRunVersion = '1.5.4'; AutoVersion = ''; AutoAttempts = 0 }
        Test-AutoInstallAllowed -State $e -Version 'v1.6.0' | Should -BeTrue
        Add-AutoInstallAttempt -State $e -Version 'v1.6.0'
        Test-AutoInstallAllowed -State $e -Version 'v1.6.0' | Should -BeTrue
        Add-AutoInstallAttempt -State $e -Version 'v1.6.0'
        $e.AutoAttempts | Should -Be 2
        Test-AutoInstallAllowed -State $e -Version 'v1.6.0' | Should -BeFalse
        Test-AutoInstallAllowed -State $e -Version 'v1.6.1' | Should -BeTrue
        Add-AutoInstallAttempt -State $e -Version 'v1.6.1'
        $e.AutoVersion | Should -BeExactly 'v1.6.1'
        $e.AutoAttempts | Should -Be 1
        # Se guarda en actualizaciones.json.
        $p = Join-Path $TestDrive 'intentos.json'
        Write-UpdateState -Path $p -State $e
        $l = Read-UpdateState -Path $p
        $l.AutoVersion | Should -BeExactly 'v1.6.1'
        $l.AutoAttempts | Should -Be 1
        (Read-UpdateState -Path (Join-Path $TestDrive 'no.json')).AutoAttempts | Should -Be 0
    }
}

Describe 'Update-GitCheckout, con repositorios de verdad' -Skip:(-not (Get-Command git -ErrorAction SilentlyContinue)) {
    BeforeAll {
        # En 5.1, con 'Stop', un aviso de git por stderr (core.autocrlf del
        # equipo) cortaria la prueba: aqui solo importa lo que queda hecho.
        function Invoke-G {
            param([string]$Dir)
            $ErrorActionPreference = 'Continue'
            $args2 = @('-C', $Dir, '-c', 'user.name=prueba', '-c', 'user.email=prueba@example.org', '-c', 'commit.gpgsign=false', '-c', 'core.hooksPath=NUL', '-c', 'core.autocrlf=false') + $args
            & git @args2 2>&1 | Out-Null
        }
        function New-Origen {
            # Un origen con main y VERSION 1.0.0, y una copia clonada.
            $ErrorActionPreference = 'Continue'
            $base = Join-Path $TestDrive ('g' + [guid]::NewGuid().ToString('N').Substring(0, 6))
            $origen = Join-Path $base 'origen'
            New-Item -ItemType Directory -Path $origen -Force | Out-Null
            & git -c core.autocrlf=false -C $origen init --quiet -b main 2>&1 | Out-Null
            [IO.File]::WriteAllText((Join-Path $origen 'VERSION'), "1.0.0`n")
            Invoke-G $origen add VERSION
            Invoke-G $origen commit --quiet -m uno
            $copia = Join-Path $base 'copia'
            & git -c core.autocrlf=false clone --quiet $origen $copia 2>&1 | Out-Null
            Invoke-G $copia config core.autocrlf false
            return @{ Origen = $origen; Copia = $copia }
        }
        function Add-Version { param([string]$Dir, [string]$V) [IO.File]::WriteAllText((Join-Path $Dir 'VERSION'), "$V`n"); Invoke-G $Dir add VERSION; Invoke-G $Dir commit --quiet -m $V }
    }

    It 'al dia: no cambia nada' {
        $r = New-Origen
        $u = Update-GitCheckout -Root $r.Copia
        $u.Ok | Should -BeTrue
        $u.Changed | Should -BeFalse
    }

    It 'atras: avanza con --ff-only y dice la version nueva' {
        $r = New-Origen
        Add-Version $r.Origen '1.1.0'
        $u = Update-GitCheckout -Root $r.Copia
        $u.Ok | Should -BeTrue
        $u.Changed | Should -BeTrue
        $u.Version | Should -BeExactly '1.1.0'
        ([IO.File]::ReadAllText((Join-Path $r.Copia 'VERSION'))).Trim() | Should -BeExactly '1.1.0'
    }

    It 'con cambios sin guardar no toca nada; lo que no se versiona no cuenta' {
        $r = New-Origen
        Add-Version $r.Origen '1.1.0'
        [IO.File]::WriteAllText((Join-Path $r.Copia 'local.txt'), 'sin versionar')
        (Update-GitCheckout -Root $r.Copia).Changed | Should -BeTrue
        Add-Version $r.Origen '1.2.0'
        [IO.File]::WriteAllText((Join-Path $r.Copia 'VERSION'), "9.9.9`n")
        $u = Update-GitCheckout -Root $r.Copia
        $u.Ok | Should -BeFalse
        $u.Message | Should -Match 'cambios'
        ([IO.File]::ReadAllText((Join-Path $r.Copia 'VERSION'))).Trim() | Should -BeExactly '9.9.9'
    }

    It 'en otra rama, o con commits propios, no toca nada' {
        $r = New-Origen
        Add-Version $r.Origen '1.1.0'
        Invoke-G $r.Copia checkout --quiet -b otra
        (Update-GitCheckout -Root $r.Copia).Message | Should -Match 'rama otra'
        Invoke-G $r.Copia checkout --quiet main
        Add-Version $r.Copia '1.0.1-mio'
        $u = Update-GitCheckout -Root $r.Copia
        $u.Ok | Should -BeFalse
        $u.Message | Should -Match 'commits'
    }
}

Describe 'Actualizar solo en el proceso residente' {
    It 'busca con Actualizar solo o con el aviso, y con Actualizar solo prepara la version nueva' {
        $f = [regex]::Match($script:daemonA, '(?s)function Step-UpdateCheck \{.*?\n\}').Value
        $f | Should -Match 'if \(-not \(\[bool\]\$settings\.UpdateAuto -or \[bool\]\$settings\.UpdateCheck\)\) \{ return \}'
        $f | Should -Match '(?s)if \(\[bool\]\$settings\.UpdateAuto -and \$autoPermitida\) \{\s+Start-AutoUpdate -Release \$release'
        # Con el instalador, tras el tope de intentos de una version, solo se avisa.
        $f | Should -Match 'Test-AutoInstallAllowed -State \$script:estadoActualizaciones -Version'
    }

    It 'anota cada intento antes de correr el instalador' {
        $g = [regex]::Match($script:daemonA, '(?s)function Step-AutoUpdate \{.*?\n\}').Value
        $g.IndexOf('Add-AutoInstallAttempt') | Should -BeGreaterThan 0
        $g.IndexOf('Add-AutoInstallAttempt') | Should -BeLessThan $g.IndexOf('Get-SilentInstallArguments')
    }

    It 'con Actualizar solo busca cada vez que se abre Yomika-Voice' {
        $script:daemonA | Should -Match 'if \(-not \[bool\]\$settings\.UpdateAuto -and -not \(Test-UpdateCheckDue'
    }

    It 'en una copia de git pone al dia con git y se reinicia; si no, baja y comprueba el instalador' {
        $f = [regex]::Match($script:daemonA, '(?s)function Start-AutoUpdate \{.*?\n\}').Value
        $f | Should -Match 'Get-AutoUpdateKind -Root \$paths\.Root'
        $f | Should -Match 'Update-GitCheckout -Root \$raiz'
        $f | Should -Match 'Save-ReleaseInstaller -Asset \$a'
        $g = [regex]::Match($script:daemonA, '(?s)function Step-AutoUpdate \{.*?\n\}').Value
        $g | Should -Match 'Test-ReadyToApplyUpdate'
        $g | Should -Match "Restart-Lector -Motivo"
        $g | Should -Match 'Start-Process -FilePath \(\[string\]\$u\.Result\.Path\) -ArgumentList \(Get-SilentInstallArguments\)'
        $script:daemonA | Should -Match "(?s)Step-UpdateCheck\s+Step-AutoUpdate"
    }

    It 'al arrancar con otra version, un globo lo dice, una vez' {
        $script:daemonA | Should -Match '\$script:estadoActualizaciones\.LastRunVersion -ne \$versionActual'
    }
}

Describe 'Actualizar solo en el panel de ajustes' {
    It 'Si/No guardado en UpdateAuto; con Si se oculta el aviso de antes' {
        $script:ajA | Should -Match '<CheckBox [^>]*Tag="ActualizarSolo"'
        $script:ajA | Should -Match "ActualizarSolo = @\{ Clave = 'UpdateAuto'; Tipo = 'bool'; Aplicar = \{ param\(\`$v\) Update-ActualizarFila \} \}"
        $script:ajA | Should -Match '(?s)x:Name="AvisoUpdateFila".*?Tag="AvisoUpdate"'
        $f = [regex]::Match($script:ajA, '(?s)function Update-ActualizarFila \{.*?\n\}').Value
        $f | Should -Match "Get-Visibilidad \(-not \[bool\]\`$settings\.UpdateAuto\)"
    }

    It 'en una copia de git, Descargar e instalar no corre el instalador' {
        $f = [regex]::Match($script:ajA, '(?s)\$aj\.BtnInstalarUpdate\.Add_Click\(\{.*?\n\}\)').Value
        $f.IndexOf("Get-AutoUpdateKind -Root `$paths.Root") | Should -BeGreaterThan 0
        $f.IndexOf("Get-AutoUpdateKind -Root `$paths.Root") | Should -BeLessThan $f.IndexOf('Save-ReleaseInstaller')
    }

    It 'viene activado de fabrica' {
        . (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib\ReadAloud.Core.ps1')
        (Get-ReadAloudSettings -Paths @{ SettingsFile = ''; LocalSettingsFile = ''; UserSettingsFile = (Join-Path $TestDrive 'no.json') }).UpdateAuto | Should -BeTrue
    }
}

Describe 'Instalacion silenciosa sin Visual C++' {
    It 'Actualizar solo no corre el instalador sin ventanas; con Visual C++, si' {
        $e = @{ AutoVersion = ''; AutoAttempts = 0; Damaged = $false }
        Test-AutoInstallAllowed -State $e -Version 'v1.6.0' -VcRuntime $false | Should -BeFalse
        Test-AutoInstallAllowed -State $e -Version 'v1.6.0' -VcRuntime $true | Should -BeTrue
        $script:daemonA | Should -Match 'Test-AutoInstallAllowed .+ -VcRuntime \(Test-VcRuntime\)'
        $script:ajA | Should -Match 'Test-AutoInstallAllowed .+ -VcRuntime \(Test-VcRuntime\)'
    }

    It 'el instalador para antes de cerrar el lector y de copiar nada' {
        $f = [regex]::Match($script:issA, '(?s)function PrepareToInstall.*?\nend;').Value
        $f | Should -Match "if WizardSilent and not HayVisualC then\s+begin\s+Result := CustomMessage\('SilentNoVc'\);\s+Exit;"
        $f.IndexOf('HayVisualC') | Should -BeLessThan $f.IndexOf('cerrar_read_aloud')
        foreach ($i in 'es', 'en') { $script:issA | Should -Match "(?m)^$i\.SilentNoVc=.*vc_redist" }
    }

    It 'mira las mismas bibliotecas que Test-VcRuntime' {
        $core = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'lib\ReadAloud.Core.ps1'))
        $f = [regex]::Match($core, '(?s)function Test-VcRuntime \{.*?\n\}').Value
        $ps = @([regex]::Matches($f, "'(\w+\.dll)'") | ForEach-Object { $_.Groups[1].Value })
        $g = [regex]::Match($script:issA, '(?s)function HayVisualC.*?\nend;').Value
        $ps.Count | Should -Be 3
        @([regex]::Matches($g, '\{sys\}\\(\w+\.dll)') | ForEach-Object { $_.Groups[1].Value }) | Should -Be $ps
    }

    It 'un fallo de setup.ps1 no sale con 0' {
        $script:issA | Should -Match 'if Ok then CodigoDeSetup := Codigo else CodigoDeSetup := 1;'
        $script:issA | Should -Match '(?s)function GetCustomSetupExitCode: Integer;.*?102.*?101'
    }
}

Describe 'El instalador vuelve a abrir Yomika-Voice tras actualizarse solo' {
    It 'con /AUTOACTUALIZAR=1, aunque corra en silencio' {
        $script:issA | Should -Match "ExpandConstant\('\{param:AUTOACTUALIZAR\|0\}'\) = '1'"
        # Despues de setup.ps1 (CurStepChanged), no en [Run]: [Run] corre antes
        # de ssPostInstall y el lector arrancaba sin lo que setup.ps1 instala.
        $script:issA | Should -Not -Match 'Check: EsActualizacionAutomatica'
        $despues = $script:issA.Substring($script:issA.IndexOf("if CurStep = ssPostInstall then"))
        $despues.IndexOf('setup.ps1') | Should -BeGreaterThan -1
        $despues.IndexOf('if EsActualizacionAutomatica then') | Should -BeGreaterThan $despues.IndexOf('setup.ps1')
        $despues | Should -Match "iniciar_read_aloud\.vbs'\) \+ '`"',\s+ExpandConstant\('\{app\}'\), SW_HIDE, ewNoWait"
        # La casilla del asistente sigue sin abrir nada en silencio.
        $script:issA | Should -Match 'Description: "\{cm:RunNow\}"; Flags: postinstall nowait skipifsilent'
    }
}

Describe 'Otro Yomika-Voice abierto de otra carpeta (P3)' {
    BeforeAll {
        . (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib\ReadAloud.Update.ps1')
    }
    It 'encuentra el lector de otra carpeta' {
        $lineas = @(
            '"C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -File "C:\Viejo\Read Aloud\read_aloud_daemon.ps1"',
            'powershell.exe -File C:\Otra\cosa.ps1'
        )
        Find-OtherReaderRoot -Root 'C:\Nuevo\Read Aloud' -CommandLines $lineas | Should -Be 'C:\Viejo\Read Aloud'
    }
    It 'no cuenta el de la misma carpeta, aunque cambien las mayusculas o la barra final' {
        $lineas = @('powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "c:\nuevo\read aloud\read_aloud_daemon.ps1"')
        Find-OtherReaderRoot -Root 'C:\Nuevo\Read Aloud\' -CommandLines $lineas | Should -Be ''
    }
    It 'sin comillas y sin procesos' {
        Find-OtherReaderRoot -Root 'C:\A' -CommandLines @('powershell.exe -File C:\B\read_aloud_daemon.ps1 -Verbose') | Should -Be 'C:\B'
        Find-OtherReaderRoot -Root 'C:\A' -CommandLines @() | Should -Be ''
        Find-OtherReaderRoot -Root 'C:\A' -CommandLines @($null) | Should -Be ''
    }
    It 'el lector avisa solo si el otro es de otra carpeta, y despues sale' {
        $daemon = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'read_aloud_daemon.ps1'))
        $bloque = $daemon.Substring($daemon.IndexOf('if (-not $mutexCreated) {'))
        $bloque = $bloque.Substring(0, $bloque.IndexOf('exit 0'))
        $bloque | Should -Match 'Find-OtherReaderRoot -Root \$paths\.Root'
        $bloque | Should -Match 'if \(\$otra\)'
        $bloque | Should -Match 'MessageBox\]::Show'
    }
}
