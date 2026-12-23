#
# ReadAloud.Dictionary.ps1
# El diccionario del panel (ADR 0017), sin conexion y sin procesos:
#  - WordNet en formato WNDB (Open English WordNet): definiciones, ejemplos y
#    formas irregulares, buscando por biseccion directamente en el disco.
#  - Diccionarios bilingues en StarDict (WikDict): cada sentido con su glosa
#    y sus traducciones, con el .idx en memoria.
#  - La traduccion de una palabra "en esta frase": la del diccionario que
#    aparece en la frase traducida.
#  - El indice inverso (las traducciones de en-es apuntan a su palabra
#    inglesa) y el archivo CSV para Anki.
#
# Nada aqui dice "ingles" o "espanol": todo va por codigo de idioma (ISO
# 639-1) y por par ('en-es'). Solo las reglas de morphy de WordNet y las
# contracciones son del ingles, y solo se usan con 'en'.
#
# Solo ASCII: el archivo se carga tambien desde Windows PowerShell 5.1.

$script:RA_DictUtf8 = New-Object Text.UTF8Encoding($false)

# --------------------------------------------------------------------------
# Palabras: la que esta en una posicion y las formas para buscarla.
# --------------------------------------------------------------------------

function Test-DictWordChar {
    param([char]$Char)
    return [char]::IsLetterOrDigit($Char) -or [Globalization.CharUnicodeInfo]::GetUnicodeCategory($Char) -eq [Globalization.UnicodeCategory]::NonSpacingMark
}

function Get-WordAtIndex {
    # La palabra que contiene la posicion Index de Text (la del cursor), con
    # su comienzo y su largo. Un apostrofo o un guion entre dos letras es
    # parte de la palabra (didn't, bike-sharing). $null si ahi no hay palabra.
    param(
        [string]$Text,
        [int]$Index
    )

    if ([string]::IsNullOrEmpty($Text) -or $Index -lt 0 -or $Index -gt $Text.Length) { return $null }
    $union = @([char]39, [char]0x2019, [char]45)   # ' (recto y curvo) y -
    $esParte = {
        param([int]$i)
        if ($i -lt 0 -or $i -ge $Text.Length) { return $false }
        $c = $Text[$i]
        if (Test-DictWordChar $c) { return $true }
        if ($union -contains $c) {
            return ($i -gt 0 -and $i + 1 -lt $Text.Length -and (Test-DictWordChar $Text[$i - 1]) -and (Test-DictWordChar $Text[$i + 1]))
        }
        return $false
    }

    $i = $Index
    if (-not (& $esParte $i)) {
        # Justo despues de la ultima letra (el cursor al final de la palabra).
        if (& $esParte ($i - 1)) { $i = $i - 1 } else { return $null }
    }
    $inicio = $i
    while (& $esParte ($inicio - 1)) { $inicio-- }
    $fin = $i
    while (& $esParte ($fin + 1)) { $fin++ }
    return @{ Word = $Text.Substring($inicio, $fin - $inicio + 1); Start = $inicio; Length = $fin - $inicio + 1 }
}

# Las reglas de formas de cada idioma (la seccion "Formas" de
# config\idiomas\<xx>.json): elisiones, terminaciones de los verbos y los
# verbos irregulares. Set-DictionaryForms las carga; sin ellas, como antes.
$script:RA_DictForms = @{}

function Set-DictionaryForms {
    # Lee la seccion Formas de cada <xx>.json de la carpeta. Irregulares va
    # escrito por verbo ("aller": "vais vas va ...") y se invierte aqui.
    param([string]$Dir)

    if (-not $Dir -or -not (Test-Path -LiteralPath $Dir)) { return }
    foreach ($f in (Get-ChildItem -LiteralPath $Dir -Filter '*.json' -ErrorAction SilentlyContinue)) {
        $datos = [IO.File]::ReadAllText($f.FullName, $script:RA_DictUtf8) | ConvertFrom-Json
        if ($null -eq $datos.Formas) { continue }
        $irregulares = @{}
        if ($null -ne $datos.Formas.Irregulares) {
            foreach ($p in $datos.Formas.Irregulares.PSObject.Properties) {
                foreach ($forma in ([string]$p.Value -split '\s+')) {
                    if (-not $forma) { continue }
                    if (-not $irregulares.ContainsKey($forma)) { $irregulares[$forma] = New-Object System.Collections.Generic.List[string] }
                    $irregulares[$forma].Add($p.Name)
                }
            }
        }
        $script:RA_DictForms[$f.BaseName.ToLowerInvariant()] = @{
            Elisions   = @($datos.Formas.Elisiones | Where-Object { $_ })
            Suffixes   = @($datos.Formas.Sufijos | Where-Object { $_ })
            Irregulars = $irregulares
        }
    }
}

function Get-DictionaryVerbCandidates {
    # Los infinitivos que podrian dar esa forma, por las reglas del idioma:
    # los irregulares y cambiar la terminacion ("finissons" -> "finir"). Son
    # candidatos: solo cuentan los que estan en el diccionario.
    param([string]$Word, [string]$Lang)

    $reglas = $script:RA_DictForms[([string]$Lang).ToLowerInvariant()]
    if ($null -eq $reglas) { return @() }
    $w = ([string]$Word).ToLowerInvariant()
    $salida = New-Object System.Collections.Generic.List[string]
    if ($reglas.Irregulars.ContainsKey($w)) { foreach ($v in $reglas.Irregulars[$w]) { $salida.Add($v) } }
    foreach ($r in $reglas.Suffixes) {
        $fin = [string]$r[0]
        if ($w.Length -le $fin.Length + 1 -or -not $w.EndsWith($fin)) { continue }
        $inf = $w.Substring(0, $w.Length - $fin.Length) + [string]$r[1]
        if ($inf -ne $w -and -not $salida.Contains($inf)) { $salida.Add($inf) }
    }
    return $salida.ToArray()
}

function Get-DictionaryLookupForms {
    # Las formas en que se busca una palabra, de la mas exacta a la menos:
    # en minusculas; sin el posesivo o la contraccion del ingles (city's,
    # didn't, we'll); con guion, entera y despues cada parte.
    param(
        [string]$Word,
        [string]$Lang = ''
    )

    $formas = New-Object System.Collections.Generic.List[string]
    $w = $Word.Trim().Replace([char]0x2019, [char]39).ToLowerInvariant()
    if (-not $w) { return @() }
    # La elision (l'eau, j'ai, qu'il) no es parte de la palabra: va primero
    # sin ella, y despues entera.
    $reglas = $script:RA_DictForms[([string]$Lang).ToLowerInvariant()]
    if ($null -ne $reglas -and $reglas.Elisions.Count -and $w -match "^([a-z]+)'(.+)$" -and $reglas.Elisions -contains $Matches[1]) {
        $resto = $Matches[2]
        $formas.Add($w)
        $formas.Insert(0, $resto)
        $w = $resto
    } else {
        $formas.Add($w)
    }

    if ($Lang -eq 'en') {
        $raiz = $null
        if ($w -match "^(.+)n't$") {
            $raiz = $Matches[1]
            $especiales = @{ 'ca' = 'can'; 'wo' = 'will'; 'sha' = 'shall' }
            if ($especiales.ContainsKey($raiz)) { $raiz = $especiales[$raiz] }
        } elseif ($w -match "^(.+)'(s|ll|re|ve|d|m)$") {
            $raiz = $Matches[1]
        } elseif ($w -match "^(.+s)'$") {
            $raiz = $Matches[1]
        }
        if ($raiz) { $formas.Add($raiz) }
    }

    if ($w.Contains('-')) {
        foreach ($parte in $w.Split('-')) { if ($parte) { $formas.Add($parte) } }
    }
    $unicas = New-Object System.Collections.Generic.List[string]
    foreach ($f in $formas) { if (-not $unicas.Contains($f)) { $unicas.Add($f) } }
    return $unicas.ToArray()
}

function ConvertTo-PlainWord {
    # Minusculas y sin tildes ni dieresis: "Orilla" y "orilla", "rio" y su
    # forma con tilde, se comparan igual.
    param([string]$Text)
    $d = $Text.Normalize([Text.NormalizationForm]::FormD)
    $sb = New-Object Text.StringBuilder
    foreach ($c in $d.ToCharArray()) {
        if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($c) -ne [Globalization.UnicodeCategory]::NonSpacingMark) { [void]$sb.Append($c) }
    }
    return $sb.ToString().Normalize([Text.NormalizationForm]::FormC).ToLowerInvariant()
}

# --------------------------------------------------------------------------
# Archivos de lineas ordenadas: biseccion en el disco.
# --------------------------------------------------------------------------

function Read-DictLineAt {
    # La linea que empieza despues del primer salto de linea a partir de Pos,
    # o la que empieza en Pos con -Exact. Devuelve @{ Start; Text } o $null.
    param(
        [IO.FileStream]$Stream,
        [long]$Pos,
        [switch]$Exact
    )

    [void]$Stream.Seek($Pos, [IO.SeekOrigin]::Begin)
    if (-not $Exact -and $Pos -gt 0) {
        while ($true) {
            $b = $Stream.ReadByte()
            if ($b -lt 0) { return $null }
            if ($b -eq 10) { break }
        }
    }
    $inicio = $Stream.Position
    $ms = New-Object IO.MemoryStream
    $b = 0
    while ($true) {
        $b = $Stream.ReadByte()
        if ($b -lt 0 -or $b -eq 10) { break }
        $ms.WriteByte([byte]$b)
    }
    if ($ms.Length -eq 0 -and $b -lt 0) { return $null }
    return @{ Start = $inicio; Text = $script:RA_DictUtf8.GetString($ms.ToArray()).TrimEnd([char]13) }
}

function Compare-DictBytes {
    # Compara dos arreglos de bytes como lo hace un orden de bytes (el de
    # "sort" en C y el de los archivos de WordNet).
    param([byte[]]$A, [byte[]]$B)
    $n = [Math]::Min($A.Length, $B.Length)
    for ($k = 0; $k -lt $n; $k++) {
        if ($A[$k] -ne $B[$k]) { return [int]$A[$k] - [int]$B[$k] }
    }
    return $A.Length - $B.Length
}

function Find-SortedLine {
    # Busca por biseccion la linea cuya primera palabra es Key en un archivo
    # de lineas ordenadas por bytes (los index.* de WordNet, el indice
    # inverso). Separator separa la clave del resto. Las lineas que empiezan
    # con dos espacios (la licencia de WordNet) se saltan. $null si no esta.
    param(
        [string]$Path,
        [string]$Key,
        [string]$Separator = ' '
    )

    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $clave = $script:RA_DictUtf8.GetBytes($Key + $Separator)
    $prefijo = $Key + $Separator
    $fs = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
    try {
        $primera = Read-DictLineAt -Stream $fs -Pos 0 -Exact
        if ($primera -and $primera.Text.StartsWith($prefijo, [StringComparison]::Ordinal)) { return $primera.Text }

        $lo = [long]0
        $hi = $fs.Length
        while ($lo -lt $hi) {
            $mid = [long][Math]::Floor(($lo + $hi) / 2)
            $l = Read-DictLineAt -Stream $fs -Pos $mid
            if ($null -eq $l) { $hi = $mid; continue }
            if ($l.Text.StartsWith('  ')) { $lo = $l.Start + 1; continue }
            if ($l.Text.StartsWith($prefijo, [StringComparison]::Ordinal)) { return $l.Text }
            $cmp = Compare-DictBytes -A ($script:RA_DictUtf8.GetBytes($l.Text + $Separator)) -B $clave
            if ($cmp -lt 0) { $lo = $l.Start + 1 } else { $hi = $mid }
        }
        return $null
    } finally {
        $fs.Dispose()
    }
}

# --------------------------------------------------------------------------
# WordNet (WNDB).
# --------------------------------------------------------------------------

$script:RA_WordNetPos = [ordered]@{ n = 'noun'; v = 'verb'; a = 'adj'; r = 'adv' }

# Las reglas de morphy de WordNet: quitar el sufijo y poner el otro.
$script:RA_WordNetRules = @{
    n = @(@('s', ''), @('ses', 's'), @('xes', 'x'), @('zes', 'z'), @('ches', 'ch'), @('shes', 'sh'), @('men', 'man'), @('ies', 'y'))
    v = @(@('s', ''), @('ies', 'y'), @('es', 'e'), @('es', ''), @('ed', 'e'), @('ed', ''), @('ing', 'e'), @('ing', ''))
    a = @(@('er', ''), @('est', ''), @('er', 'e'), @('est', 'e'))
    r = @()
}

function Open-WordNet {
    # Abre una carpeta WNDB: lee las excepciones (went -> go) y arma el mapa al
    # reves (go -> went) para mostrar las formas irregulares. Los index.* y
    # data.* se leen en cada busqueda, sin cargarlos.
    param([string]$Dir)

    $exc = @{}
    $irregular = @{}
    foreach ($p in $script:RA_WordNetPos.Keys) {
        $mapa = New-Object 'System.Collections.Generic.Dictionary[string,string[]]' ([StringComparer]::Ordinal)
        $inverso = New-Object 'System.Collections.Generic.Dictionary[string,System.Collections.Generic.List[string]]' ([StringComparer]::Ordinal)
        $f = Join-Path $Dir ($script:RA_WordNetPos[$p] + '.exc')
        if (Test-Path -LiteralPath $f) {
            foreach ($linea in [IO.File]::ReadAllLines($f, $script:RA_DictUtf8)) {
                $partes = $linea.Split([char]32, [StringSplitOptions]::RemoveEmptyEntries)
                if ($partes.Count -lt 2) { continue }
                $bases = $partes[1..($partes.Count - 1)]
                $mapa[$partes[0]] = [string[]]$bases
                foreach ($b in $bases) {
                    if (-not $inverso.ContainsKey($b)) { $inverso[$b] = New-Object System.Collections.Generic.List[string] }
                    if (-not $inverso[$b].Contains($partes[0])) { $inverso[$b].Add($partes[0]) }
                }
            }
        }
        $exc[$p] = $mapa
        $irregular[$p] = $inverso
    }
    return @{ Dir = $Dir; Exc = $exc; Irregular = $irregular }
}

function Get-WordNetBaseForms {
    # morphy: las formas base posibles de una palabra en una categoria, en
    # orden: las excepciones, la palabra tal cual y las reglas de sufijos.
    param(
        [hashtable]$WordNet,
        [string]$Word,
        [string]$Pos
    )

    $w = $Word.Trim().ToLowerInvariant().Replace(' ', '_')
    $formas = New-Object System.Collections.Generic.List[string]
    $exc = $WordNet.Exc[$Pos]
    if ($null -ne $exc -and $exc.ContainsKey($w)) { foreach ($b in $exc[$w]) { $formas.Add($b) } }
    $formas.Add($w)
    foreach ($r in $script:RA_WordNetRules[$Pos]) {
        if ($w.Length -gt $r[0].Length -and $w.EndsWith($r[0], [StringComparison]::Ordinal)) {
            $formas.Add($w.Substring(0, $w.Length - $r[0].Length) + $r[1])
        }
    }
    $unicas = New-Object System.Collections.Generic.List[string]
    foreach ($f in $formas) { if (-not $unicas.Contains($f)) { $unicas.Add($f) } }
    return $unicas.ToArray()
}

function ConvertFrom-WordNetDataLine {
    # Una linea de data.*: las palabras del synset, la definicion y los
    # ejemplos (lo que va entre comillas en la glosa).
    param(
        [string]$Line,
        [string]$Pos
    )

    $barra = $Line.IndexOf(' | ')
    if ($barra -lt 0) { return $null }
    $campos = $Line.Substring(0, $barra).Split([char]32, [StringSplitOptions]::RemoveEmptyEntries)
    $cuantas = [Convert]::ToInt32($campos[3], 16)
    $palabras = New-Object System.Collections.Generic.List[string]
    for ($k = 0; $k -lt $cuantas; $k++) {
        $palabras.Add(($campos[4 + 2 * $k] -replace '\([a-z]+\)$', '').Replace('_', ' '))
    }
    $glosa = $Line.Substring($barra + 3).Trim()
    $ejemplos = New-Object System.Collections.Generic.List[string]
    foreach ($m in [regex]::Matches($glosa, '"([^"]+)"')) { $ejemplos.Add($m.Groups[1].Value.Trim()) }
    $definicion = (($glosa -replace '\s*;?\s*"[^"]*"', '').Trim().TrimEnd(';')).Trim()
    return @{ Pos = $Pos; Words = $palabras.ToArray(); Definition = $definicion; Examples = $ejemplos.ToArray() }
}

function Get-WordNetSynset {
    param(
        [hashtable]$WordNet,
        [string]$Pos,
        [long]$Offset
    )

    $fs = [IO.File]::Open((Join-Path $WordNet.Dir ('data.' + $script:RA_WordNetPos[$Pos])), [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
    try {
        $l = Read-DictLineAt -Stream $fs -Pos $Offset -Exact
    } finally {
        $fs.Dispose()
    }
    if ($null -eq $l) { return $null }
    return ConvertFrom-WordNetDataLine -Line $l.Text -Pos $Pos
}

function Get-WordNetBaseHints {
    # Por cada categoria, la primera forma base de morphy que existe en el
    # indice de WordNet: @{ Base; Pos }. "went" da solo @{ go; v }, asi que
    # dice tambien que la palabra se usa como verbo.
    param(
        [hashtable]$WordNet,
        [string]$Word
    )
    $salida = New-Object System.Collections.Generic.List[object]
    foreach ($p in $script:RA_WordNetPos.Keys) {
        $indice = Join-Path $WordNet.Dir ('index.' + $script:RA_WordNetPos[$p])
        foreach ($base in (Get-WordNetBaseForms -WordNet $WordNet -Word $Word -Pos $p)) {
            if (Find-SortedLine -Path $indice -Key $base) {
                $salida.Add(@{ Base = $base.Replace('_', ' '); Pos = $p })
                break
            }
        }
    }
    return $salida.ToArray()
}

function Get-WordNetValidBases {
    # Las formas base de morphy que existen en el indice de WordNet, en
    # orden y sin repetir: sirven para buscar la palabra en otro diccionario
    # ("went" -> "go") sin probar formas inventadas por las reglas ("runn").
    param(
        [hashtable]$WordNet,
        [string]$Word
    )
    $salida = New-Object System.Collections.Generic.List[string]
    foreach ($h in (Get-WordNetBaseHints -WordNet $WordNet -Word $Word)) {
        if (-not $salida.Contains($h.Base)) { $salida.Add($h.Base) }
    }
    return $salida.ToArray()
}

function ConvertTo-WordNetPos {
    # La categoria de un diccionario bilingue ('noun', 'verb', 'adjective',
    # 'adverb') como la de WordNet ('n', 'v', 'a', 'r'). '' si no tiene.
    param([string]$Pos)
    switch -Regex ($Pos.ToLowerInvariant()) {
        '^noun' { return 'n' }
        '^verb' { return 'v' }
        '^adj' { return 'a' }
        '^adv' { return 'r' }
    }
    return ''
}

function Find-WordNetEntries {
    # Las acepciones de una palabra, por categoria (n, v, a, r), con la forma
    # base que se encontro. MaxSenses limita las de cada categoria (0: todas).
    param(
        [hashtable]$WordNet,
        [string]$Word,
        [int]$MaxSenses = 0
    )

    $salida = New-Object System.Collections.Generic.List[object]
    foreach ($p in $script:RA_WordNetPos.Keys) {
        $indice = Join-Path $WordNet.Dir ('index.' + $script:RA_WordNetPos[$p])
        foreach ($base in (Get-WordNetBaseForms -WordNet $WordNet -Word $Word -Pos $p)) {
            $linea = Find-SortedLine -Path $indice -Key $base
            if (-not $linea) { continue }
            # lemma pos synset_cnt p_cnt [ptr...] sense_cnt tagsense_cnt offsets...
            $c = $linea.Split([char]32, [StringSplitOptions]::RemoveEmptyEntries)
            $punteros = [int]$c[3]
            $desde = 6 + $punteros
            $acepciones = New-Object System.Collections.Generic.List[object]
            for ($k = $desde; $k -lt $c.Count; $k++) {
                if ($MaxSenses -gt 0 -and $acepciones.Count -ge $MaxSenses) { break }
                $s = Get-WordNetSynset -WordNet $WordNet -Pos $p -Offset ([long]$c[$k])
                if ($null -ne $s) { $acepciones.Add($s) }
            }
            $salida.Add(@{ Pos = $p; Base = $base.Replace('_', ' '); Senses = $acepciones.ToArray() })
            break
        }
    }
    return $salida.ToArray()
}

function Get-WordNetIrregularForms {
    # Las formas irregulares de una forma base en una categoria (mean ->
    # meant), de los .exc. Vacio si es regular.
    param(
        [hashtable]$WordNet,
        [string]$Base,
        [string]$Pos
    )
    $inv = $WordNet.Irregular[$Pos]
    $b = $Base.ToLowerInvariant().Replace(' ', '_')
    if ($null -eq $inv -or -not $inv.ContainsKey($b)) { return @() }
    return $inv[$b].ToArray()
}

# --------------------------------------------------------------------------
# Las definiciones en el idioma de la palabra ('tsvdef': el Wikcionario en
# espanol). Dos archivos ordenados por bytes, para Find-SortedLine:
#   definiciones.tsv  clave<TAB>grupo<TAB>grupo...  Un grupo es una categoria:
#                     "pos US palabra", RS y sus acepciones separadas por RS;
#                     cada una "definicion US ejemplo US sinonimos US marcas"
#   formas.tsv        forma<TAB>pos:lema<TAB>pos:lema... ("leido" -> v:leer)
# --------------------------------------------------------------------------

function Get-OwnDefinitionGroups {
    # Los grupos de una clave exacta de definiciones.tsv, con la forma de
    # Find-WordNetEntries (Pos, Base, Senses) y, en cada acepcion, tambien
    # Synonyms y Marks ("Argentina", "antiguo").
    param([string]$Dir, [string]$Key, [int]$MaxSenses = 0)

    $salida = New-Object System.Collections.Generic.List[object]
    $linea = Find-SortedLine -Path (Join-Path $Dir 'definiciones.tsv') -Key $Key -Separator "`t"
    if (-not $linea) { return $salida.ToArray() }
    $campos = $linea.Split([char]9)
    for ($k = 1; $k -lt $campos.Count; $k++) {
        $partes = $campos[$k].Split([char]0x1E)
        $cabeza = $partes[0].Split([char]0x1F)
        $acepciones = New-Object System.Collections.Generic.List[object]
        for ($i = 1; $i -lt $partes.Count; $i++) {
            if ($MaxSenses -gt 0 -and $acepciones.Count -ge $MaxSenses) { break }
            $c = @($partes[$i].Split([char]0x1F)) + @('', '', '')
            $acepciones.Add(@{ Definition = $c[0]; Examples = @($c[1] | Where-Object { $_ }); Synonyms = $c[2]; Marks = $c[3] })
        }
        if ($acepciones.Count) { $salida.Add(@{ Pos = $cabeza[0]; Base = $cabeza[1]; Senses = $acepciones.ToArray() }) }
    }
    return $salida.ToArray()
}

function Get-OwnWordEntries {
    # Las acepciones de una forma exacta y las de sus lemas (formas.tsv).
    # "casas" es antes "casa" que una estancia de Argentina: si todo lo suyo
    # lleva marca o es un nombre propio, van primero los lemas.
    param([string]$Dir, [string]$Key, [int]$MaxSenses = 0)

    $propias = @(Get-OwnDefinitionGroups -Dir $Dir -Key $Key -MaxSenses $MaxSenses)
    $delLema = New-Object System.Collections.Generic.List[object]
    $vistos = @{}
    $cola = New-Object System.Collections.Generic.Queue[object]
    $cola.Enqueue(@{ Clave = $Key; Nivel = 0; Pos = '' })
    while ($cola.Count) {
        $x = $cola.Dequeue()
        $linea = Find-SortedLine -Path (Join-Path $Dir 'formas.tsv') -Key $x.Clave -Separator "`t"
        if (-not $linea) { continue }
        foreach ($f in @($linea.Split([char]9) | Select-Object -Skip 1)) {
            $corte = $f.IndexOf(':')
            if ($corte -lt 1 -or $vistos.ContainsKey($f)) { continue }
            $vistos[$f] = $true
            $pos = $f.Substring(0, $corte)
            $lema = $f.Substring($corte + 1)
            if ($lema -eq $Key) { continue }
            $grupos = @(Get-OwnDefinitionGroups -Dir $Dir -Key $lema -MaxSenses $MaxSenses)
            $deEsa = @($grupos | Where-Object { $_.Pos -eq $pos })
            if (-not $deEsa.Count) { $deEsa = @($grupos | Where-Object { $_.Pos -ne 'proper noun' }) }
            foreach ($g in $deEsa) { $delLema.Add($g) }
            # "leidas" -> "leido" -> "leer": un paso mas.
            if (-not $deEsa.Count -and $x.Nivel -lt 1) { $cola.Enqueue(@{ Clave = $lema; Nivel = ($x.Nivel + 1); Pos = $pos }) }
        }
    }
    $claras = @($propias | Where-Object { $_.Pos -ne 'proper noun' -and -not $_.Senses[0].Marks })
    if ($claras.Count) { return @($claras) + @($delLema.ToArray()) + @($propias | Where-Object { $claras -notcontains $_ }) }
    return @($delLema.ToArray()) + @($propias)
}

function Get-SpanishRuleForms {
    # Las formas que el Wikcionario no trae y salen con una regla: el
    # pronombre pegado al verbo ("leerlo", "dandoselo"), el femenino o el
    # plural y las conjugaciones regulares. Solo se prueban si la palabra no
    # esta, y solo cuentan las que den con una que exista. Devuelve @{ Key; Verb }: con Verb solo valen las de un verbo.
    param([string]$Word)

    $w = $Word.ToLowerInvariant()
    $salida = New-Object System.Collections.Generic.List[object]
    $poner = {
        param($clave, $verbo)
        if ($clave.Length -ge 2 -and $clave -ne $w -and -not @($salida | Where-Object { $_.Key -eq $clave }).Count) { $salida.Add(@{ Key = $clave; Verb = $verbo }) }
    }
    $resto = $w
    for ($k = 0; $k -lt 2; $k++) {
        if ($resto -notmatch '^(.{2,}?)(nos|los|las|les|me|te|se|os|lo|la|le)$') { break }
        $resto = $Matches[1]
        & $poner $resto $true
        & $poner (ConvertTo-PlainWord -Text $resto) $true
    }
    foreach ($r in @(@('as', 'o'), @('os', 'o'), @('a', 'o'), @('es', ''), @('s', ''))) {
        if ($w.Length -gt ($r[0].Length + 2) -and $w.EndsWith($r[0], [StringComparison]::Ordinal)) { & $poner ($w.Substring(0, $w.Length - $r[0].Length) + $r[1]) $false }
    }
    # Las conjugaciones regulares mas comunes ("detecta" -> "detectar"), de la
    # terminacion mas larga a la mas corta.
    $plana = ConvertTo-PlainWord -Text $w
    $reglas = @(@('ando', 'ar'), @('aron', 'ar'), @('aban', 'ar'), @('aba', 'ar'), @('amos', 'ar'), @('ados', 'ar'), @('adas', 'ar'), @('ado', 'ar'), @('ada', 'ar'),
        @('iendo', 'er', 'ir'), @('ieron', 'er', 'ir'), @('emos', 'er'), @('imos', 'ir'), @('idos', 'er', 'ir'), @('idas', 'er', 'ir'), @('ido', 'er', 'ir'), @('ida', 'er', 'ir'), @('ian', 'er', 'ir'), @('ia', 'er', 'ir'), @('io', 'er', 'ir'),
        @('aran', 'ar'), @('ara', 'ar'), @('an', 'ar'), @('as', 'ar'), @('a', 'ar'), @('en', 'er', 'ir', 'ar'), @('es', 'er', 'ir', 'ar'), @('e', 'er', 'ir', 'ar'), @('o', 'ar', 'er', 'ir'))
    foreach ($r in $reglas) {
        if ($plana.Length -le ($r[0].Length + 1) -or -not $plana.EndsWith($r[0], [StringComparison]::Ordinal)) { continue }
        foreach ($fin in @($r | Select-Object -Skip 1)) { & $poner ($plana.Substring(0, $plana.Length - $r[0].Length) + $fin) $true }
    }
    return $salida.ToArray()
}

function Find-OwnDefinitions {
    # Las acepciones de una palabra en su idioma, por categoria; vacio si no
    # esta. Primero como viene; si no, por las reglas del idioma.
    param([string]$Dir, [string]$Word, [string]$Lang = '', [int]$MaxSenses = 0)

    $formas = @(Get-DictionaryLookupForms -Word $Word -Lang $Lang)
    foreach ($f in $formas) {
        $e = @(Get-OwnWordEntries -Dir $Dir -Key $f -MaxSenses $MaxSenses)
        if ($e.Count) { return $e }
    }
    if ($Lang -eq 'es' -and $formas.Count) {
        foreach ($r in @(Get-SpanishRuleForms -Word $formas[0])) {
            $e = @(Get-OwnWordEntries -Dir $Dir -Key $r.Key -MaxSenses $MaxSenses | Where-Object { -not $r.Verb -or $_.Pos -eq 'v' })
            if ($e.Count) { return $e }
        }
    }
    return @()
}

# --------------------------------------------------------------------------
# StarDict (WikDict).
# --------------------------------------------------------------------------

function Read-StarDictIfo {
    # El .ifo: clave=valor por linea (wordcount, sametypesequence, date...).
    param([string]$Path)
    $info = @{}
    foreach ($linea in [IO.File]::ReadAllLines($Path, $script:RA_DictUtf8)) {
        $i = $linea.IndexOf('=')
        if ($i -gt 0) { $info[$linea.Substring(0, $i)] = $linea.Substring($i + 1) }
    }
    return $info
}

function Open-StarDict {
    # Carga el .idx (palabra en UTF-8, un byte 0, la posicion y el largo en el
    # .dict) en un diccionario sin distinguir mayusculas. Una palabra puede
    # tener varias entradas (una por categoria). El .dict no se carga: se lee
    # cada entrada por su posicion. Solo .dict sin comprimir (WikDict lo da
    # asi); un .dict.dz se descomprime al instalar.
    param(
        [string]$Dir,
        [string]$Name = 'stardict'
    )

    # Rapido en Windows PowerShell 5.1: nada de New-Object ni de llamadas a
    # funciones por entrada (son 68 000). Cada entrada es un solo entero,
    # posicion * 2^32 + largo; si una palabra tiene varias, una lista.
    # Ojo: en un diccionario de PowerShell, $d.Count devuelve la entrada
    # "count" si existe (WikDict la tiene): se usa .psbase.Count.
    $info = Read-StarDictIfo -Path (Join-Path $Dir "$Name.ifo")
    $bytes = [IO.File]::ReadAllBytes((Join-Path $Dir "$Name.idx"))
    $indice = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::OrdinalIgnoreCase)
    $i = 0
    $n = $bytes.Length
    $entradas = 0
    while ($i -lt $n) {
        $fin = [Array]::IndexOf($bytes, [byte]0, $i)
        if ($fin -lt 0 -or $fin + 8 -gt $n) { break }
        $palabra = $script:RA_DictUtf8.GetString($bytes, $i, $fin - $i)
        $p = $fin + 1
        $posicion = ([long]$bytes[$p] -shl 24) -bor ([long]$bytes[$p + 1] -shl 16) -bor ([long]$bytes[$p + 2] -shl 8) -bor [long]$bytes[$p + 3]
        $largo = ([long]$bytes[$p + 4] -shl 24) -bor ([long]$bytes[$p + 5] -shl 16) -bor ([long]$bytes[$p + 6] -shl 8) -bor [long]$bytes[$p + 7]
        $par = [long]($posicion * 4294967296 + $largo)
        $previo = $null
        if ($indice.TryGetValue($palabra, [ref]$previo)) {
            if ($previo -is [long]) {
                $lista = New-Object 'System.Collections.Generic.List[long]'
                $lista.Add($previo)
                $lista.Add($par)
                $indice[$palabra] = $lista
            } else {
                $previo.Add($par)
            }
        } else {
            $indice[$palabra] = $par
        }
        $entradas++
        $i = $fin + 9
    }
    $formas = Join-Path $Dir 'formas.tsv'
    if (-not (Test-Path -LiteralPath $formas)) { $formas = '' }
    return @{ Dir = $Dir; Dict = (Join-Path $Dir "$Name.dict"); Index = $indice; Words = $indice.psbase.Count; Entries = $entradas; Info = $info
              Forms = $formas }
}

function Export-StarDictForms {
    # Las formas del .syn (palabra, un byte 0 y el numero de su entrada en el
    # .idx) a formas.tsv, ordenado como el indice inverso: "yeux<tab>oeil".
    # Se arma al instalar: leer el .syn entero en cada arranque tardaria varios
    # segundos en Windows PowerShell 5.1. Devuelve cuantas formas.
    param([string]$Dir, [string]$Name = 'stardict')

    $sinonimos = Join-Path $Dir "$Name.syn"
    if (-not (Test-Path -LiteralPath $sinonimos)) { return 0 }
    $enOrden = New-Object System.Collections.Generic.List[string]
    $bytes = [IO.File]::ReadAllBytes((Join-Path $Dir "$Name.idx"))
    $i = 0
    while ($i -lt $bytes.Length) {
        $fin = [Array]::IndexOf($bytes, [byte]0, $i)
        if ($fin -lt 0) { break }
        $enOrden.Add($script:RA_DictUtf8.GetString($bytes, $i, $fin - $i))
        $i = $fin + 9
    }

    $mapa = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
    $bytes = [IO.File]::ReadAllBytes($sinonimos)
    $i = 0
    while ($i -lt $bytes.Length) {
        $fin = [Array]::IndexOf($bytes, [byte]0, $i)
        if ($fin -lt 0 -or $fin + 4 -ge $bytes.Length) { break }
        $forma = $script:RA_DictUtf8.GetString($bytes, $i, $fin - $i).ToLowerInvariant()
        $num = ([int]$bytes[$fin + 1] -shl 24) -bor ([int]$bytes[$fin + 2] -shl 16) -bor ([int]$bytes[$fin + 3] -shl 8) -bor [int]$bytes[$fin + 4]
        $i = $fin + 5
        if ($num -lt 0 -or $num -ge $enOrden.Count -or $forma.IndexOf([char]9) -ge 0) { continue }
        $destino = $enOrden[$num]
        $lista = $null
        if (-not $mapa.TryGetValue($forma, [ref]$lista)) {
            $lista = New-Object System.Collections.Generic.List[string]
            $mapa[$forma] = $lista
        }
        if (-not $lista.Contains($destino)) { $lista.Add($destino) }
    }

    $claves = New-Object System.Collections.Generic.List[string]
    foreach ($k in $mapa.psbase.Keys) { $claves.Add($k) }
    $claves.Sort([StringComparer]::Ordinal)
    $w = New-Object IO.StreamWriter((Join-Path $Dir 'formas.tsv'), $false, $script:RA_DictUtf8)
    try {
        $w.NewLine = "`n"
        foreach ($k in $claves) { $w.WriteLine($k + [char]9 + ($mapa[$k].ToArray() -join '|')) }
    } finally {
        $w.Dispose()
    }
    return $claves.Count
}

function Find-StarDictSynonym {
    # Las palabras del diccionario a las que manda una forma ("yeux" ->
    # "oeil"), segun formas.tsv (Export-StarDictForms).
    param([hashtable]$Dict, [string]$Word)

    if ($null -eq $Dict -or -not $Dict.Forms) { return @() }
    return @(Find-ReverseTranslations -Path $Dict.Forms -Word $Word)
}

function Get-StarDictPairs {
    # Las entradas de una palabra como @{ Pos; Len }, en orden (tablas y no
    # arreglos, para que PowerShell no las desarme al devolverlas).
    param($Value)
    $salida = New-Object System.Collections.Generic.List[object]
    foreach ($par in @($Value)) {
        $salida.Add(@{ Pos = [long][Math]::Floor($par / 4294967296); Len = [int]($par % 4294967296) })
    }
    return $salida.ToArray()
}

function Get-StarDictRaw {
    # El texto (HTML en WikDict) de cada entrada de una palabra.
    param(
        [hashtable]$Dict,
        [string]$Word
    )

    if (-not $Dict.Index.ContainsKey($Word)) { return @() }
    $salida = New-Object System.Collections.Generic.List[string]
    $fs = [IO.File]::Open($Dict.Dict, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
    try {
        foreach ($par in (Get-StarDictPairs -Value $Dict.Index[$Word])) {
            $buf = New-Object byte[] $par.Len
            [void]$fs.Seek($par.Pos, [IO.SeekOrigin]::Begin)
            $leidos = 0
            while ($leidos -lt $buf.Length) {
                $r = $fs.Read($buf, $leidos, $buf.Length - $leidos)
                if ($r -le 0) { break }
                $leidos += $r
            }
            $salida.Add($script:RA_DictUtf8.GetString($buf, 0, $leidos))
        }
    } finally {
        $fs.Dispose()
    }
    return $salida.ToArray()
}

function ConvertTo-DictHtmlTree {
    # Un arbol minimo del HTML de una entrada: cada nodo es @{ Name; Attr;
    # Children } y el texto va como nodos con Name '#text'. Alcanza para el
    # HTML de WikDict (div, ol, li, font, br), sin depender de que sea XML
    # valido.
    param([string]$Html)

    $raiz = @{ Name = '#root'; Attr = ''; Children = (New-Object System.Collections.Generic.List[object]) }
    $pila = New-Object System.Collections.Generic.List[object]
    $pila.Add($raiz)
    $vacios = @('br', 'hr', 'img', 'meta')
    foreach ($m in [regex]::Matches($Html, '<(/?)([A-Za-z][A-Za-z0-9]*)([^>]*)>|[^<]+')) {
        $actual = $pila[$pila.Count - 1]
        if (-not $m.Groups[2].Success) {
            $texto = [Net.WebUtility]::HtmlDecode($m.Value)
            if ($texto) { $actual.Children.Add(@{ Name = '#text'; Text = $texto }) }
            continue
        }
        $nombre = $m.Groups[2].Value.ToLowerInvariant()
        if ($m.Groups[1].Value -eq '/') {
            for ($k = $pila.Count - 1; $k -ge 1; $k--) {
                if ($pila[$k].Name -eq $nombre) { $pila.RemoveRange($k, $pila.Count - $k); break }
            }
            continue
        }
        $nodo = @{ Name = $nombre; Attr = $m.Groups[3].Value; Children = (New-Object System.Collections.Generic.List[object]) }
        $actual.Children.Add($nodo)
        if (-not ($vacios -contains $nombre) -and -not $m.Groups[3].Value.EndsWith('/')) { $pila.Add($nodo) }
    }
    return $raiz
}

function Get-DictNodeText {
    # Todo el texto de un nodo y sus hijos, con los espacios juntos.
    param([hashtable]$Node)
    if ($Node.Name -eq '#text') { return $Node.Text }
    $sb = New-Object Text.StringBuilder
    foreach ($h in $Node.Children) { [void]$sb.Append((Get-DictNodeText -Node $h)) }
    return $sb.ToString()
}

function Get-DictCleanText {
    param([string]$Text)
    return (($Text -replace [string][char]0x200B, '') -replace '\s+', ' ').Trim()
}

function Find-DictNodes {
    # Los nodos de un nombre dentro de un arbol, en orden (en profundidad).
    param([hashtable]$Node, [string]$Name)
    $salida = New-Object System.Collections.Generic.List[object]
    foreach ($h in $Node.Children) {
        if ($h.Name -eq '#text') { continue }
        if ($h.Name -eq $Name) { $salida.Add($h) }
        foreach ($x in (Find-DictNodes -Node $h -Name $Name)) { $salida.Add($x) }
    }
    return $salida.ToArray()
}

function ConvertFrom-WikDictSense {
    # Un <li> de sentido: las glosas (texto propio, o una lista de glosas sin
    # traducciones) y las traducciones (cada <div>, directo o en una lista).
    param([hashtable]$Item)

    $glosas = New-Object System.Collections.Generic.List[string]
    $traducciones = New-Object System.Collections.Generic.List[string]
    $propio = New-Object Text.StringBuilder
    foreach ($h in $Item.Children) {
        switch ($h.Name) {
            '#text' { [void]$propio.Append($h.Text) }
            'div' { $t = Get-DictCleanText (Get-DictNodeText -Node $h); if ($t) { $traducciones.Add($t) } }
            'ol' {
                foreach ($li in $h.Children) {
                    if ($li.Name -ne 'li') { continue }
                    $divs = @($li.Children | Where-Object { $_.Name -eq 'div' })
                    if ($divs.Count) {
                        foreach ($d in $divs) { $t = Get-DictCleanText (Get-DictNodeText -Node $d); if ($t) { $traducciones.Add($t) } }
                    } else {
                        $t = Get-DictCleanText (Get-DictNodeText -Node $li)
                        if ($t) { $glosas.Add($t) }
                    }
                }
            }
            default { [void]$propio.Append((Get-DictNodeText -Node $h)) }
        }
    }
    $p = Get-DictCleanText $propio.ToString()
    if ($p) { $glosas.Insert(0, $p) }
    return @{ Glosses = $glosas.ToArray(); Translations = $traducciones.ToArray() }
}

function Test-DictGrammarDiv {
    # El <div> de la categoria: el que tiene como hijo directo un <font
    # class="grammar"> (no el <div> de fuera, que lo tiene mas adentro).
    param([hashtable]$Node)
    if ($Node.Name -ne 'div') { return $false }
    foreach ($f in $Node.Children) { if ($f.Name -eq 'font' -and $f.Attr -match 'class="grammar"') { return $true } }
    return $false
}

function Find-DictGrammarParent {
    # El nodo que tiene como hijo directo el <div> de la categoria.
    param([hashtable]$Node)
    foreach ($h in $Node.Children) {
        if ($h.Name -eq '#text') { continue }
        if (Test-DictGrammarDiv -Node $h) { return $Node }
        $x = Find-DictGrammarParent -Node $h
        if ($null -ne $x) { return $x }
    }
    return $null
}

function ConvertFrom-WikDictHtml {
    # Una entrada de WikDict: la pronunciacion (lo gris del comienzo), la
    # categoria (font class="grammar") y sus sentidos, que vienen despues del
    # <div> de la categoria de dos formas:
    #  - varios sentidos: una lista <ol>, un <li> por sentido;
    #  - un solo sentido (dos de cada tres entradas): la glosa y sus
    #    traducciones sueltas, sin lista ("socio-economic system...
    #    <div>capitalismo</div>").
    param([string]$Html)

    $arbol = ConvertTo-DictHtmlTree -Html $Html
    $ipa = New-Object System.Collections.Generic.List[string]
    $categoria = ''
    foreach ($f in (Find-DictNodes -Node $arbol -Name 'font')) {
        if ($f.Attr -match 'class="grammar"') {
            if (-not $categoria) { $categoria = Get-DictCleanText (Get-DictNodeText -Node $f) }
        } elseif ($f.Attr -match 'color="gray"') {
            $t = (Get-DictCleanText (Get-DictNodeText -Node $f)).Trim([char[]]@('[', ']', ';', ' '))
            if ($t -and -not $ipa.Contains($t)) { $ipa.Add($t) }
        }
    }

    # Lo que va despues del <div> de la categoria (o todo, si no hay).
    $padre = Find-DictGrammarParent -Node $arbol
    $resto = New-Object System.Collections.Generic.List[object]
    if ($null -ne $padre) {
        $visto = $false
        foreach ($h in $padre.Children) {
            if ($visto) { $resto.Add($h) } elseif ($h.Name -ne '#text' -and (Test-DictGrammarDiv -Node $h)) { $visto = $true }
        }
    } else {
        # Sin categoria (frases como "on the other hand"): lo que hay dentro
        # del <div> que envuelve la entrada.
        # Se baja mientras haya un solo <div> que a su vez tenga etiquetas: un
        # <div> con solo texto es una traduccion ("<div><div>de la cuna a la
        # tumba</div></div>"). La pronunciacion, si esta, termina en <br>.
        $caja = $arbol
        while ($true) {
            $hijos = @($caja.Children | Where-Object { -not ($_.Name -eq '#text' -and -not (Get-DictCleanText $_.Text)) })
            if ($hijos.Count -ne 1 -or $hijos[0].Name -ne 'div') { break }
            $conEtiquetas = @($hijos[0].Children | Where-Object { $_.Name -ne '#text' }).Count -gt 0
            if (-not $conEtiquetas) { break }
            $caja = $hijos[0]
        }
        $tieneBr = @($caja.Children | Where-Object { $_.Name -eq 'br' }).Count -gt 0
        $despuesDelBr = -not $tieneBr
        foreach ($h in $caja.Children) {
            if ($despuesDelBr) { $resto.Add($h) } elseif ($h.Name -eq 'br') { $despuesDelBr = $true }
        }
    }

    # Varios sentidos solo si lo primero que hay es una lista y alguno de sus
    # <li> trae traducciones (un <div> o una lista dentro). Con una glosa
    # delante, o con una lista que es solo de glosas ("path of a body",
    # "course of development"... y despues <div>trayectoria</div>), es un
    # sentido.
    $primero = $null
    foreach ($h in $resto) {
        if ($h.Name -eq '#text' -and -not (Get-DictCleanText $h.Text)) { continue }
        $primero = $h
        break
    }
    $variosSentidos = $false
    if ($null -ne $primero -and $primero.Name -eq 'ol') {
        foreach ($li in $primero.Children) {
            if ($li.Name -ne 'li') { continue }
            foreach ($x in $li.Children) { if ($x.Name -eq 'div' -or $x.Name -eq 'ol') { $variosSentidos = $true } }
        }
    }
    $sentidos = New-Object System.Collections.Generic.List[object]
    if ($variosSentidos) {
        foreach ($li in $primero.Children) {
            if ($li.Name -ne 'li') { continue }
            $s = ConvertFrom-WikDictSense -Item $li
            if ($s.Translations.Count -or $s.Glosses.Count) { $sentidos.Add($s) }
        }
    } elseif ($null -ne $primero) {
        $s = ConvertFrom-WikDictSense -Item @{ Name = 'li'; Attr = ''; Children = $resto }
        if ($s.Translations.Count -or $s.Glosses.Count) { $sentidos.Add($s) }
    }
    return @{ Pos = $categoria; Ipa = $ipa.ToArray(); Senses = $sentidos.ToArray() }
}

function Find-BilingualEntry {
    # Las entradas de una palabra en un diccionario bilingue. Junta las de la
    # primera de sus formas que este (Get-DictionaryLookupForms: "city's" ->
    # "city") y, en ingles, las de sus formas base de WordNet: "left" trae
    # "left" (izquierda) y tambien "leave" (salir), y la frase decide.
    # Devuelve @{ Lookup; Lemmas; Ipa; Groups; PosHint } o $null:
    #   Lookup   la forma principal (la primera encontrada)
    #   Ipa      la pronunciacion de Lookup
    #   Groups   @{ Lemma; Pos; Senses }, por forma y por categoria
    #   PosHint  'forma|categoria' de WordNet ('go|v'): las categorias en que
    #            la palabra lleva a cada forma ("went" -> "go" solo como verbo)
    param(
        [hashtable]$Dict,
        [string]$Word,
        [string]$Lang = '',
        [hashtable]$WordNet = $null
    )

    $busqueda = @(Get-DictionaryLookupForms -Word $Word -Lang $Lang)
    $bases = New-Object System.Collections.Generic.List[string]
    $pistas = @{}
    if ($null -ne $WordNet) {
        foreach ($f in $busqueda) {
            foreach ($h in (Get-WordNetBaseHints -WordNet $WordNet -Word $f)) {
                if (-not $bases.Contains($h.Base)) { $bases.Add($h.Base) }
                if (-not $pistas.ContainsKey($h.Base)) { $pistas[$h.Base] = New-Object System.Collections.Generic.List[string] }
                if (-not $pistas[$h.Base].Contains($h.Pos)) { $pistas[$h.Base].Add($h.Pos) }
            }
        }
    }

    $lemas = New-Object System.Collections.Generic.List[string]
    foreach ($f in $busqueda) {
        if ($Dict.Index.ContainsKey($f)) { $lemas.Add($f); break }
    }
    foreach ($b in $bases) {
        if (-not $lemas.Contains($b) -and $Dict.Index.ContainsKey($b)) { $lemas.Add($b) }
    }
    # Sin WordNet en el idioma (frances): los plurales y femeninos del .syn y
    # los infinitivos de las reglas, junto a la forma exacta ("porte" es la
    # puerta y "porter"; la frase traducida decide).
    if ($null -eq $WordNet) {
        foreach ($f in $busqueda) {
            foreach ($x in @(Find-StarDictSynonym -Dict $Dict -Word $f)) {
                if (-not $lemas.Contains($x) -and $Dict.Index.ContainsKey($x)) { $lemas.Add($x) }
            }
            foreach ($x in @(Get-DictionaryVerbCandidates -Word $f -Lang $Lang)) {
                if (-not $lemas.Contains($x) -and $Dict.Index.ContainsKey($x)) { $lemas.Add($x) }
            }
            if ($lemas.Count) { break }
        }
    }
    if (-not $lemas.Count) { return $null }

    $grupos = New-Object System.Collections.Generic.List[object]
    $ipa = New-Object System.Collections.Generic.List[string]
    foreach ($lema in $lemas) {
        foreach ($c in (Get-StarDictRaw -Dict $Dict -Word $lema)) {
            $e = ConvertFrom-WikDictHtml -Html $c
            if ($lema -eq $lemas[0]) { foreach ($x in $e.Ipa) { if (-not $ipa.Contains($x)) { $ipa.Add($x) } } }
            if ($e.Senses.Count) { $grupos.Add(@{ Lemma = $lema; Pos = $e.Pos; Senses = $e.Senses }) }
        }
    }
    if (-not $grupos.Count) { return $null }
    $pista = New-Object System.Collections.Generic.List[string]
    foreach ($lema in $lemas) {
        if ($pistas.ContainsKey($lema)) { foreach ($p in $pistas[$lema]) { $pista.Add("$lema|$p") } }
    }
    return @{ Lookup = $lemas[0]; Lemmas = $lemas.ToArray(); Ipa = $ipa.ToArray(); Groups = $grupos.ToArray(); PosHint = $pista.ToArray() }
}

# --------------------------------------------------------------------------
# La traduccion en esta frase.
# --------------------------------------------------------------------------

function Get-TranslationAlternatives {
    # "decir/hablar en serio" -> "decir en serio", "hablar en serio"; sin lo
    # que va entre parentesis. Para comparar, no para mostrar.
    param([string]$Translation)

    # La barra puede separar dos traducciones ("intencionar/querer decir") o
    # dos palabras de una ("decir/hablar en serio"): se dan las dos lecturas.
    $t = (($Translation -replace [string][char]0x200B, '') -replace '\([^)]*\)', ' ' -replace '\s+', ' ').Trim()
    if (-not $t.Contains('/')) { return @($t) }
    $salida = New-Object System.Collections.Generic.List[string]
    foreach ($parte in $t.Split('/')) { $x = $parte.Trim(); if ($x -and -not $salida.Contains($x)) { $salida.Add($x) } }
    $palabras = $t.Split([char]32)
    for ($k = 0; $k -lt $palabras.Count; $k++) {
        if (-not $palabras[$k].Contains('/')) { continue }
        $antes = ''
        if ($k -gt 0) { $antes = $palabras[0..($k - 1)] -join ' ' }
        $despues = ''
        if ($k + 1 -lt $palabras.Count) { $despues = $palabras[($k + 1)..($palabras.Count - 1)] -join ' ' }
        foreach ($alt in $palabras[$k].Split('/')) {
            if (-not $alt) { continue }
            $x = ("$antes $alt $despues" -replace '\s+', ' ').Trim()
            if (-not $salida.Contains($x)) { $salida.Add($x) }
        }
        break
    }
    return $salida.ToArray()
}

$script:RA_VerbEndings = @{}
foreach ($e in 'a as an amos ais o e es en emos eis ar er ir ando iendo yendo ado ido ada adas ados ida idas idos aba abas aban ia ias ian io aste iste ieron aron imos era eras eran ara aras aran are ire ere ira iran ase ese iese ad ed id'.Split([char]32)) { $script:RA_VerbEndings[$e] = $true }

function Test-VerbStemForm {
    # Si una palabra de la frase (sin tildes) es una forma conjugada del verbo
    # de raiz Stem ("abandon" -> "abandono", "abandonaron"). El resto tiene que
    # ser una terminacion de verbo: "din" (de "dinar") no casa con "dinero".
    param([string]$Token, [string]$Stem)
    if ($Stem.Length -lt 3 -or $Token.Length -le $Stem.Length) { return $false }
    if (-not $Token.StartsWith($Stem, [StringComparison]::Ordinal)) { return $false }
    return $script:RA_VerbEndings.ContainsKey($Token.Substring($Stem.Length))
}

function Get-TranslationMatchScore {
    # Cuanto aparece una traduccion en la frase traducida (Tokens: sus
    # palabras ya con ConvertTo-PlainWord). Cada palabra de la traduccion de 3
    # letras o mas tiene que estar: igual, 100 puntos; si no, las letras del
    # comienzo que comparte, si son al menos el largo menos 2 y al menos 4
    # (significar ~ significa). Cuenta la peor de sus palabras, menos 1 por
    # cada palabra corta de relleno ("de", "a"), mas 0.1 por cada palabra que
    # coincide despues de la primera: "querer decir" le gana a "decir" en
    # "puede querer decir". 0: no aparece.
    param(
        [string]$Translation,
        [string[]]$Tokens
    )

    $todas = @((ConvertTo-PlainWord $Translation).Split([char]32, [StringSplitOptions]::RemoveEmptyEntries))
    $palabras = @($todas | Where-Object { $_.Length -ge 3 })
    if ($palabras.Count -eq 0) {
        # Una traduccion corta ("luz" tiene 3; "da", "ir"): solo igual.
        if ($todas.Count -eq 1 -and $Tokens -contains $todas[0]) { return 100 }
        return 0
    }
    $peor = 1000
    foreach ($p in $palabras) {
        $mejor = 0
        # Un verbo en infinitivo ("rendirse", "abandonar") aparece conjugado en
        # la frase ("se rindio" no, pero "abandono" si): se compara su raiz.
        $raiz = $p
        if ($raiz.Length -gt 5 -and $raiz.EndsWith('se', [StringComparison]::Ordinal)) { $raiz = $raiz.Substring(0, $raiz.Length - 2) }
        if ($raiz.Length -ge 5 -and ($raiz.EndsWith('ar', [StringComparison]::Ordinal) -or $raiz.EndsWith('er', [StringComparison]::Ordinal) -or $raiz.EndsWith('ir', [StringComparison]::Ordinal))) { $raiz = $raiz.Substring(0, $raiz.Length - 2) } else { $raiz = '' }
        foreach ($t in $Tokens) {
            if ($t -eq $p) { $mejor = 100; break }
            if ($raiz -and $raiz.Length -gt $mejor -and (Test-VerbStemForm -Token $t -Stem $raiz)) { $mejor = $raiz.Length }
            $k = 0
            while ($k -lt $p.Length -and $k -lt $t.Length -and $p[$k] -eq $t[$k]) { $k++ }
            if ($k -ge [Math]::Max(4, $p.Length - 2) -and $k -gt $mejor) { $mejor = $k }
        }
        if ($mejor -lt $peor) { $peor = $mejor }
        if ($peor -eq 0) { return 0 }
    }
    return $peor - ($todas.Count - $palabras.Count) + 0.1 * ($palabras.Count - 1)
}

function Get-SentenceTokens {
    param([string]$Text)
    $plano = ConvertTo-PlainWord $Text
    return @([regex]::Split($plano, '[^\p{L}\p{Nd}]+') | Where-Object { $_ })
}

function Test-AnswerInSentence {
    # Si una respuesta corta aparece en la frase traducida.
    param([string]$Answer, [string]$TranslatedSentence)

    $r = ([string]$Answer).Trim()
    if (-not $r -or -not $TranslatedSentence) { return $false }
    return ((Get-TranslationMatchScore -Translation $r -Tokens (Get-SentenceTokens $TranslatedSentence)) -gt 0)
}

function Select-InSentenceTranslation {
    # Elige, de las traducciones de una entrada (Groups de
    # Find-BilingualEntry), la que aparece en la frase traducida. Gana la de
    # mas puntos y, a igualdad, la que viene antes. Si ninguna aparece, la
    # primera de un grupo de PosHint ('go|v' para "went": la primera del verbo
    # "go") o, si no hay, la primera de todas, con FromSentence = $false.
    # Devuelve tambien Lemma, la forma de la que sale la traduccion.
    param(
        [object[]]$Groups,
        [string]$TranslatedSentence,
        [string[]]$PosHint = @()
    )

    $tokens = Get-SentenceTokens -Text $TranslatedSentence
    $mejor = $null
    $primera = $null
    $primeraPista = $null
    for ($g = 0; $g -lt $Groups.Count; $g++) {
        $enPista = ($PosHint.Count -gt 0) -and ($PosHint -contains ('{0}|{1}' -f [string]$Groups[$g].Lemma, (ConvertTo-WordNetPos -Pos ([string]$Groups[$g].Pos))))
        for ($s = 0; $s -lt $Groups[$g].Senses.Count; $s++) {
            foreach ($t in $Groups[$g].Senses[$s].Translations) {
                if ($null -eq $primera) { $primera = @{ Translation = $t; Pos = $Groups[$g].Pos; Lemma = [string]$Groups[$g].Lemma; Group = $g; Sense = $s; Score = 0; FromSentence = $false } }
                if ($enPista -and $null -eq $primeraPista) { $primeraPista = @{ Translation = $t; Pos = $Groups[$g].Pos; Lemma = [string]$Groups[$g].Lemma; Group = $g; Sense = $s; Score = 0; FromSentence = $false } }
                if (-not $TranslatedSentence) { continue }
                $puntos = 0
                foreach ($alt in (Get-TranslationAlternatives -Translation $t)) {
                    $x = Get-TranslationMatchScore -Translation $alt -Tokens $tokens
                    if ($x -gt $puntos) { $puntos = $x }
                }
                if ($puntos -gt 0 -and ($null -eq $mejor -or $puntos -gt $mejor.Score)) {
                    $mejor = @{ Translation = $t; Pos = $Groups[$g].Pos; Lemma = [string]$Groups[$g].Lemma; Group = $g; Sense = $s; Score = $puntos; FromSentence = $true }
                }
            }
        }
    }
    if ($null -ne $mejor) { return $mejor }
    if ($null -ne $primeraPista) { return $primeraPista }
    return $primera
}

# --------------------------------------------------------------------------
# Indice inverso: de las traducciones de un diccionario a su palabra.
# --------------------------------------------------------------------------

function Export-ReverseDictionaryIndex {
    # Recorre todas las entradas de un diccionario bilingue (en-es) y escribe
    # un archivo "traduccion<TAB>palabra1|palabra2", ordenado por bytes, para
    # buscar con Find-SortedLine (es -> en). Las traducciones van en
    # minusculas; las de varias palabras tambien entran. Devuelve cuantas
    # claves escribio.
    #
    # Rapido: lee el .dict una vez y saca las traducciones con una expresion
    # (cada traduccion de WikDict es un <div> sin etiquetas dentro), sin armar
    # el arbol de cada entrada: armarlo tardaba 7 minutos en 5.1.
    param(
        [hashtable]$Dict,
        [string]$Path
    )

    $bytes = [IO.File]::ReadAllBytes($Dict.Dict)
    $rx = New-Object Text.RegularExpressions.Regex('<div>([^<]+)</div>')
    $zw = [string][char]0x200B
    $mapa = New-Object 'System.Collections.Generic.Dictionary[string,System.Collections.Generic.List[string]]' ([StringComparer]::Ordinal)
    foreach ($palabra in @($Dict.Index.psbase.Keys)) {
        foreach ($par in (Get-StarDictPairs -Value $Dict.Index[$palabra])) {
            $texto = $script:RA_DictUtf8.GetString($bytes, [int]$par.Pos, $par.Len)
            foreach ($m in $rx.Matches($texto)) {
                $t = [Net.WebUtility]::HtmlDecode($m.Groups[1].Value).Replace($zw, '').Trim()
                if (-not $t) { continue }
                $alternativas = $t
                if ($t.IndexOf('/') -ge 0 -or $t.IndexOf('(') -ge 0) { $alternativas = Get-TranslationAlternatives -Translation $t }
                foreach ($alt in @($alternativas)) {
                    $clave = ($alt -replace '\s+', ' ').Trim().ToLowerInvariant()
                    if (-not $clave -or $clave.IndexOf([char]9) -ge 0) { continue }
                    $lista = $null
                    if (-not $mapa.TryGetValue($clave, [ref]$lista)) {
                        $lista = New-Object System.Collections.Generic.List[string]
                        $mapa[$clave] = $lista
                    }
                    if (-not $lista.Contains($palabra)) { $lista.Add($palabra) }
                }
            }
        }
    }
    $claves = New-Object System.Collections.Generic.List[string]
    foreach ($k in $mapa.psbase.Keys) { $claves.Add($k) }
    $claves.Sort([StringComparer]::Ordinal)
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $w = New-Object IO.StreamWriter($Path, $false, $script:RA_DictUtf8)
    try {
        $w.NewLine = "`n"
        foreach ($k in $claves) { $w.WriteLine($k + [char]9 + ($mapa[$k].ToArray() -join '|')) }
    } finally {
        $w.Dispose()
    }
    return $claves.Count
}

function Find-ReverseTranslations {
    # Las palabras del otro idioma que tienen a Word entre sus traducciones,
    # segun el indice inverso. Vacio si no esta.
    param(
        [string]$Path,
        [string]$Word
    )
    $linea = Find-SortedLine -Path $Path -Key $Word.Trim().ToLowerInvariant() -Separator ([string][char]9)
    if (-not $linea) { return @() }
    return @($linea.Substring($linea.IndexOf([char]9) + 1).Split('|') | Where-Object { $_ })
}

# --------------------------------------------------------------------------
# Guardar para Anki.
# --------------------------------------------------------------------------

function Get-AnkiHeader {
    $tr = 'Traducci' + [char]0xF3 + 'n'
    $de = 'Definici' + [char]0xF3 + 'n'
    return @('#separator:Comma', '#html:false', "#columns:Palabra,Frase,$tr,$de,Fecha")
}

function ConvertTo-AnkiCsvField {
    param([string]$Value)
    $v = ([string]$Value -replace '[\r\n\t]+', ' ').Trim()
    return '"' + $v.Replace('"', '""') + '"'
}

function ConvertFrom-AnkiCsvLine {
    # Una fila del CSV (campos entre comillas, separados por comas).
    param([string]$Line)
    $campos = New-Object System.Collections.Generic.List[string]
    $sb = New-Object Text.StringBuilder
    $dentro = $false
    for ($i = 0; $i -lt $Line.Length; $i++) {
        $c = $Line[$i]
        if ($dentro) {
            if ($c -eq '"') {
                if ($i + 1 -lt $Line.Length -and $Line[$i + 1] -eq '"') { [void]$sb.Append('"'); $i++ } else { $dentro = $false }
            } else { [void]$sb.Append($c) }
        } elseif ($c -eq '"') {
            $dentro = $true
        } elseif ($c -eq ',') {
            $campos.Add($sb.ToString()); [void]$sb.Clear()
        } else { [void]$sb.Append($c) }
    }
    $campos.Add($sb.ToString())
    return $campos.ToArray()
}

function Add-AnkiCard {
    # Agrega una fila (palabra, frase, traduccion, definicion, fecha) al CSV
    # para Anki, en UTF-8 sin BOM, con las lineas de cabecera que Anki lee al
    # importar. Si la misma palabra con la misma frase ya esta, no la repite.
    # Devuelve 'added' o 'duplicate'.
    param(
        [string]$Path,
        [string]$Word,
        [string]$Sentence,
        [string]$Translation,
        [string]$Definition,
        [DateTime]$Date = [DateTime]::Now
    )

    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    # Para tarjetas, la identidad conserva signos y acentos aunque la busqueda sea flexible.
    $clave = ($Word.Trim() + [char]9 + ($Sentence -replace '\s+', ' ').Trim()).Normalize()
    $utf = New-Object Text.UTF8Encoding($false, $true)
    $archivo = [IO.File]::Open($Path, 'OpenOrCreate', 'ReadWrite', 'Read')
    try {
        $lector = [IO.StreamReader]::new($archivo, $utf, $false, 4096, $true)
        try { $contenido = $lector.ReadToEnd().TrimStart([char]0xFEFF) }
        finally { $lector.Dispose() }
        foreach ($linea in ($contenido -split '\r?\n')) {
            if (!$linea -or $linea.StartsWith('#')) { continue }
            $c = ConvertFrom-AnkiCsvLine -Line $linea
            if ($c.Count -ne 5) { throw 'El archivo de Anki debe tener cinco columnas. No se modifico.' }
            $k = ($c[0].Trim() + [char]9 + ($c[1] -replace '\s+', ' ').Trim()).Normalize()
            if ([string]::Equals($k, $clave, [StringComparison]::OrdinalIgnoreCase)) { return 'duplicate' }
        }
        $fila = (@($Word, $Sentence, $Translation, $Definition, $Date.ToString('yyyy-MM-dd')) | ForEach-Object { ConvertTo-AnkiCsvField $_ }) -join ','
        $prefijo = ''
        if (!$contenido) { $prefijo = ((Get-AnkiHeader) -join "`r`n") + "`r`n" }
        elseif (!$contenido.EndsWith("`n")) { $prefijo = "`r`n" }
        $bytes = $utf.GetBytes($prefijo + $fila + "`r`n")
        $inicio = $archivo.Length
        $archivo.Position = $inicio
        try {
            $archivo.Write($bytes,0,$bytes.Length)
            $archivo.Flush($true)
        } catch {
            $archivo.SetLength($inicio)
            throw
        }
        return 'added'
    } finally { $archivo.Dispose() }
}

# --------------------------------------------------------------------------
# Todo junto: lo que muestra la ventana.
# --------------------------------------------------------------------------

function Find-PivotEntry {
    # La palabra no esta en el bilingue From-To (WikDict trae poco de
    # portugues o italiano a espanol): su traduccion al ingles y la de esa al
    # idioma pedido. Cada acepcion dice por que palabra inglesa paso ('EN:
    # house'), para que se vea que no es una entrada directa. Devuelve lo mismo
    # que Find-BilingualEntry (Lookup, Ipa, Groups, PosHint) o $null.
    param(
        [string]$Word,
        [string]$From,
        [string]$To,
        [hashtable]$Sources,
        [int]$MaxEnglish = 3,
        [int]$MaxEach = 6
    )

    if ($From -eq 'en' -or $To -eq 'en' -or -not $Sources.Bilingual -or -not $Sources.Bilingual.ContainsKey("en-$To")) { return $null }
    $ingles = $null
    if ($Sources.Bilingual.ContainsKey("$From-en")) { $ingles = Find-BilingualEntry -Dict $Sources.Bilingual["$From-en"] -Word $Word -Lang $From }
    if ($null -eq $ingles -and $Sources.Reverse -and $Sources.Reverse.ContainsKey("$From-en")) {
        foreach ($f in (Get-DictionaryLookupForms -Word $Word -Lang $From)) {
            $otras = @(Find-ReverseTranslations -Path $Sources.Reverse["$From-en"] -Word $f)
            if ($otras.Count) {
                $ingles = @{ Lookup = $f; Ipa = @(); PosHint = @(); Groups = @(@{ Lemma = $f; Pos = ''; Senses = @(@{ Glosses = @(); Translations = $otras }) }) }
                break
            }
        }
    }
    if ($null -eq $ingles) { return $null }

    $grupos = New-Object System.Collections.Generic.List[object]
    $vistas = New-Object System.Collections.Generic.HashSet[string]([StringComparer]::OrdinalIgnoreCase)
    foreach ($g in @($ingles.Groups)) {
        $palabras = @(foreach ($s in @($g.Senses)) {
                foreach ($t in @($s.Translations)) { Get-TranslationAlternatives -Translation $t }
            }) | Where-Object { $_ } | Select-Object -Unique -First $MaxEnglish
        $sentidos = New-Object System.Collections.Generic.List[object]
        foreach ($en in @($palabras)) {
            $final = Find-BilingualEntry -Dict $Sources.Bilingual["en-$To"] -Word $en -Lang 'en'
            if ($null -eq $final) { continue }
            # De la misma categoria que la palabra, si la hay.
            $mismos = @($final.Groups | Where-Object { $g.Pos -and [string]$_.Pos -eq [string]$g.Pos })
            if (-not $mismos.Count) { $mismos = @($final.Groups) }
            # Dos por acepcion: con solo las primeras de la palabra se perdian
            # sentidos ("bank" -> "orilla" va despues de "banco" y "banca").
            $traducciones = @(foreach ($m in $mismos) {
                    foreach ($s in @($m.Senses)) {
                        @(foreach ($t in @($s.Translations)) { Get-TranslationAlternatives -Translation $t }) | Select-Object -First 2
                    }
                }) | Where-Object { $_ -and -not $vistas.Contains($_) } | Select-Object -Unique -First $MaxEach
            if (-not @($traducciones).Count) { continue }
            foreach ($x in @($traducciones)) { [void]$vistas.Add([string]$x) }
            [void]$sentidos.Add(@{ Glosses = @("EN: $en"); Translations = [string[]]@($traducciones) })
        }
        if ($sentidos.Count) { [void]$grupos.Add(@{ Lemma = $g.Lemma; Pos = $g.Pos; Senses = $sentidos.ToArray() }) }
    }
    if (-not $grupos.Count) { return $null }
    return @{ Lookup = $ingles.Lookup; Ipa = $ingles.Ipa; Groups = $grupos.ToArray(); PosHint = $ingles.PosHint }
}

function Find-DictionaryEntry {
    # Lo que muestra la ventana del diccionario para una palabra de una frase.
    #   From, To      idiomas de la palabra y de la traduccion ('en', 'es')
    #   Sources       @{ Definitions = @{ en = <Open-WordNet> };
    #                    Bilingual = @{ 'en-es' = <Open-StarDict>; ... };
    #                    Reverse = @{ 'es-en' = <ruta del indice inverso> };
    #                    Own = @{ es = <carpeta de definiciones.tsv> } }
    #   TranslatedSentence  la frase traducida (Bergamot), para elegir
    # Devuelve Word, Lookup, Ipa, Groups (los sentidos del bilingue),
    # InSentence (Select-InSentenceTranslation), Definitions (de WordNet, del
    # idioma de la palabra o, si no tiene, de la traduccion elegida),
    # DefinitionsLang, Definition y DefinitionPos (la primera acepcion de la
    # categoria de la traduccion elegida, la que va arriba en la ventana) e
    # Irregular. $null si no hay nada.
    param(
        [string]$Word,
        [string]$From,
        [string]$To,
        [hashtable]$Sources,
        [string]$TranslatedSentence = '',
        [int]$MaxSenses = 0
    )

    $par = "$From-$To"
    $defOrigen = $null
    if ($Sources.Definitions -and $Sources.Definitions.ContainsKey($From)) { $defOrigen = $Sources.Definitions[$From] }

    $entrada = $null
    if ($Sources.Bilingual -and $Sources.Bilingual.ContainsKey($par)) {
        $entrada = Find-BilingualEntry -Dict $Sources.Bilingual[$par] -Word $Word -Lang $From -WordNet $defOrigen
    }
    # Las definiciones en el idioma de la palabra. Sus lemas sirven ademas para
    # el bilingue, que solo trae la forma basica ("leyeron" -> "leer").
    $propias = @()
    if ($Sources.Own -and $Sources.Own.ContainsKey($From)) { $propias = @(Find-OwnDefinitions -Dir $Sources.Own[$From] -Word $Word -Lang $From -MaxSenses $MaxSenses) }
    $otras = @()
    if ($null -eq $entrada -and $From -eq 'es' -and $Sources.Bilingual -and $Sources.Bilingual.ContainsKey($par)) {
        $otras = @($propias | Where-Object { $_.Pos -ne 'proper noun' } | ForEach-Object { $_.Base })
        if (-not $propias.Count) { $otras = @(Get-SpanishRuleForms -Word $Word | ForEach-Object { $_.Key }) }
        foreach ($b in @($otras | Select-Object -Unique)) {
            $entrada = Find-BilingualEntry -Dict $Sources.Bilingual[$par] -Word $b -Lang $From -WordNet $defOrigen
            if ($null -ne $entrada) { break }
        }
    }
    $grupos = @()
    $ipa = @()
    $lookup = ''
    $pista = @()
    if ($null -ne $entrada) { $grupos = $entrada.Groups; $ipa = $entrada.Ipa; $lookup = $entrada.Lookup; $pista = $entrada.PosHint }

    # Sin entrada directa: el indice inverso (orilla -> bank, shore).
    if (-not $grupos.Count -and $Sources.Reverse -and $Sources.Reverse.ContainsKey($par)) {
        foreach ($f in (@(Get-DictionaryLookupForms -Word $Word -Lang $From) + $otras)) {
            $inversas = @(Find-ReverseTranslations -Path $Sources.Reverse[$par] -Word $f)
            if ($inversas.Count) {
                $lookup = $f
                $grupos = @(@{ Pos = ''; Senses = @(@{ Glosses = @(); Translations = $inversas }) })
                break
            }
        }
    }

    # Tampoco por el indice inverso: por el ingles (pt -> es: pt-en y en-es).
    if (-not $grupos.Count) {
        $rodeo = Find-PivotEntry -Word $Word -From $From -To $To -Sources $Sources
        if ($null -ne $rodeo) { $grupos = $rodeo.Groups; $ipa = $rodeo.Ipa; $lookup = $rodeo.Lookup; $pista = $rodeo.PosHint }
    }

    $elegida = $null
    if ($grupos.Count) { $elegida = Select-InSentenceTranslation -Groups $grupos -TranslatedSentence $TranslatedSentence -PosHint $pista }

    $definiciones = @()
    $defLang = ''
    $irregulares = @()
    $porElIngles = $false
    if ($propias.Count) {
        $definiciones = $propias
        $defLang = $From
        if (-not $lookup) { $lookup = ([string]$propias[0].Base).ToLowerInvariant() }
    } elseif ($null -ne $defOrigen) {
        $definiciones = @(Find-WordNetEntries -WordNet $defOrigen -Word $Word -MaxSenses $MaxSenses)
        if (-not $definiciones.Count) {
            foreach ($f in (Get-DictionaryLookupForms -Word $Word -Lang $From)) {
                $definiciones = @(Find-WordNetEntries -WordNet $defOrigen -Word $f -MaxSenses $MaxSenses)
                if ($definiciones.Count) { break }
            }
        }
        if ($definiciones.Count) {
            $defLang = $From
            foreach ($d in $definiciones) {
                foreach ($x in (Get-WordNetIrregularForms -WordNet $defOrigen -Base $d.Base -Pos $d.Pos)) { if ($irregulares -notcontains $x) { $irregulares += $x } }
            }
        }
    } elseif ($null -ne $elegida -and $Sources.Definitions -and $Sources.Definitions.ContainsKey($To)) {
        # La palabra no tiene definiciones en su idioma: las de su traduccion.
        $primeraAlt = @(Get-TranslationAlternatives -Translation $elegida.Translation)[0]
        $definiciones = @(Find-WordNetEntries -WordNet $Sources.Definitions[$To] -Word $primeraAlt -MaxSenses $MaxSenses)
        if ($definiciones.Count) { $defLang = $To }
    } elseif ($From -ne 'en' -and $Sources.Definitions -and $Sources.Definitions.ContainsKey('en') -and $Sources.Bilingual -and $Sources.Bilingual.ContainsKey("$From-en")) {
        # Ni en su idioma ni en el de la traduccion (fr -> es): las de su
        # traduccion al ingles.
        $ing = Find-BilingualEntry -Dict $Sources.Bilingual["$From-en"] -Word $Word -Lang $From
        $primeraAlt = ''
        if ($null -ne $ing -and $ing.Groups.Count) {
            $sel = Select-InSentenceTranslation -Groups $ing.Groups -TranslatedSentence '' -PosHint $ing.PosHint
            if ($null -ne $sel) { $primeraAlt = @(Get-TranslationAlternatives -Translation $sel.Translation)[0] }
        } elseif ($Sources.Reverse -and $Sources.Reverse.ContainsKey("$From-en")) {
            $primeraAlt = [string]@(Find-ReverseTranslations -Path $Sources.Reverse["$From-en"] -Word $Word)[0]
        }
        if ($primeraAlt) {
            $definiciones = @(Find-WordNetEntries -WordNet $Sources.Definitions['en'] -Word $primeraAlt -MaxSenses $MaxSenses)
            if ($definiciones.Count) { $defLang = 'en'; $porElIngles = $true }
        }
    }

    if (-not $grupos.Count -and -not $definiciones.Count) { return $null }

    # La definicion de arriba: la de la categoria de la traduccion elegida
    # ("significa" es verbo: la del verbo, no la del sustantivo "media").
    $definicion = ''
    $definicionPos = ''
    if ($definiciones.Count) {
        $grupoDef = $definiciones[0]
        # La de la misma categoria: tambien por el ingles ("repondre" es verbo).
        if ($null -ne $elegida -and ($defLang -eq $From -or $porElIngles)) {
            $p = ConvertTo-WordNetPos -Pos ([string]$elegida.Pos)
            $igual = @($definiciones | Where-Object { $_.Pos -eq $p })
            if ($igual.Count) { $grupoDef = $igual[0] }
        }
        if ($grupoDef.Senses.Count) { $definicion = $grupoDef.Senses[0].Definition; $definicionPos = $grupoDef.Pos }
    }

    return @{
        Definition      = $definicion
        DefinitionPos   = $definicionPos
        Word            = $Word
        From            = $From
        To              = $To
        Lookup          = $lookup
        Ipa             = $ipa
        Groups          = $grupos
        InSentence      = $elegida
        Definitions     = $definiciones
        DefinitionsLang = $defLang
        OwnDefinitions  = [bool]$propias.Count
        Irregular       = $irregulares
    }
}

# --------------------------------------------------------------------------
# Para la ventana del panel (parte 3): la frase de la palabra, el idioma de
# la traduccion y lo que se muestra, ya en texto.
# --------------------------------------------------------------------------

function Get-SentenceAtIndex {
    # La frase de Text que contiene la posicion Index: la que se traduce para
    # elegir la traduccion y la que se guarda para Anki. Parte el texto como
    # el lector (Split-IntoSentences, de ReadAloud.Text.ps1, si esta cargado).
    param([string]$Text, [int]$Index)

    $t = ([string]$Text -replace '\s+', ' ')
    if (-not $t.Trim()) { return '' }
    if (-not (Get-Command Split-IntoSentences -ErrorAction SilentlyContinue)) { return $t.Trim() }
    $frases = [string[]](Split-IntoSentences -Text $t).ToArray()
    $cursor = 0
    foreach ($f in $frases) {
        $i = $t.IndexOf($f, $cursor, [StringComparison]::Ordinal)
        if ($i -lt 0) { continue }
        $fin = $i + $f.Length
        if ($Index -lt $fin + 1) { return $f }
        $cursor = $fin
    }
    if ($frases.Count) { return $frases[$frases.Count - 1] }
    return $t.Trim()
}

function Get-DictionaryTargetLang {
    # El idioma al que se traducen las palabras de From: el del primer par
    # instalado que empieza por From ('en' -> 'es' con 'en-es'), mirando los
    # bilingues y despues los indices inversos. '' si no hay ninguno.
    param([string]$From, [hashtable]$Installed, [string[]]$Preferred = @())

    if ($null -eq $Installed -or -not $From) { return '' }
    # Primero el principal y despues el segundo (ADR 0018), si hay par.
    foreach ($a in @($Preferred)) {
        if (-not $a -or $a -eq $From) { continue }
        foreach ($tipo in @('Bilingual', 'Reverse')) {
            if ($null -ne $Installed[$tipo] -and $Installed[$tipo].ContainsKey("$From-$a")) { return $a }
        }
    }
    foreach ($tipo in @('Bilingual', 'Reverse')) {
        $tabla = $Installed[$tipo]
        if ($null -eq $tabla) { continue }
        foreach ($par in @($tabla.Keys | Sort-Object)) {
            if ($par -like "$From-*") { return $par.Substring($From.Length + 1) }
        }
    }
    return ''
}

function Get-DictionaryPosLabel {
    # El nombre de una categoria, en espanol sin tildes (la clave de la
    # traduccion de la interfaz): de WikDict ('noun', 'verb'...) o de WordNet
    # ('n', 'v', 'a', 's', 'r'). Si no se conoce, el original en minusculas.
    param([string]$Pos)

    $p = ([string]$Pos).Trim().ToLowerInvariant()
    $c = $p
    if ($c -eq 's') { $c = 'a' }
    if ($c.Length -gt 1) { $c = ConvertTo-WordNetPos -Pos $c }
    switch ($c) {
        'n' { return 'sustantivo' }
        'v' { return 'verbo' }
        'a' { return 'adjetivo' }
        'r' { return 'adverbio' }
    }
    switch (([string]$Pos).Trim().ToLowerInvariant()) {
        'interjection' { return 'interjeccion' }
        'preposition' { return 'preposicion' }
        'conjunction' { return 'conjuncion' }
        'pronoun' { return 'pronombre' }
        'determiner' { return 'determinante' }
        'article' { return 'articulo' }
        'numeral' { return 'numeral' }
        'propernoun' { return 'nombre propio' }
        'proper noun' { return 'nombre propio' }
    }
    return $p
}

function Get-IpaEditDistance {
    # Distancia de edicion (Levenshtein) entre dos pronunciaciones.
    param([string]$A, [string]$B)
    $n = $A.Length; $m = $B.Length
    $prev = New-Object int[] ($m + 1)
    $cur = New-Object int[] ($m + 1)
    for ($j = 0; $j -le $m; $j++) { $prev[$j] = $j }
    for ($i = 1; $i -le $n; $i++) {
        $cur[0] = $i
        for ($j = 1; $j -le $m; $j++) {
            $c = 1
            if ($A[$i - 1] -eq $B[$j - 1]) { $c = 0 }
            $v = $prev[$j] + 1
            if ($cur[$j - 1] + 1 -lt $v) { $v = $cur[$j - 1] + 1 }
            if ($prev[$j - 1] + $c -lt $v) { $v = $prev[$j - 1] + $c }
            $cur[$j] = $v
        }
        $t = $prev; $prev = $cur; $cur = $t
    }
    return $prev[$m]
}

function Get-IpaPenalty {
    # Cuanto se aleja una pronunciacion inglesa de WikDict de la de un
    # diccionario (la estadounidense o la britanica, en forma amplia). WikDict
    # trae todas las de Wiktionary en orden alfabetico, con dialectos y
    # pedazos: "river" empieza por la neozelandesa, "water" por un pedazo.
    # Suma por cada simbolo fuera de los fonemas del ingles, por los pedazos
    # ("-te", con parentesis o barras), por lo demasiado corto para la palabra,
    # por las vocales sueltas a/o/e (en ingles van en diptongo), por i/u
    # escritas como "ij"/"uw" y por los diptongos de dialecto. Resta un poco
    # a la r de la estadounidense (er) si la palabra tiene r, y a la ae si la
    # palabra tiene a.
    param([string]$Ipa, [string]$Word)
    $vocales = 'ieaou\u026A\u025B\u00E6\u0251\u0252\u0254\u028A\u028C\u0259\u025A\u025D\u025C'
    $letras = 'pbtdkgfvszhmnlrjw\u0261\u03B8\u00F0\u0283\u0292\u014B\u0279' + $vocales
    $marcas = '\u02C8\u02CC\u02D0.\u032F\u0329\u0361'
    $pen = 0.0
    $pen += 2 * [regex]::Matches($Ipa, "[^$letras$marcas]").Count
    if ($Ipa -match '^[-~]|[-~]$|[()\[\]/]') { $pen += 5 }
    $largo = ($Word -replace '[^\p{L}]', '').Length
    $minimo = [Math]::Max(1, [Math]::Floor($largo / 2))
    if ([regex]::Matches($Ipa, "[$letras]").Count -lt $minimo) { $pen += 5 }
    $pen += [regex]::Matches($Ipa, 'a(?![\u026A\u028A])').Count
    $pen += [regex]::Matches($Ipa, 'o(?!\u028A)').Count
    $pen += [regex]::Matches($Ipa, 'e(?!\u026A)').Count
    $pen += [regex]::Matches($Ipa, "[$vocales][jw]").Count
    $pen += [regex]::Matches($Ipa, '[i\u026Ae\u025B\u00E6\u0251\u0252\u0254u\u028C\u025C]\u028A').Count
    $pen += [regex]::Matches($Ipa, '[i\u026A\u025B\u00E6\u0251\u0252u\u028A\u028C\u0259\u025C]\u026A').Count
    if ($Word -match 'r' -and $Ipa -match '[\u025A\u025D]') { $pen -= 0.5 }
    if ($Word -match 'a' -and $Ipa.Contains([string][char]0x00E6)) { $pen -= 0.25 }
    return $pen
}

function Select-DictionaryIpa {
    # La pronunciacion que se muestra. En ingles, la de menos Get-IpaPenalty;
    # entre las empatadas, la mas parecida a las demas (los dialectos se
    # apartan cada uno por su lado), despues la que marca vocales largas, y
    # despues la primera. En otros idiomas, la primera (WikDict suele traer
    # una sola).
    param([string[]]$Candidates, [string]$Word, [string]$Lang = 'en')
    $c = @(@($Candidates) | Where-Object { $_ } | Select-Object -First 40)
    if ($c.Count -eq 0) { return '' }
    if ($c.Count -eq 1 -or $Lang -ne 'en') { return [string]$c[0] }
    $penas = @(foreach ($x in $c) { Get-IpaPenalty -Ipa $x -Word $Word })
    $menor = ($penas | Measure-Object -Minimum).Minimum
    $mejor = -1
    $mejorDist = 0
    $mejorLarga = 0
    for ($i = 0; $i -lt $c.Count; $i++) {
        if ($penas[$i] -ne $menor) { continue }
        $dist = 0
        foreach ($o in $c) { $dist += Get-IpaEditDistance -A $c[$i] -B $o }
        $larga = 1
        if ($c[$i].Contains([string][char]0x02D0)) { $larga = 0 }
        if ($mejor -lt 0 -or $dist -lt $mejorDist -or ($dist -eq $mejorDist -and $larga -lt $mejorLarga)) {
            $mejor = $i; $mejorDist = $dist; $mejorLarga = $larga
        }
    }
    return [string]$c[$mejor]
}

function ConvertTo-DictionaryView {
    # Lo que muestra la ventana, en texto, a partir de Find-DictionaryEntry:
    #   Word, Lookup, Ipa (Select-DictionaryIpa), Irregular ('meant, meaning')
    #   InSentence, InSentencePos, FromSentence: la traduccion de arriba
    #   Definition, DefinitionPos: la definicion de arriba
    #   More: por categoria, @{ Pos; Senses = @(@{ Translations; Gloss }) }
    #   Definitions: por categoria, @{ Pos; Items = @(@{ Definition; Example }) }
    #   DefinitionsLang: el idioma de esas definiciones
    # MaxSenses y MaxDefinitions limitan lo de "Mas significados" por
    # categoria, para que la ventana no sea eterna.
    param(
        [hashtable]$Entry,
        [int]$MaxSenses = 8,
        [int]$MaxDefinitions = 4
    )

    if ($null -eq $Entry) { return $null }
    $ipa = ''
    if (@($Entry.Ipa).Count) { $ipa = Select-DictionaryIpa -Candidates @($Entry.Ipa) -Word ([string]$Entry.Lookup) -Lang ([string]$Entry.From) }
    $en = ''
    $enPos = ''
    $deLaFrase = $false
    if ($null -ne $Entry.InSentence) {
        $en = [string]$Entry.InSentence.Translation
        $enPos = Get-DictionaryPosLabel -Pos ([string]$Entry.InSentence.Pos)
        $deLaFrase = [bool]$Entry.InSentence.FromSentence
    }

    # Mas significados: una categoria por fila, juntando las de varias formas
    # ("left" y "leave") en el orden en que vienen.
    $porPos = [ordered]@{}
    foreach ($g in @($Entry.Groups)) {
        if ($null -eq $g) { continue }
        $nombre = Get-DictionaryPosLabel -Pos ([string]$g.Pos)
        if ($g.Lemma -and $Entry.Lookup -and ([string]$g.Lemma -ne [string]$Entry.Lookup)) { $nombre = ('{0} ({1})' -f $nombre, $g.Lemma).Trim() }
        if (-not $porPos.Contains($nombre)) { $porPos[$nombre] = New-Object System.Collections.Generic.List[object] }
        foreach ($s in @($g.Senses)) {
            if ($porPos[$nombre].Count -ge $MaxSenses) { break }
            $tr = (@($s.Translations) | Where-Object { $_ }) -join ', '
            $gl = ''
            if (@($s.Glosses).Count) { $gl = [string]@($s.Glosses)[0] }
            if (-not $tr -and -not $gl) { continue }
            [void]$porPos[$nombre].Add(@{ Translations = $tr; Gloss = $gl })
        }
    }
    $mas = New-Object System.Collections.Generic.List[object]
    foreach ($k in $porPos.Keys) {
        if ($porPos[$k].Count) { [void]$mas.Add(@{ Pos = [string]$k; Senses = $porPos[$k].ToArray() }) }
    }

    $defs = New-Object System.Collections.Generic.List[object]
    foreach ($d in @($Entry.Definitions)) {
        if ($null -eq $d) { continue }
        $items = New-Object System.Collections.Generic.List[object]
        foreach ($s in @($d.Senses)) {
            if ($items.Count -ge $MaxDefinitions) { break }
            $ej = ''
            if (@($s.Examples).Count) { $ej = [string]@($s.Examples)[0] }
            [void]$items.Add(@{ Definition = [string]$s.Definition; Example = $ej; Synonyms = [string]$s.Synonyms; Marks = [string]$s.Marks })
        }
        if ($items.Count) { [void]$defs.Add(@{ Pos = (Get-DictionaryPosLabel -Pos ([string]$d.Pos)); Items = $items.ToArray() }) }
    }

    return @{
        Word            = [string]$Entry.Word
        Lookup          = [string]$Entry.Lookup
        From            = [string]$Entry.From
        To              = [string]$Entry.To
        Ipa             = $ipa
        Irregular       = (@($Entry.Irregular) | Where-Object { $_ }) -join ', '
        InSentence      = $en
        InSentencePos   = $enPos
        FromSentence    = $deLaFrase
        Definition      = [string]$Entry.Definition
        DefinitionPos   = Get-DictionaryPosLabel -Pos ([string]$Entry.DefinitionPos)
        DefinitionsLang = [string]$Entry.DefinitionsLang
        OwnDefinitions  = [bool]$Entry.OwnDefinitions
        More            = $mas.ToArray()
        Definitions     = $defs.ToArray()
    }
}

function Find-InSentenceSense {
    # Donde esta, en "Mas significados" (More de ConvertTo-DictionaryView),
    # la traduccion elegida en la frase: @{ Group; Sense; Part } (el indice
    # de la categoria, del sentido y de la traduccion entre las separadas por
    # comas), o $null si no esta. Primero en la categoria de la de arriba
    # (Pos, la etiqueta); si no, en cualquiera. Para resaltarla en la lista.
    param(
        [object[]]$More,
        [string]$Translation,
        [string]$Pos = ''
    )

    if (-not $Translation -or $null -eq $More) { return $null }
    $buscadas = @(Get-TranslationAlternatives -Translation $Translation | ForEach-Object { $_.ToLowerInvariant() })
    $grupos = @(for ($g = 0; $g -lt @($More).Count; $g++) { $g })
    $deEsa = @()
    if ($Pos) {
        $deEsa = @($grupos | Where-Object { $p = [string]@($More)[$_].Pos; $p -eq $Pos -or $p.StartsWith($Pos + ' (') })
        $grupos = @($deEsa) + @($grupos | Where-Object { $deEsa -notcontains $_ })
    }
    # En la primera categoria que la tenga, el sentido donde va antes entre
    # sus traducciones: "rio" en "rio" (el rio) y no en "calle, rio" (la
    # tipografia), aunque este venga primero (30 nov, "river").
    $mejor = $null
    foreach ($g in $grupos) {
        if ($null -ne $mejor -and $mejor.Group -ne $g) { break }
        $sentidos = @(@($More)[$g].Senses)
        for ($s = 0; $s -lt $sentidos.Count; $s++) {
            $partes = @(([string]$sentidos[$s].Translations) -split ',')
            $hallada = -1
            for ($p = 0; $p -lt $partes.Count -and $hallada -lt 0; $p++) {
                foreach ($alt in @(Get-TranslationAlternatives -Translation $partes[$p].Trim())) {
                    if ($buscadas -contains $alt.ToLowerInvariant()) { $hallada = $p; break }
                }
            }
            if ($hallada -lt 0) { continue }
            if ($null -eq $mejor -or $hallada -lt $mejor.Part -or ($hallada -eq $mejor.Part -and $partes.Count -lt $mejor.Count)) {
                $mejor = @{ Group = $g; Sense = $s; Part = $hallada; Count = $partes.Count }
            }
        }
    }
    if ($null -eq $mejor) { return $null }
    return @{ Group = $mejor.Group; Sense = $mejor.Sense; Part = $mejor.Part }
}

# --------------------------------------------------------------------------
# Frases hechas y verbos con particula (phrasal verbs, 1.5.10): "give up",
# "look after", "put up with". El diccionario toma la palabra tocada; aqui se
# mira alrededor de ella si forma una frase que esta en los diccionarios
# (WikDict trae unas 17 000 entradas de varias palabras, WordNet unos 2000
# verbos con particula), junta ("gave up") o separada por pocas palabras
# ("turn the light off"). Solo para el ingles.
# --------------------------------------------------------------------------

$script:RA_PhrasalParticles = @{}
foreach ($p in 'up down off on out in over away back along around through about across apart aside ahead forward by with to for after at into onto from of together behind past round under against upon'.Split([char]32)) {
    $script:RA_PhrasalParticles[$p] = $true
}
# Particulas que pueden ir separadas del verbo por su objeto ("turn the light
# off"); las demas son preposiciones ("took the bus to work" no es "take to").
$script:RA_PhrasalAdverbs = @{}
foreach ($p in 'up down off on out in over away back along around apart aside ahead together forward round'.Split([char]32)) {
    $script:RA_PhrasalAdverbs[$p] = $true
}
# Si despues de la particula va una de estas, no es la de la frase hecha
# ("gave the money up front", "looked at the stars up there").
$script:RA_PhrasalNextStop = @{}
foreach ($p in 'front there here'.Split([char]32)) {
    $script:RA_PhrasalNextStop[$p] = $true
}
# Palabras que nunca van entre el verbo y su particula ("look at the stars up
# there": la particula de "look up" no es esa).
$script:RA_PhrasalGapStop = @{}
foreach ($p in 'and or but that which who whom whose when while because if so then than as'.Split([char]32)) {
    $script:RA_PhrasalGapStop[$p] = $true
}

function Test-PhrasalParticle {
    param([string]$Word)
    if (-not $Word) { return $false }
    return $script:RA_PhrasalParticles.ContainsKey($Word.ToLowerInvariant())
}

function Get-DictSentenceTokens {
    # Las palabras de una frase, en orden: @{ Index; Word; Start; End; Break }.
    # Break es $true si entre la palabra anterior y esta hay una coma, un
    # punto, un parentesis o una raya: una frase hecha no los cruza.
    param([string]$Text)

    $salida = New-Object System.Collections.Generic.List[object]
    if ([string]::IsNullOrEmpty($Text)) { return $salida.ToArray() }
    $previo = -1
    foreach ($m in [regex]::Matches($Text, ("[\p{L}\p{Nd}\p{Mn}]+(?:['" + [char]0x2019 + "\-][\p{L}\p{Nd}\p{Mn}]+)*"))) {
        $quiebre = $false
        if ($previo -ge 0) {
            $entre = $Text.Substring($previo, $m.Index - $previo)
            if ($entre -match ('[,;:.!?()\[\]' + [char]0x2014 + [char]0x2013 + ']')) { $quiebre = $true }
        }
        [void]$salida.Add(@{ Index = $salida.Count; Word = [string]$m.Value; Start = [int]$m.Index; End = [int]($m.Index + $m.Length); Break = $quiebre })
        $previo = $m.Index + $m.Length
    }
    return $salida.ToArray()
}

function Find-TouchedToken {
    # Cual de las palabras de la frase es la tocada: la que se escribe igual y
    # esta mas cerca de la posicion Offset (aproximada: la frase puede haber
    # perdido espacios dobles). -1 si ninguna.
    param([object[]]$Tokens, [string]$Word, [int]$Offset = -1)

    $w = ([string]$Word).ToLowerInvariant().Replace([string][char]0x2019, "'")
    $mejor = -1
    $dist = [int]::MaxValue
    $tk = @($Tokens)
    for ($i = 0; $i -lt $tk.Count; $i++) {
        $x = ([string]$tk[$i].Word).ToLowerInvariant().Replace([string][char]0x2019, "'")
        if ($x -ne $w) { continue }
        $d = $(if ($Offset -ge 0) { [Math]::Abs([int]$tk[$i].Start - $Offset) } else { $i })
        if ($d -lt $dist) { $dist = $d; $mejor = $i }
    }
    return $mejor
}

function Find-PhrasalCandidates {
    # Las frases hechas que forman la palabra Index con las de su alrededor,
    # de la mas probable a la menos: primero las juntas, la mas larga antes
    # ("come up with" antes que "come up"), despues las separadas por 1 a
    # MaxGap palabras ("turn the light off"), la de menos palabras en medio
    # primero.
    #   Tokens   de Get-DictSentenceTokens
    #   Exists   { param($frase) } -> $true si esta en un diccionario
    #   Bases    { param($palabra) } -> las formas base de verbo ("gave" ->
    #            "give"); vacio si no puede ser un verbo
    # La palabra tocada tiene que ser el verbo o una de las particulas; tocar
    # el objeto de en medio ("light") no abre la frase. Devuelve una lista de
    # @{ Phrase; Kind ('junta' o 'separada'); Surface; Indices; Verb; Gap }.
    param(
        [object[]]$Tokens,
        [int]$Index,
        [scriptblock]$Exists,
        [scriptblock]$Bases,
        [int]$MaxGap = 3,
        [int]$MaxParticles = 3
    )

    $tk = @($Tokens)
    $n = $tk.Count
    $salida = New-Object System.Collections.Generic.List[object]
    if ($Index -lt 0 -or $Index -ge $n) { return $salida.ToArray() }

    # Los verbos posibles: la palabra tocada y, si es una particula, las que
    # van antes en la misma clausula.
    $verbos = New-Object System.Collections.Generic.List[int]
    [void]$verbos.Add($Index)
    if (Test-PhrasalParticle $tk[$Index].Word) {
        $k = $Index
        while ($k -gt 0 -and ($Index - $k) -lt ($MaxGap + $MaxParticles)) {
            if ($tk[$k].Break) { break }
            $k--
            [void]$verbos.Add($k)
        }
    }

    $guardadas = @{}
    $hechas = @{}
    foreach ($v in $verbos) {
        $palabraVerbo = [string]$tk[$v].Word
        if (-not $guardadas.ContainsKey($palabraVerbo)) { $guardadas[$palabraVerbo] = @(& $Bases $palabraVerbo | Where-Object { $_ }) }
        $formasVerbo = @($guardadas[$palabraVerbo])
        if (-not $formasVerbo.Count) { continue }

        # Junta: las particulas que siguen al verbo sin cortes.
        $corrida = New-Object System.Collections.Generic.List[int]
        $j = $v + 1
        while ($j -lt $n -and -not $tk[$j].Break -and $corrida.Count -lt $MaxParticles -and (Test-PhrasalParticle $tk[$j].Word)) { [void]$corrida.Add($j); $j++ }
        for ($largo = $corrida.Count; $largo -ge 1; $largo--) {
            $ultima = $v + $largo
            if ($Index -lt $v -or $Index -gt $ultima) { continue }
            $particulas = @(for ($q = 0; $q -lt $largo; $q++) { ([string]$tk[$corrida[$q]].Word).ToLowerInvariant() })
            foreach ($b in $formasVerbo) {
                $frase = ('{0} {1}' -f $b, ($particulas -join ' '))
                if (& $Exists $frase) {
                    $clave = 'j|{0}|{1}' -f $v, $frase
                    if (-not $hechas.ContainsKey($clave)) {
                        $hechas[$clave] = $true
                        $conAdverbio = $false
                        foreach ($q in ($v + 1)..$ultima) { if ($script:RA_PhrasalAdverbs.ContainsKey(([string]$tk[$q].Word).ToLowerInvariant())) { $conAdverbio = $true } }
                        [void]$salida.Add(@{ Phrase = $frase; Kind = 'junta'; Surface = (@($v..$ultima | ForEach-Object { [string]$tk[$_].Word }) -join ' '); Indices = @($v..$ultima); Verb = $b; Gap = 0; Likely = $conAdverbio })
                    }
                    break
                }
            }
        }

        # Separada: el verbo, 1 a MaxGap palabras (el objeto) y la particula.
        for ($gap = 1; $gap -le $MaxGap; $gap++) {
            $p0 = $v + $gap + 1
            if ($p0 -ge $n) { break }
            $seguir = $true
            for ($q = $v + 1; $q -le $p0; $q++) { if ($tk[$q].Break) { $seguir = $false; break } }
            if (-not $seguir) { break }
            for ($q = $v + 1; $q -lt $p0; $q++) {
                $enMedio = ([string]$tk[$q].Word).ToLowerInvariant()
                if ((Test-PhrasalParticle $enMedio) -or $script:RA_PhrasalGapStop.ContainsKey($enMedio)) { $seguir = $false; break }
            }
            if (-not $seguir) { break }
            if (-not (Test-PhrasalParticle $tk[$p0].Word)) { continue }
            $corrida = New-Object System.Collections.Generic.List[int]
            $j = $p0
            while ($j -lt $n -and -not $tk[$j].Break -and $corrida.Count -lt 2 -and (Test-PhrasalParticle $tk[$j].Word)) { [void]$corrida.Add($j); $j++ }
            for ($largo = $corrida.Count; $largo -ge 1; $largo--) {
                $ultima = $p0 + $largo - 1
                if (-not ($Index -eq $v -or ($Index -ge $p0 -and $Index -le $ultima))) { continue }
                $particulas = @(for ($q = 0; $q -lt $largo; $q++) { ([string]$tk[$corrida[$q]].Word).ToLowerInvariant() })
                foreach ($b in $formasVerbo) {
                    $frase = ('{0} {1}' -f $b, ($particulas -join ' '))
                    if (& $Exists $frase) {
                        $clave = 's|{0}|{1}|{2}' -f $v, $gap, $frase
                        if (-not $hechas.ContainsKey($clave)) {
                            $hechas[$clave] = $true
                            $todasAdverbio = $true
                            foreach ($q in $p0..$ultima) { if (-not $script:RA_PhrasalAdverbs.ContainsKey(([string]$tk[$q].Word).ToLowerInvariant())) { $todasAdverbio = $false } }
                            $sigue = ''
                            if (($ultima + 1) -lt $n -and -not $tk[$ultima + 1].Break) { $sigue = ([string]$tk[$ultima + 1].Word).ToLowerInvariant() }
                            $probable = $todasAdverbio -and -not $script:RA_PhrasalNextStop.ContainsKey($sigue)
                            [void]$salida.Add(@{ Phrase = $frase; Kind = 'separada'; Surface = ('{0} ... {1}' -f [string]$tk[$v].Word, (@($p0..$ultima | ForEach-Object { [string]$tk[$_].Word }) -join ' ')); Indices = @(@($v) + @($p0..$ultima)); Verb = $b; Gap = $gap; Likely = $probable })
                        }
                        break
                    }
                }
            }
        }
    }

    # Juntas antes que separadas; entre juntas, las de mas palabras; entre
    # separadas, las de menos palabras en medio.
    $orden = @($salida.ToArray() | Sort-Object -Property @{ Expression = { if ($_.Kind -eq 'junta') { 0 } else { 1 } } }, @{ Expression = { 0 - @($_.Indices).Count } }, @{ Expression = { $_.Gap } })
    return $orden
}

function Test-DictionaryPhrase {
    # Si una frase de varias palabras esta en los diccionarios: como entrada
    # del bilingue (WikDict) o como verbo de WordNet ("get_along_with").
    param([hashtable]$Sources, [string]$From, [string]$To, [string]$Phrase)

    $par = "$From-$To"
    if ($Sources.Bilingual -and $Sources.Bilingual.ContainsKey($par) -and $Sources.Bilingual[$par].Index.ContainsKey($Phrase)) { return $true }
    if ($Sources.Definitions -and $Sources.Definitions.ContainsKey($From)) {
        $wn = $Sources.Definitions[$From]
        $indice = Join-Path $wn.Dir 'index.verb'
        if (Find-SortedLine -Path $indice -Key $Phrase.Replace([char]32, [char]95)) { return $true }
    }
    return $false
}

function Get-DictionaryVerbBases {
    # Las formas base de una palabra como verbo ("gave" -> "give", "looking" ->
    # "look"): las de morphy que existen en el indice de verbos de WordNet.
    # Sin WordNet, la palabra y sus formas regulares que esten en el bilingue.
    param([hashtable]$Sources, [string]$From, [string]$To, [string]$Word)

    $w = ([string]$Word).Trim().ToLowerInvariant().Replace([string][char]0x2019, "'")
    if (-not $w) { return @() }
    if ($Sources.Definitions -and $Sources.Definitions.ContainsKey($From)) {
        $wn = $Sources.Definitions[$From]
        $indice = Join-Path $wn.Dir 'index.verb'
        $bases = New-Object System.Collections.Generic.List[string]
        foreach ($b in (Get-WordNetBaseForms -WordNet $wn -Word $w -Pos 'v')) {
            if ((Find-SortedLine -Path $indice -Key $b) -and -not $bases.Contains($b)) { [void]$bases.Add($b) }
        }
        return $bases.ToArray()
    }
    $par = "$From-$To"
    $bases = New-Object System.Collections.Generic.List[string]
    if ($Sources.Bilingual -and $Sources.Bilingual.ContainsKey($par)) {
        $idx = $Sources.Bilingual[$par].Index
        $candidatas = @($w)
        foreach ($r in $script:RA_WordNetRules['v']) {
            if ($w.Length -gt $r[0].Length -and $w.EndsWith($r[0], [StringComparison]::Ordinal)) { $candidatas += ($w.Substring(0, $w.Length - $r[0].Length) + $r[1]) }
        }
        foreach ($c in $candidatas) { if ($idx.ContainsKey($c) -and -not $bases.Contains($c)) { [void]$bases.Add($c) } }
    }
    return $bases.ToArray()
}

function Get-PhraseLookupForms {
    # Las formas en que se busca una seleccion de varias palabras: tal cual y
    # con su primera palabra en forma base ("gave up" -> "give up").
    param([string]$Phrase, [scriptblock]$Bases)

    $p = (([string]$Phrase) -replace '\s+', ' ').Trim().ToLowerInvariant().Replace([string][char]0x2019, "'")
    $formas = New-Object System.Collections.Generic.List[string]
    if (-not $p) { return $formas.ToArray() }
    [void]$formas.Add($p)
    $i = $p.IndexOf([char]32)
    if ($i -gt 0 -and $null -ne $Bases) {
        $resto = $p.Substring($i)
        foreach ($b in @(& $Bases $p.Substring(0, $i))) {
            $f = $b + $resto
            if ($b -and -not $formas.Contains($f)) { [void]$formas.Add($f) }
        }
    }
    return $formas.ToArray()
}

function Find-PanelDictionary {
    # Lo que muestra la ventana del diccionario para una palabra del panel o
    # una seleccion. Devuelve @{ View; AltView; AltKind; Phrase } o $null:
    #   View     la vista de lo que va arriba (ConvertTo-DictionaryView, con
    #            Headword, Kind 'word' o 'phrase', PhraseKind y Speak)
    #   AltView  la otra opcion, a un clic ($null si no hay) y AltKind
    #   Phrase   la frase hecha que se encontro (Find-PhrasalCandidates), si hay
    # Con Phrase (una seleccion de varias palabras) se busca esa frase tal cual.
    # Si no, con una frase hecha alrededor de la palabra, la frase traducida
    # decide: junta, gana la frase salvo que la palabra suelta salga en la
    # traduccion y la frase no (con solo una preposicion, "turn to me", la
    # frase tiene que salir en la traduccion); separada ("turn the light off"), gana si su
    # traduccion sale en la frase o, sin pruebas en contra, si su particula es
    # de las que se separan (up, off, out...; no "to" ni "for"). La que no
    # gana queda a un clic.
    param(
        [string]$Word,
        [string]$Sentence = '',
        [int]$Offset = -1,
        [string]$From,
        [string]$To,
        [hashtable]$Sources,
        [string]$TranslatedSentence = '',
        [string]$Phrase = '',
        [int]$MaxSenses = 0
    )

    $bases = { param($w) Get-DictionaryVerbBases -Sources $Sources -From $From -To $To -Word $w }
    $existe = { param($f) Test-DictionaryPhrase -Sources $Sources -From $From -To $To -Phrase $f }

    if ($Phrase -and ($Phrase.Trim() -match '\s')) {
        foreach ($forma in (Get-PhraseLookupForms -Phrase $Phrase -Bases $bases)) {
            $e = Find-DictionaryEntry -Word $forma -From $From -To $To -Sources $Sources -TranslatedSentence $TranslatedSentence -MaxSenses $MaxSenses
            if ($null -eq $e) { continue }
            $vista = ConvertTo-DictionaryView -Entry $e
            $vista.Headword = ([string]$Phrase -replace '\s+', ' ').Trim()
            $vista.Kind = 'phrase'
            $vista.PhraseKind = ''
            $vista.Speak = $vista.Headword
            return @{ View = $vista; AltView = $null; AltKind = ''; Phrase = $null }
        }
        return $null
    }

    $palabra = Find-DictionaryEntry -Word $Word -From $From -To $To -Sources $Sources -TranslatedSentence $TranslatedSentence -MaxSenses $MaxSenses
    $vistaPalabra = $null
    if ($null -ne $palabra) {
        $vistaPalabra = ConvertTo-DictionaryView -Entry $palabra
        $vistaPalabra.Headword = [string]$Word
        $vistaPalabra.Kind = 'word'
        $vistaPalabra.PhraseKind = ''
        $vistaPalabra.Speak = [string]$Word
    }

    $candidata = $null
    $vistaFrase = $null
    if ($From -eq 'en' -and $Sentence) {
        $tokens = @(Get-DictSentenceTokens -Text $Sentence)
        $i = Find-TouchedToken -Tokens $tokens -Word $Word -Offset $Offset
        if ($i -ge 0) {
            foreach ($c in @(Find-PhrasalCandidates -Tokens $tokens -Index $i -Exists $existe -Bases $bases)) {
                $e = Find-DictionaryEntry -Word $c.Phrase -From $From -To $To -Sources $Sources -TranslatedSentence $TranslatedSentence -MaxSenses $MaxSenses
                if ($null -eq $e) { continue }
                $candidata = $c
                $vistaFrase = ConvertTo-DictionaryView -Entry $e
                $vistaFrase.Headword = [string]$c.Surface
                $vistaFrase.Kind = 'phrase'
                $vistaFrase.PhraseKind = [string]$c.Kind
                $vistaFrase.Speak = $(if ($c.Kind -eq 'junta') { [string]$c.Surface } else { [string]$c.Phrase })
                break
            }
        }
    }

    if ($null -eq $vistaFrase) {
        if ($null -eq $vistaPalabra) { return $null }
        return @{ View = $vistaPalabra; AltView = $null; AltKind = ''; Phrase = $null }
    }
    if ($null -eq $vistaPalabra) {
        return @{ View = $vistaFrase; AltView = $null; AltKind = ''; Phrase = $candidata }
    }

    $conFrase = [bool]$TranslatedSentence
    $frasePorFrase = $conFrase -and $vistaFrase.InSentence -and [bool]$vistaFrase.FromSentence
    $palabraPorFrase = $conFrase -and $vistaPalabra.InSentence -and [bool]$vistaPalabra.FromSentence
    if ($candidata.Kind -eq 'junta') {
        # Junta: con una particula de las que forman verbos ("give up"), gana
        # salvo que la palabra suelta salga en la traduccion y la frase no;
        # con solo una preposicion ("turn to me", "stand by the window"), la
        # frase tiene que salir en la traduccion.
        if ($candidata.Likely) { $gana = -not ($palabraPorFrase -and -not $frasePorFrase) } else { $gana = $frasePorFrase }
    } else {
        # Separada: gana si su traduccion sale en la frase o, sin pruebas
        # contra ella, si la particula es de las que se separan del verbo.
        $gana = $frasePorFrase -or ([bool]$candidata.Likely -and -not $palabraPorFrase)
    }
    if ($gana) {
        return @{ View = $vistaFrase; AltView = $vistaPalabra; AltKind = 'word'; Phrase = $candidata }
    }
    return @{ View = $vistaPalabra; AltView = $vistaFrase; AltKind = 'phrase'; Phrase = $candidata }
}

function Get-TranslatorFromComboId {
    # El traductor de una combinacion ("piper+hymt2-7b@gpu" -> "hymt2-7b").
    param([string]$ComboId)
    if ($ComboId -match '^[^+]*\+([^@]+)') { return $Matches[1] }
    return ''
}

function Get-TranslatorDisplayName {
    param([string]$Id)
    switch ($Id) {
        'bergamot' { return 'Bergamot' }
        'hymt2-1.8b' { return 'Hy-MT2 1.8B' }
        'hymt2-7b' { return 'Hy-MT2 7B' }
        'translategemma-4b' { return 'TranslateGemma 4B' }
    }
    return [string]$Id
}

function Select-TopDefinitions {
    # Las definiciones que se ven arriba sin abrir "Mas significados": hasta
    # Max, primero la elegida y las de su categoria y luego las demas. Si las
    # definiciones no son del idioma de la palabra (las de su traduccion al
    # ingles), solo la elegida.
    param([hashtable]$View, [int]$Max = 3)

    if ($null -eq $View -or -not $View.Definition) { return @() }
    $salida = New-Object System.Collections.Generic.List[object]
    $suya = [string]$View.DefinitionsLang -eq [string]$View.From
    $grupos = @(@($View.Definitions) | Where-Object { $null -ne $_ })
    $orden = @($grupos | Where-Object { $_.Pos -eq $View.DefinitionPos }) + @($grupos | Where-Object { $_.Pos -ne $View.DefinitionPos })
    foreach ($soloElegida in @($true, $false)) {
        if (-not $soloElegida -and -not $suya) { break }
        foreach ($g in $orden) {
            foreach ($it in @($g.Items)) {
                if ($salida.Count -ge $Max) { break }
                $es = ($g.Pos -eq $View.DefinitionPos -and $it.Definition -eq $View.Definition)
                if ($es -ne $soloElegida -or ($es -and $salida.Count)) { continue }
                $salida.Add(@{ Pos = [string]$g.Pos; Definition = [string]$it.Definition; Example = [string]$it.Example; Synonyms = [string]$it.Synonyms; Marks = [string]$it.Marks })
            }
        }
    }
    if (-not $salida.Count) { $salida.Add(@{ Pos = [string]$View.DefinitionPos; Definition = [string]$View.Definition; Example = ''; Synonyms = ''; Marks = '' }) }
    return $salida.ToArray()
}

function Get-DictionaryLayout {
    # Que bloques lleva arriba la ventana y en que orden: 'definition' y
    # 'translation'. Con una traduccion en el panel, la traduccion primero,
    # como siempre. Al leer (sin traduccion), primero la definicion si es del
    # idioma del texto; Show (DictionaryShow) puede dejar uno solo: 'both',
    # 'definition' o 'translation'. Nunca deja la ventana sin nada.
    param([hashtable]$View, [bool]$Reading, [string]$Show = 'both')

    $hayT = [bool]$View.InSentence
    $hayD = [bool]$View.Definition
    if (-not $Reading) { $orden = @('translation', 'definition') }
    elseif ($Show -eq 'definition' -and $hayD) { $orden = @('definition') }
    elseif ($Show -eq 'translation' -and $hayT) { $orden = @('translation') }
    elseif ([string]$View.DefinitionsLang -eq [string]$View.From) { $orden = @('definition', 'translation') }
    else { $orden = @('translation', 'definition') }
    return @($orden | Where-Object { ($_ -eq 'translation' -and $hayT) -or ($_ -eq 'definition' -and $hayD) })
}

function Get-DictionaryHeadingKey {
    # El titulo de la traduccion de arriba: "En esta frase" solo si sale de la
    # frase (de la traduccion que se ve o de la respuesta del modelo); si es
    # la primera del diccionario, lo dice.
    param([hashtable]$View)
    if ($null -eq $View -or -not $View.InSentence) { return '' }
    # El modelo respondio algo que no esta en la traduccion de la frase: se dice
    # de quien es, sin presentarlo como de la frase.
    if ($View.ModelUnconfirmed) { return 'Seg' + [char]0xFA + 'n {0}' }
    if ($View.FromSentence) { return 'En esta frase' }
    return 'Primer significado del diccionario'
}

function Get-DictionaryDefinitionKey {
    # El titulo de la definicion. Si la traduccion de arriba no sale de la frase,
    # o la definicion no es la de esa traduccion (DefinitionApproximate), es la
    # primera del diccionario y puede ser de otro sentido: se dice ("give up
    # smoking" mostraba la de "perder un derecho" sin aviso).
    param([hashtable]$View)
    $o = [string][char]0xF3
    if ($null -ne $View -and $View.FromSentence -and -not $View.DefinitionApproximate) { return "Definici${o}n" }
    return "Primera definici${o}n del diccionario"
}

function Merge-ModelAnswerIntoView {
    # La respuesta del modelo (Hy-MT2 7B) a "que traduccion tiene esta palabra
    # en esta frase" pasa a ser la de arriba, y con ella cambia todo lo que
    # depende de ella: la categoria, la definicion de esa categoria y el
    # sentido resaltado en "Mas significados" (la ventana lo busca con
    # InSentence). La del diccionario queda en Proposed ("El diccionario
    # proponia"). No cambia la vista original: devuelve una copia.
    param([hashtable]$View, [string]$Translation, [string]$Model = '', [string]$TranslatedSentence = '', [string]$SentenceWords = '')

    $t = ([string]$Translation).Trim()
    if ($null -eq $View -or -not $t) { return $View }
    # El 7B puede contradecir su propia traduccion de la frase ("cuido" donde
    # tradujo "busco"). Si su respuesta no aparece en ella pero las palabras que
    # dio para esa traduccion si, van esas arriba y la primera queda dicha.
    $tambien = ''
    $palabras = ([string]$SentenceWords).Trim()
    if ($palabras -and @($palabras -split '\s+').Count -le 6 -and -not (Test-AnswerInSentence -Answer $t -TranslatedSentence $TranslatedSentence) -and
        (Test-AnswerInSentence -Answer $palabras -TranslatedSentence $TranslatedSentence)) {
        $tambien = $t
        $t = $palabras
    }
    $nuevo = @{}
    foreach ($k in $View.Keys) { $nuevo[$k] = $View[$k] }

    $antes = [string]$View.InSentence
    $propuesta = ''
    if ($View.ModelOrigin -and $View.Proposed) {
        $propuesta = [string]$View.Proposed
    } elseif ($antes -and (ConvertTo-PlainWord $antes) -ne (ConvertTo-PlainWord $t)) {
        $propuesta = $antes
    }
    $nuevo.Proposed = $propuesta
    $nuevo.InSentence = $t
    $nuevo.FromSentence = $true
    $nuevo.ModelOrigin = $true
    $nuevo.Model = $Model
    $nuevo.DefinitionApproximate = $false
    $nuevo.ModelAlso = $tambien
    # Lo que queda arriba y no esta en la frase se marca, para no presentarlo
    # como de la frase.
    $nuevo.ModelUnconfirmed = [bool]($TranslatedSentence -and -not (Test-AnswerInSentence -Answer $t -TranslatedSentence $TranslatedSentence))

    $marca = Find-InSentenceSense -More @($View.More) -Translation $t -Pos ''
    if ($null -ne $marca) {
        $etiqueta = ([string]@($View.More)[$marca.Group].Pos) -replace ' \(.*$', ''
        $nuevo.InSentencePos = $etiqueta
        $def = @(@($View.Definitions) | Where-Object { $_ -and [string]$_.Pos -eq $etiqueta } | Select-Object -First 1)
        if ($def.Count -and @($def[0].Items).Count) {
            $nuevo.Definition = [string]@($def[0].Items)[0].Definition
            $nuevo.DefinitionPos = $etiqueta
        } elseif ($nuevo.Definition) {
            $nuevo.DefinitionApproximate = $true
        }
    } else {
        $nuevo.InSentencePos = ''
        if ($nuevo.Definition) { $nuevo.DefinitionApproximate = $true }
    }
    return $nuevo
}

function Get-DictionaryExamples {
    # Los ejemplos de las definiciones de la vista (ConvertTo-DictionaryView),
    # en orden y sin repetir, como mucho Max: los que se traducen.
    param([hashtable]$View, [int]$Max = 8)

    $salida = New-Object System.Collections.Generic.List[string]
    if ($null -eq $View) { return $salida.ToArray() }
    foreach ($d in @($View.Definitions)) {
        foreach ($it in @($d.Items)) {
            $e = [string]$it.Example
            if ($e -and -not $salida.Contains($e)) { $salida.Add($e) }
            if ($salida.Count -ge $Max) { return $salida.ToArray() }
        }
    }
    return $salida.ToArray()
}

function Get-ExampleTargetLang {
    # A que idioma se traducen los ejemplos de las definiciones: al de la
    # palabra si las definiciones son de otro (una palabra en espanol
    # muestra las de su traduccion inglesa); si no, al de la traduccion de la
    # palabra. '' si no hay a que traducir.
    param([string]$WordLang, [string]$DefinitionsLang, [string]$TranslationLang)

    if (-not $DefinitionsLang) { return '' }
    $destino = $(if ($WordLang -and $WordLang -ne $DefinitionsLang) { $WordLang } else { $TranslationLang })
    if (-not $destino -or $destino -eq $DefinitionsLang) { return '' }
    return $destino
}

function Get-DefinitionId {
    # Con que se guarda la traduccion de una definicion: la misma frase como
    # verbo y como nombre se traduce distinto.
    param([string]$Pos, [string]$Definition)

    return $Pos + '|' + $Definition
}

function Get-DictionaryDefinitionTexts {
    # Las definiciones de la vista (ConvertTo-DictionaryView) con el texto
    # que se manda a traducir, primero la de arriba, como mucho Max. Las de
    # verbo van con "to" delante (tras el parentesis inicial, si lo hay): sin
    # el, Bergamot las lee muchas veces como nombres u ordenes (medida del
    # 14 dic).
    param([hashtable]$View, [int]$Max = 16)

    $salida = New-Object System.Collections.Generic.List[object]
    $vistas = @{}
    if ($null -eq $View) { return $salida.ToArray() }
    $todas = @(@{ Pos = [string]$View.DefinitionPos; Definition = [string]$View.Definition })
    foreach ($d in @($View.Definitions)) {
        foreach ($it in @($d.Items)) { $todas += @{ Pos = [string]$d.Pos; Definition = [string]$it.Definition } }
    }
    foreach ($x in $todas) {
        if ($salida.Count -ge $Max) { break }
        $def = [string]$x.Definition
        $id = Get-DefinitionId -Pos $x.Pos -Definition $def
        if (-not $def.Trim() -or $vistas.ContainsKey($id)) { continue }
        $vistas[$id] = $true
        $texto = $def
        if ($x.Pos -eq 'verbo') { $texto = $def -replace '^(\([^)]*\)\s*)?(?!to )', '${1}to ' }
        [void]$salida.Add(@{ Id = $id; Pos = $x.Pos; Definition = $def; Text = $texto })
    }
    return $salida.ToArray()
}

function Format-DefinitionTranslation {
    # La traduccion de una definicion, como se muestra: sin el "para" o el
    # "pour" que salen del "to" puesto a los verbos, y en minuscula si la
    # definicion en ingles empieza asi (las siglas se dejan; en aleman tambien,
    # que los sustantivos van con mayuscula).
    param([string]$Text, [string]$Definition, [string]$Pos, [string]$Target)

    $t = ([string]$Text).Trim()
    if ($Pos -eq 'verbo') {
        $antes = ''
        if ($Target -eq 'es' -or $Target -eq 'pt') { $antes = 'para ' }
        if ($Target -eq 'it') { $antes = 'per |di ' }
        if ($Target -eq 'de') { $antes = 'um zu |um |zu ' }
        if ($Target -eq 'fr') { $antes = 'pour |de |' + [char]0xE0 + ' |d[' + "'" + [char]0x2019 + ']' }
        if ($antes) { $t = $t -replace ('^(\([^)]*\)\s*)?(?:' + $antes + ')'), '$1' }
    }
    if ($Target -ne 'de' -and $Definition -cmatch '^[\p{Ll}(]' -and $t -cmatch ('^\p{Lu}[\p{Ll} ' + "'" + [char]0x2019 + ']')) {
        $t = $t.Substring(0, 1).ToLower() + $t.Substring(1)
    }
    return $t
}

function Test-WordExplainAvailable {
    # "Explicar en esta frase" solo con Hy-MT2 7B instalado y una tarjeta
    # NVIDIA (el instalador lo ofrece con 8 GB o mas): en la medida, el 7B
    # acerto 32 de 32 y el 1.8B 25 de 32, asi que con el 1.8B se equivocaba
    # a menudo (decision del 30 nov). Sin el 7B, la ventana abre "Mas
    # significados" desplegado.
    param(
        [string[]]$Installed = @(),
        [bool]$HasNvidia,
        [bool]$TranslateOn = $true
    )
    return $TranslateOn -and $HasNvidia -and (@($Installed) -contains 'hymt2-7b')
}

function Open-DictionarySources {
    # Abre lo instalado (Get-InstalledDictionary) para Find-DictionaryEntry:
    # WordNet y StarDict segun su formato; los indices inversos ya son rutas.
    # Devuelve @{ Sources; Installed; Seconds } o $null si no hay nada.
    param([hashtable]$Catalog, [string]$DictionaryDir, [string]$FormsDir = '')

    Set-DictionaryForms -Dir $FormsDir
    $reloj = [Diagnostics.Stopwatch]::StartNew()
    $inst = Get-InstalledDictionary -Catalog $Catalog -DictionaryDir $DictionaryDir
    if (-not $inst.Definitions.Count -and -not $inst.Bilingual.Count) { return $null }
    $defs = @{}
    $propias = @{}
    foreach ($k in @($inst.Definitions.Keys)) {
        $i = $inst.Definitions[$k]
        if ($i.Format -eq 'wndb') { $defs[$k] = Open-WordNet -Dir $i.Dir }
        if ($i.Format -eq 'tsvdef') { $propias[$k] = [string]$i.Dir }
    }
    $bil = @{}
    foreach ($k in @($inst.Bilingual.Keys)) {
        $i = $inst.Bilingual[$k]
        if ($i.Format -eq 'stardict') { $bil[$k] = Open-StarDict -Dir $i.Dir }
    }
    return @{
        Sources   = @{ Definitions = $defs; Bilingual = $bil; Reverse = $inst.Reverse; Own = $propias }
        Installed = $inst
        Seconds   = $reloj.Elapsed.TotalSeconds
    }
}

function Get-DictionaryCredits {
    # Las fuentes del catalogo, para el pie de la ventana: una linea por
    # fuente distinta ("WikDict by ... (CC BY-SA 4.0)").
    param([hashtable]$Catalog)

    $vistas = New-Object System.Collections.Generic.List[string]
    foreach ($p in (Get-DictionaryPieces -Catalog $Catalog)) {
        $l = ('{0} ({1})' -f [string]$p.Atribucion, [string]$p.Licencia)
        if ($p.Atribucion -and -not $vistas.Contains($l)) { [void]$vistas.Add($l) }
    }
    return $vistas.ToArray()
}

# --------------------------------------------------------------------------
# El catalogo (config\idiomas.psd1) y la instalacion de sus piezas. Lo usan
# setup.ps1 (instalar) y el lector (saber que hay instalado).
# --------------------------------------------------------------------------

# Sube este numero si cambia el formato del indice inverso: setup.ps1 lo
# vuelve a armar en los equipos que tengan el viejo.
$script:RA_DictReverseVersion = 1

function Resolve-DictionaryUrl {
    # '{Origen}/archivo.zip' -> la direccion de ese origen + '/archivo.zip'.
    # Una Url sin llaves queda igual.
    param(
        [string]$Url,
        [hashtable]$Origins
    )
    $m = [regex]::Match($Url, '^\{([A-Za-z0-9]+)\}')
    if (-not $m.Success) { return $Url }
    $nombre = $m.Groups[1].Value
    if ($null -eq $Origins -or -not $Origins.ContainsKey($nombre)) { throw "El origen '$nombre' no esta en Origenes." }
    return ([string]$Origins[$nombre]).TrimEnd('/') + $Url.Substring($m.Length)
}

function Get-DictionaryPieces {
    # Las piezas del catalogo, en orden fijo: las definiciones de cada idioma
    # y despues el diccionario bilingue de cada par. Cada una es una copia con
    # la Url resuelta, Rol ('Definiciones' o 'Bilingue'), Lang y Pair. Con
    # Langs, solo las de esos idiomas (un par, con los dos).
    param([hashtable]$Catalog, [string[]]$Langs = @())

    $salida = New-Object System.Collections.Generic.List[object]
    $listas = @(
        @{ Tabla = $Catalog.Idiomas; Rol = 'Definiciones' }
        @{ Tabla = $Catalog.Pares; Rol = 'Bilingue' }
    )
    foreach ($l in $listas) {
        if ($null -eq $l.Tabla) { continue }
        foreach ($clave in @($l.Tabla.Keys | Sort-Object)) {
            $pieza = $l.Tabla[$clave][$l.Rol]
            if ($null -eq $pieza) { continue }
            if ($Langs.Count -and @(([string]$clave) -split '-' | Where-Object { $Langs -notcontains $_ }).Count) { continue }
            $copia = @{}
            foreach ($k in $pieza.Keys) { $copia[$k] = $pieza[$k] }
            $copia.Url = Resolve-DictionaryUrl -Url ([string]$pieza.Url) -Origins $Catalog.Origenes
            $copia.Rol = $l.Rol
            $copia.Lang = ''
            $copia.Pair = ''
            if ($l.Rol -eq 'Definiciones') { $copia.Lang = $clave } else { $copia.Pair = $clave }
            $salida.Add($copia)
        }
    }
    return $salida.ToArray()
}

function Get-DictionaryReverseIndexes {
    # Los indices inversos que pide el catalogo: @{ Pair = 'es-en'; From =
    # 'en-es'; Path = <DictionaryDir>\inverso\es-en.tsv; Prebuilt }. Prebuilt
    # es una copia de InversoArmado con la Url resuelta, o $null si no hay.
    param(
        [hashtable]$Catalog,
        [string]$DictionaryDir,
        [string[]]$Langs = @()
    )
    $salida = New-Object System.Collections.Generic.List[object]
    if ($null -eq $Catalog.Pares) { return $salida.ToArray() }
    foreach ($par in @($Catalog.Pares.Keys | Sort-Object)) {
        $desde = [string]$Catalog.Pares[$par].Inverso
        if (-not $desde) { continue }
        if ($Langs.Count -and @(([string]$par) -split '-' | Where-Object { $Langs -notcontains $_ }).Count) { continue }
        $armado = $null
        $a = $Catalog.Pares[$par].InversoArmado
        if ($null -ne $a) {
            $armado = @{}
            foreach ($k in $a.Keys) { $armado[$k] = $a[$k] }
            $armado.Url = Resolve-DictionaryUrl -Url ([string]$a.Url) -Origins $Catalog.Origenes
        }
        $salida.Add(@{ Pair = $par; From = $desde; Path = (Join-Path $DictionaryDir "inverso\$par.tsv"); Prebuilt = $armado })
    }
    return $salida.ToArray()
}

function Test-DictionaryReversePrebuilt {
    # Si el indice ya armado del catalogo sirve para este equipo: tiene el
    # formato de esta version del codigo y se armo con el mismo diccionario
    # de origen que esta en el catalogo.
    param(
        [hashtable]$Index,
        [hashtable]$Source
    )
    $a = $Index.Prebuilt
    if ($null -eq $a -or -not $a.Url -or -not $a.Sha256) { return $false }
    if ([string]$a.Version -ne [string]$script:RA_DictReverseVersion) { return $false }
    return ([string]$a.DesdeSha256).ToLowerInvariant() -eq ([string]$Source.Sha256).ToLowerInvariant()
}

function Install-DictionaryReverseIndexFile {
    # Instala el indice ya armado desde su .gz bajado: comprueba el sha256
    # del .gz (y el del indice, si el catalogo lo trae), lo descomprime en un
    # .part, lo pone de golpe y deja la misma marca que si se hubiera armado
    # aqui. Lo que no coincide no se instala. Devuelve cuantas claves tiene.
    param(
        [hashtable]$Index,
        [hashtable]$Source,
        [string]$GzPath
    )
    $a = $Index.Prebuilt
    if (-not (Test-DictionaryReversePrebuilt -Index $Index -Source $Source)) { throw ('El indice ya armado {0} no sirve para esta version.' -f $Index.Pair) }
    $nombre = Split-Path -Leaf $GzPath
    $hash = (Get-FileHash -LiteralPath $GzPath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($hash -ne ([string]$a.Sha256).ToLowerInvariant()) {
        throw ('{0} no es el archivo esperado (sha256 {1}, se esperaba {2}). No se instala.' -f $nombre, $hash, $a.Sha256)
    }

    $dir = Split-Path -Parent $Index.Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $parcial = $Index.Path + '.part'
    try {
        $entrada = [IO.File]::OpenRead($GzPath)
        try {
            $gz = New-Object IO.Compression.GZipStream($entrada, [IO.Compression.CompressionMode]::Decompress)
            $salida = [IO.File]::Create($parcial)
            try { $gz.CopyTo($salida) } finally { $salida.Dispose(); $gz.Dispose() }
        } finally {
            $entrada.Dispose()
        }
        if ($a.Sha256Tsv) {
            $hashTsv = (Get-FileHash -LiteralPath $parcial -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($hashTsv -ne ([string]$a.Sha256Tsv).ToLowerInvariant()) { throw ('El indice de {0} no es el esperado (sha256 {1}). No se instala.' -f $nombre, $hashTsv) }
        }
        $claves = 0
        $lector = New-Object IO.StreamReader($parcial, $script:RA_DictUtf8)
        try { while ($null -ne $lector.ReadLine()) { $claves++ } } finally { $lector.Dispose() }
        if ($claves -eq 0) { throw ('{0} no trae ningun indice. No se instala.' -f $nombre) }
        Move-Item -LiteralPath $parcial -Destination $Index.Path -Force
    } finally {
        if (Test-Path -LiteralPath $parcial) { Remove-Item -LiteralPath $parcial -Force -ErrorAction SilentlyContinue }
    }
    $marca = [ordered]@{ Desde = $Index.From; Sha256 = ([string]$Source.Sha256).ToLowerInvariant(); Version = $script:RA_DictReverseVersion; Claves = $claves; Armado = (Get-Date).ToString('yyyy-MM-dd HH:mm'); Origen = [string]$a.Url }
    Write-DictionaryMarker -Path ([IO.Path]::ChangeExtension($Index.Path, '.txt')) -Values $marca
    return $claves
}

function Read-DictionaryMarker {
    # Las lineas clave=valor de una marca de instalacion; $null si no esta.
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $marca = @{}
    foreach ($linea in [IO.File]::ReadAllLines($Path, $script:RA_DictUtf8)) {
        $i = $linea.IndexOf('=')
        if ($i -gt 0) { $marca[$linea.Substring(0, $i)] = $linea.Substring($i + 1) }
    }
    return $marca
}

function Write-DictionaryMarker {
    param(
        [string]$Path,
        [System.Collections.Specialized.OrderedDictionary]$Values
    )
    $lineas = foreach ($k in $Values.Keys) { '{0}={1}' -f $k, $Values[$k] }
    [IO.File]::WriteAllText($Path, (($lineas -join "`n") + "`n"), $script:RA_DictUtf8)
}

function Test-DictionaryPiece {
    # Si la pieza esta instalada y es la del catalogo: su carpeta tiene todos
    # los Archivos y su pieza.txt dice el mismo sha256. Si el catalogo pasa a
    # otra version (otro sha256), deja de estarlo y setup.ps1 la reemplaza.
    param(
        [hashtable]$Piece,
        [string]$DictionaryDir
    )
    $dir = Join-Path $DictionaryDir $Piece.Destino
    $marca = Read-DictionaryMarker -Path (Join-Path $dir 'pieza.txt')
    if ($null -eq $marca -or [string]$marca.Sha256 -ne ([string]$Piece.Sha256).ToLowerInvariant()) { return $false }
    foreach ($a in @($Piece.Archivos)) {
        if (-not (Test-Path -LiteralPath (Join-Path $dir $a))) { return $false }
    }
    return $true
}

function Expand-DictionaryZip {
    # Extrae un zip entrada por entrada: salta los archivos de Exclude (por
    # nombre) y rechaza las entradas que saldrian de la carpeta (un "..\" o
    # una ruta absoluta dentro del zip).
    param(
        [string]$ZipPath,
        [string]$Destination,
        [string[]]$Exclude = @()
    )
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    $base = [IO.Path]::GetFullPath($Destination).TrimEnd('\') + '\'
    $zip = [IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        foreach ($e in $zip.Entries) {
            $completa = [IO.Path]::GetFullPath([IO.Path]::Combine($base, $e.FullName.Replace('/', '\')))
            if (-not $completa.StartsWith($base, [StringComparison]::OrdinalIgnoreCase)) {
                throw ('El zip trae una ruta que sale de la carpeta: {0}' -f $e.FullName)
            }
            if (-not $e.Name) {
                New-Item -ItemType Directory -Path $completa -Force | Out-Null
                continue
            }
            if (@($Exclude) -contains $e.Name) { continue }
            $carpeta = Split-Path -Parent $completa
            if (-not (Test-Path -LiteralPath $carpeta)) { New-Item -ItemType Directory -Path $carpeta -Force | Out-Null }
            [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $completa, $true)
        }
    } finally {
        $zip.Dispose()
    }
}

function Install-DictionaryPiece {
    # Instala una pieza desde su zip ya bajado. Comprueba el sha256 (lo que no
    # coincide no se instala), extrae aparte, sin lo de Excluir, comprueba que
    # esten los Archivos y cambia la carpeta de golpe: si algo falla, lo que
    # habia queda como estaba. Deja pieza.txt con el sha256 y el origen.
    param(
        [string]$ZipPath,
        [hashtable]$Piece,
        [string]$DictionaryDir,
        [ValidatePattern('^[a-f0-9]{32}$')][string]$DownloadId = [Guid]::NewGuid().ToString('N')
    )

    $nombre = Split-Path -Leaf $ZipPath
    if ([string]$Piece.Destino -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$') { throw ('Destino no valido para {0}: {1}' -f $Piece.Id, $Piece.Destino) }
    $hash = (Get-FileHash -LiteralPath $ZipPath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($hash -ne ([string]$Piece.Sha256).ToLowerInvariant()) {
        throw ('{0} no es el archivo esperado (sha256 {1}, se esperaba {2}). No se instala.' -f $nombre, $hash, $Piece.Sha256)
    }

    if (-not (Test-Path -LiteralPath $DictionaryDir)) { New-Item -ItemType Directory -Path $DictionaryDir -Force | Out-Null }
    $trabajo = Join-Path $DictionaryDir ('_extraer_' + $DownloadId + '_' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    try {
        Expand-DictionaryZip -ZipPath $ZipPath -Destination $trabajo -Exclude ([string[]]@($Piece.Excluir))

        # El zip trae una sola carpeta (oewn2025/, wikdict-en-es/): esa es la
        # pieza. Si trae los archivos sueltos, la pieza es todo.
        $contenido = $trabajo
        $hijos = @(Get-ChildItem -LiteralPath $trabajo -Force)
        if ($hijos.Count -eq 1 -and $hijos[0].PSIsContainer) { $contenido = $hijos[0].FullName }
        foreach ($a in @($Piece.Archivos)) {
            if (-not (Test-Path -LiteralPath (Join-Path $contenido $a))) { throw ('{0} no trae {1}. No se instala.' -f $nombre, $a) }
        }
        # Con .syn (frances), sus formas quedan listas para buscar.
        if ([string]$Piece.Formato -eq 'stardict') { [void](Export-StarDictForms -Dir $contenido) }
        $marca = [ordered]@{ Id = $Piece.Id; Sha256 = $hash; Url = $Piece.Url; Instalado = (Get-Date).ToString('yyyy-MM-dd HH:mm') }
        Write-DictionaryMarker -Path (Join-Path $contenido 'pieza.txt') -Values $marca

        $destino = Join-Path $DictionaryDir $Piece.Destino
        $anterior = $destino + '.anterior'
        if (Test-Path -LiteralPath $anterior) { Remove-Item -LiteralPath $anterior -Recurse -Force }
        $apartado = $false
        if (Test-Path -LiteralPath $destino) {
            try {
                Move-Item -LiteralPath $destino -Destination $anterior -ErrorAction Stop
                $apartado = $true
            } catch {
                throw ('No pude reemplazar {0} porque algo lo esta usando ({1}). Cierra Yomika-Voice (icono de la bandeja > Salir) y vuelve a intentarlo.' -f $Piece.Destino, $_.Exception.Message)
            }
        }
        try {
            Move-Item -LiteralPath $contenido -Destination $destino -ErrorAction Stop
        } catch {
            if ($apartado -and -not (Test-Path -LiteralPath $destino)) { Move-Item -LiteralPath $anterior -Destination $destino -ErrorAction SilentlyContinue }
            throw ('No pude instalar {0}: {1}' -f $Piece.Destino, $_.Exception.Message)
        }
        if ($apartado) { Remove-Item -LiteralPath $anterior -Recurse -Force -ErrorAction SilentlyContinue }
    } finally {
        if (Test-Path -LiteralPath $trabajo) { Remove-Item -LiteralPath $trabajo -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Test-DictionaryReverseIndex {
    # Si el indice inverso esta armado con la version de hoy del diccionario
    # de origen (su sha256) y del formato del indice.
    param(
        [hashtable]$Index,
        [hashtable]$Source
    )
    if (-not (Test-Path -LiteralPath $Index.Path)) { return $false }
    $marca = Read-DictionaryMarker -Path ([IO.Path]::ChangeExtension($Index.Path, '.txt'))
    if ($null -eq $marca) { return $false }
    return ([string]$marca.Sha256 -eq ([string]$Source.Sha256).ToLowerInvariant()) -and ([string]$marca.Version -eq [string]$script:RA_DictReverseVersion)
}

function Install-DictionaryReverseIndex {
    # Arma el indice inverso de un par (es-en) con el diccionario instalado
    # de otro (en-es): primero en un .part y despues de golpe. Devuelve
    # cuantas claves escribio.
    param(
        [hashtable]$Index,
        [hashtable]$Source,
        [string]$DictionaryDir
    )
    if ([string]$Source.Formato -ne 'stardict') { throw ('El indice inverso de {0} necesita un StarDict, y {1} es {2}.' -f $Index.Pair, $Source.Id, $Source.Formato) }
    $dict = Open-StarDict -Dir (Join-Path $DictionaryDir $Source.Destino)
    $parcial = $Index.Path + '.part'
    try {
        $claves = Export-ReverseDictionaryIndex -Dict $dict -Path $parcial
        Move-Item -LiteralPath $parcial -Destination $Index.Path -Force
    } finally {
        if (Test-Path -LiteralPath $parcial) { Remove-Item -LiteralPath $parcial -Force -ErrorAction SilentlyContinue }
    }
    $marca = [ordered]@{ Desde = $Index.From; Sha256 = ([string]$Source.Sha256).ToLowerInvariant(); Version = $script:RA_DictReverseVersion; Claves = $claves; Armado = (Get-Date).ToString('yyyy-MM-dd HH:mm') }
    Write-DictionaryMarker -Path ([IO.Path]::ChangeExtension($Index.Path, '.txt')) -Values $marca
    return $claves
}

function Get-InstalledDictionary {
    # Lo que esta instalado y sirve, con la forma de Sources de
    # Find-DictionaryEntry pero sin abrir nada: Definitions y Bilingual, por
    # idioma y por par, @{ Dir; Format }; Reverse, la ruta de cada indice.
    # Una pieza a medias o de otra version no cuenta.
    param(
        [hashtable]$Catalog,
        [string]$DictionaryDir
    )
    $definiciones = @{}
    $bilingues = @{}
    $inversos = @{}
    $porPar = @{}
    foreach ($p in (Get-DictionaryPieces -Catalog $Catalog)) {
        if (-not (Test-DictionaryPiece -Piece $p -DictionaryDir $DictionaryDir)) { continue }
        $info = @{ Dir = (Join-Path $DictionaryDir $p.Destino); Format = [string]$p.Formato }
        if ($p.Rol -eq 'Definiciones') { $definiciones[$p.Lang] = $info } else { $bilingues[$p.Pair] = $info; $porPar[$p.Pair] = $p }
    }
    foreach ($i in (Get-DictionaryReverseIndexes -Catalog $Catalog -DictionaryDir $DictionaryDir)) {
        if ($porPar.ContainsKey($i.From) -and (Test-DictionaryReverseIndex -Index $i -Source $porPar[$i.From])) { $inversos[$i.Pair] = $i.Path }
    }
    return @{ Definitions = $definiciones; Bilingual = $bilingues; Reverse = $inversos }
}
