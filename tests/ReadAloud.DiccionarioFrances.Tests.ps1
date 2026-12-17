#
# ReadAloud.DiccionarioFrances.Tests.ps1
# El diccionario con el frances (ADR 0018, parte 6): elisiones, conjugaciones,
# el .syn de WikDict, el par que se elige y las piezas de cada idioma. Sin
# red. Las tildes van con [char]: el archivo es ASCII.

BeforeAll {
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Core.ps1')
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Dictionary.ps1')
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Strings.ps1')
    Set-DictionaryForms -Dir (Join-Path $PSScriptRoot '..\config\idiomas')
    $script:catalogo = Read-PowerShellDataFile -Path (Join-Path $PSScriptRoot '..\config\idiomas.psd1')
    $script:utf8 = New-Object Text.UTF8Encoding($false)
    $script:e = [string][char]0x00E9
    $script:oe = [string][char]0x0153

    function New-TestStarDictSyn {
        # Un StarDict como los de WikDict, con su .syn: forma, un byte 0 y el
        # numero (big-endian) de la entrada en el .idx.
        param([string]$Dir, [object[]]$Entries, [object[]]$Synonyms = @())

        New-Item -ItemType Directory -Path $Dir -Force | Out-Null
        $dict = New-Object IO.MemoryStream
        $idx = New-Object IO.MemoryStream
        $numero = @{}
        foreach ($e in $Entries) {
            $cuerpo = $script:utf8.GetBytes($e.Html)
            $pos = [uint32]$dict.Length
            $dict.Write($cuerpo, 0, $cuerpo.Length)
            $nombre = $script:utf8.GetBytes($e.Word)
            $numero[$e.Word] = $numero.Count
            $idx.Write($nombre, 0, $nombre.Length)
            $idx.WriteByte(0)
            foreach ($n in @($pos, [uint32]$cuerpo.Length)) {
                $b = [BitConverter]::GetBytes([uint32]$n)
                [Array]::Reverse($b)
                $idx.Write($b, 0, 4)
            }
        }
        $syn = New-Object IO.MemoryStream
        foreach ($s in $Synonyms) {
            $forma = $script:utf8.GetBytes($s[0])
            $syn.Write($forma, 0, $forma.Length)
            $syn.WriteByte(0)
            $b = [BitConverter]::GetBytes([uint32]$numero[$s[1]])
            [Array]::Reverse($b)
            $syn.Write($b, 0, 4)
        }
        [IO.File]::WriteAllBytes((Join-Path $Dir 'stardict.dict'), $dict.ToArray())
        [IO.File]::WriteAllBytes((Join-Path $Dir 'stardict.idx'), $idx.ToArray())
        [IO.File]::WriteAllBytes((Join-Path $Dir 'stardict.syn'), $syn.ToArray())
        [IO.File]::WriteAllText((Join-Path $Dir 'stardict.ifo'), "StarDict's dict ifo file`nversion=3.0.0`nwordcount=$($Entries.Count)`n", $script:utf8)
    }

    function New-Html {
        param([string]$Pos, [string]$Translation)
        return '<div><br><div><font class="grammar" color="green">' + $Pos + '</font></div><ol><li>x<ol><li><div>' + $Translation + '</div></li></ol></li></ol></div>'
    }
}

Describe 'Las formas del frances' {
    It 'quita la elision y deja la palabra entera como segunda opcion' {
        $f = @(Get-DictionaryLookupForms -Word "l'eau" -Lang 'fr')
        $f[0] | Should -BeExactly 'eau'
        $f | Should -Contain "l'eau"
    }

    It 'con el apostrofo curvo igual' {
        @(Get-DictionaryLookupForms -Word ('qu' + [char]0x2019 + 'il') -Lang 'fr')[0] | Should -BeExactly 'il'
    }

    It 'el ingles sigue como estaba' {
        @(Get-DictionaryLookupForms -Word "didn't" -Lang 'en') | Should -Be @("didn't", 'did')
    }

    It 'da el infinitivo de <Forma>: <Infinitivo>' -ForEach @(
        @{ Forma = 'vais'; Infinitivo = 'aller' }
        @{ Forma = 'mangeons'; Infinitivo = 'manger' }
        @{ Forma = 'parlez'; Infinitivo = 'parler' }
        @{ Forma = 'finissent'; Infinitivo = 'finir' }
        @{ Forma = 'vendons'; Infinitivo = 'vendre' }
    ) {
        @(Get-DictionaryVerbCandidates -Word $Forma -Lang 'fr') | Should -Contain $Infinitivo
    }

    It 'un irregular con tilde: repondrons da repondre' {
        $w = 'r' + $script:e + 'pondrons'
        @(Get-DictionaryVerbCandidates -Word $w -Lang 'fr') | Should -Contain ('r' + $script:e + 'pondre')
    }

    It 'sin reglas (ingles o espanol) no inventa nada' {
        @(Get-DictionaryVerbCandidates -Word 'mangeons' -Lang 'es').Count | Should -Be 0
    }
}

Describe 'Las palabras gramaticales del frances' {
    It 'una forma sin entrada propia lleva a su base' {
        foreach ($par in @(@('cette', 'ce'), @('ces', 'ce'), @('telles', 'tel'), @('toutes', 'tout'), @('aux', [string][char]0x00E0))) {
            @(Get-DictionaryVerbCandidates -Word $par[0] -Lang 'fr') | Should -Contain $par[1] -Because $par[0]
        }
    }
}

Describe 'El .syn de WikDict (formas.tsv)' {
    BeforeAll {
        $script:dirSyn = Join-Path $TestDrive 'syn'
        $formas = @(@('chevaux', 'cheval'), @('yeux', ($script:oe + 'il')))
        New-TestStarDictSyn -Dir $script:dirSyn -Entries @(
            @{ Word = 'cheval'; Html = (New-Html 'noun' 'caballo') }
            @{ Word = ($script:oe + 'il'); Html = (New-Html 'noun' 'ojo') }
            @{ Word = 'porte'; Html = (New-Html 'noun' 'puerta') }
            @{ Word = 'porter'; Html = (New-Html 'verb' 'llevar') }
        ) -Synonyms $formas
        $script:n = Export-StarDictForms -Dir $script:dirSyn
        $script:d = Open-StarDict -Dir $script:dirSyn
    }

    It 'arma formas.tsv con una linea por forma' {
        $script:n | Should -Be 2
        Test-Path -LiteralPath (Join-Path $script:dirSyn 'formas.tsv') | Should -BeTrue
    }

    It 'manda cada forma a su palabra' {
        @(Find-StarDictSynonym -Dict $script:d -Word 'chevaux') | Should -Be @('cheval')
        @(Find-StarDictSynonym -Dict $script:d -Word 'yeux') | Should -Be @($script:oe + 'il')
        @(Find-StarDictSynonym -Dict $script:d -Word 'nada').Count | Should -Be 0
    }

    It 'la busqueda encuentra el plural y junta la forma exacta con el infinitivo' {
        $e = Find-BilingualEntry -Dict $script:d -Word 'yeux' -Lang 'fr'
        $e.Lookup | Should -BeExactly ($script:oe + 'il')
        $p = Find-BilingualEntry -Dict $script:d -Word 'porte' -Lang 'fr'
        @($p.Lemmas) | Should -Be @('porte', 'porter')
    }

    It 'sin formas.tsv no busca en el .syn' {
        $dir = Join-Path $TestDrive 'sinformas'
        New-TestStarDictSyn -Dir $dir -Entries @(@{ Word = 'cheval'; Html = (New-Html 'noun' 'caballo') }) -Synonyms @(, @('chevaux', 'cheval'))
        $d = Open-StarDict -Dir $dir
        @(Find-StarDictSynonym -Dict $d -Word 'chevaux').Count | Should -Be 0
    }
}

Describe 'El par que se elige' {
    BeforeAll {
        $script:inst = @{ Bilingual = @{ 'es-en' = 1; 'es-fr' = 1; 'en-es' = 1; 'en-fr' = 1; 'fr-es' = 1 }; Reverse = @{} }
    }

    It 'el principal primero' {
        Get-DictionaryTargetLang -From 'en' -Installed $script:inst -Preferred @('fr', 'es') | Should -BeExactly 'fr'
    }

    It 'si la palabra ya es del principal, el segundo' {
        Get-DictionaryTargetLang -From 'es' -Installed $script:inst -Preferred @('es', 'fr') | Should -BeExactly 'fr'
    }

    It 'sin preferidos, el primero instalado, como antes' {
        Get-DictionaryTargetLang -From 'es' -Installed $script:inst | Should -BeExactly 'en'
    }

    It 'sin par hacia el preferido, el que haya' {
        Get-DictionaryTargetLang -From 'fr' -Installed $script:inst -Preferred @('en', 'es') | Should -BeExactly 'es'
    }
}

Describe 'Las piezas del frances en el catalogo' {
    It 'son cuatro pares de WikDict, en su release, con tamano y sha256' {
        $p = @(Get-DictionaryPieces -Catalog $script:catalogo | Where-Object { $_.Pair -like '*fr*' })
        @($p | ForEach-Object { $_.Pair } | Sort-Object) | Should -Be @('en-fr', 'es-fr', 'fr-en', 'fr-es')
        foreach ($x in $p) {
            $x.Url | Should -Match ('datos-diccionario-2026-12/wikdict-' + $x.Pair + '\.zip$') -Because $x.Id
            $x.Sha256 | Should -Match '^[0-9a-f]{64}$' -Because $x.Id
            $x.Bytes | Should -BeGreaterThan 500000 -Because $x.Id
            $x.Licencia | Should -BeExactly 'CC BY-SA 4.0' -Because $x.Id
        }
    }

    It 'los que traen .syn lo piden' {
        $p = @{}
        foreach ($x in @(Get-DictionaryPieces -Catalog $script:catalogo)) { $p[[string]$x.Pair] = $x }
        @($p['fr-es'].Archivos) | Should -Contain 'stardict.syn'
        @($p['fr-en'].Archivos) | Should -Contain 'stardict.syn'
        @($p['en-fr'].Archivos) | Should -Not -Contain 'stardict.syn'
    }

    It 'sin el frances activo no se instalan' {
        $p = @(Get-DictionaryPieces -Catalog $script:catalogo -Langs @('es', 'en'))
        @($p | Where-Object { $_.Pair -like '*fr*' }).Count | Should -Be 0
        @($p | ForEach-Object { $_.Id }) | Should -Be @('oewn2025', 'wikcionario-es', 'wikdict-en-es', 'wikdict-es-en')
    }

    It 'con el, los suyos, y el indice inverso es-fr desde fr-es' {
        @(Get-DictionaryPieces -Catalog $script:catalogo -Langs @('es', 'en', 'fr')).Count | Should -Be 8
        $inv = @(Get-DictionaryReverseIndexes -Catalog $script:catalogo -DictionaryDir 'C:\x' -Langs @('es', 'en', 'fr'))
        @($inv | ForEach-Object { $_.Pair }) | Should -Be @('es-en', 'es-fr')
        @($inv | Where-Object { $_.Pair -eq 'es-fr' })[0].From | Should -BeExactly 'fr-es'
        @(Get-DictionaryReverseIndexes -Catalog $script:catalogo -DictionaryDir 'C:\x' -Langs @('es', 'en') | ForEach-Object { $_.Pair }) | Should -Be @('es-en')
    }
}

Describe 'Las categorias en la interfaz' {
    It '<Pos> se ve <Etiqueta> y tiene su traduccion al ingles' -ForEach @(
        @{ Pos = 'interjection'; Etiqueta = 'interjeccion' }
        @{ Pos = 'preposition'; Etiqueta = 'preposicion' }
        @{ Pos = 'conjunction'; Etiqueta = 'conjuncion' }
        @{ Pos = 'pronoun'; Etiqueta = 'pronombre' }
    ) {
        Get-DictionaryPosLabel -Pos $Pos | Should -BeExactly $Etiqueta
        $script:strings = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\lib\ReadAloud.Strings.ps1'))
        $script:strings | Should -Match ("'" + $Etiqueta + "' = '" + $Pos + "'")
    }

    It 'las de siempre no cambian' {
        Get-DictionaryPosLabel -Pos 'n' | Should -BeExactly 'sustantivo'
        Get-DictionaryPosLabel -Pos 'verb' | Should -BeExactly 'verbo'
    }
}

Describe 'setup.ps1 y el proceso residente con el diccionario del frances' {
    BeforeAll {
        $script:setup = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\setup.ps1'))
        $script:daemon = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\read_aloud_daemon.ps1'))
    }

    It 'instala solo los idiomas activos, y quitar un idioma borra sus diccionarios' {
        $script:setup | Should -Match 'Install-Dictionary -Langs \$planIdiomas\.Active'
        $script:setup | Should -Match 'Remove-LanguageDictionary -Lang \$Lang'
    }

    It 'el panel elige el par con el principal y el segundo y carga las formas' {
        $script:daemon | Should -Match 'Get-DictionaryTargetLang[^\r\n]*-Preferred @\(\[string\]\$tcfg\.Main, \[string\]\$tcfg\.Second\)'
        $script:daemon | Should -Match 'Open-DictionarySources[^\r\n]*-FormsDir \$tcfg\.DictFormsDir'
    }
}
