#
# ReadAloud.TraduccionIdiomas.Tests.ps1
# La traduccion de los idiomas nuevos (ADR 0018, parte 5): a que idioma se
# traduce, la ruta de Bergamot por el ingles, los modelos del catalogo y como
# se escriben para translateLocally. Sin procesos ni red. Los textos van sin
# tildes (la deteccion no las necesita): el archivo es ASCII.

BeforeAll {
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Core.ps1')
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Languages.ps1')
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Text.ps1')
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Translate.ps1')
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Translators.ps1')
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Setup.ps1')
    $script:catalogo = Import-LanguageCatalog -Path (Join-Path $PSScriptRoot '..\config\idiomas.psd1')
}

AfterAll {
    Set-DetectionLanguages -Languages @('es', 'en')
}

Describe 'Get-TranslationChoice (entre que idiomas se traduce)' {
    It 'con la app en espanol: al espanol y, desde el espanol, al ingles' {
        $r = Get-TranslationChoice -Settings @{ MainLanguage = 'auto'; SecondLanguage = 'auto' } -Detect @('es', 'en') -UiLanguage 'es'
        @($r.Languages) | Should -Be @('es', 'en')
        $r.Main | Should -BeExactly 'es'
        $r.Second | Should -BeExactly 'en'
    }

    It 'con la app en ingles es al reves' {
        $r = Get-TranslationChoice -Settings @{ MainLanguage = 'auto'; SecondLanguage = 'auto' } -Detect @() -UiLanguage 'en'
        @($r.Languages) | Should -Be @('es', 'en')
        $r.Main | Should -BeExactly 'en'
        $r.Second | Should -BeExactly 'es'
    }

    It 'suma el idioma que se lee y puede ser el principal' {
        $r = Get-TranslationChoice -Settings @{ MainLanguage = 'fr'; SecondLanguage = 'auto' } -Detect @('es', 'en', 'fr') -UiLanguage 'es'
        @($r.Languages) | Should -Be @('es', 'en', 'fr')
        $r.Main | Should -BeExactly 'fr'
        $r.Second | Should -BeExactly 'en'
    }

    It 'un principal sin voz lista cuenta como auto' {
        $r = Get-TranslationChoice -Settings @{ MainLanguage = 'fr'; SecondLanguage = 'auto' } -Detect @('es', 'en') -UiLanguage 'es'
        $r.Main | Should -BeExactly 'es'
    }
}

Describe 'Get-TranslationDirection con principal y segundo' {
    BeforeAll { Set-DetectionLanguages -Languages @('es', 'en', 'fr') }
    AfterAll { Set-DetectionLanguages -Languages @('es', 'en') }

    It 'frances va al principal' {
        $d = Get-TranslationDirection -Text 'Nous avons recu votre message et nous allons vous repondre dans les prochains jours.' -Main 'es' -Second 'en'
        $d.Source | Should -BeExactly 'fr'
        $d.Target | Should -BeExactly 'es'
    }

    It 'un texto que ya esta en el principal va al segundo' {
        $d = Get-TranslationDirection -Text 'La reunion se movio al jueves porque la sala no esta disponible.' -Main 'es' -Second 'en'
        $d.Target | Should -BeExactly 'en'
    }

    It 'ingles va al principal' {
        $d = Get-TranslationDirection -Text 'The meeting was moved to Thursday because the room is not available.' -Main 'es' -Second 'en'
        $d.Source | Should -BeExactly 'en'
        $d.Target | Should -BeExactly 'es'
    }

    It 'sin principal queda como en la 1.5: el frances al espanol' {
        $d = Get-TranslationDirection -Text 'Nous avons recu votre message et nous allons vous repondre dans les prochains jours.'
        $d.Target | Should -BeExactly 'es'
    }

    It 'sin segundo (solo queda el principal) usa el par es-en' {
        $d = Get-TranslationDirection -Text 'La reunion se movio al jueves porque la sala no esta disponible.' -Main 'es' -Second ''
        $d.Target | Should -BeExactly 'en'
    }
}

Describe 'El idioma que se pide a la lectura de una traduccion' {
    BeforeAll { Set-TranslationLanguageNames -Names (Get-TranslationLanguageNames -Catalog $script:catalogo) }

    It 'Hy-MT2 recibe el nombre en ingles de un idioma nuevo' {
        $script:RA_LanguageNames['fr'] | Should -BeExactly 'French'
        $script:RA_LanguageNames['es'] | Should -BeExactly 'Spanish'
    }

    It 'los subtitulos de un texto en frances piden leer en fr' {
        $m = Get-TranslationReadingMode -Source 'fr' -Target 'es' -Subtitles $true
        $m.ReadOriginal | Should -BeTrue
        $m.Requested | Should -BeExactly 'fr'
    }

    It 'una traduccion al frances se lee en fr' {
        $m = Get-TranslationReadingMode -Source 'es' -Target 'fr'
        $m.Requested | Should -BeExactly 'fr'
    }

    It 'es y en siguen pidiendo Spanish y English' {
        (Get-TranslationReadingMode -Source 'en' -Target 'es').Requested | Should -BeExactly 'Spanish'
        (Get-TranslationReadingMode -Source 'es' -Target 'en').Requested | Should -BeExactly 'English'
    }
}

Describe 'La ruta de Bergamot' {
    It 'el par directo es un solo paso' {
        $r = Get-BergamotRoute -Source 'fr' -Target 'en' -Pairs @('en-es', 'es-en', 'fr-en', 'en-fr')
        $r.Count | Should -Be 1
        $r[0].Source | Should -BeExactly 'fr'
        $r[0].Target | Should -BeExactly 'en'
    }

    It 'sin par directo pasa por el ingles (fr-es)' {
        $r = Get-BergamotRoute -Source 'fr' -Target 'es' -Pairs @('en-es', 'es-en', 'fr-en', 'en-fr')
        $r.Count | Should -Be 2
        ($r | ForEach-Object { $_.Source + '-' + $_.Target }) -join ' ' | Should -BeExactly 'fr-en en-es'
    }

    It 'y al reves (es-fr)' {
        $r = Get-BergamotRoute -Source 'es' -Target 'fr' -Pairs @('en-es', 'es-en', 'fr-en', 'en-fr')
        ($r | ForEach-Object { $_.Source + '-' + $_.Target }) -join ' ' | Should -BeExactly 'es-en en-fr'
    }

    It 'si falta un modelo no hay ruta' {
        (Get-BergamotRoute -Source 'fr' -Target 'es' -Pairs @('en-es', 'es-en')).Count | Should -Be 0
    }

    It 'sin saber que pares hay, directo, como en la 1.5' {
        $r = Get-BergamotRoute -Source 'en' -Target 'es'
        $r.Count | Should -Be 1
        $r[0].Target | Should -BeExactly 'es'
    }

    It 'Invoke-BergamotRoute pasa la primera traduccion a la segunda' {
        Mock Invoke-BergamotTranslate { return "$Text [$Source>$Target]" }
        $ruta = Get-BergamotRoute -Source 'fr' -Target 'es' -Pairs @('fr-en', 'en-es')
        $salida = Invoke-BergamotRoute -Client @{} -Text 'bonjour' -Route $ruta
        $salida | Should -BeExactly 'bonjour [fr>en] [en>es]'
        Should -Invoke Invoke-BergamotTranslate -Times 2 -Exactly
    }

    It 'Invoke-BergamotRoute corrige "play" al pasar del ingles al espanol, y solo ahi (1.6.1)' {
        Mock Invoke-BergamotTranslate {
            if ($Target -eq 'en') { return 'The first sentence plays right away.' }
            return 'La primera frase se juega de inmediato.'
        }
        $fr = Get-BergamotRoute -Source 'fr' -Target 'es' -Pairs @('fr-en', 'en-es')
        Invoke-BergamotRoute -Client @{} -Text 'La premiere phrase est lue.' -Route $fr | Should -BeExactly 'La primera frase se reproduce de inmediato.'
        $pt = Get-BergamotRoute -Source 'en' -Target 'pt' -Pairs @('en-pt')
        Invoke-BergamotRoute -Client @{} -Text 'The first sentence plays right away.' -Route $pt | Should -BeExactly 'La primera frase se juega de inmediato.'
    }
}

Describe 'Los pares instalados (Get-BergamotPairs)' {
    BeforeAll {
        $script:dirT = Join-Path $TestDrive 'trad'
        $modelos = Join-Path $script:dirT 'translateLocally\models'
        foreach ($n in 'en-es-base-memory', 'fr-en-base-memory', 'en-fr-base-memory', 'otra-cosa') {
            New-Item -ItemType Directory -Path (Join-Path $modelos $n) -Force | Out-Null
        }
        foreach ($n in 'en-es-base-memory', 'fr-en-base-memory') {
            Set-Content -LiteralPath (Join-Path $modelos "$n\config.intgemm8bitalpha.yml") -Value 'x'
        }
        Set-Content -LiteralPath (Join-Path $script:dirT 'translateLocally\translateLocally.exe') -Value 'x'
    }

    It 'solo las carpetas de un par con su configuracion escrita' {
        $p = Get-BergamotPairs -ModelsDir (Join-Path $script:dirT 'translateLocally\models')
        @($p) | Should -Be @('en-es', 'fr-en')
    }

    It 'sin la carpeta no hay pares' {
        (Get-BergamotPairs -ModelsDir (Join-Path $TestDrive 'no_existe')).Count | Should -Be 0
    }

    It 'Get-InstalledTranslators los anota en Bergamot' {
        $t = @(Get-InstalledTranslators -TranslateDir $script:dirT)
        $t[0].Id | Should -BeExactly 'bergamot'
        @($t[0].Pairs) | Should -Be @('en-es', 'fr-en')
    }
}

Describe 'Los modelos de Bergamot del catalogo' {
    It 'el frances tiene en-fr y fr-en; el espanol y el ingles, ninguno' {
        @(Get-TranslationPairNames -Catalog $script:catalogo -Lang 'fr') | Should -Be @('en-fr', 'fr-en')
        @(Get-TranslationPairNames -Catalog $script:catalogo -Lang 'es').Count | Should -Be 0
        @(Get-TranslationPairNames -Catalog $script:catalogo -Lang 'en').Count | Should -Be 0
    }

    It 'son tres piezas por sentido, de una direccion fija, con tamano, sha256 y destino' {
        $piezas = @(Get-TranslationPieces -Catalog $script:catalogo -Lang 'fr')
        $piezas.Count | Should -Be 6
        $base = [string]$script:catalogo.Origenes.Bergamot
        foreach ($p in $piezas) {
            $p.Url | Should -Match ('^' + [regex]::Escape($base) + '/models/' + $p.Pair + '/retrain_hr_[^/]+/exported/[^/]+\.gz$') -Because $p.Id
            $p.Bytes | Should -BeGreaterThan 0 -Because $p.Id
            $p.Sha256 | Should -Match '^[0-9a-f]{64}$' -Because $p.Id
            $p.Destino | Should -Match ('^translateLocally\\models\\' + $p.Pair + '-base-memory\\') -Because $p.Id
            $p.Tipo | Should -BeExactly 'gz' -Because $p.Id
        }
        # 52 MB en total (los tamanos medidos el 1 dic).
        ($piezas | ForEach-Object { $_.Bytes } | Measure-Object -Sum).Sum | Should -Be 51987187
    }

    It 'el modelo, la lista corta y el vocabulario de fr-en son los comprobados el 1 dic' {
        $p = @{}
        foreach ($x in @(Get-TranslationPieces -Catalog $script:catalogo -Lang 'fr')) { $p[$x.Id] = $x }
        $p['bergamot-fren-modelo'].Bytes | Should -Be 23175075
        $p['bergamot-fren-modelo'].Sha256 | Should -BeExactly '06b1eeedd3944260d00a393d12ec7192490c5b7c930b97212faf4d5f5c90a2ee'
        $p['bergamot-fren-lex'].Bytes | Should -Be 2649934
        $p['bergamot-enfr-modelo'].Bytes | Should -Be 23045432
        $p['bergamot-enfr-vocab'].Bytes | Should -Be 409706
    }

    It 'todas tienen licencia' {
        foreach ($par in 'fr-en', 'en-fr') { $script:catalogo.Pares[$par].Traduccion.Licencia | Should -BeExactly 'MPL 2.0' }
    }
}

Describe 'Write-BergamotModel' {
    BeforeEach {
        $script:carpeta = Join-Path $TestDrive ('m' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Path $script:carpeta | Out-Null
    }

    It 'con un solo vocabulario lo usa dos veces y escribe model_info.json sin BOM' {
        foreach ($n in 'model.fren.intgemm.alphas.bin', 'lex.50.50.fren.s2t.bin', 'vocab.fren.spm') { Set-Content -LiteralPath (Join-Path $script:carpeta $n) -Value 'x' }
        Write-BergamotModel -Folder $script:carpeta -Source 'fr' -Target 'en' -SourceName 'French' -TargetName 'English'

        $yml = [IO.File]::ReadAllText((Join-Path $script:carpeta 'config.intgemm8bitalpha.yml'))
        $yml | Should -Match '- model\.fren\.intgemm\.alphas\.bin'
        ([regex]::Matches($yml, '- vocab\.fren\.spm')).Count | Should -Be 2
        $bytes = [IO.File]::ReadAllBytes((Join-Path $script:carpeta 'model_info.json'))
        $bytes[0] | Should -Be 0x7B
        $info = [IO.File]::ReadAllText((Join-Path $script:carpeta 'model_info.json')) | ConvertFrom-Json
        $info.shortName | Should -BeExactly 'fr-en-base-memory'
        $info.modelName | Should -BeExactly 'French-English base-memory'
        $info.srcTags.fr | Should -BeExactly 'French'
        $info.trgTag | Should -BeExactly 'en'
    }

    It 'con dos vocabularios usa los dos, el de origen primero' {
        foreach ($n in 'model.x.bin', 'lex.x.bin', 'srcvocab.x.spm', 'trgvocab.x.spm') { Set-Content -LiteralPath (Join-Path $script:carpeta $n) -Value 'x' }
        Write-BergamotModel -Folder $script:carpeta -Source 'en' -Target 'fr' -SourceName 'English' -TargetName 'French'
        $yml = [IO.File]::ReadAllText((Join-Path $script:carpeta 'config.intgemm8bitalpha.yml'))
        $yml | Should -Match '(?s)- srcvocab\.x\.spm\s+- trgvocab\.x\.spm'
    }

    It 'sin la lista corta falla con el par en el mensaje' {
        foreach ($n in 'model.x.bin', 'vocab.x.spm') { Set-Content -LiteralPath (Join-Path $script:carpeta $n) -Value 'x' }
        { Write-BergamotModel -Folder $script:carpeta -Source 'fr' -Target 'en' -SourceName 'French' -TargetName 'English' } | Should -Throw '*fr-en*'
    }
}

Describe 'setup.ps1 con la traduccion de un idioma' {
    BeforeAll {
        $script:setup = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\setup.ps1'))
        function Get-SetupBody {
            param([string]$Nombre)
            return [regex]::Match($script:setup, "(?s)function $Nombre \{.*?\n\}").Value
        }
    }

    It 'escribe los modelos con Write-BergamotModel, los es-en y los de cualquier otro idioma' {
        Get-SetupBody 'Initialize-BergamotModels' | Should -Match 'Write-BergamotModel'
        Get-SetupBody 'Initialize-BergamotModels' | Should -Match 'base-memory'
    }

    It 'agregar un idioma baja sus modelos y quitarlo los borra' {
        Get-SetupBody 'Add-SetupLanguage' | Should -Match 'Install-LanguageTranslation'
        Get-SetupBody 'Remove-SetupLanguage' | Should -Match 'Remove-LanguageTranslation'
    }

    It 'instalar la traduccion baja tambien la de los idiomas ya activos' {
        Get-SetupBody 'Install-BasicTranslation' | Should -Match 'Install-LanguageTranslation -Langs \$planIdiomas\.Active'
    }

    It 'comprueba que traduzcan: hacia el ingles y desde el' {
        $f = Get-SetupBody 'Test-BergamotWorks'
        $f | Should -Match 'TextosDeMedida\.Corta'
    }
}

Describe 'El proceso residente con la traduccion de los idiomas' {
    BeforeAll {
        $script:daemon = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\read_aloud_daemon.ps1'))
    }

    It 'la direccion usa el principal y el segundo' {
        $script:daemon | Should -Match 'Get-TranslationDirection[^\r\n]*-Main \(\[string\]\$tcfg\.Main\) -Second \(\[string\]\$tcfg\.Second\)'
    }

    It 'Bergamot va por la ruta, tambien para la frase del diccionario' {
        ([regex]::Matches($script:daemon, 'Invoke-BergamotRoute')).Count | Should -BeGreaterOrEqual 2
    }

    It 'los idiomas de la traduccion se calculan al arrancar y al cambiar los ajustes' {
        ([regex]::Matches($script:daemon, 'Update-TranslationLanguages -Detect')).Count | Should -BeGreaterOrEqual 2
    }
}
