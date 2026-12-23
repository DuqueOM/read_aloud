#

# ReadAloud.Text.ps1
# Deteccion de idioma, segmentacion por idioma y normalizacion del texto.
# Se carga con dot-sourcing desde read_aloud.ps1 y read_aloud_daemon.ps1.
#
# Todo el archivo es ASCII a proposito: lo que tiene tildes vive en archivos
# de datos en UTF-8 (config\terms_es.tsv, config\idiomas\<codigo>.json). Asi
# el script funciona igual sin importar la codificacion con que lo abra
# Windows PowerShell.

# Un diccionario por idioma ('es' y 'en'): cada fragmento usa el de su idioma.
$script:RA_TermState = @{}

function Remove-Diacritics {
    param([string]$Text)

    if ([string]::IsNullOrEmpty($Text)) { return $Text }

    # ASCII no necesita descomposicion ni recomposicion Unicode.
    if ($Text -cnotmatch '[^\x00-\x7F]') { return $Text }
    $normalized = $Text.Normalize([Text.NormalizationForm]::FormD)
    return [regex]::Replace($normalized, '\p{Mn}', '').Normalize([Text.NormalizationForm]::FormC)
}

# --------------------------------------------------------------------------
# Perfiles de deteccion por idioma (docs\adr\0018-paquetes-de-idiomas.md). Las
# listas de cada idioma estan en config\idiomas\<codigo>.json:
#
#   Funcionales    palabras funcionales, claramente de ese idioma. Las ambiguas
#                  ("a", "no", "me", "son", "van") se omiten a proposito: en la
#                  1.0 inflaban el puntaje del espanol en textos en ingles. Se
#                  comparan sin tildes y en minusculas.
#   Letras         letras y signos propios (la tilde, la ene, los signos de
#                  apertura del espanol)
#   Terminaciones  terminaciones de palabra tipicas, sobre el texto tal cual
#   Patrones       otras expresiones regulares que cuentan como terminaciones
#                  (el 's del ingles, el l' del frances)
#   Alfabeto       una clase de expresion regular del alfabeto (\p{IsCyrillic})
#                  si no es el de la A a la Z
#   Abreviaturas, AbreviaturasAntesDeNumero   ver Test-SentenceEnd
#   PalabrasTrasOrdinal   si siguen a un numero con punto, el punto es de
#                  ordinal y no cierra la frase ("am 3. Mai")
#
# Solo compiten los idiomas activos (Set-DetectionLanguages). Una palabra
# funcional, una letra o una terminacion solo cuenta para un idioma si no es
# tambien de otro idioma activo: asi quien no activa el portugues no tiene
# confusiones entre el portugues y el espanol. Con es y en las listas no
# comparten nada, y la deteccion es la misma de la 1.5.
# --------------------------------------------------------------------------

$script:RA_LangProfiles = @{}
$script:RA_DetectionLanguages = @('es', 'en')
$script:RA_DetectionTables = @{}
$script:RA_Abbreviations = @()
$script:RA_AbbreviationsBeforeNumber = @()
$script:RA_OrdinalFollowers = @()
$script:RA_PluralWordsRegex = $null

function Get-DetectionField {
    # Una lista de los datos de un idioma (hashtable u objeto de
    # ConvertFrom-Json), como textos sin vacios.
    param($Data, [string]$Name)

    $v = $null
    if ($Data -is [Collections.IDictionary]) { $v = $Data[$Name] }
    elseif ($null -ne $Data -and $null -ne $Data.PSObject.Properties[$Name]) { $v = $Data.PSObject.Properties[$Name].Value }
    $lista = New-Object System.Collections.Generic.List[string]
    foreach ($x in @($v)) { if ($null -ne $x -and [string]$x -ne '') { $lista.Add([string]$x) } }
    return , $lista.ToArray()
}

function ConvertTo-ComparableWords {
    # Las palabras como se comparan: sin tildes y en minusculas. Solo las que
    # no son ASCII pasan por Remove-Diacritics (la carga es asi diez veces mas
    # rapida: las listas de es y en son ASCII).
    param([string[]]$Words)

    $salida = New-Object System.Collections.Generic.List[string]
    foreach ($w in $Words) {
        if ($w -match '[^\x00-\x7F]') { $w = Remove-Diacritics $w }
        $salida.Add($w.ToLowerInvariant())
    }
    return , $salida.ToArray()
}

function ConvertTo-DetectionProfile {
    # El perfil de deteccion de un idioma a partir de sus datos (los campos de
    # su .json).
    param([string]$Lang, $Data)

    $palabras = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($w in (ConvertTo-ComparableWords (Get-DetectionField $Data 'Funcionales'))) { [void]$palabras.Add($w) }
    $alfabeto = Get-DetectionField $Data 'Alfabeto'
    return @{
        Lang       = $Lang
        Stops      = $palabras
        Letters    = [string[]](Get-DetectionField $Data 'Letras')
        Suffixes   = [string[]](Get-DetectionField $Data 'Terminaciones')
        Patterns   = [string[]](Get-DetectionField $Data 'Patrones')
        Script     = $(if ($alfabeto.Count -gt 0) { [string]$alfabeto[0] } else { '' })
        Abbr       = [string[]](ConvertTo-ComparableWords (Get-DetectionField $Data 'Abreviaturas'))
        AbbrNumber = [string[]](ConvertTo-ComparableWords (Get-DetectionField $Data 'AbreviaturasAntesDeNumero'))
        AfterOrdinal = [string[]](ConvertTo-ComparableWords (Get-DetectionField $Data 'PalabrasTrasOrdinal'))
        Speech     = ConvertTo-SpeechWords -Data $Data
    }
}

function Get-DataValue {
    # Un campo de un hashtable o de un objeto de ConvertFrom-Json; $null si no
    # esta.
    param($Data, [string]$Name)
    if ($Data -is [Collections.IDictionary]) { return $Data[$Name] }
    if ($null -ne $Data -and $null -ne $Data.PSObject.Properties[$Name]) { return $Data.PSObject.Properties[$Name].Value }
    return $null
}

function ConvertTo-SpeechWords {
    # Lo que la normalizacion dice en cada idioma (Normalize-ForSpeech y
    # Expand-Units), de su .json:
    #   Unidades          en orden: Patron (expresion regular), Palabra,
    #                     Plural (si no, la palabra con s) y SoloConNumero
    #   PalabrasDePlural  detras de estas, una unidad sin numero va en plural
    #   Flechas           lo que se dice por => y por -> (y la flecha)
    #   Barra             la barra entre letras de una ruta
    #   SiglaML           ML dicho letra por letra
    #   Reemplazos        lo que se escribe de una forma y se dice de otra sin
    #                     ser una unidad (el signo menos): Patron y Palabra
    # Lo que falta queda vacio: Get-SpeechWords usa el del ingles (los
    # Reemplazos no: son solo del idioma).
    param($Data)

    $unidades = New-Object System.Collections.Generic.List[object]
    foreach ($u in @(Get-DataValue $Data 'Unidades')) {
        if ($null -eq $u) { continue }
        $patron = [string](Get-DataValue $u 'Patron')
        $palabra = [string](Get-DataValue $u 'Palabra')
        if (-not $patron -or -not $palabra) { continue }
        $plural = [string](Get-DataValue $u 'Plural')
        if (-not $plural) { $plural = $palabra + 's' }
        # Preparar los patrones una vez por idioma. La cache global de Regex
        # no alcanza para todas las unidades y las reglas de normalizacion.
        $soloNumero = [bool](Get-DataValue $u 'SoloConNumero')
        $conNumero = [regex]::new("(?<![\p{L}\p{N}.,])(\d+(?:[.,]\d+)?)\s?$patron(?![\p{L}\p{N}])")
        $sinNumero = $null
        if (-not $soloNumero) { $sinNumero = [regex]::new("(?<![\p{L}\p{N}])$patron(?![\p{L}\p{N}])") }
        $unidades.Add(@{
            Pattern = $patron; Word = $palabra; Plural = $plural; NumberOnly = $soloNumero
            WithNumber = $conNumero; Standalone = $sinNumero
        })
    }
    $flechas = @{}
    $f = Get-DataValue $Data 'Flechas'
    foreach ($k in @('=>', '->')) {
        $v = [string](Get-DataValue $f $k)
        if ($v) { $flechas[$k] = $v }
    }
    $reemplazos = New-Object System.Collections.Generic.List[object]
    foreach ($r in @(Get-DataValue $Data 'Reemplazos')) {
        if ($null -eq $r) { continue }
        $patron = [string](Get-DataValue $r 'Patron')
        if (-not $patron) { continue }
        $reemplazos.Add(@{ Pattern = $patron; Word = [string](Get-DataValue $r 'Palabra') })
    }
    return @{
        Units       = $unidades.ToArray()
        Replacements = $reemplazos.ToArray()
        PluralWords = [string[]](Get-DetectionField $Data 'PalabrasDePlural')
        Arrows      = $flechas
        Slash       = [string](Get-DataValue $Data 'Barra')
        MlLetters   = [string](Get-DataValue $Data 'SiglaML')
    }
}

function Get-SpeechWords {
    # Las palabras de la normalizacion de un idioma. Lo que su .json no trae
    # sale del ingles, como en la 1.5 con todo lo que no era espanol; sin el
    # .json del ingles, las palabras inglesas escritas aqui.
    param([string]$Lang)

    $base = @{ Units = @(); Replacements = @(); PluralWords = @(); Arrows = @{ '=>' = 'produces'; '->' = 'to' }; Slash = 'slash'; MlLetters = 'M L' }
    if ($script:RA_LangProfiles.ContainsKey('en')) {
        $en = $script:RA_LangProfiles['en'].Speech
        if ($en.Units.Count) { $base.Units = $en.Units }
        foreach ($k in @($en.Arrows.Keys)) { $base.Arrows[$k] = $en.Arrows[$k] }
        if ($en.Slash) { $base.Slash = $en.Slash }
        if ($en.MlLetters) { $base.MlLetters = $en.MlLetters }
    }
    $lang = ([string]$Lang).ToLowerInvariant()
    if (-not $script:RA_LangProfiles.ContainsKey($lang)) { return $base }
    $p = $script:RA_LangProfiles[$lang].Speech
    $flechas = @{}
    foreach ($k in @($base.Arrows.Keys)) { $flechas[$k] = $base.Arrows[$k] }
    foreach ($k in @($p.Arrows.Keys)) { $flechas[$k] = $p.Arrows[$k] }
    return @{
        Units       = $(if ($p.Units.Count) { $p.Units } else { $base.Units })
        Replacements = $p.Replacements
        PluralWords = $p.PluralWords
        Arrows      = $flechas
        Slash       = $(if ($p.Slash) { $p.Slash } else { $base.Slash })
        MlLetters   = $(if ($p.MlLetters) { $p.MlLetters } else { $base.MlLetters })
    }
}

function Register-LanguageProfile {
    # Agrega (o reemplaza) el perfil de un idioma. Los idiomas activos no
    # cambian, pero sus tablas se vuelven a armar.
    param([string]$Lang, $Data)

    $codigo = $Lang.ToLowerInvariant()
    $script:RA_LangProfiles[$codigo] = ConvertTo-DetectionProfile -Lang $codigo -Data $Data
    Set-DetectionLanguages -Languages $script:RA_DetectionLanguages
}

function Import-LanguageProfiles {
    # Los perfiles de todos los .json de una carpeta (config\idiomas). Un
    # archivo roto se salta con un aviso: los demas idiomas siguen.
    param([string]$DataDir)

    if (-not $DataDir -or -not [IO.Directory]::Exists($DataDir)) { return }
    $archivos = [IO.Directory]::GetFiles($DataDir, '*.json')
    [Array]::Sort($archivos)
    foreach ($f in $archivos) {
        $lang = [IO.Path]::GetFileNameWithoutExtension($f).ToLowerInvariant()
        if ($lang -cnotmatch '^[a-z]{2}$') { continue }
        try {
            $datos = [IO.File]::ReadAllText($f, [Text.Encoding]::UTF8) | ConvertFrom-Json
            $script:RA_LangProfiles[$lang] = ConvertTo-DetectionProfile -Lang $lang -Data $datos
        } catch {
            Write-Warning ("No pude leer {0}: {1}" -f $f, $_.Exception.Message)
        }
    }
    Set-DetectionLanguages -Languages $script:RA_DetectionLanguages
}

function Get-DetectionLanguages {
    # Los idiomas que compiten al detectar (los activos que tienen perfil).
    return @($script:RA_DetectionLanguages)
}

function Set-DetectionLanguages {
    # Que idiomas compiten al detectar: los activos (el ajuste Languages) que
    # tienen perfil, en ese orden. Tambien decide que abreviaturas no cortan
    # una frase: las de esos idiomas.
    param([string[]]$Languages)

    $lista = New-Object System.Collections.Generic.List[string]
    foreach ($l in @($Languages)) {
        $c = ([string]$l).Trim().ToLowerInvariant()
        if ($c -and $script:RA_LangProfiles.ContainsKey($c) -and -not $lista.Contains($c)) { $lista.Add($c) }
    }
    # Sin perfiles cargados (todavia), se recuerda lo pedido.
    if ($script:RA_LangProfiles.Count -eq 0) {
        $script:RA_DetectionLanguages = @($Languages | ForEach-Object { ([string]$_).Trim().ToLowerInvariant() } | Where-Object { $_ })
    } else {
        $script:RA_DetectionLanguages = $lista.ToArray()
    }
    $script:RA_DetectionTables = @{}

    $abrev = New-Object System.Collections.Generic.List[string]
    $antesDeNumero = New-Object System.Collections.Generic.List[string]
    $trasOrdinal = New-Object System.Collections.Generic.List[string]
    foreach ($c in $lista) {
        foreach ($w in $script:RA_LangProfiles[$c].AfterOrdinal) { if (-not $trasOrdinal.Contains($w)) { $trasOrdinal.Add($w) } }
        foreach ($a in $script:RA_LangProfiles[$c].Abbr) { if (-not $abrev.Contains($a)) { $abrev.Add($a) } }
        foreach ($a in $script:RA_LangProfiles[$c].AbbrNumber) { if (-not $antesDeNumero.Contains($a)) { $antesDeNumero.Add($a) } }
    }
    $script:RA_Abbreviations = $abrev.ToArray()
    $script:RA_AbbreviationsBeforeNumber = $antesDeNumero.ToArray()
    $script:RA_OrdinalFollowers = $trasOrdinal.ToArray()

    # Las palabras tras las que una unidad sin numero va en plural ("los MB",
    # "many GB"): las de todos los idiomas activos, como en la 1.5, que
    # miraba las del espanol y las del ingles en cualquier texto.
    $plurales = New-Object System.Collections.Generic.List[string]
    foreach ($c in $lista) {
        foreach ($w in $script:RA_LangProfiles[$c].Speech.PluralWords) { if (-not $plurales.Contains($w)) { $plurales.Add($w) } }
    }
    $script:RA_PluralWordsRegex = $null
    if ($plurales.Count -gt 0) {
        $alternativas = @($plurales | Sort-Object Length -Descending | ForEach-Object { [regex]::Escape($_) })
        $script:RA_PluralWordsRegex = New-Object regex(('(?i)\b(?:' + ($alternativas -join '|') + ')\s+$'))
    }
}

function Get-DetectionTables {
    # Lo que se compara al detectar con unos idiomas, armado una vez y
    # guardado: de cada palabra funcional, el unico idioma activo que la tiene
    # (las que tienen dos no estan); y por idioma, sus letras y terminaciones
    # que no son de otro, y sus patrones y su alfabeto ya compilados.
    param([string[]]$Languages)

    $langs = New-Object System.Collections.Generic.List[string]
    foreach ($l in @($Languages)) {
        $c = ([string]$l).ToLowerInvariant()
        if ($script:RA_LangProfiles.ContainsKey($c) -and -not $langs.Contains($c)) { $langs.Add($c) }
    }
    $clave = $langs.ToArray() -join ','
    if ($script:RA_DetectionTables.ContainsKey($clave)) { return $script:RA_DetectionTables[$clave] }

    $cuenta = @{}
    foreach ($l in $langs) {
        foreach ($w in $script:RA_LangProfiles[$l].Stops) { $cuenta[$w] = 1 + [int]$cuenta[$w] }
    }
    $duenos = New-Object 'System.Collections.Generic.Dictionary[string,string]'
    foreach ($l in $langs) {
        foreach ($w in $script:RA_LangProfiles[$l].Stops) { if ($cuenta[$w] -eq 1) { $duenos[$w] = $l } }
    }

    $tablas = @{ Langs = $langs.ToArray(); Owners = $duenos; Letters = @{}; Morph = @{}; Patterns = @{}; Scripts = @{} }
    $opciones = [Text.RegularExpressions.RegexOptions]::Compiled
    foreach ($l in $langs) {
        $p = $script:RA_LangProfiles[$l]
        $otros = @($langs | Where-Object { $_ -ne $l })
        $letrasOtros = @(foreach ($o in $otros) { $script:RA_LangProfiles[$o].Letters })
        $sufijosOtros = @(foreach ($o in $otros) { $script:RA_LangProfiles[$o].Suffixes })
        $tablas.Letters[$l] = [string[]]@($p.Letters | Where-Object { $letrasOtros -cnotcontains $_ })
        $suf = @($p.Suffixes | Where-Object { $sufijosOtros -notcontains $_ })
        $tablas.Morph[$l] = $null
        if ($suf.Count -gt 0) {
            $tablas.Morph[$l] = New-Object regex(('(?i)\b\p{L}+(' + (($suf | ForEach-Object { [regex]::Escape($_) }) -join '|') + ')\b'), $opciones)
        }
        $tablas.Patterns[$l] = @(foreach ($pat in $p.Patterns) { New-Object regex($pat, $opciones) })
        $tablas.Scripts[$l] = $null
        if ($p.Script) { $tablas.Scripts[$l] = New-Object regex($p.Script, $opciones) }
    }
    $script:RA_DetectionTables[$clave] = $tablas
    return $tablas
}

function Get-LanguageProfile {
    # Devuelve puntajes normalizados por numero de palabras, no conteos brutos.
    # Normalizar es lo que permite comparar una frase corta contra un parrafo
    # largo, que es justo lo que hace falta para decidir idioma frase por frase.
    #
    # Primero el alfabeto: si la mitad de las letras son de un alfabeto que no
    # es el de la A a la Z y solo un idioma activo lo usa, ese idioma decide solo.
    # Despues, el puntaje de cada idioma: palabras funcionales, letras propias
    # (1.5 cada una, hasta 4.5) y terminaciones (hasta 4), entre las palabras.
    # Gana el primero si llega a 0.10 y saca 1.3 veces al segundo.
    #
    # Devuelve Lang ('unknown' si no se decide), Scores (por idioma), Tokens,
    # y EsScore y EnScore, como en la 1.5. Languages: los que compiten (por
    # defecto, los activos).
    param([string]$Text, [string[]]$Languages = $null)

    if ($null -eq $Languages) { $Languages = $script:RA_DetectionLanguages }
    $tablas = Get-DetectionTables -Languages $Languages
    $puntajes = @{}
    foreach ($l in $tablas.Langs) { $puntajes[$l] = 0.0 }
    $salida = @{ Lang = 'unknown'; Scores = $puntajes; EsScore = 0.0; EnScore = 0.0; Tokens = 0 }

    $tokens = @(foreach ($word in ($Text -split '[^\p{L}\p{N}]+')) {
        if (!$word.Length) { continue }
        if ($word -cmatch '[^\x00-\x7F]') { $word = Remove-Diacritics $word }
        $word.ToLowerInvariant()
    })
    $tokenCount = $tokens.Count
    $salida.Tokens = $tokenCount
    if ($tokenCount -eq 0 -or $tablas.Langs.Count -eq 0) { return $salida }

    # El alfabeto.
    $candidatos = @($tablas.Langs)
    $conAlfabeto = @($tablas.Langs | Where-Object { $null -ne $tablas.Scripts[$_] })
    if ($conAlfabeto.Count -gt 0) {
        $letras = ([regex]::Matches($Text, '\p{L}')).Count
        $porAlfabeto = @(foreach ($l in $conAlfabeto) {
            if ($letras -gt 0 -and ($tablas.Scripts[$l].Matches($Text).Count / $letras) -ge 0.5) { $l }
        })
        if ($porAlfabeto.Count -eq 1) {
            $puntajes[$porAlfabeto[0]] = 1.0
            $salida.Lang = $porAlfabeto[0]
            return $salida
        }
        if ($porAlfabeto.Count -gt 1) { $candidatos = $porAlfabeto }
        else { $candidatos = @($tablas.Langs | Where-Object { $null -eq $tablas.Scripts[$_] }) }
    }
    if ($candidatos.Count -eq 0) { return $salida }

    $aciertos = @{}
    foreach ($l in $candidatos) { $aciertos[$l] = 0.0 }
    foreach ($t in $tokens) {
        $dueno = $null
        if ($tablas.Owners.TryGetValue($t, [ref]$dueno) -and $aciertos.ContainsKey($dueno)) { $aciertos[$dueno] += 1.0 }
    }

    # Senales ortograficas y morfologicas, con tope para que un texto largo no
    # quede decidido por un solo tipo de evidencia.
    foreach ($l in $candidatos) {
        $senal = 0.0
        foreach ($ch in $tablas.Letters[$l]) {
            if ($Text.IndexOf($ch, [StringComparison]::Ordinal) -ge 0) { $senal += 1.5 }
        }
        if ($senal -gt 4.5) { $senal = 4.5 }

        $morf = 0
        if ($null -ne $tablas.Morph[$l]) { $morf += $tablas.Morph[$l].Matches($Text).Count }
        foreach ($re in $tablas.Patterns[$l]) { $morf += $re.Matches($Text).Count }
        if ($morf -gt 4) { $morf = 4 }

        $puntajes[$l] = ($aciertos[$l] + $senal + $morf) / $tokenCount
    }

    # El primero y el segundo (a igualdad, el que va antes en los activos).
    $mejor = ''
    $primero = -1.0
    $segundo = 0.0
    foreach ($l in $candidatos) {
        $v = $puntajes[$l]
        if ($v -gt $primero) {
            if ($primero -ge 0) { $segundo = $primero }
            $primero = $v
            $mejor = $l
        } elseif ($v -gt $segundo) {
            $segundo = $v
        }
    }
    if ($primero -ge 0.10 -and $primero -gt ($segundo * 1.3)) { $salida.Lang = $mejor }

    if ($puntajes.ContainsKey('es')) { $salida.EsScore = $puntajes['es'] }
    if ($puntajes.ContainsKey('en')) { $salida.EnScore = $puntajes['en'] }
    return $salida
}

function ConvertTo-RequestedLanguage {
    # El idioma forzado de una lectura como codigo: 'Spanish' y 'English' (los
    # nombres de -Language de la 1.5) o el codigo de un idioma activo ('fr').
    # 'auto', '' o lo que no es un idioma activo dan ''.
    param([string]$Requested)

    $r = ([string]$Requested).Trim().ToLowerInvariant()
    if ($r -eq 'spanish') { return 'es' }
    if ($r -eq 'english') { return 'en' }
    if ($r -cmatch '^[a-z]{2}$' -and $script:RA_DetectionLanguages -contains $r) { return $r }
    return ''
}

function Get-DocumentLanguage {
    param(
        [string]$Text,
        [string]$Requested = 'Auto',
        [string]$Fallback = 'es'
    )

    $forzado = ConvertTo-RequestedLanguage -Requested $Requested
    if ($forzado) { return $forzado }

    $profile = Get-LanguageProfile -Text $Text
    if ($profile.Lang -ne 'unknown') { return $profile.Lang }

    return $Fallback
}

# .NET guarda solo 15 expresiones de las que se usan sin objeto propio, y
# preparar una frase usa mas: las volvia a analizar en cada una.
if ([regex]::CacheSize -lt 256) { [regex]::CacheSize = 256 }

# Los perfiles de config\idiomas, al cargar este archivo. Sin la carpeta (una
# copia rota), ningun idioma se decide y se lee con el de respaldo.
if ($PSScriptRoot) { Import-LanguageProfiles -DataDir (Join-Path (Split-Path -Parent $PSScriptRoot) 'config\idiomas') }

# Abreviaturas tras las que no se corta la frase aunque siga una mayuscula:
# titulos y formas que casi nunca cierran una frase ("Sr. Lopez", "Mr. Smith",
# "e.g. Before"). Van en minusculas y sin tildes, que es como se compara la
# palabra ("pag" vale por la forma con tilde). Las de dos partes se comparan
# juntas y sin el espacio: "p. ej." es "p.ej" y "EE. UU." es "ee.uu".
# Son las de los idiomas activos (Abreviaturas en su .json); las de
# AbreviaturasAntesDeNumero solo cuentan cuando sigue una cifra: "No. 5",
# "Jan. 3". Delante de una mayuscula son fin de frase ("Le dije que no.
# Luego...", "...in Sept. We").
#
# Si una de estas cierra de verdad una frase, las dos frases quedan en un solo
# fragmento y la voz lee el punto igual, con su pausa. Un corte de mas, en
# cambio, es un audio aparte: silencio y entonacion de final en medio de la
# frase. Por eso, ante la duda, no se corta.

function Test-SentenceEnd {
    # Decide si un signo de fin seguido de espacio cierra la frase. Before es
    # el texto hasta el signo (sin el), Punct el signo o los signos (".",
    # "...", "?!") y After lo que sigue al espacio.
    param([string]$Before, [string]$Punct, [string]$After)

    if ($After -eq '') { return $true }
    $next = $After[0]

    # Sigue en minuscula: la frase continua ("p. m. con", "no se... y se fue").
    if ([char]::IsLower($next)) { return $false }
    # Una pregunta o exclamacion en espanol abre siempre frase nueva.
    if ($next -eq [char]0x00BF -or $next -eq [char]0x00A1) { return $true }
    # Puntos suspensivos, pregunta o exclamacion: fin de frase.
    if ($Punct -ne '.') { return $true }

    # "am 3. Mai", "im 3. Stock": el punto es del ordinal.
    if ($script:RA_OrdinalFollowers.Count -and $Before -match '(?<![\p{L}\p{N}.,:])\d{1,2}$') {
        $sigue = [regex]::Match($After, '^\p{L}+').Value
        if ($sigue -and $script:RA_OrdinalFollowers -contains (Remove-Diacritics $sigue).ToLowerInvariant()) { return $false }
    }

    # Solo importa el final: la palabra pegada al punto y la anterior.
    if ($Before.Length -gt 40) { $Before = $Before.Substring($Before.Length - 40) }
    $word = ([regex]::Match($Before, '\p{L}[\p{L}.]*$')).Value
    if ($word -eq '') { return $true }

    # Iniciales sueltas ("J. K. Rowling") y siglas de letra doble ("EE. UU.").
    if ($word -cmatch '^\p{Lu}$' -or $word -cmatch '^(\p{Lu})\1$') { return $false }

    $key = (Remove-Diacritics $word).ToLowerInvariant()
    if ($script:RA_Abbreviations -contains $key) { return $false }

    $pair = [regex]::Match($Before, '(?<!\p{L})(\p{L}{1,2})\.\s(\p{L}{1,2})$')
    if ($pair.Success) {
        $pairKey = (Remove-Diacritics ($pair.Groups[1].Value + '.' + $pair.Groups[2].Value)).ToLowerInvariant()
        if ($script:RA_Abbreviations -contains $pairKey) { return $false }
    }

    if ([char]::IsDigit($next) -and $script:RA_AbbreviationsBeforeNumber -contains $key) { return $false }

    # "etc." y cualquier otra palabra: fin de frase.
    return $true
}

function Split-IntoSentences {
    # Parte en frases por punto, pregunta o exclamacion seguidos de espacio, y
    # por salto de linea. No corta cuando sigue una minuscula ni despues de
    # una abreviatura (ver Test-SentenceEnd). Cada frase es un trozo del texto
    # original, sin cambios: lo que se muestra coincide con lo que se oye.
    param([string]$Text)

    $t = $Text -replace "`r`n", "`n"
    $t = $t -replace "`r", "`n"
    $sentences = New-Object System.Collections.Generic.List[string]

    foreach ($line in ($t -split "`n")) {
        $trimmed = $line.Trim()
        if ($trimmed -eq '') { continue }

        $start = 0
        foreach ($m in [regex]::Matches($trimmed, '[\.\!\?]+\s+')) {
            $punct = $m.Value.TrimEnd()
            $desde = [Math]::Max(0, $m.Index - 40)
            $before = $trimmed.Substring($desde, $m.Index - $desde)
            $sigue = $m.Index + $m.Length
            $after = $trimmed.Substring($sigue, [Math]::Min(20, $trimmed.Length - $sigue))
            if (-not (Test-SentenceEnd -Before $before -Punct $punct -After $after)) { continue }

            $p = $trimmed.Substring($start, $m.Index + $punct.Length - $start).Trim()
            if ($p -ne '') { [void]$sentences.Add($p) }
            $start = $m.Index + $m.Length
        }

        $p = $trimmed.Substring($start).Trim()
        if ($p -ne '') { [void]$sentences.Add($p) }
    }

    return ,$sentences
}

function Split-IntoLanguageSegments {
    # Agrupa frases contiguas del mismo idioma. Cambiar de voz cuesta
    # naturalidad, asi que solo se cambia con evidencia fuerte: la frase
    # necesita un minimo de palabras y un idioma claro. Un termino suelto en
    # ingles dentro de una frase en espanol no fuerza el cambio; de eso se
    # encarga el diccionario de terminos.
    param(
        [string]$Text,
        [string]$DocumentLang = 'es',
        [string]$Requested = 'Auto',
        [int]$MinTokensToSwitch = 5
    )

    $segments = New-Object System.Collections.Generic.List[object]
    $sentences = Split-IntoSentences -Text $Text

    if ($sentences.Count -eq 0) {
        [void]$segments.Add(@{ Lang = $DocumentLang; Text = $Text; Sentences = @($Text) })
        return ,$segments
    }

    # Con idioma forzado no hay nada que segmentar: todo va a una sola voz.
    if (ConvertTo-RequestedLanguage -Requested $Requested) {
        [void]$segments.Add(@{ Lang = $DocumentLang; Text = ($sentences -join ' '); Sentences = $sentences.ToArray() })
        return ,$segments
    }

    $currentLang = $DocumentLang
    $buffer = New-Object System.Collections.Generic.List[string]

    foreach ($sentence in $sentences) {
        $profile = Get-LanguageProfile -Text $sentence
        $sentenceLang = $currentLang

        if (($profile.Lang -ne 'unknown') -and ($profile.Tokens -ge $MinTokensToSwitch)) {
            $sentenceLang = $profile.Lang
        }

        if (($sentenceLang -ne $currentLang) -and ($buffer.Count -gt 0)) {
            [void]$segments.Add(@{ Lang = $currentLang; Text = ($buffer -join ' '); Sentences = $buffer.ToArray() })
            $buffer.Clear()
        }

        $currentLang = $sentenceLang
        [void]$buffer.Add($sentence)
    }

    if ($buffer.Count -gt 0) {
        [void]$segments.Add(@{ Lang = $currentLang; Text = ($buffer -join ' '); Sentences = $buffer.ToArray() })
    }

    return ,$segments
}

function Import-SpeechTerms {
    # Carga config\terms_es.tsv: termino en ingles <TAB> como se debe pronunciar
    # con voz en espanol. Las lineas que empiezan con # son comentarios.
    # Una tercera columna, opcional, es la grafia para la voz propia (Qwen);
    # si falta, las dos voces usan la segunda. Con -Engine 'qwen' se devuelve
    # el diccionario de esa voz.
    param([string]$Path, [string]$Engine = 'piper')

    $map = New-Object System.Collections.Specialized.OrderedDictionary

    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) {
        return $map
    }

    foreach ($line in (Get-Content -LiteralPath $Path -Encoding UTF8)) {
        $trimmed = $line.Trim()
        if ($trimmed -eq '' -or $trimmed.StartsWith('#')) { continue }

        $parts = $trimmed -split "`t+", 3
        if ($parts.Count -lt 2) { continue }

        $term = $parts[0].Trim()
        $spoken = $parts[1].Trim()
        if ($Engine -eq 'qwen' -and $parts.Count -ge 3 -and $parts[2].Trim() -ne '') { $spoken = $parts[2].Trim() }
        if ($term -eq '' -or $spoken -eq '') { continue }

        # Los terminos mas largos se aplican primero para que "pull request"
        # gane sobre "pull". Por eso se ordena al final de la carga.
        $map[$term] = $spoken
    }

    $ordered = New-Object System.Collections.Specialized.OrderedDictionary
    foreach ($key in ($map.Keys | Sort-Object -Property Length -Descending)) {
        $ordered[$key] = $map[$key]
    }

    return $ordered
}

function Import-AllSpeechTerms {
    # El diccionario de fabrica y el del usuario (runtime\terminos_usuario.tsv,
    # que sobrevive a las actualizaciones). Si un termino esta en los dos, manda
    # el del usuario.
    param([string]$BasePath, [string]$UserPath, [string]$Engine = 'piper')

    $base = Import-SpeechTerms -Path $BasePath -Engine $Engine
    $user = Import-SpeechTerms -Path $UserPath -Engine $Engine

    $merged = @{}
    foreach ($k in $base.Keys) { $merged[$k.ToLowerInvariant()] = @{ Key = $k; Value = $base[$k] } }
    foreach ($k in $user.Keys) { $merged[$k.ToLowerInvariant()] = @{ Key = $k; Value = $user[$k] } }

    $ordered = New-Object System.Collections.Specialized.OrderedDictionary
    # psbase: un termino llamado "values" o "keys" taparia la propiedad del hashtable.
    foreach ($entry in ($merged.psbase.Values | Sort-Object { $_.Key.Length } -Descending)) {
        $ordered[$entry.Key] = $entry.Value
    }
    return $ordered
}

function Set-UserSpeechTerm {
    # Agrega o reemplaza un termino en el archivo del usuario. SpokenQwen es la
    # grafia para la voz propia; vacia, las dos voces usan Spoken. Devuelve
    # falso si el termino o su pronunciacion no sirven.
    param([string]$Path, [string]$Term, [string]$Spoken, [string]$SpokenQwen = '')

    $Term = $Term.Trim()
    $Spoken = $Spoken.Trim()
    $SpokenQwen = $SpokenQwen.Trim()
    if ($Term -eq '' -or $Spoken -eq '') { return $false }
    foreach ($t in $Term, $Spoken, $SpokenQwen) {
        if ($t -match "[\t\r\n]") { return $false }
    }

    $lines = New-Object System.Collections.Generic.List[string]
    if (Test-Path -LiteralPath $Path) {
        foreach ($line in (Get-Content -LiteralPath $Path -Encoding UTF8)) {
            $first = ($line -split "`t", 2)[0].Trim()
            if ($first -ieq $Term) { continue }
            $lines.Add($line)
        }
    }

    $new = $Term + "`t" + $Spoken
    if ($SpokenQwen -ne '') { $new += "`t" + $SpokenQwen }
    $lines.Add($new)

    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    [IO.File]::WriteAllLines($Path, $lines.ToArray(), (New-Object Text.UTF8Encoding($false)))
    return $true
}

function Remove-UserSpeechTerm {
    # Quita un termino del archivo del usuario. Falso si no estaba.
    param([string]$Path, [string]$Term)

    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    $Term = $Term.Trim()
    $kept = New-Object System.Collections.Generic.List[string]
    $found = $false
    foreach ($line in (Get-Content -LiteralPath $Path -Encoding UTF8)) {
        if ((($line -split "`t", 2)[0].Trim()) -ieq $Term) { $found = $true; continue }
        $kept.Add($line)
    }
    if ($found) { [IO.File]::WriteAllLines($Path, $kept.ToArray(), (New-Object Text.UTF8Encoding($false))) }
    return $found
}

function Find-SpeechTerm {
    # Como se dice hoy un termino (con el diccionario ya cargado). $null si no
    # esta.
    param([string]$Term, [string]$Lang = 'es')

    $state = $script:RA_TermState[$Lang]
    $key = $Term.Trim().ToLowerInvariant()
    if ($null -eq $state -or $key -eq '' -or -not $state.Lookup.ContainsKey($key)) { return $null }
    $piper = $state.Lookup[$key]
    $qwen = $state.LookupQwen[$key]
    if ($qwen -eq $piper) { $qwen = '' }
    return @{ Piper = $piper; Qwen = $qwen }
}

function Get-SpeechTermEntries {
    # Todo lo que dice el diccionario de un idioma, de fabrica y del usuario,
    # para listarlo: termino, como se dice con Piper y con la voz propia, y de
    # donde viene ('fabrica', 'mio' o 'fabrica+mio' si el usuario cambio uno de
    # fabrica). Ordenado por termino.
    param([string]$BasePath, [string]$UserPath)

    $base = Import-SpeechTerms -Path $BasePath
    $baseQ = Import-SpeechTerms -Path $BasePath -Engine 'qwen'
    $user = Import-SpeechTerms -Path $UserPath
    $userQ = Import-SpeechTerms -Path $UserPath -Engine 'qwen'

    $rows = @{}
    foreach ($k in $base.Keys) {
        $rows[$k.ToLowerInvariant()] = @{ Term = $k; Piper = $base[$k]; Qwen = $baseQ[$k]; Origin = 'fabrica' }
    }
    foreach ($k in $user.Keys) {
        $id = $k.ToLowerInvariant()
        $origin = $(if ($rows.ContainsKey($id)) { 'fabrica+mio' } else { 'mio' })
        $rows[$id] = @{ Term = $k; Piper = $user[$k]; Qwen = $userQ[$k]; Origin = $origin }
    }

    $list = New-Object System.Collections.Generic.List[object]
    foreach ($id in ([string[]]@($rows.psbase.Keys) | Sort-Object)) {
        $r = $rows[$id]
        if ($r.Qwen -eq $r.Piper) { $r.Qwen = '' }
        $list.Add([pscustomobject]$r)
    }
    return $list.ToArray()
}

function Set-SpeechTerms {
    # Se compila una sola expresion regular con todos los terminos en vez de
    # aplicar una sustitucion por termino. Ademas de ser mucho mas rapido,
    # evita que el resultado de una sustitucion vuelva a coincidir con otra
    # regla y se deforme dos veces.
    param($Terms, $QwenTerms = $null, [string]$Lang = 'es')

    $state = @{ Map = $Terms; Lookup = @{}; LookupQwen = @{}; Regex = $null }
    $script:RA_TermState[$Lang] = $state

    if ($null -eq $Terms -or $Terms.Count -eq 0) { return }

    $alternatives = New-Object System.Collections.Generic.List[string]

    foreach ($term in $Terms.Keys) {
        $state.Lookup[$term.ToLowerInvariant()] = $Terms[$term]
        if ($null -ne $QwenTerms -and $QwenTerms.Contains($term)) {
            $state.LookupQwen[$term.ToLowerInvariant()] = $QwenTerms[$term]
        } else {
            $state.LookupQwen[$term.ToLowerInvariant()] = $Terms[$term]
        }
        [void]$alternatives.Add([regex]::Escape($term))
    }

    # Las claves llegan ordenadas de mas larga a mas corta, y la alternancia de
    # .NET elige la primera que coincide: por eso "pull request" gana a "pull".
    $pattern = '(?<![\p{L}\p{N}])(?:' + ($alternatives -join '|') + ')(?![\p{L}\p{N}])'

    $state.Regex = New-Object regex(
        $pattern,
        ([Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [Text.RegularExpressions.RegexOptions]::Compiled))
}

function Get-SpeechTermsPaths {
    # El diccionario de pronunciacion de un idioma: el de fabrica
    # (config\terms_<codigo>.tsv) y el del usuario
    # (runtime\terminos_usuario_<codigo>.tsv). Para es y en, las rutas de
    # siempre (TermsFile, TermsFileEn...). @{ Base; User }, vacias si Paths
    # no dice donde.
    param([hashtable]$Paths, [string]$Lang)

    $lang = ([string]$Lang).ToLowerInvariant()
    if ($lang -eq 'es') { return @{ Base = [string]$Paths.TermsFile; User = [string]$Paths.UserTermsFileEs } }
    if ($lang -eq 'en') { return @{ Base = [string]$Paths.TermsFileEn; User = [string]$Paths.UserTermsFileEn } }
    $r = @{ Base = ''; User = '' }
    if ($lang -cmatch '^[a-z]{2}$') {
        if ($Paths.ConfigDir) { $r.Base = Join-Path $Paths.ConfigDir "terms_$lang.tsv" }
        if ($Paths.RuntimeDir) { $r.User = Join-Path $Paths.RuntimeDir "terminos_usuario_$lang.tsv" }
    }
    return $r
}

function Initialize-SpeechTerms {
    # Carga el diccionario de cada idioma (por defecto, espanol e ingles), con
    # el de fabrica y el del usuario, y para Piper y para la voz propia. Un
    # idioma sin terms_<codigo>.tsv queda sin diccionario: se lee igual.
    param([hashtable]$Paths, [string[]]$Languages = @('es', 'en'))

    foreach ($lang in $Languages) {
        $r = Get-SpeechTermsPaths -Paths $Paths -Lang $lang
        Set-SpeechTerms (Import-AllSpeechTerms -BasePath $r.Base -UserPath $r.User) `
            (Import-AllSpeechTerms -BasePath $r.Base -UserPath $r.User -Engine 'qwen') -Lang ([string]$lang).ToLowerInvariant()
    }
}

function Get-SpeechTerms {
    param([string]$Lang = 'es')

    $state = $script:RA_TermState[$Lang]
    if ($null -eq $state) { return $null }
    return $state.Map
}

function Expand-EnglishTerms {
    # Reescribe terminos con la grafia que la voz dice bien. En espanol resuelve
    # el caso real de trabajo: una frase con palabras sueltas en ingles, donde
    # cambiar de voz sonaria peor que ajustar la grafia. En ingles sirve para
    # siglas y nombres que la voz inglesa lee mal.
    param([string]$Text, [string]$Engine = 'piper', [string]$Lang = 'es')

    $state = $script:RA_TermState[$Lang]
    if ($null -eq $state -or $null -eq $state.Regex) { return $Text }

    $lookup = $state.Lookup
    if ($Engine -eq 'qwen') { $lookup = $state.LookupQwen }

    $evaluator = [Text.RegularExpressions.MatchEvaluator] {
        param($match)

        $key = $match.Value.ToLowerInvariant()
        if ($lookup.ContainsKey($key)) { return $lookup[$key] }
        return $match.Value
    }

    return $state.Regex.Replace($Text, $evaluator)
}

function Expand-Units {
    # Unidades abreviadas que la voz leeria letra por letra. "45 s" en espanol
    # sonaba "cuarenta y cinco ese", y "MB" como "eme be" en los dos idiomas.
    # Las de tiempo solo cuentan pegadas a un numero: una "s" o una "h" sueltas
    # pueden ser cualquier cosa. Las de tamano siempre, porque "MB" o "GB" no
    # significan otra cosa. Con 1 va en singular.
    #
    # Las unidades y sus palabras son las del idioma (Unidades en su .json,
    # Get-SpeechWords): en espanol tambien las de tiempo; en ingles, solo las
    # de tamano, como en la 1.5.
    param([string]$Text, [string]$Lang)

    $palabras = Get-SpeechWords -Lang $Lang
    $plurales = $script:RA_PluralWordsRegex

    $t = $Text
    # Replace invoca el evaluador antes de pasar a la siguiente unidad.
    # No hace falta copiar el ambito en un modulo por patron y fragmento.
    foreach ($unit in $palabras.Units) {
        $word = $unit.Word
        $wordPlural = $unit.Plural

        # Con numero delante: singular solo si el numero es exactamente 1.
        # Evitar crear un delegado PowerShell para cada patron ausente.
        if ($unit.WithNumber.IsMatch($t)) {
            $t = $unit.WithNumber.Replace($t, [Text.RegularExpressions.MatchEvaluator]{
                param($m)
                $number = $m.Groups[1].Value
                if ($number -eq '1') { return "$number $word" }
                return "$number $wordPlural"
            })
        }

        # Sin numero: en singular ("el MB"), salvo detras de una palabra que
        # pide plural ("los MB", "many GB": PalabrasDePlural de los idiomas
        # activos).
        if (-not $unit.NumberOnly -and $unit.Standalone.IsMatch($t)) {
            $t = $unit.Standalone.Replace($t, [Text.RegularExpressions.MatchEvaluator]{
                param($m)
                $before = $t.Substring(0, $m.Index)
                if ($null -ne $plurales -and $plurales.IsMatch($before)) { return $wordPlural }
                return $word
            })
        }
    }

    return $t
}

function Get-SpokenNumberPatterns {
    # Los patrones de Format-SpokenNumbers, armados una vez. Crear el evaluador
    # de PowerShell cuesta mucho mas que buscar: por eso se pregunta antes con
    # IsMatch, y una frase sin cifras que cambiar no lo paga.
    if ($null -ne $script:RA_SpokenNumbers) { return $script:RA_SpokenNumbers }

    $hueco = '[ \u00A0\u202F]'
    $numero = "(?:[1-9]\d{0,2}(?:${hueco}\d{3})+(?!\d)|\d+(?:[.,:]\d+)*)"
    $medida = '(?:%|[\u20AC\u00A3]|(?:km/h|[kcm]?m|[km]?g|m?l|[kmgt]b|[kmg]?hz|k?wh?|USD|EUR|MXN|' +
        'pesos|euros|d\u00F3lares|dollars|pounds|c\u00E9ntimos|centavos|cents|metros|meters|kil\u00F3metros|kilometers|miles|' +
        'cent\u00EDmetros|centimeters|mil\u00EDmetros|millimeters|kilos|kilogramos|kilograms|gramos|grams|litros|liters|grados|degrees|' +
        'segundos|seconds|minutos|minutes|min|horas|hours|d\u00EDas|days|semanas|weeks|meses|months|a\u00F1os|years|' +
        'personas|people|veces|times|palabras|words|puntos|points|millones|million|mil|thousand)(?![\p{L}\p{N}]))'
    $moneda = '[$\u20AC\u00A3]'
    # Un rango: raya corta entre dos numeros, o guion si el segundo lleva una
    # medida, una moneda o los dos son horas. Si sigue otro guion o un igual, no.
    $rango = "(?<![\p{L}\p{N}_.,:/+\-\u2212\u2010-\u2014$])(?<!\d$hueco)(?<a>${moneda}?${numero}(?:${hueco}?$medida)?)" +
        "(?<g>${hueco}*\u2013${hueco}*|[-\u2010\u2011]|${hueco}+-${hueco}+)(?<b>(?<m>$moneda)?$numero)(?<u>${hueco}?$medida)?" +
        "(?![\p{L}\p{N}_]|[.,:/]\d|${hueco}*[-+=/\u2212\u2010-\u2014]${hueco}*\d|${hueco}*=)"
    $script:RA_SpokenNumbers = @{
        Hueco         = $hueco
        Rango         = New-Object regex($rango, 'IgnoreCase')
        # Millares con espacio delante de una medida.
        Millares      = New-Object regex("(?<![\p{L}\p{N}_.,:/+])(?<!\d$hueco)[1-9]\d{0,2}(?:${hueco}\d{3})+(?=${hueco}?(?:de\s+)?$medida)", 'IgnoreCase')
        MillaresFijos = New-Object regex('(?<![\p{L}\p{N}_.,:/+])(?<!\d[ \u00A0\u202F])[1-9]\d{0,2}(?:[\u00A0\u202F]\d{3})+(?![\p{N}]|[ \u00A0\u202F]\d)')
        Comas         = New-Object regex('(?<![\p{L}\p{N}_.,])\d{1,3}(?:,\d{3}){2,}(?![\p{N}]|,\d)')
        Pesos         = New-Object regex('(?<![\p{L}\p{N}_.,])(?:(?<=\$ ?)[1-9]\d{0,2},\d{3}|[1-9]\d{0,2},\d{3}(?=(?:\.\d{2})?\s?(?:pesos|d\u00F3lares|USD|MXN)(?!\p{L})))(?![\p{N},])', 'IgnoreCase')
        Dolares       = New-Object regex('(?<![\p{L}\p{N}$])\$(\d+(?:,\d{3})*(?:\.\d+)?)(\s+(?:thousand|million|billion|trillion))?(?![\p{L}\p{N}]|[.,]\d)', 'IgnoreCase')
        Medidas       = New-Object regex('(?<=(\d))\s?(km|kg)(?![\p{L}\p{N}/])')
    }
    return $script:RA_SpokenNumbers
}

function Format-SpokenNumbers {
    # Piper y Kokoro leen las cifras con su propio diccionario, que falla en
    # estas formas (medido en espanol y en ingles): "10 000 metros" sale "diez
    # cero cero cero", "5-8 km" pierde la "a", y "1,234,567" en espanol es un
    # decimal. Qwen las resuelve en lib\qwen_bloques.py, salvo el nexo de los
    # rangos con medida o moneda (-SoloNexo): "5 - 8 km" lo decia sin la "a" en
    # espanol y con "minus" en ingles. Solo lo inequivoco: una fecha, un telefono, un marcador con guion o una resta quedan como estan.
    param([string]$Text, [string]$Lang, [switch]$SoloNexo)

    if ($Lang -notin 'es', 'en' -or $Text -notmatch '\d') { return $Text }
    $n = Get-SpokenNumberPatterns
    $hueco = $n.Hueco
    $juntar = { param($v) [regex]::Replace($v, "(?<=\d)${hueco}(?=\d{3})", '') }
    $a, $y = $(if ($Lang -eq 'es') { ' a ', ' y ' } else { ' to ', ' and ' })

    $t = $Text
    if ($n.Rango.IsMatch($t)) { $t = $n.Rango.Replace($t, [Text.RegularExpressions.MatchEvaluator]{
        param($m)
        $horas = $m.Groups['a'].Value -match '^\d{1,2}:\d{2}$' -and $m.Groups['b'].Value -match '^\d{1,2}:\d{2}$'
        if ($m.Groups['g'].Value -notmatch '\u2013' -and -not $m.Groups['u'].Success -and -not $m.Groups['m'].Success -and -not $horas) { return $m.Value }
        # "Entre 5-8" es "entre 5 y 8".
        $union = $(if ($Text.Substring(0, $m.Index) -match '(?i)\b(?:entre|between)\s+$') { $y } else { $a })
        if ($SoloNexo) {
            # Los pares con dos signos ("5%-10%"), los millares con espacio y los importes con
            # centavos los escribe en palabras qwen_bloques.py, ya medido.
            if ($m.Groups['a'].Value -match '%' -or $m.Value -match "\d${hueco}\d{3}|\d[.,]\d{3}[.,]\d") { return $m.Value }
            return $m.Groups['a'].Value + $union + $m.Groups['b'].Value + $m.Groups['u'].Value
        }
        return (& $juntar $m.Groups['a'].Value) + $union + (& $juntar $m.Groups['b'].Value) + $m.Groups['u'].Value
    }) }
    if ($SoloNexo) { return $t }

    # Millares con espacio delante de una medida, o con un espacio que no parte.
    if ($n.Millares.IsMatch($t)) { $t = $n.Millares.Replace($t, [Text.RegularExpressions.MatchEvaluator]{ param($m) & $juntar $m.Value }) }
    if ($n.MillaresFijos.IsMatch($t)) { $t = $n.MillaresFijos.Replace($t, [Text.RegularExpressions.MatchEvaluator]{ param($m) & $juntar $m.Value }) }
    if ($Lang -eq 'es') {
        if ($n.Comas.IsMatch($t)) { $t = $n.Comas.Replace($t, [Text.RegularExpressions.MatchEvaluator]{ param($m) $m.Value.Replace(',', '') }) }
        # "10,000 pesos" (la coma de Mexico) son miles: una moneda no lleva tres
        # decimales. Sin moneda no se sabe, y queda igual.
        if ($n.Pesos.IsMatch($t)) { $t = $n.Pesos.Replace($t, [Text.RegularExpressions.MatchEvaluator]{ param($m) $m.Value.Replace(',', '') }) }
    } else {
        if ($n.Dolares.IsMatch($t)) { $t = $n.Dolares.Replace($t, [Text.RegularExpressions.MatchEvaluator]{
            param($m)
            $m.Groups[1].Value + $m.Groups[2].Value + $(if ($m.Groups[1].Value -eq '1' -and -not $m.Groups[2].Success) { ' dollar' } else { ' dollars' })
        }) }
        # No en el .json: otros idiomas toman de ahi lo que les falta.
        if ($n.Medidas.IsMatch($t)) { $t = $n.Medidas.Replace($t, [Text.RegularExpressions.MatchEvaluator]{
            param($m)
            $uno = $t.Substring(0, $m.Index) -match '(?<![\d.,])1$'
            ' ' + $(if ($m.Groups[2].Value -eq 'km') { 'kilometer' } else { 'kilogram' }) + $(if (-not $uno) { 's' })
        }) }
    }
    return $t
}

function Get-EngineText {
    # El texto que recibe el motor que de verdad lee. El plan se escribe para el
    # motor previsto; si Qwen aun carga o cede la tarjeta, lee Piper, y con las
    # cifras preparadas para Qwen decia "diez cero cero cero metros".
    # Repetirlo sobre un texto ya preparado no lo cambia.
    param([string]$Engine, [string]$Lang, [string]$Text)
    if ($Engine -eq 'qwen') { return $Text }
    return Format-SpokenNumbers -Text $Text -Lang $Lang
}

function Remove-Laughter {
    # Las voces personalizadas dicen mal una risa escrita ("jajaja"), y suena
    # mejor la frase sin ella: el texto que se muestra la conserva. Solo la risa
    # clara: "ja" suelto, el verbo "ha", "Jiji" o "haha.txt" quedan como estan.
    # Una frase que solo es risa devuelve '', y el plan se la salta.
    param([string]$Text, [string]$Lang)

    if ($Lang -notin 'es', 'en', 'fr') { return $Text }
    if ($null -eq $script:RA_Laughter) {
        $junta = 'a?(?:j[a\u00E1]){2,}j?|(?:je){2,}j?|(?:ji){3,}j?|a?(?:ha){2,}h?|(?:he){2,}h?'
        $una = @{
            es = "(?:$junta|ja(?:[ ,-]{1,2}ja)+|je(?:[ ,-]{1,2}je)+)"
            en = "(?:$junta|ha(?:[ ,-]{1,2}ha)+)"
            fr = "(?:$junta)"
        }
        $script:RA_Laughter = @{}
        foreach ($l in $una.Keys) {
            $risa = "(?<![\p{L}\p{N}_@#/\\.-])$($una[$l])(?:[ ,]+$($una[$l]))*(?![\p{L}\p{N}_@/\\-]|\.[\p{L}\p{N}])"
            $script:RA_Laughter[$l] = New-Object regex(
                "\u00A1+$risa[!.\u2026]+|\($risa[!.\u2026]*\)|[`"\u201C\u00AB]$risa[!.\u2026]*[`"\u201D\u00BB]|$risa", 'IgnoreCase')
        }
    }
    $r = $script:RA_Laughter[$Lang]
    if (-not $r.IsMatch($Text)) { return $Text }

    $m = [string][char]1
    $t = $r.Replace($Text, $m)
    # Al empezar una frase se va con su puntuacion, y la siguiente palabra
    # queda como principio.
    $t = [regex]::Replace($t, "(^\s*|[.!?\u2026]\s+|[\u00A1\u00BF]\s*)$m[ ,.;:!\u2026$m]*(\p{L}?)",
        [Text.RegularExpressions.MatchEvaluator]{ param($x) $x.Groups[1].Value + $x.Groups[2].Value.ToUpperInvariant() })
    # En medio o al final no deja comas ni espacios de mas.
    $t = [regex]::Replace($t, "[ ,]*$m[ $m]*(?=[,.;:!?)\u2026]|\s*$)", '')
    $t = [regex]::Replace($t, "(,?) *$m[ $m]*", '$1 ')
    $t = [regex]::Replace($t, '[\u00A1\u00BF]\s*[!?]+', '')
    if ($t -notmatch '[\p{L}\p{N}]') { return '' }
    return $t.Trim()
}

function Normalize-ForSpeech {
    param(
        [string]$Text,
        [string]$Lang,
        [string]$MlMode = 'MachineLearning',
        [switch]$SkipTerms,
        [string]$Engine = 'piper'
    )

    $t = $Text
    if ($Engine -eq 'qwen') { $t = Remove-Laughter -Text $t -Lang $Lang }
    # Lo que se dice en este idioma (las flechas, la barra, ML), de su .json.
    $palabras = Get-SpeechWords -Lang $Lang

    $t = Format-SpokenNumbers -Text $t -Lang $Lang -SoloNexo:($Engine -eq 'qwen')

    $t = $t -replace ([string][char]0x201C), '"'
    $t = $t -replace ([string][char]0x201D), '"'
    $t = $t -replace ([string][char]0x2018), "'"
    $t = $t -replace ([string][char]0x2019), "'"
    $t = $t -replace ([string][char]0x2013), ' - '
    $t = $t -replace ([string][char]0x2014), ' - '
    $t = $t -replace ([string][char]0x2026), '...'

    # Lo propio de cada idioma (Reemplazos en su .json): el signo menos, que las
    # voces en espanol y en frances no dicen ("-4" sonaba "cuatro"), o las
    # abreviaturas francesas de "numero" y "Monsieur".
    foreach ($r in $palabras.Replacements) { $t = [regex]::Replace($t, $r.Pattern, $r.Word) }

    # Lo que la voz leeria como ruido o con rarezas: los trazos de un arbol de
    # carpetas, las comillas de codigo y el enfasis de Markdown. Las barras de
    # una tabla y los tabuladores son separadores de celda: pasan a ser pausas.
    $t = [regex]::Replace($t, '[\u2500-\u257F]+', ' ')
    # Un trozo que termina en raya ("... con raya -") se dice como una coma.
    $t = [regex]::Replace($t, '\s+-\s*$', ',')
    $t = $t.Replace('`', '')
    $t = $t.Replace('**', '').Replace('__', '')
    if (([regex]::Matches($t, '\|')).Count -ge 2 -or $t.Contains("`t")) {
        $t = [regex]::Replace($t, '^\s*\|\s*|\s*\|\s*$', '')
        $t = [regex]::Replace($t, '\s*[\|\t]+\s*', ', ')
    }

    # "ml" suelto es machine learning; tras un numero ("250 ml"), mililitros,
    # y lo dice Expand-Units.
    $siglaMl = '(?<![\p{L}\p{N}])(?!(?<=\d\s*)(?-i:m[lL])(?![\p{L}\p{N}]))ml(?![\p{L}\p{N}])'
    if ($MlMode -eq 'MachineLearning') {
        $t = [regex]::Replace($t, $siglaMl, 'machine learning', 'IgnoreCase')
    } elseif ($MlMode -eq 'Letters') {
        $t = [regex]::Replace($t, $siglaMl, $palabras.MlLetters, 'IgnoreCase')
    }

    $t = Expand-Units -Text $t -Lang $Lang

    if (-not $SkipTerms) {
        $t = Expand-EnglishTerms -Text $t -Engine $Engine -Lang $Lang
    }

    $t = $t.Replace('=>', ' ' + $palabras.Arrows['=>'] + ' ')
    $t = $t.Replace('->', ' ' + $palabras.Arrows['->'] + ' ')
    $t = $t.Replace([string][char]0x2192, ' ' + $palabras.Arrows['->'] + ' ')

    # La flecha que apunta al texto que sigue introduce un comentario
    # ("carpeta  <- nota"): se dice como una pausa. Sin espacio antes de la coma.
    $t = $t.Replace([string][char]0x2190, ', ')
    $t = [regex]::Replace($t, '\s+,', ',')
    $t = [regex]::Replace($t, ',[ \t]{2,}', ', ')

    # Las barras de rutas se leen mejor dichas. Se limita a barras entre letras
    # para no romper fechas ni fracciones numericas.
    $t = [regex]::Replace($t, '(?<=\p{L})/(?=\p{L})', ' ' + $palabras.Slash + ' ')

    return $t
}

function Prepare-TextForPiper {
    # Piper corta por frases. Los encabezados y vinetas sin puntuacion suenan
    # atropellados, asi que se les agrega un punto.
    param([string]$Text, [switch]$Continues)

    $t = $Text -replace "`r`n", "`n"
    $t = $t -replace "`r", "`n"
    $t = $t -replace "[`t ]+", ' '

    $out = New-Object System.Collections.Generic.List[string]

    # Sin limite: con -1, PowerShell 7 cuenta desde la derecha y devuelve el
    # texto entero en una sola parte.
    foreach ($line in ($t -split "`n")) {
        $trimmed = $line.Trim()

        if ($trimmed -eq '') {
            $out.Add('')
            continue
        }

        $trimmed = $trimmed -replace '^\s*[-*]\s+', ''

        if (!$Continues -and ($trimmed.Length -lt 140) -and ($trimmed -notmatch '[\.\!\?\:\;\,]$')) {
            $trimmed = "$trimmed."
        }

        $out.Add($trimmed)
    }

    return ($out -join "`n")
}

function Split-SentencesIntoUnits {
    # Agrupa frases en unidades de lectura: cada unidad es un fragmento de
    # audio y, a la vez, lo que se resalta en el panel de texto. Por eso cada
    # unidad es una sola frase, y el resaltado coincide con lo que se oye.
    #
    # Solo se juntan las frases muy cortas con la siguiente, porque un
    # fragmento de una o dos palabras sonaria entrecortado. Esa misma regla
    # hace que el primer fragmento sea corto y la voz arranque enseguida.
    param(
        [string[]]$Sentences,
        [int]$MinChars = 25
    )

    $units = New-Object System.Collections.Generic.List[string]
    $actual = ''

    foreach ($frase in $Sentences) {
        $t = $frase.Trim()
        if ($t -eq '') { continue }

        if ($actual -eq '') { $actual = $t } else { $actual = "$actual $t" }

        if ($actual.Length -ge $MinChars) {
            [void]$units.Add($actual)
            $actual = ''
        }
    }

    if ($actual -ne '') { [void]$units.Add($actual) }

    return ,$units
}

function Format-DisplayText {
    # Texto tal como se muestra en el panel: el original, sin las
    # transformaciones que solo sirven para la voz.
    param(
        [string]$Text,
        [string]$Kind
    )

    $t = $Text -replace "`t+", '    '

    if ($Kind -eq 'vineta') {
        $t = $t -replace '^\s*[-*>]\s+', ([string][char]0x2022 + '  ')
    }

    return $t
}

function Test-TableRow {
    # Una fila de tabla copiada del portapapeles llega con tabuladores entre
    # columnas, o con barras verticales si viene de Markdown.
    param([string]$Line)

    if ($Line -match "`t") { return $true }
    return (([regex]::Matches($Line, '\|')).Count -ge 2)
}

function Test-TableSeparator {
    # La linea de guiones que separa el encabezado de una tabla no se lee.
    param([string]$Line)

    $l = $Line.Trim()
    if ($l -eq '') { return $false }
    return ($l -match '^[\s\|:+_=-]+$') -and ($l -match '[-=_|]')
}

function Test-ListItem {
    param([string]$Line)
    return ($Line -match '^\s*([-*>]|[0-9]+[\.\)])\s+\S')
}

function Test-TreeLine {
    # Una linea de un arbol de carpetas o de un diagrama: lleva los trazos de
    # dibujo de cuadro (U+2500 a U+257F), como en "|-- src/". Cada linea es una
    # entrada aparte, igual que una fila de tabla.
    param([string]$Line)
    return ($Line -match '[\u2500-\u257F]')
}

function Test-Heading {
    # Un titulo es una linea corta, sin puntuacion final, que abre su propio
    # bloque. Se exige que empiece bloque para no confundir un titulo con la
    # primera linea de un parrafo partido a lo ancho, que tambien termina sin
    # punto pero viene seguida de mas texto de la misma frase.
    param(
        [string]$Line,
        [bool]$AbreBloque
    )

    $l = $Line.Trim()
    if ($l -eq '') { return $false }

    if ($l -match '^#{1,6}\s+\S') { return $true }

    if (-not $AbreBloque) { return $false }
    if ($l.Length -gt 70) { return $false }
    if ($l -match '[\.\!\?,;:]$') { return $false }
    if (Test-ListItem -Line $l) { return $false }
    if (Test-TableRow -Line $l) { return $false }
    if (Test-TreeLine -Line $l) { return $false }

    return $true
}

function Split-IntoBlocks {
    # Parte el texto en bloques segun su estructura visible y le asigna a cada
    # uno la pausa que le corresponde despues.
    #
    # Es lo que hace que un cambio de fila, de parrafo o de titulo se oiga como
    # un cambio. Sin esto todo el texto se leia de corrido, con la misma pausa
    # entre dos frases de un parrafo que entre dos filas de una tabla.
    param(
        [string]$Text,
        [hashtable]$Pauses
    )

    $t = $Text -replace "`r`n", "`n"
    $t = $t -replace "`r", "`n"

    $blocks = New-Object System.Collections.Generic.List[object]
    $parrafo = New-Object System.Collections.Generic.List[string]
    $abreBloque = $true

    foreach ($linea in ($t -split "`n")) {
        $l = $linea.Trim()

        if ($l -eq '') {
            if ($parrafo.Count -gt 0) {
                [void]$blocks.Add(@{ Text = ($parrafo -join ' '); Kind = 'parrafo'; PauseAfter = $Pauses.Paragraph })
                $parrafo.Clear()
            }
            $abreBloque = $true
            continue
        }

        if (Test-TableSeparator -Line $l) { continue }

        $tipo = 'parrafo'
        if (Test-TreeLine -Line $l) {
            $tipo = 'arbol'
        } elseif (Test-Heading -Line $l -AbreBloque $abreBloque) {
            $tipo = 'titulo'
        } elseif (Test-TableRow -Line $l) {
            $tipo = 'fila'
        } elseif (Test-ListItem -Line $l) {
            $tipo = 'vineta'
        }

        if ($tipo -ne 'parrafo') {
            # Los titulos, las filas y las vinetas son bloques de una sola
            # linea: cada uno termina donde termina la linea.
            if ($parrafo.Count -gt 0) {
                [void]$blocks.Add(@{ Text = ($parrafo -join ' '); Kind = 'parrafo'; PauseAfter = $Pauses.Paragraph })
                $parrafo.Clear()
            }

            $pausa = $Pauses.TableRow
            if ($tipo -eq 'titulo') { $pausa = $Pauses.AfterHeading }

            [void]$blocks.Add(@{ Text = $l; Kind = $tipo; PauseAfter = $pausa })
            $abreBloque = $true
            continue
        }

        [void]$parrafo.Add($l)
        $abreBloque = $false
    }

    if ($parrafo.Count -gt 0) {
        [void]$blocks.Add(@{ Text = ($parrafo -join ' '); Kind = 'parrafo'; PauseAfter = $Pauses.Paragraph })
    }

    # Un titulo tambien necesita aire antes, para que no parezca la
    # continuacion de lo anterior.
    for ($i = 1; $i -lt $blocks.Count; $i++) {
        if ($blocks[$i].Kind -eq 'titulo' -and $blocks[$i - 1].PauseAfter -lt $Pauses.BeforeHeading) {
            $blocks[$i - 1].PauseAfter = $Pauses.BeforeHeading
        }
    }

    if ($blocks.Count -gt 0) {
        # Al final del texto no hay nada que separar.
        $blocks[$blocks.Count - 1].PauseAfter = 0.0
    }

    return ,$blocks
}

# --------------------------------------------------------------------------
# Lo que se cuela al copiar de una pagina y no es texto para leer
# --------------------------------------------------------------------------
$script:RA_CssEtiquetas = 'html|body|svg|div|span|p|ul|ol|li|table|thead|tbody|tr|td|th|h[1-6]|text|tspan|rect|circle|ellipse|polygon|path|line|g|img|button|input|label|section|article|header|footer|nav|main|pre|code'

function Test-CssBody {
    # Lo que va entre las llaves de una regla CSS: "propiedad: valor;" o, en
    # @keyframes y @media, otras reglas adentro.
    param([string]$Body)

    $b = $Body
    if ($b.Contains('{')) { $b = $b.Substring($b.LastIndexOf('{') + 1) }
    $b = $b.Trim(' ', "`t", "`r", "`n", '}')
    if ($b -eq '') { return $true }
    $partes = @($b.Split(';') | Where-Object { $_.Trim() -ne '' })
    if ($partes.Count -eq 0) { return $true }
    $buenas = @($partes | Where-Object { $_ -match '^\s*-{0,2}[A-Za-z][\w-]*\s*:\s*\S' }).Count
    return (2 * $buenas -ge $partes.Count)
}

function Get-CssSelectorStart {
    # Donde empieza el selector que termina justo antes de la llave. Before es
    # el texto entre la regla anterior (o el principio) y la llave. -1: eso no
    # es un selector, es prosa.
    param([string]$Before, [bool]$AfterRule)

    $limpio = $Before.TrimEnd()
    if ($limpio -eq '') { return -1 }

    if ($AfterRule -and $limpio.Length -lt 600) {
        $inicio = $limpio.Length - $limpio.TrimStart().Length
        $s = $limpio.Substring($inicio)
        if ($s -match ('^([#.@:*\[]|/\*|(' + $script:RA_CssEtiquetas + ')\b)') -and $s -notmatch '[.!?]\s+\p{Lu}') { return $inicio }
    }

    # Solo la ultima linea: un selector no arrastra los parrafos de arriba.
    $desde = $limpio.LastIndexOf("`n") + 1
    $linea = $limpio.Substring($desde)
    if ($linea.Length -gt 600) { $desde += $linea.Length - 600; $linea = $linea.Substring($linea.Length - 600) }

    $m = [regex]::Match($linea, '(?<!\S)@[a-z-]+[^;{}]*$')
    if ($m.Success) { return $desde + $m.Index }
    $pieza = '(?:[#.:*>+~\[][^\s{}]*|(?:' + $script:RA_CssEtiquetas + ')(?:[.#:\[][^\s{}]*)?,?)'
    $m = [regex]::Match($linea, '(?<!\S)' + $pieza + '(?:\s+' + $pieza + ')*$')
    if ($m.Success) { return $desde + $m.Index }
    # Pegado a la prosa, sin espacio: "... cada tarea.#grafico{".
    $m = [regex]::Match($linea, '[#.][A-Za-z_][\w-]*$')
    if ($m.Success) { return $desde + $m.Index }
    return -1
}

# Nombres que llevan una mayuscula adentro: no son dos etiquetas pegadas.
$script:RA_NombresConMayuscula = 'GitHub|GitLab|ChatGPT|OpenAI|JavaScript|TypeScript|YouTube|PowerShell|PowerPoint|LinkedIn|WhatsApp|DevOps|MLOps|OneDrive|PostgreSQL|MySQL|NoSQL|DeepSeek|LangChain|FastAPI|CosyVoice|NAudio|SoVITS|OpenGL|WebSocket'

function Split-GluedLabels {
    # Las etiquetas de un diagrama llegan pegadas, sin nada entre ellas
    # ("RequisitosPruebas"): se parten donde una mayuscula sigue a una
    # minuscula, un numero o un cierre.
    param([string]$Text)

    # Una marca tambien puede estar pegada a la etiqueta anterior.
    # Los nombres que empiezan en minuscula requieren un limite izquierdo.
    $nombres = '(?:(?<!\p{L})(?:macOS|iOS|iPhone|iPad|eBay)|(?=\p{Lu})(?:' + $script:RA_NombresConMayuscula + '))'
    $marcado = [regex]::Replace($Text, $nombres, { param($m) $m.Value.Substring(0, 1) + [regex]::Replace($m.Value.Substring(1), '(?=\p{Lu})', [string][char]1) })
    # WPFControlador -> WPF / Controlador. No partir APIs o IDs.
    $partes = [regex]::Split($marcado, '(?<=\p{Lu}{2})(?=\p{Lu}\p{Ll}{2})|(?<=[\p{Ll}\d)\]?!%"\u00BB])(?=[\p{Lu}\u00BF\u00A1\u00AB])')
    return ,([string[]]@($partes | ForEach-Object { $_.Replace([string][char]1, '').Trim() } | Where-Object { $_ -ne '' }))
}

function Remove-CopiedCode {
    # Quita el codigo que una pagina mete en lo copiado sin que se vea: los
    # estilos de un diagrama (Mermaid los lleva dentro del dibujo) y los
    # bloques <style>, <script> y <svg>. Detras de los estilos de un diagrama
    # vienen sus etiquetas pegadas unas a otras ("UsuarioRespuesta"): tambien
    # se quitan, hasta el fin de la linea. Con KeepLabels se conservan, cada
    # una en su linea, como una lista.
    param([string]$Text, [bool]$KeepLabels = $false)

    if ([string]::IsNullOrEmpty($Text)) { return '' }
    $t = [regex]::Replace($Text, '(?is)<(style|script|svg)\b[^>]*>.*?</\1\s*>', ' ')
    if (-not $t.Contains('{')) { return $t }

    # Algunas copias Markdown escapan el selector del diagrama.
    $t = [regex]::Replace($t, '\\(?=#chatgpt-mermaid-[\w\\-]+[^{}\r\n]*\{)', '')
    $sale = New-Object Text.StringBuilder
    $llaves = [char[]]@('{', '}')
    $pos = 0          # hasta donde esta ya copiado o quitado
    $busca = 0        # desde donde se busca la siguiente llave
    $trasRegla = $false
    $esDibujo = $false

    while ($busca -lt $t.Length) {
        $abre = $t.IndexOf('{', $busca)
        if ($abre -lt 0) { break }

        $fondo = 1
        $i = $abre + 1
        while ($fondo -gt 0) {
            $i = $t.IndexOfAny($llaves, $i)
            if ($i -lt 0) { break }
            if ($t[$i] -eq '{') { $fondo++ } else { $fondo-- }
            $i++
        }
        if ($i -lt 0) {
            # Sin cerrar: lo copiado se corto a la mitad de una regla.
            $i = $t.IndexOf("`n", $abre)
            if ($i -lt 0) { $i = $t.Length }
        }

        $antes = $t.Substring($pos, $abre - $pos)
        $inicio = Get-CssSelectorStart -Before $antes -AfterRule $trasRegla
        if ($inicio -lt 0 -or -not (Test-CssBody -Body $t.Substring($abre + 1, $i - $abre - 1))) {
            $busca = $abre + 1
            continue
        }

        if ($inicio -gt 0) { [void]$sale.Append($t, $pos, $inicio) }
        if (-not $trasRegla) { [void]$sale.Append(' ') }
        if ($t.Substring($pos + $inicio, $i - $pos - $inicio) -match 'mermaid|svg|\.node\b|\.edge|stroke') { $esDibujo = $true }
        $pos = $i
        $busca = $i
        $trasRegla = $true
    }

    if ($trasRegla -and $esDibujo -and $pos -lt $t.Length -and -not [char]::IsWhiteSpace($t[$pos])) {
        $fin = $t.IndexOf("`n", $pos)
        if ($fin -lt 0) { $fin = $t.Length }
        $etiquetas = $t.Substring($pos, $fin - $pos)
        $sueltas = Split-GluedLabels -Text $etiquetas
        # Dos pegadas pueden ser una errata en un parrafo; tres o mas, no.
        if ($sueltas.Count -ge 3 -or ($sueltas.Count -eq 2 -and $etiquetas -notmatch '[.!?](\s|$)')) {
            $pos = $fin
            if ($KeepLabels) { [void]$sale.Append("`n`n" + (@($sueltas | ForEach-Object { '- ' + $_ }) -join "`n") + "`n") }
        }
    }
    if ($pos -lt $t.Length) { [void]$sale.Append($t, $pos, $t.Length - $pos) }
    return $sale.ToString()
}

function Get-TableCells {
    # En cuantas celdas se parte una linea y con que: tabuladores o barras
    # ('marca'), o tres espacios o mas ('espacios'), que es como queda una
    # tabla copiada del panel de Yomika-Voice.
    param([string]$Line)

    $l = $Line.Trim()
    # La vineta o el numero de una lista de Word va seguido de un tabulador.
    $l = [regex]::Replace($l, '^([^\p{L}\p{N}\s|]|o|\(?[\p{L}\p{N}]{1,3}[.)])\t+', '')
    $tipo = 'marca'
    if ($l.Contains("`t")) { $c = [regex]::Split($l, '\t+') }
    elseif (([regex]::Matches($l, '\|')).Count -ge 2) { $c = $l.Trim('|').Split('|') }
    else { $c = [regex]::Split($l, ' {3,}'); $tipo = 'espacios' }
    $celdas = [string[]]@($c | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
    return @{ Count = $celdas.Count; Kind = $tipo; Cells = $celdas }
}

function Remove-TablesAndDiagrams {
    # Quita las tablas (dos filas seguidas o mas), los arboles y cuadros
    # dibujados con trazos y los diagramas escritos en Mermaid. Una sola linea
    # con un tabulador no es una tabla. Con Keep no quita nada: solo cambia por
    # tabuladores los espacios de una tabla separada con ellos, para que se lea
    # fila por fila y no de corrido.
    param([string]$Text, [switch]$Keep)

    $lineas = ($Text -replace "`r`n", "`n" -replace "`r", "`n") -split "`n"
    $queda = New-Object System.Collections.Generic.List[string]
    $i = 0
    while ($i -lt $lineas.Count) {
        $l = $lineas[$i]

        if (-not $Keep -and $l -cmatch '^\s*((graph|flowchart)\s+(TB|TD|BT|RL|LR)\b|(sequenceDiagram|classDiagram|stateDiagram|erDiagram|gantt|mindmap)\S*\s*$)') {
            while ($i -lt $lineas.Count -and $lineas[$i].Trim() -ne '') { $i++ }
            continue
        }

        $j = $i
        $primero = $null
        $iguales = 0
        while ($j -lt $lineas.Count -and $lineas[$j].Trim() -ne '') {
            $k = $j
            if (-not (Test-TreeLine -Line $lineas[$j])) {
                if (-not (Test-TableSeparator -Line $lineas[$j])) {
                    $c = Get-TableCells -Line $lineas[$j]
                    if ($c.Count -ge 2 -and ($null -eq $primero -or $c.Kind -eq $primero.Kind)) {
                        if ($null -eq $primero) { $primero = $c }
                        if ($c.Count -eq $primero.Count) { $iguales++ }
                    } else { $k = -1 }
                } elseif ($null -eq $primero) { $k = -1 }
            }
            if ($k -lt 0) { break }
            $j++
        }

        $filas = $j - $i
        $esTabla = $filas -ge 2
        # Con solo espacios, las columnas tienen que cuadrar: un texto
        # justificado tambien puede llevar huecos.
        if ($esTabla -and $null -ne $primero -and $primero.Kind -eq 'espacios' -and 3 * $iguales -lt 2 * $filas) { $esTabla = $false }
        if ($esTabla -and $Keep) {
            for (; $i -lt $j; $i++) {
                if ($null -ne $primero -and $primero.Kind -eq 'espacios') { $queda.Add(((Get-TableCells -Line $lineas[$i]).Cells -join "`t")) } else { $queda.Add($lineas[$i]) }
            }
        } elseif ($esTabla) {
            # Donde estaba la tabla queda un corte de parrafo.
            $queda.Add('')
            $i = $j
        } else {
            $queda.Add($l)
            $i++
        }
    }
    return ($queda -join "`n")
}

function Select-ReadableText {
    # Lo que se lee de lo seleccionado: sin el codigo que se cuela al copiar y,
    # salvo que se pida (ajuste ReadTables), sin tablas ni diagramas. Si sin
    # ellos no queda casi nada, es que se selecciono la tabla: se lee. Nunca
    # devuelve vacio si habia algo.
    param(
        [string]$Text,
        [bool]$ReadTables = $false
    )

    if (-not $ReadTables) {
        $sin = Remove-TablesAndDiagrams -Text (Remove-CopiedCode -Text $Text)
        if ([regex]::Matches($sin, '\p{L}+').Count -ge 8) { return $sin }
    }
    $todo = Remove-CopiedCode -Text $Text -KeepLabels $true
    if (-not ($todo -match '[\p{L}\p{N}]')) { return $Text }
    return (Remove-TablesAndDiagrams -Text $todo -Keep)
}

function Get-DefaultPauses {
    return @{
        Paragraph     = 0.35
        BeforeHeading = 0.55
        AfterHeading  = 0.30
        TableRow      = 0.18
    }
}

function Get-ChunkLimit {
    # Caracteres maximos del fragmento numero $Index de una lectura: corto el
    # primero, para que la voz empiece enseguida; intermedio el segundo, y
    # despues el maximo. Un fragmento largo retrasa a los que vienen detras
    # (la voz propia genera por grupos y cada grupo tarda lo que su frase mas
    # larga), y el primero es el que se espera con la ventana ya a la vista.
    param([int]$Index, [int]$First = 70, [int]$Max = 180)

    if ($Max -le 0) { return [int]::MaxValue }
    if ($First -le 0 -or $First -ge $Max) { return $Max }
    if ($Index -le 0) { return $First }
    if ($Index -eq 1) { return [Math]::Min($Max, [int]($First * 1.5)) }
    return $Max
}

function Split-LongText {
    # Parte un texto largo en trozos que no pasen de los limites dados (el
    # primer trozo usa el primer limite, el segundo el segundo, y asi hasta el
    # ultimo, que sirve para todos los que quedan). Corta donde una persona
    # haria una pausa: antes en ; o :, despues en una coma o una raya y, si
    # no hay ninguna a una distancia razonable, en un espacio. El signo queda
    # con el trozo de la izquierda. Un signo entre dos cifras es parte del
    # numero y no se corta ahi (3:30, 1:2, 2,5, 1990-2000): partir "3:30" deja
    # "3:" con tono de final en un trozo y "30" en el siguiente.
    param([string]$Text, [int[]]$Limits = @(180))

    $out = New-Object System.Collections.Generic.List[string]
    $rest = $Text.Trim()
    $n = 0

    while ($true) {
        $max = $Limits[[Math]::Min($n, $Limits.Count - 1)]
        if ($max -lt 20) { $max = 20 }
        if ($rest.Length -le $max) { break }

        $minimo = [int][Math]::Floor($max * 0.4)
        # Antes de forzar un corte por espacio, admitir una pausa algo
        # anterior. Mantener la prioridad del intervalo normal.
        $desde = $minimo
        if ($rest.Length -gt [int]($max * 1.5)) {
            $desde = [Math]::Min($minimo, [Math]::Max(19, [int]($max * 0.3)))
        }
        $fuerte = -1
        $coma = -1
        $espacio = -1

        for ($i = $max - 1; $i -ge $desde; $i--) {
            if ($i -lt $minimo -and $coma -ge 0) { break }
            $c = $rest[$i]
            $entreCifras = ($i + 1 -lt $rest.Length) -and [char]::IsDigit($rest[$i - 1]) -and [char]::IsDigit($rest[$i + 1])
            if ($c -eq ';' -or $c -eq ':') {
                if (-not $entreCifras) {
                    $fuerte = $i
                    break
                }
            } elseif ($c -eq ',') {
                if ((-not $entreCifras) -and $coma -lt 0) { $coma = $i }
            } elseif ($c -eq [char]0x2014 -or $c -eq [char]0x2013) {
                if ((-not $entreCifras) -and $coma -lt 0) { $coma = $i }
            } elseif ($c -eq ' ' -and $i -ge $minimo) {
                if ($espacio -lt 0) { $espacio = $i }
            }
        }

        # Sin ninguna pausa natural a la vista, partir en un espacio solo vale
        # la pena si la frase es de verdad larga: cortar una de 90 caracteres
        # por un tope de 70 deja "...para" colgando.
        if ($fuerte -lt 0 -and $coma -lt 0 -and $rest.Length -le [int]($max * 1.5)) { break }

        if ($fuerte -ge 0) {
            $pieza = $rest.Substring(0, $fuerte + 1)
            $rest = $rest.Substring($fuerte + 1)
        } elseif ($coma -ge 0) {
            $pieza = $rest.Substring(0, $coma + 1)
            $rest = $rest.Substring($coma + 1)
        } elseif ($espacio -ge 0) {
            # Evitar dejar un enlace al final de una pieza forzada.
            # Retroceso acotado, sin analizar todo el documento.
            $cola = $rest.Substring($minimo, $espacio - $minimo)
            if ($cola -match ' (?:para que|a pesar de|que|para|de|sin|con|el|la|los|las|un|una|y|o|no|the|to|of|and)$') {
                $espacio -= $Matches[0].Length
            }
            # Conservar importes, rangos y operaciones en la misma llamada
            # al normalizador. Examinar solo el entorno del corte candidato.
            $base = [Math]::Max(0, $espacio - 96)
            $zona = $rest.Substring($base, [Math]::Min($rest.Length - $base, $espacio - $base + 96))
            if ($zona -match '\d') {
                $cantidad = '(?:[$\u20ac\u00a3]\s*)?\d+(?:[.,:/]\d+|[ \u00a0\u202f]\d{3}\b)*(?:\s*%)?'
                $escala = '(?:\s+(?:mil|millones|mill\u00f3n|million|thousand|billion)(?:\s+de)?\b)?'
                $unidad = '(?:\s*(?:km/h|[kmc]?m|k?g|mg|ml|l|ms|s|min|h|[kmgt]?b(?:/s)?|[kmg]?hz|[kmg]?wh|USD|EUR|MXN|pesos?|euros?|dollars?|d\u00f3lar(?:es)?|meters?|metros?|kilogramos?|kilograms?|horas?|hours?|\u00b0[CF])\b)?'
                $fecha = '(?:\s+de\s+\p{L}{3,10}\s+de\s+\d{4}\b)?'
                $valor = $cantidad + $escala + $unidad + $fecha
                $expr = $valor + '(?:\s*[-+=x/\u00d7\u00f7\u2212\u2013\u2014]\s*' + $valor + '){0,6}'
                foreach ($span in [regex]::Matches($zona,$expr,'IgnoreCase',[timespan]::FromMilliseconds(100))) {
                    $left = $base + $span.Index
                    $right = $left + $span.Length
                    if ($left -ge $espacio) { break }
                    if ($right -le $espacio) { continue }
                    if ($left -gt $minimo -and $rest[$left-1] -eq ' ') {
                        $espacio = $left - 1
                    } elseif ($right -lt $rest.Length -and $rest[$right] -eq ' ' -and $right -le $max + 48) {
                        $espacio = $right
                    }
                    break
                }
            }
            $pieza = $rest.Substring(0, $espacio)
            $rest = $rest.Substring($espacio + 1)
        } else {
            $pieza = $rest.Substring(0, $max)
            $rest = $rest.Substring($max)
        }

        $pieza = $pieza.Trim()
        if ($pieza -ne '') { [void]$out.Add($pieza); $n++ }
        $rest = $rest.Trim()
    }

    if ($rest -ne '') { [void]$out.Add($rest) }
    return $out.ToArray()
}

function New-SpeechPlan {
    # Empieza el plan de lectura de un texto: decide el idioma del documento y
    # lo parte en bloques, que es lo unico que necesita el texto entero. Los
    # fragmentos los va sacando Step-SpeechPlan, en orden, a Chunks. Cada uno
    # lleva su idioma, el texto para la voz, el original para mostrar, el
    # bloque al que pertenece y la pausa que lo sigue.
    #
    # Las frases se separan sobre el texto original y cada una se transforma
    # para la voz por separado. Hacerlo al reves, transformar y despues
    # partir, podia desalinear lo que se muestra de lo que se oye cuando una
    # sustitucion quitaba o agregaba un punto.
    param(
        [string]$Text,
        [string]$Requested = 'Auto',
        [string]$MlMode = 'MachineLearning',
        [int]$MinChunkChars = 25,
        [string]$Fallback = 'es',
        [hashtable]$Pauses = $null,
        [int]$FirstChunkChars = 70,
        [int]$MaxChunkChars = 180,
        [string]$Engine = 'piper',
        [string]$EngineEn = '',
        # El motor de cada idioma (@{ es = 'qwen'; en = 'piper'; fr = 'piper' }).
        # Sin el, Engine es el del espanol y EngineEn el del ingles; los demas
        # idiomas van con Piper: la voz propia solo existe en es y en.
        [hashtable]$Engines = $null
    )

    if ($EngineEn -eq '') { $EngineEn = $Engine }
    if ($null -eq $Pauses) { $Pauses = Get-DefaultPauses }

    $docLang = Get-DocumentLanguage -Text $Text -Requested $Requested -Fallback $Fallback
    $blocks = Split-IntoBlocks -Text $Text -Pauses $Pauses
    $chars = 0
    foreach ($b in $blocks) { $chars += $b.Text.Length }

    return @{
        DocumentLang = $docLang
        Chunks       = New-Object System.Collections.Generic.List[object]
        Done         = $false
        # Caracteres del texto y cuantos ya pasaron, para estimar lo que falta.
        Chars        = $chars
        CharsDone    = 0
        Options      = @{ Requested = $Requested; MlMode = $MlMode; MinChunkChars = $MinChunkChars
                          First = $FirstChunkChars; Max = $MaxChunkChars; Engine = $Engine; EngineEn = $EngineEn; Engines = $Engines }
        # Por donde va: el bloque, las frases que le quedan y el ultimo
        # fragmento hecho, que espera a saber si cierra el bloque (la pausa
        # va en el ultimo).
        Blocks       = $blocks
        Block        = 0
        Units        = $null
        Held         = $null
        # Reutilizar solo resultados inmutables de esta lectura. El motor, el
        # idioma y las mayusculas importan. El corte y la pausa se deciden despues.
        Pieces       = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
        Languages    = [Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    }
}

function Get-BlockUnits {
    # Las frases de un bloque, en orden, cada una con su idioma: @{ Lang; Text }.
    param([hashtable]$Plan, $Block)

    $texto = $Block.Text
    if ($Block.Kind -eq 'titulo') { $texto = $texto -replace '^#{1,6}\s+', '' }

    $segments = $null
    if (!$Plan.Languages.TryGetValue($texto, [ref]$segments)) {
        $segments = Split-IntoLanguageSegments -Text $texto -DocumentLang $Plan.DocumentLang -Requested $Plan.Options.Requested
        if ($Plan.Languages.Count -lt 128 -and $texto.Length -le 1024) { $Plan.Languages[$texto] = $segments }
    }

    $unidades = New-Object System.Collections.Generic.Queue[object]
    foreach ($segment in $segments) {
        $frases = @($segment.Sentences)
        if ($frases.Count -eq 0) { $frases = @($segment.Text) }
        foreach ($u in (Split-SentencesIntoUnits -Sentences $frases -MinChars $Plan.Options.MinChunkChars)) {
            $unidades.Enqueue(@{ Lang = $segment.Lang; Text = $u })
        }
    }
    return ,$unidades
}

function Add-UnitChunks {
    # Los fragmentos de una frase. Una mas larga que el tope del lugar que le
    # toca se parte donde se haria una pausa; cada trozo es un fragmento
    # aparte, con su texto para la voz y el original para mostrar.
    param([hashtable]$Plan, $Block, $Unit)

    $o = $Plan.Options
    $siguiente = $Plan.Chunks.Count + [int]($null -ne $Plan.Held)
    $limites = @(
        (Get-ChunkLimit -Index $siguiente -First $o.First -Max $o.Max)
        (Get-ChunkLimit -Index ($siguiente + 1) -First $o.First -Max $o.Max)
        (Get-ChunkLimit -Index ($siguiente + 2) -First $o.First -Max $o.Max)
    )
    $motor = 'piper'
    if ($null -ne $o.Engines -and $o.Engines.ContainsKey([string]$Unit.Lang)) { $motor = [string]$o.Engines[[string]$Unit.Lang] }
    elseif ($Unit.Lang -eq 'en') { $motor = $o.EngineEn }
    elseif ($Unit.Lang -eq 'es') { $motor = $o.Engine }

    $piezas = @(Split-LongText -Text $Unit.Text -Limits $limites)
    for ($p = 0; $p -lt $piezas.Count; $p++) {
        $pieza = $piezas[$p]
        $key = $motor + '|' + $Unit.Lang + '|' + $pieza
        $normalized = $null
        if (!$Plan.Pieces.TryGetValue($key, [ref]$normalized)) {
            $normalized = Normalize-ForSpeech -Text $pieza -Lang $Unit.Lang -MlMode $o.MlMode -Engine $motor
            if ($Plan.Pieces.Count -lt 256 -and $pieza.Length -le 512) { $Plan.Pieces[$key] = $normalized }
        }
        # Un limite tecnico no termina la oracion, incluso si
        # el motor envia cada pieza en un bloque distinto.
        $continua = $p -lt ($piezas.Count - 1)
        $prepared = (Prepare-TextForPiper -Text $normalized -Continues:$continua).Trim()
        if ($prepared -eq '') { continue }

        if ($null -ne $Plan.Held) { $Plan.Chunks.Add($Plan.Held) }
        $Plan.Held = @{
            Lang       = $Unit.Lang
            Text       = $prepared
            Display    = (Format-DisplayText -Text $pieza -Kind $Block.Kind)
            Block      = $Plan.Block
            Kind       = $Block.Kind
            PauseAfter = 0.0
        }
    }
}

function Step-SpeechPlan {
    # Sigue el plan frase a frase hasta tener $MinChunks fragmentos y haber
    # gastado $Milliseconds, o hasta el final. Da igual en cuantos pasos se
    # haga: los fragmentos son los mismos y no cambian despues de salir.
    param([hashtable]$Plan, [int]$MinChunks = 0, [int]$Milliseconds = 0, [switch]$ToEnd)

    $reloj = [Diagnostics.Stopwatch]::StartNew()
    while (-not $Plan.Done) {
        if ($Plan.Block -ge $Plan.Blocks.Count) {
            $Plan.Done = $true
            $Plan.CharsDone = $Plan.Chars
            return
        }
        $block = $Plan.Blocks[$Plan.Block]
        if ($null -eq $Plan.Units) { $Plan.Units = Get-BlockUnits -Plan $Plan -Block $block }
        if ($Plan.Units.Count -gt 0) {
            $unidad = $Plan.Units.Dequeue()
            Add-UnitChunks -Plan $Plan -Block $block -Unit $unidad
            $Plan.CharsDone = [Math]::Min($Plan.Chars, $Plan.CharsDone + $unidad.Text.Length)
        }
        if ($Plan.Units.Count -eq 0) {
            if ($null -ne $Plan.Held) {
                # La pausa va despues del ultimo fragmento del bloque.
                $Plan.Held.PauseAfter = [double]$block.PauseAfter
                $Plan.Chunks.Add($Plan.Held)
                $Plan.Held = $null
            }
            $Plan.Units = $null
            $Plan.Block++
        }
        if (-not $ToEnd -and $Plan.Block -lt $Plan.Blocks.Count -and
            $Plan.Chunks.Count -ge $MinChunks -and $reloj.ElapsedMilliseconds -ge $Milliseconds) { return }
    }
}

function Build-SpeechPlan {
    # El plan entero de una vez: texto crudo -> lista de fragmentos listos para
    # sintetizar. Los parametros son los de New-SpeechPlan.
    param(
        [string]$Text,
        [string]$Requested = 'Auto',
        [string]$MlMode = 'MachineLearning',
        [int]$MinChunkChars = 25,
        [string]$Fallback = 'es',
        [hashtable]$Pauses = $null,
        [int]$FirstChunkChars = 70,
        [int]$MaxChunkChars = 180,
        [string]$Engine = 'piper',
        [string]$EngineEn = '',
        [hashtable]$Engines = $null
    )

    $plan = New-SpeechPlan @PSBoundParameters
    Step-SpeechPlan -Plan $plan -ToEnd
    return @{ DocumentLang = $plan.DocumentLang; Chunks = $plan.Chunks }
}
