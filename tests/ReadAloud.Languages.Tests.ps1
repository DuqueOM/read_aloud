#
# ReadAloud.Languages.Tests.ps1
# Pruebas de lib\ReadAloud.Languages.ps1 (ADR 0018): el catalogo de idiomas,
# los idiomas activos, el idioma principal, el segundo y a cual se traduce.

BeforeAll {
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Core.ps1')
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Languages.ps1')

    function New-TestCatalog {
        # Un catalogo chico en una carpeta de la prueba: es, en y fr (demo),
        # con sus .json en UTF-8. Las tildes se escriben con [char].
        param([string]$Dir)
        New-Item -ItemType Directory -Path (Join-Path $Dir 'idiomas') -Force | Out-Null
        $psd = @"
@{
    Idiomas = @{
        fr = @{ Estado = 'demo'; Orden = 3; NombreIngles = 'French'; Voz = 'fr_FR-siwis-medium' }
        en = @{ Estado = 'estable'; Orden = 2; NombreIngles = 'English'; Voz = 'en_US-lessac-high'; VozRapida = 'en_US-lessac-medium' }
        es = @{ Estado = 'estable'; Orden = 1; Fijo = `$true; NombreIngles = 'Spanish'; Voz = 'es_MX-claude-high' }
        xx = @{ NombreIngles = 'Sin orden' }
    }
    Pares = @{}
}
"@
        Set-Content -LiteralPath (Join-Path $Dir 'idiomas.psd1') -Value $psd -Encoding ASCII
        $utf8 = New-Object Text.UTF8Encoding($false)
        $es = 'Espa' + [char]0x00F1 + 'ol'
        $fr = 'Fran' + [char]0x00E7 + 'ais'
        [IO.File]::WriteAllText((Join-Path $Dir 'idiomas\es.json'), ('{ "Nombre": "' + $es + '" }'), $utf8)
        [IO.File]::WriteAllText((Join-Path $Dir 'idiomas\en.json'), '{ "Nombre": "English" }', $utf8)
        [IO.File]::WriteAllText((Join-Path $Dir 'idiomas\fr.json'), ('{ "Nombre": "' + $fr + '", "Abreviaturas": ["m", "mme"], "Una": ["sola"], "Vacia": [] }'), $utf8)
        return (Join-Path $Dir 'idiomas.psd1')
    }
}

Describe 'Import-LanguageCatalog' {
    BeforeAll {
        $script:ruta = New-TestCatalog -Dir (Join-Path $TestDrive 'cat')
        $script:cat = Import-LanguageCatalog -Path $script:ruta
    }

    It 'ordena los idiomas por Orden, y los que no lo tienen al final' {
        @($script:cat.Codigos) | Should -Be @('es', 'en', 'fr', 'xx')
    }

    It 'lee los .json en UTF-8, con sus tildes' {
        $script:cat.Idiomas.fr.Datos.Nombre | Should -BeExactly ('Fran' + [char]0x00E7 + 'ais')
        $script:cat.Idiomas.es.Datos.Nombre | Should -BeExactly ('Espa' + [char]0x00F1 + 'ol')
    }

    It 'las listas del .json quedan como listas de texto, tambien las de uno y las vacias' {
        @($script:cat.Idiomas.fr.Datos.Abreviaturas) | Should -Be @('m', 'mme')
        $script:cat.Idiomas.fr.Datos.Una.GetType() | Should -Be ([string[]])
        @($script:cat.Idiomas.fr.Datos.Una) | Should -Be @('sola')
        @($script:cat.Idiomas.fr.Datos.Vacia).Count | Should -Be 0
    }

    It 'un idioma sin .json queda con Datos vacio' {
        $script:cat.Idiomas.xx.Datos.Count | Should -Be 0
    }

    It 'un .json roto avisa y deja Datos vacio, sin fallar' {
        $dir = Join-Path $TestDrive 'roto'
        $r = New-TestCatalog -Dir $dir
        Set-Content -LiteralPath (Join-Path $dir 'idiomas\fr.json') -Value '{ roto'
        $salida = @(Import-LanguageCatalog -Path $r 3>&1)
        @($salida | Where-Object { $_ -is [Management.Automation.WarningRecord] }).Count | Should -Be 1
        $c = $salida | Where-Object { $_ -is [hashtable] } | Select-Object -First 1
        $c.Idiomas.fr.Datos.Count | Should -Be 0
        $c.Idiomas.es.Datos.Nombre | Should -Not -BeNullOrEmpty
    }
}

Describe 'Nombre, estado y voz de un idioma' {
    BeforeAll {
        $script:cat = Import-LanguageCatalog -Path (New-TestCatalog -Dir (Join-Path $TestDrive 'cat2'))
    }

    It 'el nombre en su idioma, o en ingles con -English' {
        Get-LanguageName -Catalog $script:cat -Lang 'FR' | Should -BeExactly ('Fran' + [char]0x00E7 + 'ais')
        Get-LanguageName -Catalog $script:cat -Lang 'fr' -English | Should -BeExactly 'French'
    }

    It 'sin datos, el codigo en mayusculas' {
        Get-LanguageName -Catalog $script:cat -Lang 'de' | Should -BeExactly 'DE'
        Get-LanguageName -Catalog $script:cat -Lang 'xx' | Should -BeExactly 'XX'
    }

    It 'estable solo si lo dice; si no, demo' {
        Get-LanguageStatus -Catalog $script:cat -Lang 'es' | Should -BeExactly 'estable'
        Get-LanguageStatus -Catalog $script:cat -Lang 'fr' | Should -BeExactly 'demo'
        Get-LanguageStatus -Catalog $script:cat -Lang 'xx' | Should -BeExactly 'demo'
        Get-LanguageStatus -Catalog $script:cat -Lang 'de' | Should -BeExactly 'demo'
    }

    It 'la voz por defecto y la rapida' {
        Get-LanguageDefaultVoice -Catalog $script:cat -Lang 'en' | Should -BeExactly 'en_US-lessac-high'
        Get-LanguageDefaultVoice -Catalog $script:cat -Lang 'en' -Fast | Should -BeExactly 'en_US-lessac-medium'
        Get-LanguageDefaultVoice -Catalog $script:cat -Lang 'fr' -Fast | Should -BeExactly ''
        Get-LanguageDefaultVoice -Catalog $script:cat -Lang 'de' | Should -BeExactly ''
    }
}

Describe 'ConvertTo-LanguageCode' {
    BeforeAll {
        $script:cat = Import-LanguageCatalog -Path (New-TestCatalog -Dir (Join-Path $TestDrive 'cat3'))
    }

    It '<Pedido> da <Codigo>' -ForEach @(
        @{ Pedido = 'Spanish'; Codigo = 'es' }
        @{ Pedido = 'english'; Codigo = 'en' }
        @{ Pedido = 'Auto'; Codigo = 'auto' }
        @{ Pedido = ''; Codigo = 'auto' }
        @{ Pedido = 'FR'; Codigo = 'fr' }
        @{ Pedido = 'French'; Codigo = 'fr' }
        @{ Pedido = 'Klingon'; Codigo = '' }
        @{ Pedido = 'fra'; Codigo = '' }
    ) {
        ConvertTo-LanguageCode -Value $Pedido -Catalog $script:cat | Should -BeExactly $Codigo
    }

    It 'sin catalogo reconoce los nombres de la 1.5 y los codigos' {
        ConvertTo-LanguageCode -Value 'English' | Should -BeExactly 'en'
        ConvertTo-LanguageCode -Value 'de' | Should -BeExactly 'de'
        ConvertTo-LanguageCode -Value 'French' | Should -BeExactly ''
    }
}

Describe 'Get-ActiveLanguages' {
    BeforeAll {
        $script:cat = Import-LanguageCatalog -Path (New-TestCatalog -Dir (Join-Path $TestDrive 'cat4'))
    }

    It 'los del ajuste que estan en el catalogo, con el espanol primero' {
        @(Get-ActiveLanguages -Settings @{ Languages = @('fr', 'de', 'en') } -Catalog $script:cat) | Should -Be @('es', 'fr', 'en')
    }

    It 'sin el ajuste, solo el espanol' {
        @(Get-ActiveLanguages -Settings @{} -Catalog $script:cat) | Should -Be @('es')
    }

    It 'sin catalogo, los del ajuste tal cual' {
        @(Get-ActiveLanguages -Settings @{ Languages = 'en,de' }) | Should -Be @('es', 'en', 'de')
    }
}

Describe 'El idioma principal y el segundo (ADR 0018, opcion B)' {
    It 'principal <Ajuste>, aplicacion <Ui>, activos <Activos>: <Principal>' -ForEach @(
        @{ Ajuste = 'auto'; Ui = 'es'; Activos = @('es', 'en'); Principal = 'es' }
        @{ Ajuste = 'auto'; Ui = 'en'; Activos = @('es', 'en'); Principal = 'en' }
        @{ Ajuste = 'fr'; Ui = 'es'; Activos = @('es', 'en', 'fr'); Principal = 'fr' }
        # Un idioma que se quito vuelve al de la aplicacion.
        @{ Ajuste = 'fr'; Ui = 'en'; Activos = @('es', 'en'); Principal = 'en' }
        # La aplicacion en ingles sin el ingles activo: el espanol.
        @{ Ajuste = 'auto'; Ui = 'en'; Activos = @('es'); Principal = 'es' }
        @{ Ajuste = 'FR'; Ui = 'es'; Activos = @('es', 'fr'); Principal = 'fr' }
        @{ Ajuste = 'basura'; Ui = 'es'; Activos = @('es', 'en'); Principal = 'es' }
    ) {
        Resolve-MainLanguage -Setting $Ajuste -UiLanguage $Ui -Active $Activos | Should -BeExactly $Principal
    }

    It 'segundo <Ajuste> con el principal <Principal> y activos <Activos>: <Segundo>' -ForEach @(
        @{ Ajuste = 'auto'; Principal = 'es'; Activos = @('es', 'en'); Segundo = 'en' }
        @{ Ajuste = 'auto'; Principal = 'en'; Activos = @('es', 'en'); Segundo = 'es' }
        @{ Ajuste = 'auto'; Principal = 'fr'; Activos = @('es', 'en', 'fr'); Segundo = 'en' }
        @{ Ajuste = 'de'; Principal = 'es'; Activos = @('es', 'en', 'de'); Segundo = 'de' }
        # El mismo principal, o uno que no esta activo, cuentan como auto.
        @{ Ajuste = 'es'; Principal = 'es'; Activos = @('es', 'en'); Segundo = 'en' }
        @{ Ajuste = 'de'; Principal = 'es'; Activos = @('es', 'en'); Segundo = 'en' }
        # Sin el ingles: el primer activo que no es el principal.
        @{ Ajuste = 'auto'; Principal = 'es'; Activos = @('es', 'fr'); Segundo = 'fr' }
        @{ Ajuste = 'auto'; Principal = 'es'; Activos = @('es'); Segundo = '' }
    ) {
        Resolve-SecondLanguage -Setting $Ajuste -Main $Principal -Active $Activos | Should -BeExactly $Segundo
    }
}

Describe 'Get-TranslationTarget' {
    It 'con es y en, como la 1.5: el ingles al espanol y el espanol al ingles' {
        Get-TranslationTarget -Source 'en' -Main 'es' -Second 'en' | Should -BeExactly 'es'
        Get-TranslationTarget -Source 'es' -Main 'es' -Second 'en' | Should -BeExactly 'en'
        Get-TranslationTarget -Source 'es' -Main 'en' -Second 'es' | Should -BeExactly 'en'
        Get-TranslationTarget -Source 'en' -Main 'en' -Second 'es' | Should -BeExactly 'es'
    }

    It 'otro idioma va al principal; el principal, al segundo' {
        Get-TranslationTarget -Source 'fr' -Main 'es' -Second 'en' | Should -BeExactly 'es'
        Get-TranslationTarget -Source 'es' -Main 'fr' -Second 'en' | Should -BeExactly 'fr'
        Get-TranslationTarget -Source 'fr' -Main 'fr' -Second 'en' | Should -BeExactly 'en'
    }

    It 'sin segundo idioma, un texto en el principal no tiene a donde ir' {
        Get-TranslationTarget -Source 'es' -Main 'es' -Second '' | Should -BeExactly ''
    }
}

Describe 'Get-LanguageSettings' {
    BeforeAll {
        $script:cat = Import-LanguageCatalog -Path (New-TestCatalog -Dir (Join-Path $TestDrive 'cat5'))
    }

    It 'junta los idiomas activos, el principal, el segundo y la voz y el motor de cada uno' {
        $ajustes = @{ Languages = @('es', 'en', 'fr'); MainLanguage = 'auto'; SecondLanguage = 'auto'
                      Voices = @{ es = 'es_MX-claude-high'; en = 'en_US-lessac-medium' }; EngineEs = 'auto'; EngineEn = 'piper' }
        $r = Get-LanguageSettings -Settings $ajustes -Catalog $script:cat -UiLanguage 'en'
        @($r.Active) | Should -Be @('es', 'en', 'fr')
        $r.Main | Should -BeExactly 'en'
        $r.Second | Should -BeExactly 'es'
        $r.Languages.en.Voice | Should -BeExactly 'en_US-lessac-medium'
        $r.Languages.fr.Voice | Should -BeExactly 'fr_FR-siwis-medium'
        $r.Languages.es.Engine | Should -BeExactly 'auto'
        $r.Languages.en.Engine | Should -BeExactly 'piper'
        # La voz propia solo existe en es y en.
        $r.Languages.fr.Engine | Should -BeExactly 'piper'
        $r.Languages.fr.Status | Should -BeExactly 'demo'
        $r.Languages.fr.Name | Should -BeExactly ('Fran' + [char]0x00E7 + 'ais')
    }
}

Describe 'config\idiomas.psd1 del repositorio' {
    BeforeAll {
        $script:real = Import-LanguageCatalog -Path (Join-Path $PSScriptRoot '..\config\idiomas.psd1')
    }

    It 'el espanol y el ingles van primero, estables, y el espanol es fijo' {
        @($script:real.Codigos)[0..1] | Should -Be @('es', 'en')
        Get-LanguageStatus -Catalog $script:real -Lang 'es' | Should -BeExactly 'estable'
        Get-LanguageStatus -Catalog $script:real -Lang 'en' | Should -BeExactly 'estable'
        $script:real.Idiomas.es.Fijo | Should -BeTrue
    }

    It 'cada idioma tiene su nombre en ingles, su voz y su .json con el nombre propio' {
        foreach ($c in $script:real.Codigos) {
            $script:real.Idiomas[$c].NombreIngles | Should -Not -BeNullOrEmpty -Because $c
            $script:real.Idiomas[$c].Voz | Should -Match ('^' + $c + '_[A-Z]{2}-') -Because $c
            $script:real.Idiomas[$c].Datos.Nombre | Should -Not -BeNullOrEmpty -Because $c
        }
    }

    It 'la voz por defecto de es y en es la de settings.psd1' {
        $ajustes = Read-PowerShellDataFile -Path (Join-Path $PSScriptRoot '..\config\settings.psd1')
        $script:real.Idiomas.es.Voz | Should -BeExactly $ajustes.Voices.es
        $script:real.Idiomas.en.Voz | Should -BeExactly $ajustes.Voices.en
    }

    It 'los .json de config\idiomas son UTF-8 sin BOM y de un idioma del catalogo' {
        foreach ($f in Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot '..\config\idiomas') -Filter '*.json') {
            $bytes = [IO.File]::ReadAllBytes($f.FullName)
            ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB) | Should -BeFalse -Because $f.Name
            $script:real.Idiomas.ContainsKey($f.BaseName) | Should -BeTrue -Because $f.Name
        }
    }

    It 'el diccionario sigue leyendo sus piezas' {
        . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Dictionary.ps1')
        $cat = Read-PowerShellDataFile -Path (Join-Path $PSScriptRoot '..\config\idiomas.psd1')
        $piezas = @(Get-DictionaryPieces -Catalog $cat -Langs @('es', 'en'))
        @($piezas | ForEach-Object { $_.Id }) | Should -Be @('oewn2025', 'wikcionario-es', 'wikdict-en-es', 'wikdict-es-en')
    }

    It 'la voz y la voz rapida de cada idioma estan en Voces, con ese idioma' {
        $voces = Get-PiperVoiceCatalog -Catalog $script:real
        foreach ($c in $script:real.Codigos) {
            foreach ($n in @($script:real.Idiomas[$c].Voz, $script:real.Idiomas[$c].VozRapida) | Where-Object { $_ }) {
                $voces.ContainsKey($n) | Should -BeTrue -Because $n
                $voces[$n].Lang | Should -BeExactly $c -Because $n
            }
        }
    }

    It 'las voces se bajan de una version fija (no de main) del repositorio de voces de Piper' {
        $script:real.Origenes.VocesPiper | Should -Match '^https://huggingface\.co/rhasspy/piper-voices/resolve/[0-9a-f]{40}$'
    }

    It 'cada voz tiene su idioma, su ruta, su tamano, los dos sha256 y su licencia' {
        $voces = Get-PiperVoiceCatalog -Catalog $script:real
        $voces.Count | Should -Be $script:real.Voces.Count
        foreach ($v in $voces.Values) {
            Test-LanguageCode -Code $v.Lang | Should -BeTrue -Because $v.Name
            $v.Name | Should -Match ('^' + $v.Lang + '_[A-Z]{2}-[a-z_]+-(x_low|low|medium|high)$')
            $v.ModelUrl | Should -BeExactly ($script:real.Origenes.VocesPiper + '/' + $v.Lang + '/' + $v.Name.Split('-')[0] + '/' + $v.Name.Split('-')[1] + '/' + $v.Name.Split('-')[2] + '/' + $v.Name + '.onnx') -Because $v.Name
            $v.ConfigUrl | Should -BeExactly ($v.ModelUrl + '.json') -Because $v.Name
            $v.Bytes | Should -BeGreaterThan 10MB -Because $v.Name
            $v.Sha256 | Should -Match '^[0-9a-f]{64}$' -Because $v.Name
            $v.JsonSha256 | Should -Match '^[0-9a-f]{64}$' -Because $v.Name
            $v.License | Should -Not -BeNullOrEmpty -Because $v.Name
        }
    }

    It 'la voz francesa es la comprobada el 1 dic (sumas de la API y del archivo bajado)' {
        $fr = (Get-PiperVoiceCatalog -Catalog $script:real)['fr_FR-siwis-medium']
        $fr.Bytes | Should -Be 63201294
        $fr.Sha256 | Should -BeExactly '641d1ab097da2b81128c076810edb052b385decc8be3381814802a64a73baf99'
        $fr.JsonSha256 | Should -BeExactly '39479916c2db192b5ac9764daddd0c744d83e023ad890c6976c0633ae4df8959'
        $fr.License | Should -BeExactly 'CC BY 4.0'
        $fr.Attribution | Should -Match 'SIWIS'
    }

    It 'la voz mas rapida por defecto de lib\ReadAloud.Voices.ps1 es la del catalogo' {
        . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Voices.ps1')
        $mapa = Get-FasterVoiceMap -Catalog $script:real
        $mapa.Count | Should -Be $script:RA_FasterVoices.Count
        foreach ($k in @($mapa.Keys)) { $script:RA_FasterVoices[$k] | Should -BeExactly $mapa[$k] -Because $k }
    }
}

Describe 'Get-ReaderLanguages (con que idiomas y voces lee el lector)' {
    BeforeAll {
        $script:catL = @{ Idiomas = @{
                es = @{ Voz = 'es_MX-a-high' }; en = @{ Voz = 'en_US-b-high' }; fr = @{ Voz = 'fr_FR-c-medium' }
            } }
        function New-ReaderDir {
            # Una carpeta de voces con las que se pidan (archivos falsos:
            # Get-VoiceModelPath solo mira que esten los dos).
            param([string[]]$Voces)
            $d = Join-Path $TestDrive ('v' + [guid]::NewGuid().ToString('N').Substring(0, 8))
            New-Item -ItemType Directory -Path $d | Out-Null
            foreach ($v in $Voces) {
                [IO.File]::WriteAllText((Join-Path $d "$v.onnx"), 'x')
                [IO.File]::WriteAllText((Join-Path $d "$v.onnx.json"), '{}')
            }
            return @{ VoicesDir = $d }
        }
    }

    It 'con es y en y sus voces, como la 1.5' {
        $p = New-ReaderDir -Voces 'es_MX-a-high', 'en_US-b-high'
        $r = Get-ReaderLanguages -Paths $p -Settings @{ Languages = @('es', 'en') } -Catalog $script:catL
        $r.Detect | Should -Be @('es', 'en')
        $r.WithVoice | Should -Be @('es', 'en')
        $r.Models.en | Should -BeExactly (Join-Path $p.VoicesDir 'en_US-b-high.onnx')
        @($r.Missing).Count | Should -Be 0
    }

    It 'sin la voz inglesa, el ingles se detecta igual y se lee con la espanola, como en la 1.5' {
        $p = New-ReaderDir -Voces 'es_MX-a-high'
        $r = Get-ReaderLanguages -Paths $p -Settings @{ Languages = @('es', 'en') } -Catalog $script:catL
        $r.Detect | Should -Be @('es', 'en')
        $r.WithVoice | Should -Be @('es')
        $r.Models.en | Should -BeExactly $r.Models.es
    }

    It 'el frances con su voz se detecta y se lee con ella' {
        $p = New-ReaderDir -Voces 'es_MX-a-high', 'en_US-b-high', 'fr_FR-c-medium'
        $r = Get-ReaderLanguages -Paths $p -Settings @{ Languages = @('es', 'en', 'fr') } -Catalog $script:catL
        $r.Detect | Should -Be @('es', 'en', 'fr')
        $r.Models.fr | Should -BeExactly (Join-Path $p.VoicesDir 'fr_FR-c-medium.onnx')
    }

    It 'un idioma solo de alta calidad no se detecta mientras no tenga elegida la de Qwen' {
        $cat = @{ Idiomas = @{ es = @{ Voz = 'es_MX-a-high' }; en = @{ Voz = 'en_US-b-high' }; it = @{ Voz = 'it_IT-p-medium'; SoloAlta = $true } } }
        $p = New-ReaderDir -Voces 'es_MX-a-high', 'en_US-b-high', 'it_IT-p-medium'
        $r = Get-ReaderLanguages -Paths $p -Settings @{ Languages = @('es', 'en', 'it') } -Catalog $cat
        $r.Detect | Should -Be @('es', 'en')
        $r.OnlyHigh | Should -Be @('it')
        $r.Models.ContainsKey('it') | Should -BeFalse
        $r = Get-ReaderLanguages -Paths $p -Settings @{ Languages = @('es', 'en', 'it'); Engines = @{ it = 'piper' } } -Catalog $cat
        $r.Detect | Should -Be @('es', 'en')
    }

    It 'con la voz de Qwen elegida, el idioma solo de alta calidad se detecta' {
        $cat = @{ Idiomas = @{ es = @{ Voz = 'es_MX-a-high' }; en = @{ Voz = 'en_US-b-high' }; it = @{ Voz = 'it_IT-p-medium'; SoloAlta = $true } } }
        $p = New-ReaderDir -Voces 'es_MX-a-high', 'en_US-b-high', 'it_IT-p-medium'
        $r = Get-ReaderLanguages -Paths $p -Settings @{ Languages = @('es', 'en', 'it'); Engines = @{ it = 'qwen' } } -Catalog $cat
        $r.Detect | Should -Be @('es', 'en', 'it')
        @($r.OnlyHigh).Count | Should -Be 0
        $r.Models.it | Should -BeExactly (Join-Path $p.VoicesDir 'it_IT-p-medium.onnx')
    }

    It 'Test-LanguageHighOnly: solo los marcados en el catalogo' {
        $cat = @{ Idiomas = @{ it = @{ SoloAlta = $true }; fr = @{ Voz = 'x' } } }
        Test-LanguageHighOnly -Catalog $cat -Lang 'it' | Should -BeTrue
        Test-LanguageHighOnly -Catalog $cat -Lang 'fr' | Should -BeFalse
        Test-LanguageHighOnly -Catalog $null -Lang 'it' | Should -BeFalse
    }

    It 'el frances sin su voz no se detecta: queda en Missing' {
        $p = New-ReaderDir -Voces 'es_MX-a-high', 'en_US-b-high'
        $r = Get-ReaderLanguages -Paths $p -Settings @{ Languages = @('es', 'en', 'fr') } -Catalog $script:catL
        $r.Detect | Should -Be @('es', 'en')
        $r.Missing | Should -Be @('fr')
        $r.Models.ContainsKey('fr') | Should -BeFalse
    }

    It 'la voz del frances elegida en los ajustes manda sobre la del catalogo' {
        $p = New-ReaderDir -Voces 'es_MX-a-high', 'fr_FR-propia-high'
        $r = Get-ReaderLanguages -Paths $p -Settings @{ Languages = @('es', 'fr'); Voices = @{ fr = 'fr_FR-propia-high' } } -Catalog $script:catL
        $r.Models.fr | Should -BeExactly (Join-Path $p.VoicesDir 'fr_FR-propia-high.onnx')
    }

    It 'sin el ingles activo no se detecta, pero -Language English sigue teniendo voz' {
        $p = New-ReaderDir -Voces 'es_MX-a-high', 'en_US-b-high'
        $r = Get-ReaderLanguages -Paths $p -Settings @{ Languages = @('es') } -Catalog $script:catL
        $r.Detect | Should -Be @('es')
        $r.Models.en | Should -BeExactly $r.Models.es
    }

    It 'sin catalogo (uno roto), un idioma nuevo no tiene voz y no se detecta' {
        $p = New-ReaderDir -Voces 'es_MX-a-high', 'fr_FR-c-medium'
        $r = Get-ReaderLanguages -Paths $p -Settings @{ Languages = @('es', 'fr'); VoiceEs = 'es_MX-a-high' } -Catalog $null
        $r.Detect | Should -Be @('es')
        $r.Missing | Should -Be @('fr')
    }
}

Describe 'El proceso residente con los idiomas activos (ADR 0018, parte 4b)' {
    BeforeAll {
        $raiz = Split-Path -Parent $PSScriptRoot
        $script:daemonL = [IO.File]::ReadAllText((Join-Path $raiz 'read_aloud_daemon.ps1'), [Text.Encoding]::UTF8)
        $script:lectorL = [IO.File]::ReadAllText((Join-Path $raiz 'read_aloud.ps1'), [Text.Encoding]::UTF8)
        $script:synthL = [regex]::Match($script:daemonL, '(?s)function Update-SynthSettings \{.*?\n\}').Value
    }

    It 'carga lib\ReadAloud.Languages.ps1 antes que el texto' {
        $script:daemonL.IndexOf("lib\ReadAloud.Languages.ps1") | Should -BeGreaterThan 0
        $script:daemonL.IndexOf("lib\ReadAloud.Languages.ps1") | Should -BeLessThan $script:daemonL.IndexOf("lib\ReadAloud.Text.ps1")
    }

    It 'al arrancar, detecta los idiomas con voz lista y resuelve su motor' {
        $script:daemonL | Should -Match '\$lectorIdiomas = Get-ReaderLanguages -Paths \$paths -Settings \$settings -Catalog \$languageCatalog'
        $script:daemonL | Should -Match 'Set-LanguageEngines -Languages \$lectorIdiomas\.Detect'
        $script:daemonL | Should -Match 'Set-ReaderLanguages -Languages \$lectorIdiomas\.Detect'
        $f = [regex]::Match($script:daemonL, '(?s)function Set-LanguageEngines \{.*?\n\}').Value
        $f | Should -Match 'Resolve-LanguageVoice'
    }

    It 'el diccionario de pronunciacion es el de los idiomas que se detectan' {
        $script:daemonL | Should -Match 'Initialize-SpeechTerms -Paths \$paths -Languages \$script:idiomasLectura'
    }

    It 'las voces van en el mismo hashtable que lee el hilo de voz, que nunca se reemplaza' {
        @([regex]::Matches($script:daemonL, '(?m)^\s*\$models = ')).Count | Should -Be 1
        $script:daemonL | Should -Match 'Models\s+= \$models'
        $script:synthL | Should -Not -Match '\$models = '
    }

    It 'los cambios de Ajustes recalculan los idiomas, las voces y los motores' {
        $script:synthL | Should -Match 'Get-ReaderLanguages -Paths \$paths -Settings \$settings -Catalog \$languageCatalog'
        $script:synthL | Should -Match 'Set-LanguageEngines -Languages \$lectura\.Detect'
        $script:synthL | Should -Match 'Set-ReaderLanguages -Languages \$lectura\.Detect'
    }

    It 'cada plan lleva el motor de cada idioma' {
        @([regex]::Matches($script:daemonL, '(Build|New)-SpeechPlan -Text \$Text -Requested \$Requested')).Count | Should -Be 2
        @([regex]::Matches($script:daemonL, "-EngineEn \`$engines\['en'\] -Engines \`$engines")).Count | Should -Be 1
        # El plan que ya se muestra mientras se prepara (1.11.0) usa su copia.
        @([regex]::Matches($script:daemonL, "-EngineEn \`$planEngines\['en'\] -Engines \`$planEngines")).Count | Should -Be 1
    }

    It 'read_aloud.ps1 acepta codigos en -Language y usa los mismos idiomas en -ShowPlan y -Direct' {
        $script:lectorL | Should -Match "\[ValidatePattern\('\^\(\?i\)\(auto\|spanish\|english\|\[a-z\]\{2\}\)\`$'\)\]"
        @([regex]::Matches($script:lectorL, '(?m)^\s+Initialize-ReaderLanguages\s*$')).Count | Should -Be 2
        $script:lectorL | Should -Not -Match '(?m)^\s+Initialize-SpeechTerms -Paths \$paths\s*$'
    }
}

Describe 'Get-PiperVoiceCatalog y las voces de un idioma' {
    BeforeAll {
        $script:catV = @{
            Origenes = @{ VocesPiper = 'https://example.org/voces/' }
            Idiomas  = @{
                es = @{ Voz = 'es_MX-a-high'; VozRapida = 'es_MX-b-medium' }
                fr = @{ Voz = 'fr_FR-c-medium' }
                de = @{ Voz = 'de_DE-d-medium'; VozRapida = 'de_DE-d-medium' }
            }
            Voces    = @{
                'es_MX-a-high'   = @{ Idioma = 'es'; Ruta = 'es/es_MX/a/high/es_MX-a-high'; Bytes = 1; Sha256 = 'AB'; JsonSha256 = 'CD'; Licencia = 'CC0' }
                'es_MX-b-medium' = @{ Idioma = 'es'; Ruta = '/es/es_MX/b/medium/es_MX-b-medium'; Bytes = 2 }
                'fr_FR-c-medium' = @{ Idioma = 'FR'; Ruta = 'fr/fr_FR/c/medium/fr_FR-c-medium'; Bytes = 3 }
                'sin-ruta'       = @{ Idioma = 'fr' }
                '..\fuera'       = @{ Idioma = 'fr'; Ruta = 'x' }
            }
        }
    }

    It 'arma las dos direcciones con el origen, sin barras de mas, y pasa los sha256 a minusculas' {
        $v = Get-PiperVoiceCatalog -Catalog $script:catV
        $v['es_MX-a-high'].ModelUrl | Should -BeExactly 'https://example.org/voces/es/es_MX/a/high/es_MX-a-high.onnx'
        $v['es_MX-b-medium'].ConfigUrl | Should -BeExactly 'https://example.org/voces/es/es_MX/b/medium/es_MX-b-medium.onnx.json'
        $v['es_MX-a-high'].Sha256 | Should -BeExactly 'ab'
        $v['fr_FR-c-medium'].Lang | Should -BeExactly 'fr'
    }

    It 'deja fuera una voz sin ruta o con un nombre que no sirve como archivo' {
        $v = Get-PiperVoiceCatalog -Catalog $script:catV
        $v.ContainsKey('sin-ruta') | Should -BeFalse
        $v.ContainsKey('..\fuera') | Should -BeFalse
        $v.Count | Should -Be 3
    }

    It 'sin el origen no hay voces' {
        (Get-PiperVoiceCatalog -Catalog @{ Voces = $script:catV.Voces }).Count | Should -Be 0
        (Get-PiperVoiceCatalog -Catalog $null).Count | Should -Be 0
    }

    It 'las voces de un idioma, ordenadas' {
        Get-LanguageVoiceNames -Catalog $script:catV -Lang 'es' | Should -Be @('es_MX-a-high', 'es_MX-b-medium')
        @(Get-LanguageVoiceNames -Catalog $script:catV -Lang 'it').Count | Should -Be 0
    }

    It 'la voz mas rapida: solo los idiomas con una distinta' {
        $m = Get-FasterVoiceMap -Catalog $script:catV
        $m.Count | Should -Be 1
        $m['es_MX-a-high'] | Should -BeExactly 'es_MX-b-medium'
    }
}

Describe 'Get-SetupLanguagePlan (setup.ps1 -Languages, -AddLanguage, -RemoveLanguage)' {
    BeforeAll {
        $script:catP = @{ Idiomas = @{ es = @{}; en = @{}; fr = @{} } }
    }

    It 'sin nada: la voz de los activos, sin guardar; los que el catalogo no tiene no se instalan' {
        $p = Get-SetupLanguagePlan -Catalog $script:catP -Current @('es', 'en', 'de')
        $p.Mode | Should -BeExactly 'normal'
        $p.Install | Should -Be @('es', 'en')
        $p.Save | Should -BeFalse
    }

    It '-Languages: esos, con el espanol primero, y se guardan' {
        $p = Get-SetupLanguagePlan -Catalog $script:catP -Current @('es', 'en') -Languages @('fr,en')
        $p.Install | Should -Be @('es', 'fr', 'en')
        $p.Active | Should -Be @('es', 'fr', 'en')
        $p.Save | Should -BeTrue
    }

    It '-Languages con un idioma que el catalogo no tiene es un error' {
        { Get-SetupLanguagePlan -Catalog $script:catP -Languages @('es', 'de') } | Should -Throw "*'de'*"
        { Get-SetupLanguagePlan -Catalog $script:catP -Languages @('es,francais') } | Should -Throw "*'francais'*"
    }

    It '-AddLanguage: solo su voz, y los activos con el' {
        $p = Get-SetupLanguagePlan -Catalog $script:catP -Current @('es', 'en') -Add 'FR'
        $p.Mode | Should -BeExactly 'add'
        $p.Install | Should -Be @('fr')
        $p.Active | Should -Be @('es', 'en', 'fr')
        $p.Save | Should -BeTrue
        { Get-SetupLanguagePlan -Catalog $script:catP -Add 'de' } | Should -Throw "*'de'*"
    }

    It '-RemoveLanguage: ninguna voz, los activos sin el; el espanol no se quita' {
        $p = Get-SetupLanguagePlan -Catalog $script:catP -Current @('es', 'en', 'fr') -Remove 'fr'
        $p.Mode | Should -BeExactly 'remove'
        @($p.Install).Count | Should -Be 0
        $p.Active | Should -Be @('es', 'en')
        $p.Remove | Should -BeExactly 'fr'
        { Get-SetupLanguagePlan -Catalog $script:catP -Remove 'es' } | Should -Throw '*espanol*'
        { Get-SetupLanguagePlan -Catalog $script:catP -Remove 'french' } | Should -Throw '*codigo*'
    }

    It '-SkipEnglish: sin el ingles y sin guardar, como en la 1.5; con -Languages, sin el ingles y se guarda' {
        $p = Get-SetupLanguagePlan -Catalog $script:catP -Current @('es', 'en', 'fr') -SkipEnglish
        $p.Install | Should -Be @('es', 'fr')
        $p.Save | Should -BeFalse
        $p = Get-SetupLanguagePlan -Catalog $script:catP -Languages @('es,en') -SkipEnglish
        $p.Active | Should -Be @('es')
        $p.Save | Should -BeTrue
    }

    It 'dos pedidos a la vez es un error' {
        { Get-SetupLanguagePlan -Catalog $script:catP -Add 'fr' -Remove 'fr' } | Should -Throw '*solo una*'
        { Get-SetupLanguagePlan -Catalog $script:catP -Languages @('es') -Add 'fr' } | Should -Throw '*solo una*'
    }
}

Describe 'Get-VoicesToRemove' {
    BeforeAll {
        $script:catR = @{
            Idiomas = @{ es = @{ Voz = 'es_MX-a-high'; VozRapida = 'es_MX-b-medium' }; fr = @{ Voz = 'fr_FR-c-medium' } }
            Voces   = @{ 'es_MX-a-high' = @{ Idioma = 'es' }; 'es_MX-b-medium' = @{ Idioma = 'es' }; 'fr_FR-c-medium' = @{ Idioma = 'fr' }; 'fr_FR-d-low' = @{ Idioma = 'fr' } }
        }
    }

    It 'las del catalogo de ese idioma y la elegida para el' {
        $s = @{ Voices = @{ fr = 'fr_FR-propia-high' } }
        Get-VoicesToRemove -Catalog $script:catR -Settings $s -Lang 'fr' -Active @('es') | Should -Be @('fr_FR-c-medium', 'fr_FR-d-low', 'fr_FR-propia-high')
    }

    It 'no borra una voz que usa otro idioma activo' {
        # Raro, pero posible a mano: leer el frances con la voz de otro idioma.
        $s = @{ Voices = @{ es = 'fr_FR-d-low'; fr = 'fr_FR-c-medium' } }
        Get-VoicesToRemove -Catalog $script:catR -Settings $s -Lang 'fr' -Active @('es') | Should -Be @('fr_FR-c-medium')
    }

    It 'un nombre de voz que no sirve como archivo no se borra' {
        $s = @{ Voices = @{ fr = '..\..\otra' } }
        Get-VoicesToRemove -Catalog $script:catR -Settings $s -Lang 'fr' -Active @('es') | Should -Not -Contain '..\..\otra'
    }
}
