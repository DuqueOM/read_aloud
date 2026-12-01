#
# ReadAloud.Languages.Tests.ps1
# Pruebas de lib\ReadAloud.Languages.ps1 (ADR 0018): el catalogo de idiomas,
# los idiomas activos, el idioma principal, el segundo y a cual se traduce.

BeforeAll {
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Core.ps1')
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Languages.ps1')

    function New-TestCatalog {
        # Un catalogo chico en una carpeta de la prueba: es, en y fr (beta),
        # con sus .json en UTF-8. Las tildes se escriben con [char].
        param([string]$Dir)
        New-Item -ItemType Directory -Path (Join-Path $Dir 'idiomas') -Force | Out-Null
        $psd = @"
@{
    Idiomas = @{
        fr = @{ Estado = 'beta'; Orden = 3; NombreIngles = 'French'; Voz = 'fr_FR-siwis-medium' }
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

    It 'estable solo si lo dice; si no, beta' {
        Get-LanguageStatus -Catalog $script:cat -Lang 'es' | Should -BeExactly 'estable'
        Get-LanguageStatus -Catalog $script:cat -Lang 'fr' | Should -BeExactly 'beta'
        Get-LanguageStatus -Catalog $script:cat -Lang 'xx' | Should -BeExactly 'beta'
        Get-LanguageStatus -Catalog $script:cat -Lang 'de' | Should -BeExactly 'beta'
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
        $r.Languages.fr.Status | Should -BeExactly 'beta'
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
        $piezas = @(Get-DictionaryPieces -Catalog $cat)
        @($piezas | ForEach-Object { $_.Id }) | Should -Be @('oewn2025', 'wikdict-en-es', 'wikdict-es-en')
    }
}
