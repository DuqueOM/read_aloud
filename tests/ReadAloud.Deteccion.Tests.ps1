#
# ReadAloud.Deteccion.Tests.ps1
# La deteccion de idioma con varios idiomas activos (ADR 0018, parte 2):
# los perfiles de config\idiomas\<codigo>.json, la regla de lo exclusivo, el
# alfabeto, el idioma forzado por codigo y las abreviaturas de cada idioma.
# Las frases con tildes se leen de un archivo UTF-8 de la prueba: este
# archivo es ASCII.

BeforeAll {
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Text.ps1')

    function ConvertFrom-Escaped {
        # '<00E9>' -> la letra: las frases de prueba van en ASCII.
        param([string]$Text)
        return [regex]::Replace($Text, '<([0-9A-Fa-f]{4})>', { param($m) [string][char][Convert]::ToInt32($m.Groups[1].Value, 16) })
    }

    $script:frases = @{
        fr = @(
            'Le chat dort sur le canap<00E9> pendant que nous travaillons dans la cuisine.'
            'Je ne sais pas pourquoi il est parti si t<00F4>t ce matin.'
            'Les r<00E9>sultats de l''<00E9>tude seront publi<00E9>s avant la fin de l''ann<00E9>e.'
            'Nous avons d<00E9>cid<00E9> de prendre le train parce que c''est plus rapide.'
            'Elle m''a dit qu''elle viendrait avec ses enfants demain soir.'
            'C''est une tr<00E8>s bonne id<00E9>e, mais il faut encore la tester.'
            'Pouvez-vous m''expliquer comment fonctionne ce programme ?'
            'Il fait beau aujourd''hui, alors nous allons nous promener au parc.'
        ) | ForEach-Object { ConvertFrom-Escaped $_ }
        es = @(
            'El gato duerme en el sof<00E1> mientras trabajamos en la cocina.'
            'No s<00E9> por qu<00E9> se fue tan temprano esta ma<00F1>ana.'
            'Los resultados del estudio se publicar<00E1>n antes de que termine el a<00F1>o.'
            'Decidimos tomar el tren porque es m<00E1>s r<00E1>pido que el autob<00FA>s.'
            'La configuraci<00F3>n del servidor tiene que estar lista para ma<00F1>ana.'
            'Hoy probamos la lectura con una voz nueva y funciona bien.'
        ) | ForEach-Object { ConvertFrom-Escaped $_ }
        en = @(
            'The results of the study will be published before the end of the year.'
            'We decided to take the train because it is faster than the bus.'
            'This is a sentence that was written in English for the test.'
            'The server configuration needs to be ready by tomorrow morning.'
        )
    }
}

AfterAll {
    Set-DetectionLanguages -Languages @('es', 'en')
}

Describe 'Los perfiles de config\idiomas' {
    It 'se cargan al cargar la biblioteca: es, en y fr' {
        $script:RA_LangProfiles.ContainsKey('es') | Should -BeTrue
        $script:RA_LangProfiles.ContainsKey('en') | Should -BeTrue
        $script:RA_LangProfiles.ContainsKey('fr') | Should -BeTrue
    }

    It 'compiten es y en por defecto, como en la 1.5' {
        @(Get-DetectionLanguages) | Should -Be @('es', 'en')
    }

    It 'las listas de es y en son las de la 1.5 (107 y 114 palabras, 14 letras)' {
        $script:RA_LangProfiles.es.Stops.Count | Should -Be 107
        $script:RA_LangProfiles.en.Stops.Count | Should -Be 114
        $script:RA_LangProfiles.es.Letters.Count | Should -Be 14
        $script:RA_LangProfiles.es.Letters -ccontains ([string][char]0x00BF) | Should -BeTrue
    }

    It 'es y en no comparten palabras funcionales: la regla de lo exclusivo no cambia nada' {
        $comunes = @($script:RA_LangProfiles.es.Stops | Where-Object { $script:RA_LangProfiles.en.Stops.Contains($_) })
        $comunes.Count | Should -Be 0
    }

    It 'las palabras con tilde del .json se comparan sin tilde' {
        $script:RA_LangProfiles.fr.Stops.Contains('apres') | Should -BeTrue
        $script:RA_LangProfiles.fr.Stops.Contains('etre') | Should -BeTrue
    }

    It 'las abreviaturas activas son las de la 1.5' {
        $antes = @('sr', 'sra', 'srta', 'sres', 'sras', 'dr', 'dra', 'dres', 'lic', 'ing', 'prof', 'ud', 'uds',
                   'pag', 'num', 'aprox', 'p.ej', 'ee.uu', 'a.m', 'p.m', 'mr', 'mrs', 'ms', 'st', 'vs', 'e.g', 'i.e', 'u.s', 'u.k')
        @($script:RA_Abbreviations | Sort-Object) | Should -Be @($antes | Sort-Object)
        @($script:RA_AbbreviationsBeforeNumber | Sort-Object) | Should -Be @(@('no', 'jan', 'feb', 'mar', 'apr', 'jun', 'jul', 'aug', 'sep', 'sept', 'oct', 'nov', 'dec') | Sort-Object)
    }

    It 'un .json roto avisa y los demas idiomas siguen' {
        $dir = Join-Path $TestDrive 'perfiles'
        New-Item -ItemType Directory -Path $dir | Out-Null
        Set-Content -LiteralPath (Join-Path $dir 'xx.json') -Value '{ roto'
        Set-Content -LiteralPath (Join-Path $dir 'yy.json') -Value '{ "Funcionales": ["yyy"] }'
        $avisos = @(Import-LanguageProfiles -DataDir $dir 3>&1 | Where-Object { $_ -is [Management.Automation.WarningRecord] })
        $avisos.Count | Should -Be 1
        $script:RA_LangProfiles.ContainsKey('yy') | Should -BeTrue
        $script:RA_LangProfiles.ContainsKey('es') | Should -BeTrue
        $script:RA_LangProfiles.Remove('yy')
    }
}

Describe 'Sin el frances activo' {
    BeforeAll { Set-DetectionLanguages -Languages @('es', 'en') }

    It 'una frase en frances nunca sale fr: <_>' -ForEach @(0, 1, 2, 3) {
        (Get-LanguageProfile -Text $script:frases.fr[$_]).Lang | Should -Not -Be 'fr'
    }

    It 'pedir fr a la fuerza no sirve si no esta activo' {
        Get-DocumentLanguage -Text $script:frases.es[0] -Requested 'fr' | Should -Be 'es'
    }
}

Describe 'Con el frances activo (es, en, fr)' {
    BeforeAll { Set-DetectionLanguages -Languages @('es', 'en', 'fr') }
    AfterAll { Set-DetectionLanguages -Languages @('es', 'en') }

    It 'frances: <_>' -ForEach @(0, 1, 2, 3, 4, 5, 6, 7) {
        $p = Get-LanguageProfile -Text $script:frases.fr[$_]
        $p.Lang | Should -Be 'fr' -Because ($script:frases.fr[$_] + ' (' + (($p.Scores.GetEnumerator() | Sort-Object Name | ForEach-Object { '{0}={1:N3}' -f $_.Name, $_.Value }) -join ' ') + ')')
    }

    It 'espanol: <_>' -ForEach @(0, 1, 2, 3, 4, 5) {
        $p = Get-LanguageProfile -Text $script:frases.es[$_]
        $p.Lang | Should -Be 'es' -Because ($script:frases.es[$_] + ' (' + (($p.Scores.GetEnumerator() | Sort-Object Name | ForEach-Object { '{0}={1:N3}' -f $_.Name, $_.Value }) -join ' ') + ')')
    }

    It 'ingles: <_>' -ForEach @(0, 1, 2, 3) {
        (Get-LanguageProfile -Text $script:frases.en[$_]).Lang | Should -Be 'en'
    }

    It 'da el puntaje de cada idioma activo' {
        $p = Get-LanguageProfile -Text $script:frases.fr[0]
        @($p.Scores.Keys | Sort-Object) | Should -Be @('en', 'es', 'fr')
        $p.Scores.fr | Should -BeGreaterThan $p.Scores.es
    }

    It 'una palabra de dos idiomas activos no cuenta para ninguno ("de", "la", "que")' {
        $t = Get-DetectionTables -Languages (Get-DetectionLanguages)
        foreach ($w in @('de', 'la', 'que', 'un', 'les')) { $t.Owners.ContainsKey($w) | Should -BeFalse -Because $w }
        $t.Owners['avec'] | Should -Be 'fr'
        $t.Owners['the'] | Should -Be 'en'
        $t.Owners['para'] | Should -Be 'es'
    }

    It 'la e con tilde aguda es del espanol y del frances: no cuenta para ninguno' {
        $t = Get-DetectionTables -Languages (Get-DetectionLanguages)
        $e = [string][char]0x00E9
        $t.Letters.es -ccontains $e | Should -BeFalse
        $t.Letters.fr -ccontains $e | Should -BeFalse
        $t.Letters.es -ccontains ([string][char]0x00F1) | Should -BeTrue
        $t.Letters.fr -ccontains ([string][char]0x00E7) | Should -BeTrue
    }

    It 'con es y en solos, la e con tilde sigue contando para el espanol' {
        $t = Get-DetectionTables -Languages @('es', 'en')
        $t.Letters.es -ccontains ([string][char]0x00E9) | Should -BeTrue
    }

    It 'segmenta un texto en espanol con un parrafo en frances' {
        $texto = $script:frases.es[5] + ' ' + $script:frases.es[3] + ' ' + $script:frases.fr[0] + ' ' + $script:frases.fr[3]
        $segmentos = Split-IntoLanguageSegments -Text $texto -DocumentLang 'es'
        @($segmentos | ForEach-Object { $_.Lang }) | Should -Be @('es', 'fr')
    }

    It 'el idioma forzado por codigo' {
        Get-DocumentLanguage -Text $script:frases.es[0] -Requested 'fr' | Should -Be 'fr'
        Get-DocumentLanguage -Text $script:frases.fr[0] -Requested 'Spanish' | Should -Be 'es'
        # Split-IntoLanguageSegments devuelve una List[object]: sin @(), que
        # en este Windows falla con ella ("Argument types do not match").
        $segmentos = Split-IntoLanguageSegments -Text ($script:frases.es[0] + ' ' + $script:frases.en[0]) -DocumentLang 'fr' -Requested 'fr'
        $segmentos.Count | Should -Be 1
        $segmentos[0].Lang | Should -Be 'fr'
    }

    It 'las abreviaturas del frances no cortan la frase ("Mme. Dupont")' {
        $s = Split-IntoSentences -Text 'Nous avons vu Mme. Dupont hier. Elle va bien.'
        @($s).Count | Should -Be 2
    }

    It 'sin el frances, "Mme." si corta' {
        Set-DetectionLanguages -Languages @('es', 'en')
        try {
            $s = Split-IntoSentences -Text 'Nous avons vu Mme. Dupont hier. Elle va bien.'
            @($s).Count | Should -Be 3
        } finally {
            Set-DetectionLanguages -Languages @('es', 'en', 'fr')
        }
    }
}

Describe 'El alfabeto decide solo' {
    BeforeAll {
        # Un perfil de prueba con el alfabeto cirilico (sin .json en el repositorio).
        Register-LanguageProfile -Lang 'ru' -Data @{ Funcionales = @(); Alfabeto = '\p{IsCyrillic}' }
        $script:ruso = ConvertFrom-Escaped '<042D><0442><043E> <043F><0440><043E><0441><0442><043E><0439> <0442><0435><043A><0441><0442> <043D><0430> <0440><0443><0441><0441><043A><043E><043C> <044F><0437><044B><043A><0435>.'
    }
    AfterAll {
        $script:RA_LangProfiles.Remove('ru')
        Set-DetectionLanguages -Languages @('es', 'en')
    }

    It 'con el ruso activo, un texto en cirilico es ruso aunque no tenga palabras de la lista' {
        Set-DetectionLanguages -Languages @('es', 'en', 'ru')
        $p = Get-LanguageProfile -Text $script:ruso
        $p.Lang | Should -Be 'ru'
    }

    It 'con el ruso activo, un texto en espanol sigue siendo espanol' {
        Set-DetectionLanguages -Languages @('es', 'en', 'ru')
        (Get-LanguageProfile -Text $script:frases.es[2]).Lang | Should -Be 'es'
    }

    It 'sin el ruso activo, el cirilico no se decide' {
        Set-DetectionLanguages -Languages @('es', 'en')
        (Get-LanguageProfile -Text $script:ruso).Lang | Should -Be 'unknown'
    }
}

Describe 'Set-DetectionLanguages' {
    AfterEach { Set-DetectionLanguages -Languages @('es', 'en') }

    It 'deja fuera los idiomas sin perfil y los repetidos' {
        Set-DetectionLanguages -Languages @('es', 'EN', 'xx', 'en', 'fr')
        @(Get-DetectionLanguages) | Should -Be @('es', 'en', 'fr')
    }

    It 'Get-LanguageProfile puede comparar otros idiomas que los activos' {
        (Get-LanguageProfile -Text $script:frases.fr[2] -Languages @('es', 'fr')).Lang | Should -Be 'fr'
        @(Get-DetectionLanguages) | Should -Be @('es', 'en')
    }
}
