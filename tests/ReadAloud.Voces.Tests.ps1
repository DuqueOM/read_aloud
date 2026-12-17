#
# ReadAloud.Voces.Tests.ps1
# Que voces de Piper ofrece el panel de ajustes y cuales instala setup.ps1.

BeforeAll {
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Core.ps1')
}

Describe 'Select-VisibleVoice' {
    BeforeAll {
        $instaladas = @('en_GB-cori-high', 'en_US-lessac-high', 'en_US-lessac-medium', 'es_MX-claude-high', 'es_MX-ald-medium')
    }

    It 'solo ofrece las de calidad alta cuando ninguna otra esta elegida' {
        $r = @(Select-VisibleVoice -Names $instaladas -Configured @('es_MX-claude-high', 'en_US-lessac-high'))
        $r | Should -Be @('en_GB-cori-high', 'en_US-lessac-high', 'es_MX-claude-high')
    }

    It 'una media que quedo de una version anterior no aparece junto a la alta' {
        $r = @(Select-VisibleVoice -Names $instaladas -Configured @('es_MX-claude-high', 'en_US-lessac-high'))
        $r -contains 'en_US-lessac-medium' | Should -BeFalse
    }

    It 'la voz elegida se ofrece aunque no sea de calidad alta' {
        $r = @(Select-VisibleVoice -Names $instaladas -Configured @('es_MX-ald-medium', 'en_US-lessac-high'))
        $r -contains 'es_MX-ald-medium' | Should -BeTrue
    }

    It 'sin voces instaladas no devuelve nada' {
        @(Select-VisibleVoice -Names @() -Configured @('es_MX-claude-high')).Count | Should -Be 0
    }
}

Describe 'setup.ps1' {
    BeforeAll {
        . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Languages.ps1')
        $texto = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\setup.ps1') -Raw -Encoding UTF8
        # Las voces que sabe instalar estan en config\idiomas.psd1 (ADR 0018).
        $catalogoIdiomas = Import-LanguageCatalog -Path (Join-Path $PSScriptRoot '..\config\idiomas.psd1')
        $catalogo = @((Get-PiperVoiceCatalog -Catalog $catalogoIdiomas).Keys)
    }

    It 'sabe instalar las dos voces que usa por defecto' {
        $ajustes = Get-ReadAloudSettings -Paths @{ SettingsFile = ''; LocalSettingsFile = ''; UserSettingsFile = 'C:\no\existe.json' }
        $catalogo -contains $ajustes.VoiceEs | Should -BeTrue
        $catalogo -contains $ajustes.VoiceEn | Should -BeTrue
    }

    It 'la inglesa por defecto es la alta, y la media esta para un equipo lento' {
        $catalogo -contains 'en_US-lessac-high' | Should -BeTrue
        $catalogo -contains 'en_US-lessac-medium' | Should -BeTrue
    }

    It 'lee el catalogo de voces de config\idiomas.psd1 y ya no tiene uno propio' {
        $texto | Should -Match "Import-LanguageCatalog -Path \(Join-Path \`$paths\.ConfigDir 'idiomas\.psd1'\)"
        $texto | Should -Match '\$voiceCatalog = Get-PiperVoiceCatalog -Catalog \$languageCatalog'
        $texto | Should -Match 'Set-FasterVoices -Map \(Get-FasterVoiceMap -Catalog \$languageCatalog\)'
        $texto | Should -Not -Match '\$voiceCatalog = @\{'
        $texto | Should -Not -Match 'piper-voices/resolve/'
    }

    It 'baja cada archivo de la direccion del catalogo' {
        $f = [regex]::Match($texto, '(?s)function Install-Voice \{.*?\n\}').Value
        $f | Should -Match 'Get-RemoteFile -Url \$v\.ModelUrl'
        $f | Should -Match 'Get-RemoteFile -Url \$v\.ConfigUrl'
    }

    It 'comprueba el sha256 antes de poner la voz, y vuelve a bajar una copia que no es la de la version' {
        $f = [regex]::Match($texto, '(?s)function Install-Voice \{.*?\n\}').Value
        $f.IndexOf('Test-VoiceFiles') | Should -BeGreaterThan 0
        $f.IndexOf('Test-VoiceFiles') | Should -BeLessThan $f.IndexOf('ya estaba instalada')
        $f.IndexOf('Get-FileSha256') | Should -BeLessThan $f.IndexOf('Move-Item')
        $f | Should -Match 'No se instala'
        $g = [regex]::Match($texto, '(?s)function Test-VoiceFiles \{.*?\n\}').Value
        $g | Should -Match 'JsonSha256'
        $g | Should -Match '\.Bytes'
    }

    It 'sabe instalar la voz mas rapida de cada voz que la tiene' {
        . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Voices.ps1')
        foreach ($k in @($script:RA_FasterVoices.Keys)) {
            $catalogo -contains $k | Should -BeTrue -Because $k
            $catalogo -contains $script:RA_FasterVoices[$k] | Should -BeTrue -Because $script:RA_FasterVoices[$k]
        }
    }
}

Describe 'La voz mas rapida' {
    BeforeAll {
        . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Voices.ps1')
    }

    It 'la inglesa alta pasa a la media, la espanola alta a la media mexicana, y otra no tiene' {
        Get-FasterVoice -Name 'en_US-lessac-high' | Should -Be 'en_US-lessac-medium'
        Get-FasterVoice -Name 'es_MX-claude-high' | Should -Be 'es_MX-ald-medium'
        Get-FasterVoice -Name 'en_GB-cori-high' | Should -Be ''
        Get-FasterVoice -Name '' | Should -Be ''
    }

    It 'es lenta si tarda mas que su audio' {
        Test-VoiceTooSlow -Factor 6.9 | Should -BeTrue
        Test-VoiceTooSlow -Factor 1.01 | Should -BeTrue
        Test-VoiceTooSlow -Factor 1.0 | Should -BeFalse
        Test-VoiceTooSlow -Factor 0.18 | Should -BeFalse
    }

    It 'el idioma sale del nombre' {
        Get-VoiceLang -Name 'en_US-lessac-medium' | Should -Be 'en'
        Get-VoiceLang -Name 'es_MX-ald-medium' | Should -Be 'es'
        Get-VoiceLang -Name 'raro' | Should -Be ''
    }

    It 'hay una frase corta y una larga para cada idioma, en ASCII' {
        foreach ($l in 'es', 'en') {
            $t = Get-VoiceMeasureTexts -Lang $l
            $t.Short.Length | Should -BeLessThan 80
            $t.Long.Length | Should -BeGreaterThan 120
            ($t.Short + $t.Long) | Should -Match '^[\x20-\x7E]+$'
        }
    }
}

Describe 'Get-WavSeconds' {
    BeforeAll {
        . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Voices.ps1')
        function New-TestWav {
            # Un WAV PCM de 16 bits mono, con Seconds de silencio.
            param([string]$Path, [int]$Rate, [double]$Seconds)
            $datos = [int]($Rate * $Seconds) * 2
            $ms = New-Object IO.MemoryStream
            $w = New-Object IO.BinaryWriter($ms)
            $w.Write([Text.Encoding]::ASCII.GetBytes('RIFF')); $w.Write([int](36 + $datos)); $w.Write([Text.Encoding]::ASCII.GetBytes('WAVE'))
            $w.Write([Text.Encoding]::ASCII.GetBytes('fmt ')); $w.Write([int]16); $w.Write([int16]1); $w.Write([int16]1)
            $w.Write([int]$Rate); $w.Write([int]($Rate * 2)); $w.Write([int16]2); $w.Write([int16]16)
            $w.Write([Text.Encoding]::ASCII.GetBytes('data')); $w.Write([int]$datos); $w.Write((New-Object byte[] $datos))
            $w.Flush()
            [IO.File]::WriteAllBytes($Path, $ms.ToArray())
        }
    }

    It 'lee lo que dura por la cabecera' {
        $p = Join-Path $TestDrive 'a.wav'
        New-TestWav -Path $p -Rate 22050 -Seconds 2.5
        Get-WavSeconds -Path $p | Should -Be 2.5
    }

    It 'un archivo que no esta o no es un WAV da 0' {
        Get-WavSeconds -Path (Join-Path $TestDrive 'no.wav') | Should -Be 0
        $p = Join-Path $TestDrive 'b.wav'
        [IO.File]::WriteAllText($p, 'hola')
        Get-WavSeconds -Path $p | Should -Be 0
    }
}

Describe 'Lo medido de cada voz' {
    BeforeAll {
        . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Voices.ps1')
    }

    BeforeEach {
        $script:archivoVoces = Join-Path $TestDrive ('voces_' + [guid]::NewGuid().ToString('n') + '.json')
    }

    It 'sin archivo no hay nada' {
        (Read-VoiceSpeeds -Path $script:archivoVoces).Count | Should -Be 0
    }

    It 'se guarda cada voz sin borrar las demas, y una medida que fallo no se guarda' {
        Save-VoiceSpeed -Path $script:archivoVoces -Result @{ Ok = $true; Voice = 'en_US-lessac-high'; Factor = 6.9; First = 3.1; Generate = 52.0; Audio = 7.5 } -Source 'instalacion'
        Save-VoiceSpeed -Path $script:archivoVoces -Result @{ Ok = $true; Voice = 'es_MX-claude-high'; Factor = 0.9; First = 0.8; Generate = 9.0; Audio = 10.0 } -Source 'medir'
        Save-VoiceSpeed -Path $script:archivoVoces -Result @{ Ok = $false; Voice = 'en_US-lessac-medium'; Error = 'x' } -Source 'medir'
        $v = Read-VoiceSpeeds -Path $script:archivoVoces
        $v.Count | Should -Be 2
        [double]$v['en_US-lessac-high'].factor | Should -Be 6.9
        $v['en_US-lessac-high'].fuente | Should -Be 'instalacion'
        $v['es_MX-claude-high'].fuente | Should -Be 'medir'
    }

    It 'medir otra vez una voz la reemplaza' {
        Save-VoiceSpeed -Path $script:archivoVoces -Result @{ Ok = $true; Voice = 'en_US-lessac-high'; Factor = 6.9; First = 3; Generate = 52; Audio = 7.5 } -Source 'instalacion'
        Save-VoiceSpeed -Path $script:archivoVoces -Result @{ Ok = $true; Voice = 'en_US-lessac-high'; Factor = 0.2; First = 0.5; Generate = 2; Audio = 10 } -Source 'medir'
        [double](Read-VoiceSpeeds -Path $script:archivoVoces)['en_US-lessac-high'].factor | Should -Be 0.2
    }

    It 'un archivo roto se ignora' {
        [IO.File]::WriteAllText($script:archivoVoces, '{ no es json')
        (Read-VoiceSpeeds -Path $script:archivoVoces).Count | Should -Be 0
    }
}

Describe 'Get-SlowVoiceAdvice' {
    BeforeAll {
        . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Voices.ps1')
        $script:voces = @{ es = 'es_MX-claude-high'; en = 'en_US-lessac-high' }
    }

    It 'la inglesa lenta, con la media instalada: aviso con la media' {
        $s = @{ 'en_US-lessac-high' = @{ factor = 6.9 }; 'es_MX-claude-high' = @{ factor = 0.9 } }
        $a = @(Get-SlowVoiceAdvice -Voices $script:voces -Speeds $s -Installed @('en_US-lessac-high', 'en_US-lessac-medium'))
        $a.Count | Should -Be 1
        $a[0].Lang | Should -Be 'en'
        $a[0].Faster | Should -Be 'en_US-lessac-medium'
        $a[0].FasterInstalled | Should -BeTrue
        $a[0].FasterFactor | Should -Be -1
    }

    It 'sin la media instalada, el aviso dice que hay que bajarla' {
        $s = @{ 'en_US-lessac-high' = @{ factor = 6.9 } }
        (@(Get-SlowVoiceAdvice -Voices $script:voces -Speeds $s -Installed @('en_US-lessac-high'))[0]).FasterInstalled | Should -BeFalse
    }

    It 'si la media se midio y no es mas rapida, no hay aviso' {
        $s = @{ 'en_US-lessac-high' = @{ factor = 1.2 }; 'en_US-lessac-medium' = @{ factor = 1.3 } }
        @(Get-SlowVoiceAdvice -Voices $script:voces -Speeds $s).Count | Should -Be 0
    }

    It 'una voz rapida, sin medir o sin una mas rapida no tiene aviso' {
        @(Get-SlowVoiceAdvice -Voices $script:voces -Speeds @{ 'en_US-lessac-high' = @{ factor = 0.18 } }).Count | Should -Be 0
        @(Get-SlowVoiceAdvice -Voices $script:voces -Speeds @{}).Count | Should -Be 0
        @(Get-SlowVoiceAdvice -Voices @{ en = 'en_GB-cori-high' } -Speeds @{ 'en_GB-cori-high' = @{ factor = 5 } }).Count | Should -Be 0
    }

    It 'las dos lentas: dos avisos, primero el espanol' {
        $s = @{ 'en_US-lessac-high' = @{ factor = 6.9 }; 'es_MX-claude-high' = @{ factor = 1.4 } }
        @(Get-SlowVoiceAdvice -Voices $script:voces -Speeds $s | ForEach-Object { $_.Lang }) | Should -Be @('es', 'en')
    }
}

Describe 'Measure-PiperVoice' {
    BeforeAll {
        . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Voices.ps1')
        $script:piperDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'read_aloud_piper'
        $script:hayPiper = (Test-Path -LiteralPath (Join-Path $script:piperDir 'bin\piper\piper.exe')) -and (Test-Path -LiteralPath (Join-Path $script:piperDir 'voices\es_MX-claude-high.onnx'))
    }

    It 'sin piper.exe no lanza: devuelve el error' {
        $r = Measure-PiperVoice -PiperExe (Join-Path $TestDrive 'no\piper.exe') -EspeakData 'x' -Model (Join-Path $TestDrive 'v.onnx') -Lang 'es' -WorkDir $TestDrive
        $r.Ok | Should -BeFalse
        $r.Error | Should -Not -BeNullOrEmpty
    }

    It 'con Piper instalado junto al repositorio, mide la voz espanola y no deja archivos' -Skip:(-not (Test-Path -LiteralPath (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'read_aloud_piper') 'bin\piper\piper.exe'))) {
        $dir = Join-Path $TestDrive 'medir'
        $r = Measure-PiperVoice -PiperExe (Join-Path $script:piperDir 'bin\piper\piper.exe') -EspeakData (Join-Path $script:piperDir 'bin\piper\espeak-ng-data') `
            -Model (Join-Path $script:piperDir 'voices\es_MX-claude-high.onnx') -Lang 'es' -WorkDir $dir
        $r.Ok | Should -BeTrue -Because $r.Error
        $r.Audio | Should -BeGreaterThan 2
        $r.Factor | Should -BeGreaterThan 0
        @(Get-ChildItem -LiteralPath $dir).Count | Should -Be 0
    }
}

Describe 'setup.ps1 mide las voces y pasa a la mas rapida' {
    BeforeAll {
        $script:setupV = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\setup.ps1') -Raw
        $script:pruebaV = [regex]::Match($script:setupV, '(?s)function Test-Installation \{.*?\n\}').Value
        $script:rapidaV = [regex]::Match($script:setupV, '(?s)function Use-FasterVoice \{.*?\n\}').Value
    }

    It 'la prueba de funcionamiento mide cada voz y guarda lo medido' {
        $script:setupV | Should -Match "lib\\ReadAloud\.Voices\.ps1"
        $script:pruebaV | Should -Match 'Test-VoiceSpeed'
        $script:setupV | Should -Match 'Measure-PiperVoice'
        $script:setupV | Should -Match "Save-VoiceSpeed -Path \`$paths\.VoiceSpeedFile -Result \`$r -Source 'instalacion'"
    }

    It 'la espanola tiene que funcionar; las lentas pasan a la mas rapida despues de medir todas' {
        $script:pruebaV | Should -Match "if \(\`$lang -eq 'es' -and -not \`$r\.Ok\) \{ return \`$false \}"
        $script:pruebaV.IndexOf('Use-FasterVoice') | Should -BeGreaterThan $script:pruebaV.IndexOf('foreach ($lang in $idiomas)')
        $script:pruebaV | Should -Match 'Test-VoiceTooSlow'
    }

    It 'no cambia una voz que la persona eligio en Ajustes, y solo la cambia si de verdad es mas rapida' {
        $script:rapidaV.IndexOf('Test-UserVoiceChoice') | Should -BeGreaterThan 0
        $script:rapidaV.IndexOf('Test-UserVoiceChoice') | Should -BeLessThan $script:rapidaV.IndexOf('Install-Voice')
        $script:rapidaV | Should -Match '\$r\.Factor -lt \$Slow\.Factor'
        $script:rapidaV | Should -Match 'Save-UserVoice -Paths \$paths -Lang \$Lang -Voice \$rapida -Settings \$settings'
    }

    It 'si falla la voz mas rapida, sigue la que estaba sin romper la instalacion' {
        $script:rapidaV | Should -Match '(?s)try \{.*Install-Voice.*\} catch \{'
    }

    It '-AddVoice instala y mide solo esa voz, sin la traduccion ni el diccionario' {
        $script:setupV | Should -Match '\[string\]\$AddVoice'
        $script:setupV | Should -Match '(?s)if \(\$AddVoice\) \{\s+\$planDePasos = @\(''voz_rapida''\)\s+\$SkipTranslation = \[switch\]\$true\s+\$SkipDictionary = \[switch\]\$true'
        $script:setupV | Should -Match '(?s)\} elseif \(\$AddVoice\) \{\s+# Solo esa voz.*?Install-Voice -Name \$AddVoice.*?Test-VoiceSpeed'
    }

    It 'la prueba de funcionamiento mide la voz de cada idioma que se instala' {
        $script:pruebaV | Should -Match '\$idiomas = @\(\$planIdiomas\.Install\)'
        $script:pruebaV | Should -Match 'Get-VoiceModelPath -Paths \$paths -Settings \$settings -Lang \$lang -Default \(Get-LanguageDefaultVoice'
    }
}

Describe 'setup.ps1 y los idiomas (ADR 0018)' {
    BeforeAll {
        $script:setupI = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\setup.ps1') -Raw
        $script:principalI = $script:setupI.Substring($script:setupI.IndexOf('$exitCode = 0'))
    }

    It '-AddLanguage guarda el idioma solo despues de instalar y medir su voz' {
        $f = [regex]::Match($script:setupI, '(?s)function Add-SetupLanguage \{.*?\n\}').Value
        $f.IndexOf('Install-Voice') | Should -BeGreaterThan 0
        $f.IndexOf('Test-VoiceSpeed') | Should -BeGreaterThan $f.IndexOf('Install-Voice')
        $f | Should -Match "if \(-not \`$r\.Ok\) \{ throw"
        $f.IndexOf('Save-ActiveLanguages') | Should -BeGreaterThan $f.IndexOf('if (-not $r.Ok)')
    }

    It '-Languages guarda los idiomas antes de bajar las voces' {
        $script:principalI.IndexOf('Save-ActiveLanguages -Active $planIdiomas.Active') | Should -BeGreaterThan 0
        $script:principalI.IndexOf('Save-ActiveLanguages -Active $planIdiomas.Active') | Should -BeLessThan $script:principalI.IndexOf('        Install-SetupVoices')
        [regex]::Match($script:setupI, '(?s)function Install-SetupVoices \{.*?\n\}').Value | Should -Match ([regex]::Escape('foreach ($lang in @($planIdiomas.Install))'))
    }

    It 'un pedido de idiomas que no sirve se dice dentro del try, como cualquier fallo' {
        $script:principalI | Should -Match '(?s)^\$exitCode = 0\s+try \{.*?if \(\$errorDeIdiomas\) \{ throw \$errorDeIdiomas \}'
    }

    It 'quitar un idioma cierra los Piper de este lector solo si una voz no se deja borrar' {
        $f = [regex]::Match($script:setupI, '(?s)function Remove-SetupLanguage \{.*?\n\}').Value
        $f | Should -Match 'Get-VoicesToRemove'
        $f.IndexOf('Stop-PiperInUse') | Should -BeGreaterThan $f.IndexOf('} catch {')
    }
}

Describe 'setup.ps1 -RemoveLanguage en una carpeta aparte' {
    # Corre setup.ps1 de verdad, en Windows PowerShell 5.1, con -PiperBaseDir
    # en TestDrive: no necesita Piper ni la red.
    BeforeAll {
        $script:setupR = (Resolve-Path (Join-Path $PSScriptRoot '..\setup.ps1')).Path
        $script:ps51 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        function Invoke-SetupR {
            param([string]$Base, [string[]]$Arguments)
            $salida = & $script:ps51 -NoProfile -ExecutionPolicy Bypass -File $script:setupR -PiperBaseDir $Base -NoStartupPrompt @Arguments 2>&1 | Out-String
            return @{ Code = $LASTEXITCODE; Output = $salida }
        }
        function New-BaseR {
            $b = Join-Path $TestDrive ('b' + [guid]::NewGuid().ToString('N').Substring(0, 8))
            New-Item -ItemType Directory -Path (Join-Path $b 'voices'), (Join-Path $b 'runtime') -Force | Out-Null
            foreach ($n in 'fr_FR-siwis-medium', 'es_MX-claude-high', 'fr_FR-propia-high') {
                [IO.File]::WriteAllText((Join-Path $b "voices\$n.onnx"), 'x')
                [IO.File]::WriteAllText((Join-Path $b "voices\$n.onnx.json"), '{}')
            }
            [IO.File]::WriteAllText((Join-Path $b 'runtime\ajustes.json'), '{ "Languages": ["es", "en", "fr"], "Speed": 1.1 }')
            return $b
        }
    }

    It 'quita el frances de Languages, borra sus voces del catalogo y deja lo demas' {
        $b = New-BaseR
        $r = Invoke-SetupR -Base $b -Arguments @('-RemoveLanguage', 'fr')
        $r.Code | Should -Be 0 -Because $r.Output
        $j = [IO.File]::ReadAllText((Join-Path $b 'runtime\ajustes.json')) | ConvertFrom-Json
        @($j.Languages) | Should -Be @('es', 'en')
        $j.Speed | Should -Be 1.1
        Test-Path -LiteralPath (Join-Path $b 'voices\fr_FR-siwis-medium.onnx') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $b 'voices\fr_FR-siwis-medium.onnx.json') | Should -BeFalse
        # Una voz francesa que no es del catalogo ni la elegida queda.
        Test-Path -LiteralPath (Join-Path $b 'voices\fr_FR-propia-high.onnx') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $b 'voices\es_MX-claude-high.onnx') | Should -BeTrue
    }

    It 'el espanol no se quita: codigo 1 y ajustes.json sin tocar' {
        $b = New-BaseR
        $antes = [IO.File]::ReadAllText((Join-Path $b 'runtime\ajustes.json'))
        $r = Invoke-SetupR -Base $b -Arguments @('-RemoveLanguage', 'es')
        $r.Code | Should -Be 1
        $r.Output | Should -Match 'espanol no se quita'
        [IO.File]::ReadAllText((Join-Path $b 'runtime\ajustes.json')) | Should -BeExactly $antes
        Test-Path -LiteralPath (Join-Path $b 'voices\es_MX-claude-high.onnx') | Should -BeTrue
    }

    It 'un idioma que no esta en el catalogo: codigo 1, sin bajar nada' {
        $b = New-BaseR
        $r = Invoke-SetupR -Base $b -Arguments @('-AddLanguage', 'xx')
        $r.Code | Should -Be 1
        $r.Output | Should -Match "No conozco el idioma 'xx'"
        $r.Output | Should -Not -Match 'descargando'
    }
}

Describe 'Ajustes y Medir este equipo con las voces' {
    BeforeAll {
        $raiz = Split-Path -Parent $PSScriptRoot
        $script:ajV = [IO.File]::ReadAllText((Join-Path $raiz 'lib\ReadAloud.Settings.ps1'), [Text.Encoding]::UTF8)
        $script:daemonV = [IO.File]::ReadAllText((Join-Path $raiz 'read_aloud_daemon.ps1'), [Text.Encoding]::UTF8)
    }

    It 'Ajustes tiene el aviso y el boton Usar la voz mas rapida, y lo revisa al abrirse y al medir' {
        $script:ajV | Should -Match 'x:Name="VozLentaFila"'
        $script:ajV | Should -Match 'x:Name="VozLentaFila"[^>]*Header="Usar la voz m'
        $script:ajV | Should -Match '(?s)function Show-SettingsWindow.*?Update-VozAviso'
        $script:ajV | Should -Match "(?s)function Update-MedirNota.*?Update-VozAviso"
        $script:ajV | Should -Match "'-AddVoice', \`$c\.Faster"
    }

    It 'solo elige al momento una voz mas rapida ya medida; la que no se midio pasa por -AddVoice' {
        $f = [regex]::Match($script:ajV, '(?s)function Start-VozRapida \{.*?\n\}').Value
        $f | Should -Match 'if \(\$c\.FasterInstalled -and \[double\]\$c\.FasterFactor -ge 0\) \{'
    }

    It 'Medir este equipo lleva las voces elegidas y el hilo las mide antes que los traductores' {
        $script:ajV | Should -Match "Kind = 'measure'; Id = 0; Voices = \(Get-VocesPiper\)"
        $f = [regex]::Match($script:daemonV, '(?s)function Invoke-DeviceMeasure \{.*?\n    \}').Value
        $f.IndexOf('Measure-PiperVoice') | Should -BeGreaterThan 0
        $f.IndexOf('Measure-PiperVoice') | Should -BeLessThan $f.IndexOf('Get-InstalledTranslators')
        $f | Should -Match "Save-VoiceSpeed -Path \`$tcfg\.VoiceSpeedFile -Result \`$r -Source 'medir'"
        $f | Should -Match "Source = 'medido'"
        $script:daemonV | Should -Match "VoicesLib\s+= \(Join-Path \`$paths\.LibDir 'ReadAloud\.Voices\.ps1'\)"
        $script:daemonV | Should -Match 'if \(\$tcfg\.VoicesLib\) \{ \. \$tcfg\.VoicesLib \}'
    }
}
