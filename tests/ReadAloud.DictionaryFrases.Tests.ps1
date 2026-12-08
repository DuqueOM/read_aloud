#
# ReadAloud.DictionaryFrases.Tests.ps1
# Las frases hechas del diccionario (1.5.10, lib\ReadAloud.Dictionary.ps1):
# buscar el verbo con particula alrededor de la palabra tocada ("give up",
# "turn the light off"), decidir si va arriba la frase o la palabra suelta,
# la respuesta del modelo en la vista y la comparacion por raiz de los verbos.

BeforeAll {
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Dictionary.ps1')
    $script:utf8 = New-Object Text.UTF8Encoding($false)

    function New-TestStarDict {
        param([string]$Dir, [object[]]$Entries)
        New-Item -ItemType Directory -Path $Dir -Force | Out-Null
        $dict = New-Object IO.MemoryStream
        $idx = New-Object IO.MemoryStream
        foreach ($e in $Entries) {
            $cuerpo = $script:utf8.GetBytes($e.Html)
            $pos = [uint32]$dict.Length
            $dict.Write($cuerpo, 0, $cuerpo.Length)
            $nombre = $script:utf8.GetBytes($e.Word)
            $idx.Write($nombre, 0, $nombre.Length)
            $idx.WriteByte(0)
            foreach ($n in @($pos, [uint32]$cuerpo.Length)) {
                $b = [BitConverter]::GetBytes([uint32]$n)
                if ([BitConverter]::IsLittleEndian) { [Array]::Reverse($b) }
                $idx.Write($b, 0, 4)
            }
        }
        [IO.File]::WriteAllBytes((Join-Path $Dir 'stardict.dict'), $dict.ToArray())
        [IO.File]::WriteAllBytes((Join-Path $Dir 'stardict.idx'), $idx.ToArray())
        [IO.File]::WriteAllText((Join-Path $Dir 'stardict.ifo'), "StarDict's dict ifo file`nversion=3.0.0`nbookname=Test`nwordcount=$($Entries.Count)`nsametypesequence=h`n", $script:utf8)
    }

    function New-VerbHtml {
        param([string]$Translations)
        return '<div>/<font color="gray">test</font>/<br>' + "`n" + '<div><font class="grammar" color="green">verb</font></div><ol><li><ol><li><div>' + ($Translations -replace ', ', '</div></li><li><div>') + '</div></li></ol></li></ol></div>'
    }

    $dir = Join-Path $TestDrive 'frases-en-es'
    New-TestStarDict -Dir $dir -Entries @(
        @{ Word = 'give'; Html = (New-VerbHtml 'dar, entregar') }
        @{ Word = 'give up'; Html = (New-VerbHtml 'rendirse, abandonar') }
        @{ Word = 'look'; Html = (New-VerbHtml 'mirar') }
        @{ Word = 'look after'; Html = (New-VerbHtml 'cuidar') }
        @{ Word = 'turn'; Html = (New-VerbHtml 'girar') }
        @{ Word = 'turn off'; Html = (New-VerbHtml 'apagar') }
        @{ Word = 'light'; Html = (New-VerbHtml 'encender') }
    )
    $script:Fuentes = @{ Bilingual = @{ 'en-es' = (Open-StarDict -Dir $dir) } }

    $script:Existe = { param($f) @('give up', 'look after', 'turn off', 'put up with', 'put up', 'look forward to', 'pick up', 'look up') -contains $f }
    $script:Bases = {
        param($w)
        $m = @{ gave = 'give'; giving = 'give'; give = 'give'; looked = 'look'; look = 'look'; turn = 'turn'; turned = 'turn'; put = 'put'; picked = 'pick'; pick = 'pick'; looking = 'look'; light = 'light' }
        if ($m.ContainsKey($w.ToLowerInvariant())) { return @($m[$w.ToLowerInvariant()]) }
        return @()
    }
}

Describe 'Get-DictSentenceTokens y Find-TouchedToken' {
    It 'da las palabras con su posicion y marca los cortes' {
        $t = @(Get-DictSentenceTokens -Text "He didn't give up, never.")
        @($t | ForEach-Object { $_.Word }) | Should -Be @('He', "didn't", 'give', 'up', 'never')
        $t[3].Break | Should -BeFalse
        $t[4].Break | Should -BeTrue
        $t[2].Start | Should -Be 10
    }

    It 'un texto vacio no da palabras' {
        @(Get-DictSentenceTokens -Text '').Count | Should -Be 0
    }

    It 'la palabra tocada es la que se escribe igual y esta mas cerca de la posicion' {
        $t = @(Get-DictSentenceTokens -Text 'Look up and look up again')
        Find-TouchedToken -Tokens $t -Word 'look' -Offset 0 | Should -Be 0
        Find-TouchedToken -Tokens $t -Word 'Look' -Offset 12 | Should -Be 3
        Find-TouchedToken -Tokens $t -Word 'zzz' -Offset 0 | Should -Be -1
    }
}

Describe 'Find-PhrasalCandidates' {
    It 'junta: el verbo y su particula, tocando cualquiera de los dos' {
        $t = @(Get-DictSentenceTokens -Text 'She wants to give up smoking.')
        foreach ($i in 3, 4) {
            $c = @(Find-PhrasalCandidates -Tokens $t -Index $i -Exists $script:Existe -Bases $script:Bases)
            $c.Count | Should -Be 1
            $c[0].Phrase | Should -Be 'give up'
            $c[0].Kind | Should -Be 'junta'
            $c[0].Surface | Should -Be 'give up'
        }
    }

    It 'lleva el verbo a su forma base y no abre la frase al tocar otra palabra' {
        $t = @(Get-DictSentenceTokens -Text 'She gave up smoking.')
        @(Find-PhrasalCandidates -Tokens $t -Index 1 -Exists $script:Existe -Bases $script:Bases)[0].Phrase | Should -Be 'give up'
        @(Find-PhrasalCandidates -Tokens $t -Index 3 -Exists $script:Existe -Bases $script:Bases).Count | Should -Be 0
    }

    It 'la mas larga primero' {
        $t = @(Get-DictSentenceTokens -Text 'We put up with it.')
        $c = @(Find-PhrasalCandidates -Tokens $t -Index 1 -Exists $script:Existe -Bases $script:Bases)
        @($c | ForEach-Object { $_.Phrase }) | Should -Be @('put up with', 'put up')
        $c = @(Find-PhrasalCandidates -Tokens $t -Index 3 -Exists $script:Existe -Bases $script:Bases)
        $c[0].Phrase | Should -Be 'put up with'
    }

    It 'tres palabras con dos particulas' {
        $t = @(Get-DictSentenceTokens -Text 'I am looking forward to it.')
        $c = @(Find-PhrasalCandidates -Tokens $t -Index 4 -Exists $script:Existe -Bases $script:Bases)
        $c[0].Phrase | Should -Be 'look forward to'
    }

    It 'separada: el objeto en medio, tocando el verbo o la particula, no el objeto' {
        $t = @(Get-DictSentenceTokens -Text 'Please turn the light off now.')
        foreach ($i in 1, 4) {
            $c = @(Find-PhrasalCandidates -Tokens $t -Index $i -Exists $script:Existe -Bases $script:Bases)
            $c.Count | Should -Be 1
            $c[0].Phrase | Should -Be 'turn off'
            $c[0].Kind | Should -Be 'separada'
            $c[0].Gap | Should -Be 2
            $c[0].Likely | Should -BeTrue
            $c[0].Surface | Should -Be 'turn ... off'
        }
        @(Find-PhrasalCandidates -Tokens $t -Index 3 -Exists $script:Existe -Bases $script:Bases).Count | Should -Be 0
    }

    It 'una preposicion o un corte en medio la descartan' {
        $a = @(Get-DictSentenceTokens -Text 'He looked at the stars up there.')
        @(Find-PhrasalCandidates -Tokens $a -Index 1 -Exists $script:Existe -Bases $script:Bases).Count | Should -Be 0
        $b = @(Get-DictSentenceTokens -Text 'He turned the light, off.')
        @(Find-PhrasalCandidates -Tokens $b -Index 1 -Exists $script:Existe -Bases $script:Bases).Count | Should -Be 0
    }

    It 'up front no cuenta como particula probable' {
        $t = @(Get-DictSentenceTokens -Text 'He gave the money up front.')
        $c = @(Find-PhrasalCandidates -Tokens $t -Index 1 -Exists $script:Existe -Bases $script:Bases)
        $c.Count | Should -Be 1
        $c[0].Likely | Should -BeFalse
    }

    It 'junta con solo una preposicion no es probable; con una particula de verbo si' {
        $t = @(Get-DictSentenceTokens -Text 'She looked after the kids.')
        (@(Find-PhrasalCandidates -Tokens $t -Index 1 -Exists $script:Existe -Bases $script:Bases))[0].Likely | Should -BeFalse
        $u = @(Get-DictSentenceTokens -Text 'She picked up the kids.')
        (@(Find-PhrasalCandidates -Tokens $u -Index 1 -Exists $script:Existe -Bases $script:Bases))[0].Likely | Should -BeTrue
    }
}

Describe 'Test-VerbStemForm y Get-TranslationMatchScore con la raiz del infinitivo' {
    It 'una forma conjugada casa con la raiz; otra palabra que empieza igual, no' {
        Test-VerbStemForm -Token 'rechazo' -Stem 'rechaz' | Should -BeTrue
        Test-VerbStemForm -Token 'abandonaron' -Stem 'abandon' | Should -BeTrue
        Test-VerbStemForm -Token 'dinero' -Stem 'din' | Should -BeFalse
        Test-VerbStemForm -Token 'mi' -Stem 'mir' | Should -BeFalse
    }

    It 'rechazar sale en "Rechazo la oferta" y "diniar" no sale en "dinero"' {
        (Get-TranslationMatchScore -Translation 'rechazar' -Tokens @('rechazo', 'la', 'oferta')) | Should -BeGreaterThan 0
        (Get-TranslationMatchScore -Translation 'dinar' -Tokens @('dio', 'el', 'dinero')) | Should -Be 0
    }

    It 'un verbo con se (rendirse) casa por su raiz' {
        (Get-TranslationMatchScore -Translation 'rendirse' -Tokens @('rendia', 'ella')) | Should -BeGreaterThan 0
    }

    It 'lo que ya casaba sigue igual: igual a una palabra, 100' {
        (Get-TranslationMatchScore -Translation 'banco' -Tokens @('el', 'banco')) | Should -Be 100
    }
}

Describe 'Find-PanelDictionary' {
    It 'una frase hecha junta va arriba con la palabra suelta a un clic' {
        $r = Find-PanelDictionary -Word 'give' -Sentence 'She wants to give up smoking.' -From 'en' -To 'es' -Sources $script:Fuentes -TranslatedSentence 'Ella quiere dejar de fumar.'
        $r.View.Kind | Should -Be 'phrase'
        $r.View.Headword | Should -Be 'give up'
        $r.View.PhraseKind | Should -Be 'junta'
        $r.View.Lookup | Should -Be 'give up'
        $r.AltKind | Should -Be 'word'
        $r.AltView.Kind | Should -Be 'word'
        $r.AltView.Headword | Should -Be 'give'
        $r.Phrase.Phrase | Should -Be 'give up'
    }

    It 'tocar la particula abre la misma frase' {
        $r = Find-PanelDictionary -Word 'up' -Sentence 'She wants to give up smoking.' -From 'en' -To 'es' -Sources $script:Fuentes
        $r.View.Kind | Should -Be 'phrase'
        $r.View.Headword | Should -Be 'give up'
    }

    It 'una preposicion sin pruebas en la frase deja la palabra arriba, y con pruebas sube la frase' {
        # (sin WordNet de prueba, la palabra se busca en su forma base)
        $s = 'I look after dinner.'
        $r = Find-PanelDictionary -Word 'look' -Sentence $s -From 'en' -To 'es' -Sources $script:Fuentes -TranslatedSentence 'Miro despues de la cena.'
        $r.View.Kind | Should -Be 'word'
        $r.AltKind | Should -Be 'phrase'
        $r.AltView.Headword | Should -Be 'look after'
        $r = Find-PanelDictionary -Word 'look' -Sentence 'I look after the kids.' -From 'en' -To 'es' -Sources $script:Fuentes -TranslatedSentence 'Cuido a los ninos.'
        $r.View.Kind | Should -Be 'phrase'
        $r.View.InSentence | Should -Be 'cuidar'
        $r.View.FromSentence | Should -BeTrue
    }

    It 'separada: sube la frase si su traduccion sale en la frase y la particula se separa' {
        $s = 'Please turn the light off now.'
        $r = Find-PanelDictionary -Word 'turn' -Sentence $s -From 'en' -To 'es' -Sources $script:Fuentes -TranslatedSentence 'Apago la luz ahora.'
        $r.View.Kind | Should -Be 'phrase'
        $r.View.PhraseKind | Should -Be 'separada'
        $r.View.Headword | Should -Be 'turn ... off'
        $r.View.Speak | Should -Be 'turn off'
        $r.AltView.Headword | Should -Be 'turn'
    }

    It 'separada con la palabra suelta confirmada y la frase no: queda la palabra' {
        $r = Find-PanelDictionary -Word 'turn' -Sentence 'Please turn the light off now.' -From 'en' -To 'es' -Sources $script:Fuentes -TranslatedSentence 'Giro la luz ahora.'
        $r.View.Kind | Should -Be 'word'
        $r.AltKind | Should -Be 'phrase'
    }

    It 'sin ninguna frase hecha es la de siempre, sin alternativa' {
        $r = Find-PanelDictionary -Word 'light' -Sentence 'The light is on.' -From 'en' -To 'es' -Sources $script:Fuentes
        $r.View.Kind | Should -Be 'word'
        $r.View.Headword | Should -Be 'light'
        $r.AltView | Should -BeNullOrEmpty
        $r.Phrase | Should -BeNullOrEmpty
    }

    It 'una seleccion de varias palabras se busca tal cual y con el verbo en su forma base' {
        $r = Find-PanelDictionary -Word 'giving' -Phrase 'giving up' -Sentence 'He is giving up.' -From 'en' -To 'es' -Sources $script:Fuentes
        $r.View.Kind | Should -Be 'phrase'
        $r.View.Headword | Should -Be 'giving up'
        $r.View.Lookup | Should -Be 'give up'
        Find-PanelDictionary -Word 'zzz' -Phrase 'zzz qqq' -From 'en' -To 'es' -Sources $script:Fuentes | Should -BeNullOrEmpty
    }

    It 'una palabra que no esta ni sola ni en frase da $null' {
        Find-PanelDictionary -Word 'qqqq' -Sentence 'A qqqq here.' -From 'en' -To 'es' -Sources $script:Fuentes | Should -BeNullOrEmpty
    }
}

Describe 'Merge-ModelAnswerIntoView' {
    BeforeAll {
        $script:vista = @{
            Word = 'bank'; Lookup = 'bank'; InSentence = 'banco'; InSentencePos = 'sustantivo'; FromSentence = $false
            Definition = 'a financial institution'; DefinitionPos = 'sustantivo'
            More = @(
                @{ Pos = 'sustantivo'; Senses = @(@{ Translations = 'banco, banca'; Gloss = 'institution' }, @{ Translations = 'ribera, orilla'; Gloss = 'edge' }) }
                @{ Pos = 'verbo (bank)'; Senses = @(@{ Translations = 'depositar'; Gloss = 'to put' }) }
            )
            Definitions = @(
                @{ Pos = 'sustantivo'; Items = @(@{ Definition = 'a financial institution'; Example = '' }, @{ Definition = 'sloping land beside water'; Example = '' }) }
                @{ Pos = 'verbo'; Items = @(@{ Definition = 'put into a bank'; Example = '' }) }
            )
        }
    }

    It 'la respuesta del modelo pasa arriba y todo lo que depende de ella cambia junto' {
        $v = Merge-ModelAnswerIntoView -View $script:vista -Translation 'depositar' -Model 'Hy-MT2 7B'
        $v.InSentence | Should -Be 'depositar'
        $v.FromSentence | Should -BeTrue
        $v.ModelOrigin | Should -BeTrue
        $v.Model | Should -Be 'Hy-MT2 7B'
        $v.InSentencePos | Should -Be 'verbo'
        $v.Definition | Should -Be 'put into a bank'
        $v.Proposed | Should -Be 'banco'
        $v.DefinitionApproximate | Should -BeFalse
        (Find-InSentenceSense -More @($v.More) -Translation $v.InSentence -Pos $v.InSentencePos).Group | Should -Be 1
    }

    It 'no cambia la vista original' {
        $null = Merge-ModelAnswerIntoView -View $script:vista -Translation 'depositar' -Model 'Hy-MT2 7B'
        $script:vista.InSentence | Should -Be 'banco'
        $script:vista.ContainsKey('Proposed') | Should -BeFalse
    }

    It 'si la respuesta es la misma que la del diccionario, no hay "proponia"' {
        $v = Merge-ModelAnswerIntoView -View $script:vista -Translation 'Banco' -Model 'Hy-MT2 7B'
        $v.Proposed | Should -BeNullOrEmpty
        $v.InSentencePos | Should -Be 'sustantivo'
    }

    It 'una respuesta que no esta en los sentidos deja la definicion como aproximada' {
        $v = Merge-ModelAnswerIntoView -View $script:vista -Translation 'costa' -Model 'Hy-MT2 7B'
        $v.InSentence | Should -Be 'costa'
        $v.InSentencePos | Should -BeNullOrEmpty
        $v.DefinitionApproximate | Should -BeTrue
    }

    It 'una segunda respuesta conserva lo que proponia el diccionario' {
        $a = Merge-ModelAnswerIntoView -View $script:vista -Translation 'depositar' -Model 'Hy-MT2 7B'
        $b = Merge-ModelAnswerIntoView -View $a -Translation 'ribera' -Model 'Hy-MT2 7B'
        $b.Proposed | Should -Be 'banco'
        $b.InSentence | Should -Be 'ribera'
    }

    It 'una respuesta que no esta en la frase traducida no se presenta como de la frase' {
        # 8 dic: "He looked after dinner for his keys." El 7B traduce la frase
        # con "busco" y a la pregunta por la palabra responde "cuido".
        $frase = 'Despues de la cena, busco sus llaves.'
        $v = Merge-ModelAnswerIntoView -View $script:vista -Translation ('cuid' + [char]0xF3) -Model 'Hy-MT2 7B' -TranslatedSentence $frase
        $v.ModelUnconfirmed | Should -BeTrue
        Get-DictionaryHeadingKey -View $v | Should -Be ('Seg' + [char]0xFA + 'n {0}')
    }

    It 'si la respuesta esta en la frase traducida, o no hay frase, sigue como "En esta frase"' {
        foreach ($frase in @('Voy a depositar el cheque.', '')) {
            $v = Merge-ModelAnswerIntoView -View $script:vista -Translation 'depositar' -Model 'Hy-MT2 7B' -TranslatedSentence $frase
            $v.ModelUnconfirmed | Should -BeFalse
            Get-DictionaryHeadingKey -View $v | Should -Be 'En esta frase'
        }
    }

    It 'si no esta en la frase, van arriba las palabras que el modelo dio para ella' {
        $primera = 'cuid' + [char]0xF3
        $v = Merge-ModelAnswerIntoView -View $script:vista -Translation $primera -Model 'Hy-MT2 7B' -TranslatedSentence 'Despues de la cena, busco sus llaves.' -SentenceWords 'busco'
        $v.InSentence | Should -Be 'busco'
        $v.ModelAlso | Should -Be $primera
        $v.ModelUnconfirmed | Should -BeFalse
        Get-DictionaryHeadingKey -View $v | Should -Be 'En esta frase'
        # Una respuesta posterior que si esta en la frase no arrastra la nota.
        $w = Merge-ModelAnswerIntoView -View $v -Translation 'llaves' -Model 'Hy-MT2 7B' -TranslatedSentence 'Despues de la cena, busco sus llaves.'
        $w.ModelAlso | Should -BeNullOrEmpty
    }

    It 'las palabras no se usan si la respuesta ya esta, si no aparecen o si son la frase entera' {
        $frase = 'Despues de la cena, busco sus llaves de la casa.'
        $casos = @(
            @{ A = 'llaves'; P = 'busco'; Arriba = 'llaves'; Duda = $false }
            @{ A = 'cuidar'; P = 'perdio'; Arriba = 'cuidar'; Duda = $true }
            @{ A = 'cuidar'; P = $frase; Arriba = 'cuidar'; Duda = $true }
        )
        foreach ($c in $casos) {
            $v = Merge-ModelAnswerIntoView -View $script:vista -Translation $c.A -Model 'Hy-MT2 7B' -TranslatedSentence $frase -SentenceWords $c.P
            $v.InSentence | Should -Be $c.Arriba
            $v.ModelAlso | Should -BeNullOrEmpty
            $v.ModelUnconfirmed | Should -Be $c.Duda
        }
    }

    It 'sin respuesta o sin vista devuelve lo mismo' {
        (Merge-ModelAnswerIntoView -View $script:vista -Translation '').InSentence | Should -Be 'banco'
        Merge-ModelAnswerIntoView -View $null -Translation 'x' | Should -BeNullOrEmpty
    }
}

Describe 'Titulo y origen de la traduccion de arriba' {
    It 'el titulo depende de si sale de la frase' {
        Get-DictionaryHeadingKey -View @{ InSentence = 'banco'; FromSentence = $true } | Should -Be 'En esta frase'
        Get-DictionaryHeadingKey -View @{ InSentence = 'banco'; FromSentence = $false } | Should -Be 'Primer significado del diccionario'
        Get-DictionaryHeadingKey -View @{ InSentence = ''; FromSentence = $false } | Should -BeNullOrEmpty
        Get-DictionaryHeadingKey -View $null | Should -BeNullOrEmpty
    }

    It 'la definicion que puede ser de otro sentido se titula como la primera del diccionario' {
        $o = [string][char]0xF3
        Get-DictionaryDefinitionKey -View @{ FromSentence = $true } | Should -BeExactly "Definici${o}n"
        Get-DictionaryDefinitionKey -View @{ FromSentence = $false } | Should -BeExactly "Primera definici${o}n del diccionario"
        Get-DictionaryDefinitionKey -View @{ FromSentence = $true; DefinitionApproximate = $true } | Should -BeExactly "Primera definici${o}n del diccionario"
        $d = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\read_aloud_daemon.ps1'))
        $d | Should -Match 'T \(Get-DictionaryDefinitionKey -View \$v\)'
    }

    It 'el traductor sale del id de la combinacion' {
        Get-TranslatorFromComboId -ComboId 'piper+hymt2-7b@gpu' | Should -Be 'hymt2-7b'
        Get-TranslatorFromComboId -ComboId 'qwen+bergamot@cpu' | Should -Be 'bergamot'
        Get-TranslatorFromComboId -ComboId '' | Should -BeNullOrEmpty
        Get-TranslatorDisplayName -Id 'hymt2-7b' | Should -Be 'Hy-MT2 7B'
        Get-TranslatorDisplayName -Id 'bergamot' | Should -Be 'Bergamot'
        Get-TranslatorDisplayName -Id 'otro' | Should -Be 'otro'
    }
}

Describe 'La ventana del diccionario en el demonio (1.5.10)' {
    BeforeAll {
        $script:d = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\read_aloud_daemon.ps1'), [Text.Encoding]::UTF8)
        $script:trabajo = [regex]::Match($script:d, '(?s)function Invoke-DictionaryJob \{.*?\n    \}').Value
    }

    It 'la palabra tocada lleva donde cae en su frase y la otra version de la frase del panel' {
        $f = [regex]::Match($script:d, '(?s)function Get-PanelWordAt \{.*?\n\}').Value
        $f | Should -Match 'Offset = \$desfase'
        $f | Should -Match 'Other = \[string\]\$otra\.Text; OtherLang = \[string\]\$otra\.Lang; OtherSource = \[string\]\$otra\.Source'
        $g = [regex]::Match($script:d, '(?s)function Get-PanelPairedText \{.*?\n\}').Value
        $g | Should -Match "Tag -eq 'secundario'"
        $g | Should -Match "'original'"
        $script:d | Should -Match '\$t\.Combo = \[string\]\$Evento\.Combo'
    }

    It 'una sola fuente para la frase: la del panel si esta en el idioma que pide el diccionario, si no Bergamot' {
        $script:trabajo | Should -Match '\[string\]\$Job\.OtherLang -eq \$a'
        $script:trabajo | Should -Match "SentenceSource = 'panel:'"
        $script:trabajo | Should -Match "SentenceSource = 'bergamot'"
        $script:trabajo | Should -Match 'Find-PanelDictionary'
    }

    It 'pregunta al 7B solo si ya esta abierto, y no lo abre ni cede la tarjeta' {
        $script:trabajo | Should -Match '\[string\]\$t\.Server\.Id -eq ''hymt2-7b'''
        $script:trabajo | Should -Match 'Process\.HasExited'
        $script:trabajo | Should -Match 'Where-Object \{ \$_\.Kind -eq ''Translation'' \}'
        $script:trabajo | Should -Match 'Merge-ModelAnswerIntoView'
        $script:trabajo | Should -Not -Match 'Use-Combo|Open-TranslateServer|Select-Combo|Restore-Voice'
    }

    It 'el registro no lleva la palabra ni la frase' {
        $linea = [regex]::Match($script:trabajo, "(?s)Write-TranslateLog \('Diccionario \{0\}: \{1\} -> \{2\}, \{3\}\{4\}.*?\)\)\r?\n").Value
        $linea | Should -Not -BeNullOrEmpty
        $linea | Should -Not -Match 'Job\.Word|Job\.Sentence|Job\.Phrase|TranslatedSentence'
    }

    It 'la ventana pone el titulo segun de donde sale, dice la fuente y no repite la nota vieja' {
        $f = [regex]::Match($script:d, '(?s)function Show-DictionaryView \{.*?\n\}').Value
        $f | Should -Match 'Get-DictionaryHeadingKey -View \$v'
        $f | Should -Match 'Get-DictionarySourceText'
        $f | Should -Match "T \('El diccionario propon' \+ \[char\]0xED \+ 'a: \{0\}'\)"
        $f | Should -Match 'Switch-DictionaryAlt'
        $f | Should -Not -Match 'No depende de la frase'
        # Con la respuesta sin confirmar se ve la frase para comparar.
        $f | Should -Match '\(-not \$v\.ModelOrigin -or \$v\.ModelUnconfirmed -or \$v\.ModelAlso\) -and \$r\.TranslatedSentence'
    }

    It 'la respuesta del modelo vuelve a dibujar todo desde la vista base' {
        $e = [regex]::Match($script:d, '(?s)function Show-DictionaryExplain \{.*?\n\}').Value
        $e | Should -Match '\$r\.Explain = @\{'
        $e | Should -Match 'Show-DictionaryView'
        $v = [regex]::Match($script:d, '(?s)function Get-DictionaryShownView \{.*?\n\}').Value
        $v | Should -Match 'Merge-ModelAnswerIntoView'
    }

    It 'el clic derecho busca una seleccion de 2 a 6 palabras de una linea, con el clic dentro de ella' {
        $s = [regex]::Match($script:d, '(?s)function Get-PanelSelectionInfo \{.*?\n\}').Value
        $s | Should -Match 'sel\.Contains\(\$pos\)'
        $s | Should -Match '\[\\r\\n\]'
        $s | Should -Match '\$palabras\.Count -lt 2 -or \$palabras\.Count -gt 6'
        $s | Should -Match '\$info\.Phrase ='
        $script:d | Should -Match 'Get-PanelSelectionInfo -Point \$punto'
        $r = [regex]::Match($script:d, '(?s)function Request-PanelDictionary \{.*?\n\}').Value
        $r | Should -Match 'Phrase = \$frase'
    }

    It 'el menu del clic derecho pide el nombre de la frase hecha sin preguntar al modelo' {
        $script:trabajo | Should -Match '(?s)if \(\$Job\.Peek\) \{.*?''dictionary-peek''.*?return.*?hymt2-7b'
        $script:trabajo | Should -Match 'if \(-not \$Job\.Peek\) \{ \$evento\.Error'
        $script:d | Should -Match "'dictionary-peek' \{\r?\n\s+try \{ Invoke-DictionaryJob -Job \`$job \}"
        $script:d | Should -Match 'Request-DictionaryMenuPeek -Info \$info'
        $script:d | Should -Match 'Show-DictionaryMenuPeek -Evento \$Evento'
    }

    It 'Mas significados se recuerda entre palabras y al reabrir el lector' {
        $script:d | Should -Match '\$estado\.DictMore = \[bool\]\$script:dictMoreOpen'
        $script:d | Should -Match "contains 'DictMore'\) \{ \`$script:dictMoreOpen"
        $script:d | Should -Match '\$script:dictMoreOpen = -not \$abierto\r?\n\s+Save-PlayerState'
        $f = [regex]::Match($script:d, '(?s)function Show-DictionaryView \{.*?\n\}').Value
        $f | Should -Match 'if \(\$null -ne \$script:dictMoreOpen\) \{ \$mas\.Visibility'
        # Ya no se olvida en cada busqueda.
        $script:d | Should -Not -Match '\$r\.MoreOpen|dictRequest\.MoreOpen'
    }

    It 'Guardar usa la vista que se ve y Explicar pregunta por la frase hecha si es la que se ve' {
        $g = [regex]::Match($script:d, '(?s)function Save-DictionaryWord \{.*?\n\}').Value
        $g | Should -Match '\$v = Get-DictionaryShownView'
        $x = [regex]::Match($script:d, '(?s)function Request-DictionaryExplain \{.*?\n\}').Value
        $x | Should -Match "\`$v\.Kind -eq 'phrase'"
    }
}

Describe 'La segunda pregunta a Hy-MT2' {
    BeforeAll {
        . (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib\ReadAloud.Translate.ps1')
        $script:d2 = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'read_aloud_daemon.ps1'))
    }

    It 'pregunta por las palabras de la traduccion, en los dos idiomas' {
        $q = Get-SentenceWordsQuestion -Word 'looked' -Sentence 'He "looked" for it.' -Translated 'Lo busco.' -Source 'en' -Target 'es'
        $q | Should -Match '^English sentence: "He ''looked'' for it\."\nSpanish translation: "Lo busco\."\n'
        $q | Should -Match 'Which words of the Spanish translation correspond to "looked"\?'
    }

    It 'se hace al abrir la ventana y en "Explicar", solo si la primera respuesta no esta en la frase' {
        $d2 = $script:d2.Replace("`r`n", "`n")
        ([regex]::Matches($d2, 'Get-ModelSentenceWords -Answer')).Count | Should -Be 2
        $d2 | Should -Match 'if \(-not \$Translated -or \(Test-AnswerInSentence -Answer \$Answer -TranslatedSentence \$Translated\)\) \{ return '''' \}'
        $d2 | Should -Match 'Translated = \[string\]\$r\.TranslatedSentence'
        ([regex]::Matches($d2, '-SentenceWords \$palabras|-SentenceWords \(\[string\]\$e\.SentenceWords\)')).Count | Should -Be 2
    }
}
