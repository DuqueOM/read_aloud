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

    # Las voces en espanol y en frances no dicen el signo: "-4 grados" sonaba
    # "4 grados" (medido con Whisper, ADR 0018, prueba 6).
    It 'dice el signo menos en <Idioma>: <Texto>' -ForEach @(
        @{ Idioma = 'es'; Texto = 'hace -4 grados'; Esperado = 'hace menos 4 grados' }
        @{ Idioma = 'es'; Texto = '-12 en la cuenta'; Esperado = 'menos 12 en la cuenta' }
        @{ Idioma = 'es'; Texto = 'cayo (-0,3 %) y x=-2'; Esperado = 'cayo (menos 0,3 %) y x=menos 2' }
        @{ Idioma = 'fr'; Texto = 'il fait -4 ce matin'; Esperado = 'il fait moins 4 ce matin' }
        @{ Idioma = 'fr'; Texto = 'il fait <2212>4'; Esperado = 'il fait moins 4' }
        # El ingles ya lo dice.
        @{ Idioma = 'en'; Texto = 'it is -4 today'; Esperado = 'it is -4 today' }
    ) {
        Normalize-ForSpeech -Text (ConvertFrom-Escaped $Texto) -Lang $Idioma | Should -BeExactly $Esperado
    }

    It 'no toma por signo un guion de rango, de nombre o de lista: <Texto>' -ForEach @(
        @{ Texto = 'de 10-20 paginas' }
        @{ Texto = 'el COVID-19 y UTC-5' }
        @{ Texto = 'el 2026-12-14' }
        @{ Texto = '- 3 manzanas' }
        @{ Texto = 'tienes 5 - 2' }
    ) {
        Normalize-ForSpeech -Text $Texto -Lang 'es' | Should -BeExactly $Texto
    }

    # Las voces de Qwen leian "850,00" como "850 mil", y "<20AC>" como "dolares"
    # (medido con Whisper).
    It 'importes en <Idioma>: <Texto>' -ForEach @(
        @{ Idioma = 'es'; Texto = 'son 850,00 <20AC> al mes'; Esperado = 'son 850 euros al mes' }
        @{ Idioma = 'es'; Texto = 'pagamos $ 320,00 hoy'; Esperado = 'pagamos 320 d<00F3>lares hoy' }
        @{ Idioma = 'es'; Texto = 'son 1.250.000,00 pesos'; Esperado = 'son 1.250.000 pesos' }
        @{ Idioma = 'es'; Texto = 'cuesta 1 <20AC> o 12,50<20AC>'; Esperado = 'cuesta 1 euro o 12,50 euros' }
        @{ Idioma = 'fr'; Texto = 'le loyer est de 850,00 <20AC>'; Esperado = 'le loyer est de 850 euros' }
        @{ Idioma = 'fr'; Texto = '1 <20AC> et 21 <20AC>'; Esperado = '1 euro et 21 euros' }
        # Lo que no es ",00" no cambia, ni el ingles.
        @{ Idioma = 'es'; Texto = 'son 1,000 y 3,005'; Esperado = 'son 1,000 y 3,005' }
        @{ Idioma = 'en'; Texto = 'it is 850.00 <20AC>'; Esperado = 'it is 850.00 <20AC>' }
    ) {
        Normalize-ForSpeech -Text (ConvertFrom-Escaped $Texto) -Lang $Idioma | Should -BeExactly (ConvertFrom-Escaped $Esperado)
    }

    # Lo que Piper decia mal (comprobado con sus fonemas): "n.o" sonaba "ene
    # o", "28 oC" terminaba en "ce", "1/3" sonaba "uno barra tres", "3.er"
    # "tres punto er" y "$ 320" "dolar trescientos veinte".
    It 'en espanol: <Texto>' -ForEach @(
        @{ Texto = 'el n.<00BA> 5, N<00B0> 8 y n<00BA> 7'; Esperado = 'el n<00FA>mero 5, n<00FA>mero 8 y n<00FA>mero 7' }
        @{ Texto = 'hace 28 <00B0>C, ayer 1 <00B0>C y -4<00B0>C'; Esperado = 'hace 28 grados, ayer 1 grado y menos 4 grados' }
        @{ Texto = 'el horno a 350 <00B0>F'; Esperado = 'el horno a 350 grados Fahrenheit' }
        @{ Texto = '3 kg, 1 kg, 5 km y 12 cm'; Esperado = '3 kilogramos, 1 kilogramo, 5 kil<00F3>metros y 12 cent<00ED>metros' }
        @{ Texto = 'falta 1/3 del total y 3/4 de hora'; Esperado = 'falta un tercio del total y tres cuartos de hora' }
        @{ Texto = '1/2 taza, 1/2 litro y 1/2 de todo'; Esperado = 'media taza, medio litro y la mitad de todo' }
        @{ Texto = '1/2 kg de arroz y 1/4 l de leche'; Esperado = 'medio kilo de arroz y un cuarto de litro de leche' }
        @{ Texto = 'el 3.er piso, la 1.<00AA> vez y el 2.<00BA> turno'; Esperado = 'el tercer piso, la primera vez y el segundo turno' }
        @{ Texto = 'US$ 15, US$ 1 y $ 1.500'; Esperado = '15 d<00F3>lares, 1 d<00F3>lar y 1.500 d<00F3>lares' }
        @{ Texto = '$ 5 millones y $ 20 mil'; Esperado = '5 millones de d<00F3>lares y 20 mil d<00F3>lares' }
        @{ Texto = '$ 90.000 COP, $ 15 USD y $ 3 pesos'; Esperado = '90.000 pesos, 15 d<00F3>lares y 3 pesos' }
    ) {
        Normalize-ForSpeech -Text (ConvertFrom-Escaped $Texto) -Lang 'es' | Should -BeExactly (ConvertFrom-Escaped $Esperado)
    }

    It 'en espanol no toca lo que no es eso: <Texto>' -ForEach @(
        @{ Texto = 'paso 1/3 y pagina 1/2 (1/3)' }
        @{ Texto = 'el 1/3 a las 5, del 1/3 al 5/4, abre 24/7 el 3/12/2026' }
        @{ Texto = 'usa $1, $env:PATH, $x, a$10 y \$10' }
        @{ Texto = '90<00B0> de giro el 1<00BA> de mayo' }
    ) {
        $t = ConvertFrom-Escaped $Texto
        Normalize-ForSpeech -Text $t -Lang 'es' | Should -BeExactly $t
    }

    It 'en frances, numero y Monsieur: <Texto>' -ForEach @(
        @{ Texto = 'M. Dupont habite au n<00B0> 24'; Esperado = 'Monsieur Dupont habite au num<00E9>ro 24' }
        @{ Texto = 'N<00B0>5 de la liste'; Esperado = 'num<00E9>ro 5 de la liste' }
        @{ Texto = 'la taille M. puis 90<00B0> de plus'; Esperado = 'la taille M. puis 90<00B0> de plus' }
    ) {
        Normalize-ForSpeech -Text (ConvertFrom-Escaped $Texto) -Lang 'fr' | Should -BeExactly (ConvertFrom-Escaped $Esperado)
    }
}

Describe 'Aleman, portugues e italiano (ADR 0018)' {
    BeforeAll { Set-DetectionLanguages -Languages @('es', 'en', 'de', 'pt', 'it') }
    AfterAll { Set-DetectionLanguages -Languages @('es', 'en') }

    # Lo que Piper decia mal en esos idiomas: "kg" letra por letra, "850,00"
    # como "coma cero cero", "$" antes del numero.
    It 'en <Idioma>: <Texto>' -ForEach @(
        @{ Idioma = 'de'; Texto = '3 kg, 1 kg und 1 h bei 28 <00B0>C'; Esperado = '3 Kilogramm, ein Kilogramm und eine Stunde bei 28 Grad' }
        @{ Idioma = 'de'; Texto = 'Nr. 5 kostet 850,00 <20AC>, z. B. $ 320'; Esperado = 'Nummer 5 kostet 850 Euro, zum Beispiel 320 Dollar' }
        @{ Idioma = 'de'; Texto = '1/3 des Ganzen und 1/2 Stunde'; Esperado = 'ein Drittel des Ganzen und eine halbe Stunde' }
        @{ Idioma = 'pt'; Texto = '3 kg e 1 h a 28 <00B0>C'; Esperado = '3 quilos e uma hora a 28 graus' }
        @{ Idioma = 'pt'; Texto = 'n.<00BA> 5: R$ 320 e US$ 1'; Esperado = 'n<00FA>mero 5: 320 reais e 1 d<00F3>lar' }
        @{ Idioma = 'pt'; Texto = '1/3 do total'; Esperado = 'um ter<00E7>o do total' }
        @{ Idioma = 'it'; Texto = '3 kg e 1 h a 28 <00B0>C'; Esperado = "3 chili e un'ora a 28 gradi" }
        @{ Idioma = 'it'; Texto = 'n. 5 costa 850,00 <20AC>, ecc.'; Esperado = 'numero 5 costa 850 euro, eccetera' }
        @{ Idioma = 'it'; Texto = '1/3 del totale e $ 320'; Esperado = 'un terzo del totale e 320 dollari' }
    ) {
        Normalize-ForSpeech -Text (ConvertFrom-Escaped $Texto) -Lang $Idioma | Should -BeExactly (ConvertFrom-Escaped $Esperado)
    }

    It 'el punto de un ordinal aleman no corta la frase' {
        $frases = Split-IntoSentences -Text 'Wir sehen uns am 3. Mai im 2. Stock. Danach gehen wir.'
        $frases.Count | Should -Be 2
        $frases[0] | Should -BeExactly 'Wir sehen uns am 3. Mai im 2. Stock.'
    }

    It 'detecta el idioma de una frase: <Lang>' -ForEach @(
        @{ Lang = 'de'; Texto = 'Die Wissenschaft weist nun darauf hin, dass wir nicht mehr viel Zeit haben.' }
        @{ Lang = 'pt'; Texto = 'O presidente disse que n<00E3>o vai aceitar uma mudan<00E7>a sem mais informa<00E7><00F5>es.' }
        @{ Lang = 'it'; Texto = 'Il viaggio nella citt<00E0> vecchia <00E8> stato molto bello e anche tranquillo.' }
        @{ Lang = 'es'; Texto = 'El presidente dijo que no va a aceptar un cambio sin m<00E1>s informaci<00F3>n.' }
        @{ Lang = 'en'; Texto = 'The president said he will not accept a change without more information.' }
    ) {
        Get-DocumentLanguage -Text (ConvertFrom-Escaped $Texto) | Should -Be $Lang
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
        @($p.Units | ForEach-Object { $_.Pattern }) | Should -Be @('km/h', 'Gb/s', 'Mb/s', 'm[lL]', 'TB', 'GB', 'MB', '[kK]B', 'ms', 's', 'min', 'h', 'kg', 'km', 'cm', 'mm')
        @($p.Units | Where-Object { $_.NumberOnly -and $_.Pattern -notmatch '/|\[lL\]' } | ForEach-Object { $_.Word }) | Should -Be @('milisegundo', 'segundo', 'minuto', 'hora', 'kilogramo', (ConvertFrom-Escaped 'kil<00F3>metro'), (ConvertFrom-Escaped 'cent<00ED>metro'), (ConvertFrom-Escaped 'mil<00ED>metro'))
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
        (Get-VoiceMeasureTexts -Lang 'xx').Short | Should -BeExactly (Get-VoiceMeasureTexts -Lang 'en').Short
    }

    It 'es y en siguen siendo las de siempre' {
        (Get-VoiceMeasureTexts -Lang 'es').Short | Should -Match '^Esta es una prueba corta'
        (Get-VoiceMeasureTexts -Lang 'en').Short | Should -Match '^This is a short test'
    }
}
