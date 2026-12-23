# Lo que se acepta y lo que se rechaza de una traduccion: cifras, negaciones,
# omisiones y los terminos del usuario.
BeforeAll {
    foreach ($lib in 'Text', 'Translate', 'Translators', 'TranslationQueue') { . "$PSScriptRoot/../lib/ReadAloud.$lib.ps1" }
    $pares = Import-Csv "$PSScriptRoot/fixtures/traduccion/correctas.tsv" -Delimiter ([char]9) -Encoding UTF8
    function Get-Motivo { param($Texto, $Salida, $De = 'en') Get-TranslationPartCheck $Texto $Salida $(if ($De -eq 'en') { 'es' } else { 'en' }) @() $De }
}

Describe 'Traducciones corrientes del motor basico' {
    It 'no rechaza ninguna' {
        $pares.Count | Should -BeGreaterThan 250
        $malas = @($pares | Where-Object { Get-Motivo $_.texto $_.traduccion $_.origen } | ForEach-Object { $_.texto + ' => ' + $_.traduccion })
        $malas -join "`n" | Should -BeNullOrEmpty
    }
    It 'rechaza la misma traduccion con una cifra cambiada o quitada' {
        $pasan = foreach ($p in $pares) {
            $to = $(if ($p.origen -eq 'en') { 'es' } else { 'en' })
            $m = [regex]::Matches($p.traduccion, '\d')
            if (!$m.Count) { continue }
            foreach ($hit in $m[0], $m[$m.Count - 1]) {
                $sin = $p.traduccion.Remove($hit.Index, 1)
                foreach ($mala in $sin, $sin.Insert($hit.Index, [string](([int]$hit.Value + 3) % 10))) {
                    if (Test-StableTranslation $p.texto $mala @() $p.origen $to) { $p.texto + ' => ' + $mala }
                }
            }
        }
        @($pasan) -join "`n" | Should -BeNullOrEmpty
    }
}

Describe 'Cantidades por su valor' {
    It 'acepta <a> como <b>' -ForEach @(
        @{ a = '1,200 patients'; b = '1.200 pacientes' }
        @{ a = '8 billion people'; b = '8 mil millones de personas' }
        @{ a = '8 billion people'; b = '8.000 millones de personas' }
        @{ a = '$1.5 billion'; b = '1,5 mil millones de dolares' }
        @{ a = '€650'; b = '650 €' }
        @{ a = '$5M'; b = '5 millones de dolares' }
        @{ a = 'in the 1990s'; b = 'en los noventa' }
        @{ a = 'the 21st century'; b = 'el siglo XXI' }
        @{ a = 'the 2nd time'; b = 'la segunda vez' }
        @{ a = 'a 30-year-old man'; b = 'un hombre de 30 años' }
        @{ a = 'at 3 PM'; b = 'a las 15:00' }
        @{ a = 'born on 12/25/1987'; b = 'nacido el 25/12/1987' }
        @{ a = 'born on May 12, 1987'; b = 'nacido el 12/05/1987' }
        @{ a = '5 dogs'; b = 'cinco perros' }
        @{ a = 'pages 10-20'; b = 'paginas 10 a 20' }
        @{ a = 'at least 8 glasses'; b = 'al menos 8 vasos' }
        @{ a = '60 km per hour'; b = '60 km/h' }
        @{ a = 'children under 12'; b = 'menores de 12 años' }
    ) { Test-StableTranslation $a $b @() 'en' 'es' | Should -BeTrue }

    It 'rechaza <a> como <b>' -ForEach @(
        @{ a = '21 000 people'; b = '21 personas' }
        @{ a = '8 billion people'; b = '8 billones de personas' }
        @{ a = '8 billion people'; b = '8 millones de personas' }
        @{ a = '1.234 km'; b = '1234 km' }
        @{ a = '$500'; b = '500 euros' }
        @{ a = '5 mL'; b = '5 L' }
        @{ a = '5 dogs'; b = 'los perros' }
        @{ a = '-5 °C'; b = '5 °C' }
        @{ a = '1.10.2'; b = '1102' }
        @{ a = 'in the 1990s'; b = 'en los ochenta' }
        @{ a = 'at 3 PM'; b = 'a las 14:00' }
        @{ a = 'born on May 12, 1987'; b = 'nacido el 13/05/1987' }
        @{ a = '5 dogs'; b = 'cuatro perros' }
        @{ a = '10 minutes'; b = '10 horas' }
    ) { Test-StableTranslation $a $b @() 'en' 'es' | Should -BeFalse }

    It 'rechaza errores que el modelo de lenguaje cometio' {
        Get-Motivo 'Recortaron el presupuesto en 3 millones de dólares.' 'They cut the budget in half a million dollars.' 'es' | Should -Be 'unverified'
        Get-Motivo 'Subieron de 3.200 millones a 4.100 millones de dólares.' 'They rose from 3.200 million to 4.100 million dollars.' 'es' | Should -Be 'unverified'
        Get-Motivo 'Cuesta 1.299,99 euros.' 'It costs 1.29999 euros.' 'es' | Should -Be 'unverified'
    }
    It 'reconoce los millares del frances y del aleman' {
        Test-StableTranslation '8 milliards' '8 billion' @() 'fr' 'en' | Should -BeTrue
        Test-StableTranslation '8 Milliarden' '8 billion' @() 'de' 'en' | Should -BeTrue
        Test-StableTranslation '8 Billionen' '8 billion' @() 'de' 'en' | Should -BeFalse
        Test-StableTranslation '5 Stunden' '5 heures' @() 'de' 'fr' | Should -BeTrue
    }
}

Describe 'Lo que falta en la traduccion' {
    It 'vuelve al original si se pierde la negacion: <a>' -ForEach @(
        @{ a = 'Do not delete the file.'; b = 'Borre el archivo.'; de = 'en' }
        @{ a = "It doesn't work without water."; b = 'Funciona con agua.'; de = 'en' }
        @{ a = 'No como carne, pero me gusta el pescado.'; b = 'I like meat, but I like fish.'; de = 'es' }
        @{ a = 'Nunca llegaron.'; b = 'They arrived.'; de = 'es' }
    ) { Get-Motivo $a $b $de | Should -Be 'unverified' }

    It 'no confunde otra forma de decirlo: <a>' -ForEach @(
        @{ a = 'He did not sign.'; b = 'Se negó a firmar.'; de = 'en' }
        @{ a = "It's cheap, isn't it?"; b = "$([char]191)Es barato, verdad?"; de = 'en' }
        @{ a = 'Nothing but the truth will do.'; b = 'Solo la verdad servirá.'; de = 'en' }
        @{ a = 'Pan sin gluten.'; b = 'Gluten-free bread.'; de = 'es' }
        @{ a = 'No se puede ver.'; b = 'It is invisible.'; de = 'es' }
    ) { Get-Motivo $a $b $de | Should -BeNullOrEmpty }

    It 'nota que falta buena parte o que salio sin traducir' {
        $largo = 'The committee met on Monday to discuss the plan and agreed to publish the report before summer.'
        Get-Motivo $largo 'El comité se reunió.' | Should -Be 'unverified'
        Get-Motivo $largo $largo | Should -Be 'unverified'
        Get-Motivo 'git pull --ff-only' 'git pull --ff-only' | Should -BeNullOrEmpty
        Get-Motivo 'Visual Studio Code' 'Visual Studio Code' | Should -BeNullOrEmpty
    }
    It 'las mismas cifras en otro orden son una duda, no un error' {
        $a = 'In 2020, 45 people came.'
        $b = 'Vinieron 45 personas en 2020.'
        Get-Motivo $a $b | Should -Be 'ambiguity'
        $view = Get-TranslationPartDecision $a $b 'es' 'A2' -Source 'en'
        $view.Action | Should -Be 'translation'
        $view.Cacheable | Should -BeFalse
        (Get-TranslationPartDecision $a $b 'es' 'A1' -Source 'en').Text | Should -BeExactly $a
        (Get-TranslationPartDecision $a 'Vinieron 54 personas en 2020.' 'es' 'A2' -Source 'en').Action | Should -Be 'original'
    }
}

Describe 'Terminos del usuario' {
    BeforeAll { $lista = 'Read Aloud', 'pull request = solicitud de cambios', 'branch = rama' }
    It 'vale en los dos sentidos y solo con el idioma principal' {
        $ida = @(Get-TranslationTerms $lista 'en' 'es' 'es')
        $ida[1].Source | Should -BeExactly 'pull request'
        $ida[1].Target | Should -BeExactly 'solicitud de cambios'
        (Get-TranslationTerms $lista 'es' 'en' 'es')[1].Target | Should -BeExactly 'pull request'
        @(Get-TranslationTerms $lista 'fr' 'de' 'es').Count | Should -Be 1
        @(Select-TranslationTerms $ida 'I read aloud a Pull Request.').Count | Should -Be 1
    }
    It 'reconoce el idioma de cada lado aunque el principal sea el otro' {
        . "$PSScriptRoot/../lib/ReadAloud.Languages.ps1"
        . "$PSScriptRoot/../lib/ReadAloud.Text.ps1"
        # Windows en ingles: el principal es el ingles y la lista va igual.
        foreach ($principal in 'es', 'en') {
            $t = @(Get-TranslationTerms $lista 'en' 'es' $principal)
            $t[1].Source, $t[1].Target | Should -Be @('pull request', 'solicitud de cambios')
            # "branch = rama" no da pistas: sigue al resto de la lista.
            $t[2].Source, $t[2].Target | Should -Be @('branch', 'rama')
            (Get-TranslationTerms $lista 'es' 'en' $principal)[1].Source | Should -BeExactly 'solicitud de cambios'
        }
        # Sola y sin pistas, manda el idioma principal.
        @(Get-TranslationTerms @('rama = branch') 'en' 'es' 'en')[0].Target | Should -BeExactly 'rama'
        # Una palabra inglesa dentro de un texto en espanol no se cambia al traducirlo.
        $vuelta = @(Get-TranslationTerms $lista 'es' 'en' 'en')
        @(Select-TranslationTerms $vuelta 'Revisa el pull request.').Count | Should -Be 0
    }
    It 'la orden de diagnostico traduce con la misma lista que la lectura' {
        $ordenes = @([IO.File]::ReadAllLines("$PSScriptRoot/../read_aloud_daemon.ps1") -match "Enqueue\(@\{ Kind = 'translate';")
        $ordenes.Count | Should -Be 2
        $ordenes | ForEach-Object { $_ | Should -Match 'ReviewMode = .+; Glossary = \$settings\.TranslateGlossary' }
    }
    It 'van en la peticion, solo si los hay' {
        $t = @(Get-TranslationTerms $lista 'en' 'es' 'es')
        $con = (Get-TranslationRequest -Family hymt2 -Text 'x' -Source en -Target es -Terms $t).Body.messages[0].content
        $con | Should -Match 'pull request translates to solicitud de cambios'
        (Get-TranslationRequest -Family tgemma -Text 'x' -Source en -Target es -Terms $t).Body.prompt | Should -Match '"branch" -> "rama"'
        (Get-TranslationRequest -Family hymt2 -Text 'x' -Source en -Target es).Body.messages[0].content | Should -Not -Match 'Refer to'
    }
    It 'el reintento no repite la misma peticion' -ForEach @(@{ f = 'hymt2' }, @{ f = 'tgemma' }) {
        $a = (Get-TranslationRequest -Family $f -Text 'x' -Source en -Target es).Body
        $b = (Get-TranslationRequest -Family $f -Text 'x' -Source en -Target es -Attempt 1).Body
        $a.seed | Should -Be 1234
        $b.seed | Should -Not -Be $a.seed
        $b.temperature | Should -Not -Be $a.temperature
    }
    It 'marca y repone cada termino, o nada' {
        $t = @(Get-TranslationTerms $lista 'en' 'es' 'es')
        $h = ConvertTo-TermHtml 'Open a pull request & a branch <now>' $t
        $h.Html | Should -BeExactly 'Open a <span id="0">RAZXA</span> &amp; a <span id="1">RAZXB</span> &lt;now&gt;'
        ConvertFrom-TermHtml 'Abre <span id="0">RAZXA</span> &amp; <span id="1">RAZXB</span>' $h.Targets | Should -BeExactly 'Abre solicitud de cambios & rama'
        ConvertFrom-TermHtml 'Abre <span id="0">RAZXA</span>' $h.Targets | Should -BeNullOrEmpty
        ConvertFrom-TermHtml 'Abre <span id="0">RAZXA</span> <span id="0">RAZXA</span>' $h.Targets | Should -BeNullOrEmpty
    }
    It 'concuerda el articulo' {
        $t = @(Get-TranslationTerms $lista 'en' 'es' 'es')
        Repair-TermArticle 'El despliegue del solicitud de cambios al rama usa un nuevo rama.' $t |
            Should -BeExactly 'El despliegue de la solicitud de cambios a la rama usa una nueva rama.'
        Repair-TermArticle 'Abre el Read Aloud.' $t | Should -BeExactly 'Abre el Read Aloud.'
    }
    It 'un termino traducido de otra manera es una duda' {
        $t = @(Get-TranslationTerms $lista 'en' 'es' 'es')
        Get-TranslationPartCheck 'Open a branch.' 'Abre una sucursal.' 'es' @() 'en' $t | Should -Be 'ambiguity'
        Get-TranslationPartCheck 'Open two branch.' 'Abre dos ramas.' 'es' @() 'en' $t | Should -BeNullOrEmpty
    }
}
