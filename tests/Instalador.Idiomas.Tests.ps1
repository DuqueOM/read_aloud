# Los idiomas en el asistente y en Ajustes (ADR 0018, parte 7).

BeforeAll {
    $raiz = Split-Path -Parent $PSScriptRoot
    . (Join-Path $raiz 'lib\ReadAloud.Core.ps1')
    . (Join-Path $raiz 'lib\ReadAloud.Languages.ps1')
    . (Join-Path $raiz 'lib\ReadAloud.Dictionary.ps1')
    $script:catalogo = Import-LanguageCatalog -Path (Join-Path $raiz 'config\idiomas.psd1')
    $script:iss = [IO.File]::ReadAllText((Join-Path $raiz 'instalador\read_aloud.iss'), [Text.Encoding]::UTF8)
    $script:setup = [IO.File]::ReadAllText((Join-Path $raiz 'setup.ps1'))
    $script:ajustes = [IO.File]::ReadAllText((Join-Path $raiz 'lib\ReadAloud.Settings.ps1'), [Text.Encoding]::UTF8)
}

Describe 'Las casillas de idiomas del asistente' {
    It 'hay una por cada idioma del catalogo, con su tamano y su texto en los dos idiomas' {
        foreach ($codigo in $script:catalogo.Codigos) {
            $linea = [regex]::Match($script:iss, "(?m)^Name: ""lang_$codigo"";.*$").Value
            $linea | Should -Not -BeNullOrEmpty -Because $codigo

            $todo = $codigo -ne 'es' -and $codigo -ne 'en'
            $info = Get-LanguageDownloadInfo -Catalog $script:catalogo -Lang $codigo -Translation $todo -Dictionary $todo
            $linea | Should -Match ("ExtraDiskSpaceRequired: {0}\b" -f $info.Bytes) -Because $codigo

            $nombre = [regex]::Match($linea, 'Description: "\{cm:(\w+)\}"').Groups[1].Value
            foreach ($i in 'es', 'en') { $script:iss | Should -Match "(?m)^$i\.$nombre=.+" -Because "$i.$nombre" }
        }
    }

    It 'los MB que dice cada casilla son los del catalogo' {
        $fr = Get-LanguageDownloadInfo -Catalog $script:catalogo -Lang 'fr'
        $voz = [int][Math]::Round($fr.Bytes / 1e6)
        $traduccion = [int][Math]::Round((@(Get-TranslationPieces -Catalog $script:catalogo -Lang 'fr' | ForEach-Object { $_.Bytes }) | Measure-Object -Sum).Sum / 1e6)
        $dicc = (@(Get-DictionaryPieces -Catalog $script:catalogo | Where-Object { $_.Pair -and ($_.Pair -split '-') -contains 'fr' } | ForEach-Object { $_.Bytes }) | Measure-Object -Sum).Sum
        $linea = [regex]::Match($script:iss, '(?m)^es\.LangFr=.+$').Value
        $linea | Should -Match "voz $voz MB"
        $linea | Should -Match "traducci.n $traduccion MB"
        $linea | Should -Match ("diccionario {0} MB" -f [int][Math]::Round($dicc / 1e6))
    }

    It 'el tipo de instalacion del resumen sale en el idioma del asistente' {
        $iss = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\instalador\read_aloud.iss'), [Text.Encoding]::UTF8)
        $iss | Should -Match 'Description: "\{cm:TipoElegido\}"; Flags: iscustom'
        $iss | Should -Match '(?m)^es\.TipoElegido=Personalizada'
        $iss | Should -Match '(?m)^en\.TipoElegido=Custom'
    }

    It 'el espanol es fijo, el ingles viene marcado y los demo no' {
        $script:iss | Should -Match '(?m)^Name: "lang_es";.*Flags: fixed'
        $script:iss | Should -Match '(?m)^Name: "lang_en";.*Types: custom'
        foreach ($codigo in $script:catalogo.Codigos) {
            if ((Get-LanguageStatus -Catalog $script:catalogo -Lang $codigo) -ne 'demo') { continue }
            [regex]::Match($script:iss, "(?m)^Name: ""lang_$codigo"";.*$").Value | Should -Not -Match 'Types:'
        }
    }

    It 'al actualizar no se preguntan ni se pasan, para no deshacer lo de Ajustes' {
        $script:iss | Should -Match 'Result := \(PageID = wpSelectComponents\) and not InstalacionNueva\(WizardDirValue\);'
        $f = [regex]::Match($script:iss, '(?s)function ArgumentosIdiomas: String;.*?\r?\nend;').Value
        $f | Should -Match "if not InstalacionNueva\(ExpandConstant\('\{app\}'\)\) then Exit;"
        $f | Should -Match "-Languages "
        $f | Should -Match "-UiLanguage ' \+ ActiveLanguage"
    }

    It 'se decide antes de crear la carpeta de datos y llega a setup.ps1' {
        $paso = [regex]::Match($script:iss, '(?s)procedure CurStepChanged.*?\r?\nend;').Value
        $paso.IndexOf('Idiomas := ArgumentosIdiomas;') | Should -BeGreaterThan 0
        $paso.IndexOf('Idiomas := ArgumentosIdiomas;') | Should -BeLessThan $paso.IndexOf('ForceDirectories')
        $paso | Should -Match 'ArgumentosDePiezas \+ Idiomas,'
    }

    It 'la voz de cada idioma y quitar un idioma tienen su paso' {
        $pasos = @($script:catalogo.Codigos | ForEach-Object { "voz_$_" }) + 'quitar_idioma'
        foreach ($c in $pasos) {
            foreach ($i in 'es', 'en') { $script:iss | Should -Match "(?m)^$i\.Step_$c=.+" -Because "$i $c" }
        }
    }
}

Describe 'El idioma del asistente como idioma de la aplicacion' {
    It 'se guarda si no hay ninguno puesto' {
        Get-UiLanguageToSave -Settings @{ Language = 'auto' } -UserSettings @{} -UiLanguage 'en' | Should -Be 'en'
        Get-UiLanguageToSave -Settings @{ Language = '' } -UserSettings @{} -UiLanguage 'ES' | Should -Be 'es'
    }

    It 'no pisa lo que la persona eligio, ni acepta otra cosa que es y en' {
        Get-UiLanguageToSave -Settings @{ Language = 'auto' } -UserSettings @{ Language = 'auto' } -UiLanguage 'en' | Should -Be ''
        Get-UiLanguageToSave -Settings @{ Language = 'es' } -UserSettings @{} -UiLanguage 'en' | Should -Be ''
        Get-UiLanguageToSave -Settings @{ Language = 'auto' } -UserSettings @{} -UiLanguage 'fr' | Should -Be ''
        Get-UiLanguageToSave -Settings @{ Language = 'auto' } -UserSettings @{} -UiLanguage '' | Should -Be ''
    }

    It 'setup.ps1 tiene -UiLanguage y lo guarda como Language' {
        $script:setup | Should -Match '\[string\]\$UiLanguage'
        $script:setup | Should -Match "Save-UserSetting -Paths \`$paths -Name 'Language' -Value \`$idiomaApp"
    }
}

Describe 'Lo que baja agregar un idioma' {
    It 'la voz sola, o tambien la traduccion y el diccionario si estan instalados' {
        $voz = Get-LanguageDownloadInfo -Catalog $script:catalogo -Lang 'fr'
        $todo = Get-LanguageDownloadInfo -Catalog $script:catalogo -Lang 'fr' -Translation $true -Dictionary $true
        $voz.Bytes | Should -BeGreaterThan 60000000
        $todo.Bytes | Should -BeGreaterThan ($voz.Bytes + 60000000)
        @($todo.Licenses).Count | Should -BeGreaterThan 1
    }

    It 'del ingles, solo la voz: su traduccion y su diccionario son los de siempre' {
        $voz = Get-LanguageDownloadInfo -Catalog $script:catalogo -Lang 'en'
        $todo = Get-LanguageDownloadInfo -Catalog $script:catalogo -Lang 'en' -Translation $true -Dictionary $true
        $todo.Bytes | Should -Be $voz.Bytes
    }
}

Describe 'Las voces de un idioma sin voz alta' {
    It 'la francesa media se ofrece; la media de un idioma con alta, no' {
        $v = @(Select-VisibleVoice -Names @('es_MX-claude-high', 'es_ES-davefx-medium', 'fr_FR-siwis-medium'))
        $v | Should -Contain 'fr_FR-siwis-medium'
        $v | Should -Not -Contain 'es_ES-davefx-medium'
    }
}

Describe 'La seccion de idiomas de Ajustes' {
    It 'tiene el principal, el segundo y las filas de los idiomas' {
        foreach ($n in 'SegundoFila', 'BtnAgregarIdioma', 'IdiomasNuevos', 'IdiomasFilas', 'IdiomasNota') {
            $script:ajustes | Should -Match "x:Name=""$n""" -Because $n
        }
        foreach ($n in 'Principal', 'Segundo') { $script:ajustes | Should -Match "<ComboBox Tag=""$n"">" -Because $n }
        $script:ajustes | Should -Match "Principal\s+= @\{ Clave = 'MainLanguage'"
        $script:ajustes | Should -Match "Segundo\s+= @\{ Clave = 'SecondLanguage'"
    }

    It 'agrega y quita con setup.ps1 en segundo plano, con confirmacion, y reinicia' {
        $f = [regex]::Match($script:ajustes, '(?s)function Start-CambioDeIdioma \{.*?\r?\n\}').Value
        $f | Should -Match "'YesNo'"
        $f | Should -Match '-AddLanguage'
        $f | Should -Match '-RemoveLanguage'
        $f | Should -Match '-NoStartupPrompt'
        $f | Should -Match '-WindowStyle Hidden'
        $script:ajustes | Should -Match "Restart-Lector -Motivo 'el cambio de idiomas'"
    }

    It 'prepara la voz de alta calidad con setup.ps1 -AddQwenVoice, con confirmacion' {
        $f = [regex]::Match($script:ajustes, '(?s)function Start-VozAlta \{.*?\r?\n\}').Value
        $f | Should -Match "'YesNo'"
        $f | Should -Match '-AddQwenVoice'
        $f | Should -Match 'Start-SetupDeVoz'
        $run = [regex]::Match($script:ajustes, '(?s)function Start-SetupDeVoz \{.*?\r?\n\}').Value
        $run | Should -Match '-WindowStyle Hidden'
        $run | Should -Match 'setup\.ps1'
    }

    It 'agrega una voz desde un archivo y crea otra desde una grabacion, con permiso' {
        $f = [regex]::Match($script:ajustes, '(?s)function Start-AgregarVoz \{.*?\r?\n\}').Value
        $f | Should -Match 'Get-VoiceImport'
        $f | Should -Match '-ImportVoice'
        $f = [regex]::Match($script:ajustes, '(?s)function Start-CrearVoz \{.*?\r?\n\}').Value
        foreach ($x in '-NewVoice', '-Recording', '-VoiceTitle', '-BaseModel') { $f | Should -Match $x -Because $x }
        [regex]::Match($script:ajustes, '(?s)function Update-CrearVoz \{.*?\r?\n\}').Value | Should -Match 'VozPermiso\.IsChecked'
    }

    It 'cada idioma ofrece la voz basica, la de alta calidad y las propias, y se puede renombrar' {
        $f = (@('Get-VocesDeIdioma', 'Update-PaginaIdioma') | ForEach-Object { [regex]::Match($script:ajustes, "(?s)function $_ \{.*?\r?\n\}").Value }) -join ' '
        foreach ($x in 'piper:', 'qwen:', 'Start-VozAlta', 'VoiceNames', "'propia'") { $f | Should -Match ([regex]::Escape($x)) -Because $x }
    }
}

Describe 'Lo que dice setup.ps1 al crear una voz de Qwen3-TTS' {
    BeforeAll {
        $ruta = Join-Path (Split-Path -Parent $PSScriptRoot) 'setup.ps1'
        $ast = [Management.Automation.Language.Parser]::ParseFile($ruta, [ref]$null, [ref]$null)
        foreach ($nombre in 'Invoke-SetupVoicePython', 'Invoke-SetupQwenVoiceScript') {
            $f = $ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $nombre }, $true)
            . ([scriptblock]::Create($f.Extent.Text))
        }
        $script:paths = @{ LibDir = [string]$TestDrive }
        $script:settings = @{ QwenMinFreeRamMB = 2400 }
        $script:ramLibre = 8000
        function Get-RamAvailableMiB { $script:ramLibre }
        # Un Python de mentira: avisos por la salida de error (uno vacio) y la linea del guion.
        foreach ($codigo in 0, 1) {
            $lineas = '@echo off', 'echo SoX could not be found! 1>&2', 'echo. 1>&2', 'echo Voz creada en alta-fr', "exit /b $codigo"
            [IO.File]::WriteAllLines((Join-Path $TestDrive "python_$codigo.cmd"), [string[]]$lineas)
        }
    }

    It 'si sale bien, solo dice que voz creo: ni avisos de librerias ni RemoteException' {
        $qwen = @{ Python = (Join-Path $TestDrive 'python_0.cmd'); HfHome = 'x'; BusyFile = '' }
        $dicho = (Invoke-SetupQwenVoiceScript -Qwen $qwen -Arguments @('--salida', 'y') 6>&1 | Out-String)
        $dicho | Should -Match 'Voz creada en alta-fr'
        $dicho | Should -Not -Match 'SoX'
        $dicho | Should -Not -Match 'RemoteException'
    }

    It 'si falla, se ven los avisos para saber por que, sin lineas vacias' {
        $qwen = @{ Python = (Join-Path $TestDrive 'python_1.cmd'); HfHome = 'x'; BusyFile = '' }
        $dicho = New-Object Collections.Generic.List[string]
        { Invoke-SetupQwenVoiceScript -Qwen $qwen -Arguments @('--salida', 'y') 6>&1 | ForEach-Object { $dicho.Add([string]$_) } } |
            Should -Throw '*No se pudo crear la voz (codigo 1)*'
        ($dicho -join "`n") | Should -Match 'SoX could not be found'
        ($dicho -join "`n") | Should -Not -Match 'RemoteException'
    }

    It 'con <libre> MB libres no abre el modelo, y lo dice' -ForEach @(@{ libre = 2399; dice = 'Falta memoria*2*400*' }, @{ libre = 0; dice = 'memoria hay libre' }) {
        $testigo = Join-Path $TestDrive 'abierto.txt'
        [IO.File]::WriteAllLines((Join-Path $TestDrive 'python_testigo.cmd'), [string[]]@('@echo off', "echo x> `"$testigo`"", 'exit /b 0'))
        $qwen = @{ Python = (Join-Path $TestDrive 'python_testigo.cmd'); HfHome = 'x'; BusyFile = '' }
        $script:ramLibre = $libre
        try {
            { Invoke-SetupQwenVoiceScript -Qwen $qwen -Arguments @('--salida', 'y') 6>&1 | Out-Null } | Should -Throw "*$dice*"
            (Invoke-SetupVoicePython -Qwen $qwen -Script 'servidor_qwen.py' -Arguments @()).Code | Should -Be 1
            Test-Path -LiteralPath $testigo | Should -BeFalse
            $script:ramLibre = 2400
            (Invoke-SetupVoicePython -Qwen $qwen -Script 'servidor_qwen.py' -Arguments @()).Code | Should -Be 0
            Test-Path -LiteralPath $testigo | Should -BeTrue
        } finally { $script:ramLibre = 8000; Remove-Item -LiteralPath $testigo -ErrorAction SilentlyContinue }
    }
}

Describe 'La pagina de avance del instalador' {
    # setup.ps1 reescribe el archivo de avance mientras el asistente lo lee.
    It 'si no puede leer el avance, deja en pantalla lo ultimo que leyo' {
        $iss = [IO.File]::ReadAllText((Join-Path $raiz 'instalador\read_aloud.iss')) -replace "`r", ''
        $bucle = [regex]::Match($iss, '(?s)while not FileExists\(ArchivoCodigo\) do\n    begin\n(.*?)\n    end;').Groups[1].Value
        $bucle | Should -Not -BeNullOrEmpty
        $antes = ($bucle -split 'if LoadStringsFromFile')[0]
        $antes | Should -Not -Match ':='
    }
}

Describe 'Lo que copia el instalador' {
    # La 1.6.0 salio sin config\idiomas: la linea de config no entraba en las
    # subcarpetas y, sin esos datos, no se reconoce bien el idioma del texto.
    It 'cada archivo de config y de lib llega a la instalacion' {
        $reglas = @([IO.File]::ReadAllLines((Join-Path $raiz 'instalador\read_aloud.iss')) | Where-Object { $_ -match '^Source: "\.\.\\([^"]+)"' } | ForEach-Object {
                [void]($_ -match '^Source: "\.\.\\([^"]+)"'); $origen = $Matches[1]
                $excluye = @($(if ($_ -match 'Excludes: "([^"]+)"') { $Matches[1] -split ',' }))
                [pscustomobject]@{ Carpeta = [string](Split-Path $origen); Nombre = (Split-Path $origen -Leaf); Excluye = $excluye; Dentro = $_ -match 'recursesubdirs' }
            })
        $faltan = @(foreach ($a in @(Get-ChildItem (Join-Path $raiz 'config'), (Join-Path $raiz 'lib') -Recurse -File)) {
                $relativo = $a.FullName.Substring($raiz.TrimEnd('\').Length + 1)
                if ($relativo -match '__pycache__' -or $a.Name -like '*.local.psd1') { continue }
                $carpeta = Split-Path $relativo
                $va = @($reglas | Where-Object { $r = $_
                        $a.Name -like $r.Nombre -and ($carpeta -eq $r.Carpeta -or ($r.Dentro -and $carpeta -like ($r.Carpeta + '\*'))) -and
                        -not @($r.Excluye | Where-Object { $_ -and $a.Name -like $_ }) })
                if (-not $va) { $relativo }
            })
        $faltan | Should -BeNullOrEmpty
    }
}
