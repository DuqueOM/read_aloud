# Las definiciones en el idioma de la palabra (1.8.0): los archivos tsvdef del
# Wikcionario en español, con unas pocas palabras armadas en TestDrive.

BeforeAll {
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Dictionary.ps1')

    $script:Dir = Join-Path $TestDrive 'wikcionario-es'
    New-Item -ItemType Directory -Path $script:Dir -Force | Out-Null
    $rs = [string][char]0x1E; $us = [string][char]0x1F
    function ConvertTo-Grupo { param([string]$Pos, [string]$Palabra, [string[]]$Acepciones) (@("$Pos$us$Palabra") + $Acepciones) -join $rs }
    $defs = @{
        'banco' = @((ConvertTo-Grupo 'n' 'banco' @("Empresa de servicios monetarios.${us}¿Hay un banco cerca?${us}${us}", "Mueble para sentarse.${us}${us}banca, banquillo${us}", "Grupo de peces.${us}${us}cardumen${us}", "Asiento de los remeros.${us}${us}${us}antiguo")), (ConvertTo-Grupo 'interjection' 'banco' @("Expresa aceptación.${us}${us}${us}Argentina")))
        'casa'  = @(ConvertTo-Grupo 'n' 'casa' @("Edificación destinada a vivienda.${us}${us}hogar${us}"))
        'casas' = @((ConvertTo-Grupo 'n' 'casas' @("Conjunto de casas de una estancia.${us}${us}${us}Argentina")), (ConvertTo-Grupo 'proper noun' 'Casas' @("Apellido.${us}${us}${us}")))
        'casar' = @(ConvertTo-Grupo 'v' 'casar' @("Contraer matrimonio.${us}${us}${us}"))
        'dar'   = @(ConvertTo-Grupo 'v' 'dar' @("Traspasar algo a otra persona.${us}${us}${us}"))
        'leer'  = @(ConvertTo-Grupo 'v' 'leer' @("Interpretar lo escrito.${us}${us}${us}"))
        'lelo'  = @(ConvertTo-Grupo 'a' 'lelo' @("Fatuo, simple.${us}${us}${us}"))
    }
    $formas = @{ 'casas' = @('n:casa', 'v:casar'); 'dando' = @('v:dar'); 'leído' = @('v:leer'); 'leyeron' = @('v:leer') }
    function Write-Ordenado {
        param([string]$Ruta, [hashtable]$Tabla)
        # El mismo orden que armar.py: por bytes, con el tabulador.
        $claves = [string[]]@($Tabla.Keys); [Array]::Sort($claves, [StringComparer]::Ordinal)
        [IO.File]::WriteAllText($Ruta, ((@($claves | ForEach-Object { $_ + "`t" + ($Tabla[$_] -join "`t") }) -join "`n") + "`n"), (New-Object Text.UTF8Encoding($false)))
    }
    Write-Ordenado (Join-Path $script:Dir 'definiciones.tsv') $defs
    Write-Ordenado (Join-Path $script:Dir 'formas.tsv') $formas
    $script:Fuentes = @{ Definitions = @{}; Bilingual = @{}; Reverse = @{}; Own = @{ es = $script:Dir } }
}

Describe 'Definiciones en el idioma de la palabra' {
    It 'trae la definicion, el ejemplo, los sinonimos y las marcas' {
        $e = @(Find-OwnDefinitions -Dir $script:Dir -Word 'Banco' -Lang 'es')
        $e.Count | Should -Be 2
        $e[0].Pos | Should -Be 'n'
        $e[0].Senses.Count | Should -Be 4
        $e[0].Senses[0].Examples | Should -Be @('¿Hay un banco cerca?')
        $e[0].Senses[1].Synonyms | Should -Be 'banca, banquillo'
        $e[0].Senses[3].Marks | Should -Be 'antiguo'
        @(Find-OwnDefinitions -Dir $script:Dir -Word 'banco' -Lang 'es' -MaxSenses 2)[0].Senses.Count | Should -Be 2
    }

    It '<Palabra> lleva a <Base>' -ForEach @(
        @{ Palabra = 'leído'; Base = 'leer' }
        @{ Palabra = 'leyeron'; Base = 'leer' }
        @{ Palabra = 'leerlo'; Base = 'leer' }
        @{ Palabra = 'dándoselo'; Base = 'dar' }
        @{ Palabra = 'leídas'; Base = 'leer' }
        @{ Palabra = 'lelas'; Base = 'lelo' }
        @{ Palabra = 'bancos'; Base = 'banco' }
        @{ Palabra = 'casaban'; Base = 'casar' }
        @{ Palabra = 'leemos'; Base = 'leer' }
    ) {
        @(Find-OwnDefinitions -Dir $script:Dir -Word $Palabra -Lang 'es')[0].Base | Should -Be $Base
    }

    It '"casas" es antes el plural de casa que lo de una estancia o el apellido' {
        @(Find-OwnDefinitions -Dir $script:Dir -Word 'casas' -Lang 'es' | ForEach-Object { $_.Base }) | Should -Be @('casa', 'casar', 'casas', 'Casas')
    }

    It 'una palabra que no esta, o sin los archivos, no da nada ni falla' {
        @(Find-OwnDefinitions -Dir $script:Dir -Word 'zzzz' -Lang 'es').Count | Should -Be 0
        @(Find-OwnDefinitions -Dir (Join-Path $TestDrive 'no') -Word 'banco' -Lang 'es').Count | Should -Be 0
    }

    It 'sin traduccion, la ventana trae igual la definicion' {
        $v = ConvertTo-DictionaryView -Entry (Find-DictionaryEntry -Word 'banco' -From 'es' -To 'en' -Sources $script:Fuentes)
        $v.Definition | Should -Be 'Empresa de servicios monetarios.'
        $v.DefinitionsLang | Should -Be 'es'
        $v.OwnDefinitions | Should -BeTrue
        $v.Lookup | Should -Be 'banco'
        Get-DictionaryLayout -View $v -Reading $true | Should -Be @('definition')
    }

    It 'apagado (Own vacio) no las usa' {
        Find-DictionaryEntry -Word 'banco' -From 'es' -To 'en' -Sources @{ Definitions = @{}; Bilingual = @{}; Reverse = @{}; Own = @{} } | Should -BeNullOrEmpty
    }
}

Describe 'Lo que va arriba en la ventana' {
    BeforeAll {
        $script:Vista = @{ From = 'es'; DefinitionsLang = 'es'; InSentence = 'bench'; Definition = 'B'; DefinitionPos = 'sustantivo'
            Definitions = @(@{ Pos = 'verbo'; Items = @(@{ Definition = 'V' }) }, @{ Pos = 'sustantivo'; Items = @(@{ Definition = 'A' }, @{ Definition = 'B'; Synonyms = 'b' }) }) }
    }

    It 'hasta tres: la elegida, las de su categoria y las demas' {
        $t = @(Select-TopDefinitions -View $script:Vista)
        @($t | ForEach-Object { $_.Definition }) | Should -Be @('B', 'A', 'V')
        $t[0].Synonyms | Should -Be 'b'
        @(Select-TopDefinitions -View $script:Vista -Max 2).Count | Should -Be 2
    }

    It 'si las definiciones son de otro idioma, solo la elegida' {
        $v = $script:Vista.Clone(); $v.DefinitionsLang = 'en'
        @(Select-TopDefinitions -View $v | ForEach-Object { $_.Definition }) | Should -Be @('B')
    }

    It 'leyendo <Reading>, <Show>, definiciones en <Lang>: <Orden>' -ForEach @(
        @{ Reading = $true; Show = 'both'; Lang = 'es'; Orden = @('definition', 'translation') }
        @{ Reading = $true; Show = 'both'; Lang = 'en'; Orden = @('translation', 'definition') }
        @{ Reading = $true; Show = 'definition'; Lang = 'es'; Orden = @('definition') }
        @{ Reading = $true; Show = 'translation'; Lang = 'es'; Orden = @('translation') }
        @{ Reading = $false; Show = 'definition'; Lang = 'es'; Orden = @('translation', 'definition') }
    ) {
        $v = $script:Vista.Clone(); $v.DefinitionsLang = $Lang
        @(Get-DictionaryLayout -View $v -Reading $Reading -Show $Show) | Should -Be $Orden
    }

    It 'con "solo la traduccion" y sin traduccion, queda la definicion' {
        $v = $script:Vista.Clone(); $v.InSentence = ''
        @(Get-DictionaryLayout -View $v -Reading $true -Show 'translation') | Should -Be @('definition')
    }
}
