#
# ReadAloud.NormalizacionIdiomas.Tests.ps1
# La normalizacion por idioma (ADR 0018, parte 3): las unidades, las flechas,
# la barra y ML con las palabras de cada idioma (config\idiomas\<codigo>.json),
# el diccionario de pronunciacion de cada idioma, el motor por idioma en el
# plan y los textos de medida de la voz. Lo de es y en lo fijan las pruebas
# de ReadAloud.Text.Tests.ps1 y los planes de tests\fixtures, que no cambian.
# Las letras con tilde van como <00E9>: este archivo es ASCII.

BeforeAll {
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Text.ps1')
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Voices.ps1')

    function ConvertFrom-Escaped {
        param([string]$Text)
        return [regex]::Replace($Text, '<([0-9A-Fa-f]{4})>', { param($m) [string][char][Convert]::ToInt32($m.Groups[1].Value, 16) })
    }
}

AfterAll {
    Set-DetectionLanguages -Languages @('es', 'en')
}

Describe 'Expand-Units en frances' {
    BeforeAll { Set-DetectionLanguages -Languages @('es', 'en', 'fr') }
    AfterAll { Set-DetectionLanguages -Languages @('es', 'en') }

    It '<Texto> -> <Esperado>' -ForEach @(
        @{ Texto = 'il p<00E8>se 8 GB'; Esperado = 'il p<00E8>se 8 gigaoctets' }
        @{ Texto = 'il p<00E8>se 5 Go'; Esperado = 'il p<00E8>se 5 gigaoctets' }
        @{ Texto = 'il p<00E8>se 1 Mo'; Esperado = 'il p<00E8>se 1 m<00E9>gaoctet' }
        @{ Texto = 'en 300 ms'; Esperado = 'en 300 millisecondes' }
        @{ Texto = 'en 45 s'; Esperado = 'en 45 secondes' }
        @{ Texto = 'en 1 h'; Esperado = 'en 1 heure' }
        @{ Texto = 'le MB qui manque'; Esperado = 'le m<00E9>gaoctet qui manque' }
        @{ Texto = 'les MB qui restent'; Esperado = 'les m<00E9>gaoctets qui restent' }
        @{ Texto = 'combien de GB'; Esperado = 'combien de gigaoctets' }
        # "Go" o "Mo" sin numero no son unidades.
        @{ Texto = 'Go west'; Esperado = 'Go west' }
    ) {
        Expand-Units -Text (ConvertFrom-Escaped $Texto) -Lang 'fr' | Should -BeExactly (ConvertFrom-Escaped $Esperado)
    }

    It 'en espanol, con el frances activo, sigue igual' {
        Expand-Units -Text 'los GB que quedan en 45 s' -Lang 'es' | Should -BeExactly 'los gigabytes que quedan en 45 segundos'
    }
}

Describe 'Expand-Units sin el frances activo' {
    It '"les MB" no pide plural: "les" es una palabra de plural del frances' {
        Set-DetectionLanguages -Languages @('es', 'en')
        Expand-Units -Text 'les MB' -Lang 'fr' | Should -BeExactly (ConvertFrom-Escaped 'les m<00E9>gaoctet')
    }

    It 'un idioma sin .json dice las unidades en ingles, como en la 1.5' {
        Expand-Units -Text 'it is 8 GB in 45 s' -Lang 'xx' | Should -BeExactly 'it is 8 gigabytes in 45 s'
    }
}

Describe 'Normalize-ForSpeech por idioma' {
    BeforeAll { Set-SpeechTerms $null -Lang 'fr' }

    It 'dice las flechas en <Idioma>' -ForEach @(
        @{ Idioma = 'fr'; Esperado = 'a  vers  b y c  donne  d' }
        @{ Idioma = 'es'; Esperado = 'a  hacia  b y c  produce  d' }
        @{ Idioma = 'en'; Esperado = 'a  to  b y c  produces  d' }
        @{ Idioma = 'xx'; Esperado = 'a  to  b y c  produces  d' }
    ) {
        Normalize-ForSpeech -Text 'a -> b y c => d' -Lang $Idioma | Should -BeExactly $Esperado
    }

    It 'la flecha de una ruta tambien' {
        Normalize-ForSpeech -Text ('a ' + [char]0x2192 + ' b') -Lang 'fr' | Should -BeExactly 'a  vers  b'
    }

    It 'la barra y ML' {
        Normalize-ForSpeech -Text 'docs/config' -Lang 'fr' | Should -BeExactly 'docs slash config'
        Normalize-ForSpeech -Text 'un mod<00E8>le de ML' -Lang 'fr' -MlMode 'Letters' | Should -BeExactly 'un mod<00E8>le de M L'
        Normalize-ForSpeech -Text 'un modelo de ML' -Lang 'es' -MlMode 'Letters' | Should -BeExactly 'un modelo de eme ele'
    }
}

Describe 'Get-SpeechWords' {
    It 'lo que un idioma no trae sale del ingles' {
        $p = Get-SpeechWords -Lang 'xx'
        $p.Arrows['->'] | Should -BeExactly 'to'
        $p.Slash | Should -BeExactly 'slash'
        @($p.Units | ForEach-Object { $_.Word }) | Should -Be @('kilometer per hour', 'gigabit per second', 'megabit per second', 'milliliter', 'terabyte', 'gigabyte', 'megabyte', 'kilobyte')
    }

    It 'el espanol trae tambien las unidades de tiempo, en orden (ms antes que s)' {
        $p = Get-SpeechWords -Lang 'es'
        @($p.Units | ForEach-Object { $_.Pattern }) | Should -Be @('km/h', 'Gb/s', 'Mb/s', 'm[lL]', 'TB', 'GB', 'MB', '[kK]B', 'ms', 's', 'min', 'h')
        @($p.Units | Where-Object { $_.NumberOnly -and $_.Pattern -notmatch '/|\[lL\]' } | ForEach-Object { $_.Word }) | Should -Be @('milisegundo', 'segundo', 'minuto', 'hora')
    }
}

Describe 'El diccionario de pronunciacion de cada idioma' {
    BeforeAll {
        $script:config = Join-Path $TestDrive 'config'
        $script:runtime = Join-Path $TestDrive 'runtime'
        New-Item -ItemType Directory -Path $script:config, $script:runtime | Out-Null
        $utf8 = New-Object Text.UTF8Encoding($false)
        [IO.File]::WriteAllText((Join-Path $script:config 'terms_fr.tsv'), "GitHub`tguite heube`n", $utf8)
        [IO.File]::WriteAllText((Join-Path $script:runtime 'terminos_usuario_fr.tsv'), "Bergamot`tbergamote`n", $utf8)
        $script:rutas = @{ TermsFile = (Join-Path $TestDrive 'no_es.tsv'); TermsFileEn = (Join-Path $TestDrive 'no_en.tsv')
                           UserTermsFileEs = (Join-Path $TestDrive 'no_ues.tsv'); UserTermsFileEn = (Join-Path $TestDrive 'no_uen.tsv')
                           ConfigDir = $script:config; RuntimeDir = $script:runtime }
    }
    AfterAll { Set-SpeechTerms $null -Lang 'fr' }

    It 'es y en usan las rutas de siempre; los demas, terms_<codigo>.tsv' {
        (Get-SpeechTermsPaths -Paths $script:rutas -Lang 'es').Base | Should -Be $script:rutas.TermsFile
        (Get-SpeechTermsPaths -Paths $script:rutas -Lang 'en').User | Should -Be $script:rutas.UserTermsFileEn
        (Get-SpeechTermsPaths -Paths $script:rutas -Lang 'fr').Base | Should -Be (Join-Path $script:config 'terms_fr.tsv')
        (Get-SpeechTermsPaths -Paths $script:rutas -Lang 'fr').User | Should -Be (Join-Path $script:runtime 'terminos_usuario_fr.tsv')
    }

    It 'sin ConfigDir ni RuntimeDir, un idioma nuevo queda sin diccionario y no falla' {
        $r = Get-SpeechTermsPaths -Paths @{ TermsFile = 'a'; TermsFileEn = 'b' } -Lang 'fr'
        $r.Base | Should -BeExactly ''
        { Initialize-SpeechTerms -Paths @{ TermsFile = 'a'; TermsFileEn = 'b' } -Languages @('fr') } | Should -Not -Throw
    }

    It 'carga el de fabrica y el del usuario del frances' {
        Initialize-SpeechTerms -Paths $script:rutas -Languages @('fr')
        Expand-EnglishTerms -Text 'le code est sur GitHub et Bergamot' -Lang 'fr' | Should -BeExactly 'le code est sur guite heube et bergamote'
    }
}

Describe 'Build-SpeechPlan con el frances activo' {
    BeforeAll { Set-DetectionLanguages -Languages @('es', 'en', 'fr') }
    AfterAll { Set-DetectionLanguages -Languages @('es', 'en') }

    It 'un texto en frances va en frances, con sus unidades' {
        $texto = ConvertFrom-Escaped 'Le fichier que nous avons t<00E9>l<00E9>charg<00E9> hier p<00E8>se 8 Go et il est dans le dossier.'
        $plan = Build-SpeechPlan -Text $texto
        $plan.DocumentLang | Should -Be 'fr'
        @($plan.Chunks | ForEach-Object { $_.Lang } | Select-Object -Unique) | Should -Be @('fr')
        ($plan.Chunks | ForEach-Object { $_.Text }) -join ' ' | Should -Match 'gigaoctets'
    }

    It 'el motor del frances es Piper aunque el del espanol sea la voz propia' {
        # Con Engine 'qwen', el espanol usaria la grafia de Qwen de sus
        # terminos; el frances no tiene voz propia.
        Set-SpeechTerms (& { $m = New-Object System.Collections.Specialized.OrderedDictionary; $m['GitHub'] = 'piper'; $m }) `
            (& { $m = New-Object System.Collections.Specialized.OrderedDictionary; $m['GitHub'] = 'qwen'; $m }) -Lang 'fr'
        try {
            $texto = 'Nous avons mis le code sur GitHub parce que nous voulons le partager avec vous.'
            $plan = Build-SpeechPlan -Text $texto -Engine 'qwen' -EngineEn 'qwen'
            ($plan.Chunks | ForEach-Object { $_.Text }) -join ' ' | Should -Match 'piper'
            $plan = Build-SpeechPlan -Text $texto -Engines @{ fr = 'qwen' }
            ($plan.Chunks | ForEach-Object { $_.Text }) -join ' ' | Should -Match 'qwen'
        } finally {
            Set-SpeechTerms $null -Lang 'fr'
        }
    }
}

Describe 'Get-VoiceMeasureTexts por idioma' {
    It 'el frances trae las suyas, de su .json' {
        $t = Get-VoiceMeasureTexts -Lang 'fr'
        $t.Short | Should -Match '^Ceci est un court essai'
        $t.Long.Length | Should -BeGreaterThan 120
    }

    It 'un idioma sin las suyas usa las del ingles' {
        (Get-VoiceMeasureTexts -Lang 'de').Short | Should -BeExactly (Get-VoiceMeasureTexts -Lang 'en').Short
    }

    It 'es y en siguen siendo las de siempre' {
        (Get-VoiceMeasureTexts -Lang 'es').Short | Should -Match '^Esta es una prueba corta'
        (Get-VoiceMeasureTexts -Lang 'en').Short | Should -Match '^This is a short test'
    }
}
