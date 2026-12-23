#
# ReadAloud.Translate.ps1
# Logica de la traduccion rapida (ADR 0016), sin procesos ni ventanas: la
# direccion, el troceo en parrafos, las peticiones a cada motor, la eleccion
# del traductor y de donde corre, la regla de memoria y la vuelta a la voz
# propia. Todo se prueba con Pester (tests\ReadAloud.Translate.Tests.ps1).
#
# Necesita lib\ReadAloud.Text.ps1 cargado antes (deteccion de idioma, frases
# y bloques).
#
# Solo ASCII: el archivo se carga tambien desde Windows PowerShell 5.1.

# --------------------------------------------------------------------------
# Catalogo de traductores conocidos.
#
# Quality es la media de los dos jueces a ciegas de la fase 0 (ADR 0016,
# escala de 1 a 5). CacheMiB es lo que ocupa su cache de contexto con 4096
# posiciones, aparte del archivo. Pattern reconoce el archivo GGUF en la
# carpeta de modelos. Un GGUF que no esta aqui no se usa: no se sabe su
# plantilla ni su calidad.
# --------------------------------------------------------------------------
$script:RA_TranslatorCatalog = @(
    @{ Id = 'bergamot';          Engine = 'bergamot'; Family = 'bergamot'; Quality = 2.455; CacheMiB = 0;   Pattern = '' }
    @{ Id = 'hymt2-1.8b';        Engine = 'llama';    Family = 'hymt2';    Quality = 3.515; CacheMiB = 256; Pattern = '^Hy-MT2-1\.8B.*\.gguf$' }
    @{ Id = 'hymt2-7b';          Engine = 'llama';    Family = 'hymt2';    Quality = 4.43;  CacheMiB = 512; Pattern = '^Hy-MT2-7B.*\.gguf$' }
    @{ Id = 'translategemma-4b'; Engine = 'llama';    Family = 'tgemma';   Quality = 4.225; CacheMiB = 256; Pattern = '^translategemma-4b.*\.gguf$' }
)

# Nota de cada voz en la misma escala que la traduccion. No se midio con
# jueces: la voz propia es la que el usuario eligio de oido, y Piper la voz
# por defecto. Con estas notas, en el equipo del ADR la prioridad Automatica
# elige la voz propia con Hy-MT2 1.8B en el procesador (7.6 frente a 6.9).
$script:RA_VoiceQuality = @{ qwen = 5.0; piper = 2.5 }

# Penalizaciones de la nota: por cada segundo hasta el primer sonido por
# encima de 1 s, y por cuanto se frena la voz (1.0 = el doble de lenta).
$script:RA_FirstSoundPenalty = 0.3
$script:RA_FirstSoundFree = 1.0
$script:RA_SlowdownPenalty = 2.0

# Tiempos medidos en la fase 0 (ADR 0016), para cuando no hay un perfil del
# equipo: segundos hasta el primer sonido (la mediana de 40, 150 y 500
# palabras) y cuanto se frena la voz. La clave es voz+traductor@donde.
$script:RA_DefaultComboMetrics = @{
    'qwen+bergamot@cpu'           = @{ FirstSound = 4.7;  Slowdown = 0.0 }
    'qwen+hymt2-1.8b@cpu'         = @{ FirstSound = 3.9;  Slowdown = 0.04 }
    'qwen+translategemma-4b@cpu'  = @{ FirstSound = 5.5;  Slowdown = 0.06 }
    'qwen+hymt2-7b@cpu'           = @{ FirstSound = 10.3; Slowdown = 1.42 }
    'piper+bergamot@cpu'          = @{ FirstSound = 1.2;  Slowdown = 0.0 }
    'piper+hymt2-1.8b@cpu'        = @{ FirstSound = 2.5;  Slowdown = 0.0 }
    'piper+hymt2-1.8b@gpu'        = @{ FirstSound = 0.6;  Slowdown = 0.0 }
    'piper+hymt2-7b@gpu'          = @{ FirstSound = 0.7;  Slowdown = 0.0 }
    'piper+translategemma-4b@gpu' = @{ FirstSound = 0.7;  Slowdown = 0.0 }
}

# Regla de memoria (ADR 0016). En la tarjeta: lo libre, menos lo que la voz
# propia toma al leer, debe cubrir el modelo, su cache, el calculo y un
# margen. En el procesador: 1.25 veces el archivo mas 1.5 GB de RAM.
$script:RA_GpuComputeMiB = 400
$script:RA_GpuMarginMiB = 600
$script:RA_RamFactor = 1.25
$script:RA_RamMarginMiB = 1536

$script:RA_LanguageNames = @{ es = 'Spanish'; en = 'English' }

function Get-TranslatorCatalog {
    return $script:RA_TranslatorCatalog
}

function Set-TranslationLanguageNames {
    # Los nombres en ingles de los idiomas nuevos (NombreIngles del catalogo,
    # Get-TranslationLanguageNames), que Hy-MT2 pide escritos enteros. El
    # espanol y el ingles ya estan.
    param([hashtable]$Names)

    if ($null -eq $Names) { return }
    foreach ($k in @($Names.Keys)) {
        $codigo = ([string]$k).Trim().ToLowerInvariant()
        if ($codigo -ne 'es' -and $codigo -ne 'en' -and [string]$Names[$k]) { $script:RA_LanguageNames[$codigo] = [string]$Names[$k] }
    }
}

# --------------------------------------------------------------------------
# Direccion y troceo.
# --------------------------------------------------------------------------

function Get-TranslationDirection {
    # A que idioma se traduce, con la misma deteccion que la lectura (un texto
    # ambiguo usa el idioma de respaldo como origen): al principal (Main); si
    # el texto ya esta en el principal, al segundo (ADR 0018). Sin Main, o sin
    # segundo, ingles -> espanol y espanol -> ingles, como en la 1.5.
    param(
        [string]$Text,
        [string]$Fallback = 'es',
        [string]$Main = '',
        [string]$Second = ''
    )

    $origen = Get-DocumentLanguage -Text $Text -Fallback $Fallback
    $destino = ''
    if ($Main) { $destino = $(if ($origen -ne $Main) { $Main } else { $Second }) }
    if (-not $destino) { $destino = $(if ($origen -eq 'es') { 'en' } else { 'es' }) }
    return @{ Source = $origen; Target = $destino }
}

function Split-TranslationParts {
    # Parte el texto en lo que se pide al traductor, bloque por bloque (un
    # parrafo, un titulo, una fila o una vineta). Cada bloque trae sus frases
    # (Sentences): el panel pone cada frase con su otra version justo debajo
    # (1.5.1).
    #
    # Con -Sentences (Bergamot) cada frase es una parte: Bergamot traduce
    # frase por frase de todos modos, asi que la traduccion es la misma y
    # cada frase siempre tiene la suya.
    #
    # Sin -Sentences (los modelos de lenguaje), por bloques, como en la 1.5.0:
    # el modelo ve el parrafo entero, que le da el contexto (de quien habla un
    # pronombre, el genero de un adjetivo). Con -FirstSentence la primera
    # frase del primer bloque va sola, para que la voz empiece pronto, y el
    # resto de ese bloque despues; un bloque mas largo que MaxChars se parte
    # entre frases. El panel parte despues la traduccion en frases
    # (Get-PartSentences).
    # Las lineas de un arbol de carpetas no se traducen.
    #
    # Devuelve Blocks (Index, Kind, Prefix, Source, PauseAfter, Translate y
    # Sentences) y Parts (Block, SentenceFrom, SentenceTo, Closes, Text,
    # First), en el orden en que se piden. SentenceFrom y SentenceTo son las
    # frases del bloque que van en la parte; Closes, si es la ultima parte de
    # su bloque (la que lleva la pausa de fin de parrafo).
    param(
        [string]$Text,
        [switch]$FirstSentence,
        [switch]$Sentences,
        [int]$MaxChars = 1200,
        [hashtable]$Pauses = $null
    )

    if ($null -eq $Pauses) { $Pauses = Get-DefaultPauses }

    $bloques = New-Object System.Collections.Generic.List[object]
    $partes = New-Object System.Collections.Generic.List[object]
    $primeraPendiente = [bool]$FirstSentence
    $indice = 0

    foreach ($b in (Split-IntoBlocks -Text $Text -Pauses $Pauses)) {
        $texto = [string]$b.Text
        $prefijo = ''
        if ($b.Kind -eq 'titulo') { $texto = $texto -replace '^#{1,6}\s+', '' }
        if ($b.Kind -eq 'vineta') {
            $m = [regex]::Match($texto, '^\s*([-*>]|[0-9]+[\.\)])\s+')
            if ($m.Success) {
                $prefijo = $m.Value.Trim()
                $texto = $texto.Substring($m.Length)
            }
        }
        $texto = $texto.Trim()
        $traducir = ($b.Kind -ne 'arbol') -and ($texto -match '\p{L}')

        $fila = @{
            Index      = $indice
            Kind       = $b.Kind
            Prefix     = $prefijo
            Source     = $texto
            PauseAfter = [double]$b.PauseAfter
            Translate  = $traducir
            Sentences  = [string[]]@()
        }
        [void]$bloques.Add($fila)

        if ($traducir) {
            $frases = [string[]](Split-IntoSentences -Text $texto).ToArray()
            # En una fila de tabla cada celda va sola: juntas, el traductor
            # las toma por una frase y las mezcla ("Plan Price" salia "Precio
            # del plan").
            $porCelda = $false
            if ($b.Kind -eq 'fila') {
                $celdas = Get-TableCells -Line $texto
                if ($celdas.Count -ge 2) {
                    $porCelda = $true
                    $frases = [string[]]@(foreach ($celda in $celdas.Cells) { (Split-IntoSentences -Text $celda).ToArray() })
                }
            }
            if ($frases.Count -eq 0) { $frases = [string[]]@($texto) }
            $fila.Sentences = $frases
            $ultima = $frases.Count - 1

            # Los grupos de frases: @(desde, hasta).
            $grupos = New-Object System.Collections.Generic.List[object]
            if ($Sentences -or $porCelda) {
                for ($k = 0; $k -le $ultima; $k++) { [void]$grupos.Add(@($k, $k)) }
            } else {
                $k = 0
                if ($primeraPendiente -and $frases.Count -gt 1) {
                    [void]$grupos.Add(@(0, 0))
                    $k = 1
                }
                $desde = $k
                $largo = 0
                for (; $k -le $ultima; $k++) {
                    $f = $frases[$k]
                    if ($k -gt $desde -and ($largo + 1 + $f.Length) -gt $MaxChars) {
                        [void]$grupos.Add(@($desde, ($k - 1)))
                        $desde = $k
                        $largo = 0
                    }
                    $largo += $(if ($largo -gt 0) { 1 + $f.Length } else { $f.Length })
                }
                if ($desde -le $ultima) { [void]$grupos.Add(@($desde, $ultima)) }
            }
            $primeraPendiente = $false

            foreach ($g in $grupos) {
                $pieza = ($frases[$g[0]..$g[1]] -join ' ')
                [void]$partes.Add(@{ Block = $indice; SentenceFrom = [int]$g[0]; SentenceTo = [int]$g[1]; Closes = ($g[1] -eq $ultima)
                                     Text = $pieza; First = ($partes.Count -eq 0) })
            }
        }

        $indice++
    }

    return @{ Blocks = $bloques; Parts = $partes }
}

function Get-TranslationPanelRange {
    # Las posiciones son relativas al bloque, aunque Pairs sea una lista global.
    param([hashtable]$Panel, [hashtable]$EventData, [switch]$Alignment)

    if (!$Panel -or $null -eq $Panel.Pairs -or $null -eq $Panel.FirstPair -or
        $EventData.Id -isnot [int] -or $EventData.Id -ne $Panel.Id) { return }
    $block = $EventData.Block
    $from = $EventData.SentenceFrom
    $to = $EventData.SentenceTo
    if ($block -isnot [int] -or $from -isnot [int] -or $to -isnot [int] -or
        $from -lt 0 -or $to -lt $from -or !$Panel.FirstPair.ContainsKey($block)) { return }
    $base = $Panel.FirstPair[$block]
    if ($to -ge ($Panel.Pairs.Count - $base)) { return }
    $first = $base + $from
    $last = $base + $to
    for ($i = $first; $i -le $last; $i++) {
        $row = $Panel.Pairs[$i]
        if ($null -eq $row -or $row.Block -ne $block) { return }
        if (!$Alignment -and $null -ne $row.PartFirst) { return }
        if ($Alignment -and ($null -eq $row.PartFirst -or $row.PartFirst -ne $first -or
            $row.PartLast -ne $last)) { return }
    }
    if ($Alignment -and ($EventData.Pairs -isnot [array] -or
        $EventData.Pairs.Count -ne $Panel.Pairs[$first].AlignmentCount)) { return }
    return @{ First=$first; Last=$last }
}

function Get-PartSentences {
    # La traduccion de una parte de varias frases (Split-TranslationParts sin
    # -Sentences), partida en Count frases para ponerlas debajo de las
    # originales. $null si no sale el mismo numero de frases (el modelo junto
    # o partio alguna): entonces el panel la muestra entera.
    param([string]$Translation, [int]$Count)

    # Con la coma la lista llega entera aunque tenga una sola frase (sin
    # ella, PowerShell la deja en un texto y [0] seria su primera letra).
    if ($Count -le 1) { return ,([string[]]@(([string]$Translation).Trim())) }
    $frases = [string[]](Split-IntoSentences -Text ((([string]$Translation) -replace '\s+', ' ').Trim())).ToArray()
    if ($frases.Count -ne $Count) { return $null }
    return ,$frases
}
# --------------------------------------------------------------------------
# Peticiones a los motores.
# --------------------------------------------------------------------------

function Get-TranslationMaxTokens {
    param([string]$Text)
    return [int][Math]::Max(64, [Math]::Floor($Text.Length * 0.8) + 64)
}

function Get-TranslationRequest {
    # Ruta y cuerpo de la peticion a llama-server para cada familia, con la
    # plantilla y el muestreo que recomienda la ficha de cada modelo.
    #  - Hy-MT2: chat con la plantilla del propio modelo (llama-server --jinja).
    #  - TranslateGemma: prompt crudo, sin <bos> (llama-server lo agrega), y
    #    <end_of_turn> como fin, porque el GGUF no lo declara.
    param(
        [string]$Family,
        [string]$Text,
        [string]$Source,
        [string]$Target,
        # Terminos del usuario presentes en el texto: @{ Source; Target }.
        [object[]]$Terms = @(),
        # 0, el primer intento. Los demas cambian la semilla y arriesgan menos:
        # con la misma peticion el modelo repite el mismo error.
        [int]$Attempt = 0
    )

    $tope = Get-TranslationMaxTokens -Text $Text
    $Terms = @($Terms | Where-Object { $null -ne $_ })
    $de = $script:RA_LanguageNames[$Source]
    $a = $script:RA_LanguageNames[$Target]

    switch ($Family) {
        'hymt2' {
            $instruccion = "Translate the following text into $a. Note that you should only output the " +
                "translated result without any additional explanation:`n`n$Text"
            if ($Terms.Count) {
                # La plantilla de terminos de la ficha del modelo.
                $lista = @($Terms | ForEach-Object { '{0} translates to {1}' -f $_.Source, $_.Target }) -join "`n"
                $instruccion = "Refer to the following translations:`n$lista`n`n$instruccion"
            }
            return @{
                Path = '/v1/chat/completions'
                Body = [ordered]@{
                    messages       = @(@{ role = 'user'; content = $instruccion })
                    stream         = $true
                    max_tokens     = $tope
                    seed           = 1234 + $Attempt
                    temperature    = $(if ($Attempt) { 0.3 } else { 0.7 })
                    top_p          = 0.6
                    top_k          = 20
                    repeat_penalty = 1.05
                }
            }
        }
        'tgemma' {
            $aviso = ''
            if ($Terms.Count) {
                $aviso = ' Use these translations: ' + (@($Terms | ForEach-Object { '"{0}" -> "{1}"' -f $_.Source, $_.Target }) -join '; ') + '.'
            }
            $prompt = "<start_of_turn>user`nYou are a professional $de ($Source) to $a ($Target) translator. Your goal is " +
                "to accurately convey the meaning and nuances of the original $de text while adhering to $a grammar, " +
                "vocabulary, and cultural sensitivities.`nProduce only the $a translation, without any additional " +
                "explanations or commentary.$aviso Please translate the following $de text into ${a}:`n`n`n$($Text.Trim())" +
                "<end_of_turn>`n<start_of_turn>model`n"
            return @{
                Path = '/completion'
                Body = [ordered]@{
                    prompt         = $prompt
                    stream         = $true
                    n_predict      = $tope
                    stop           = @('<end_of_turn>', '<start_of_turn>')
                    seed           = 1234 + $Attempt
                    temperature    = $(if ($Attempt) { 0.3 } else { 0.0 })
                    top_k          = $(if ($Attempt) { 20 } else { 1 })
                    repeat_penalty = 1.0
                }
            }
        }
        default { throw "Familia de traductor desconocida: $Family" }
    }
}

function Get-TranslationGlossary {
    param($Value)
    if ($null -eq $Value) { return }
    if (@($Value).Count -gt 32) { throw 'TranslateGlossary: maximo 32 terminos' }
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($item in $Value) {
        if ($item -isnot [string] -or [string]::IsNullOrWhiteSpace($item) -or
            $item.Length -gt 100 -or $item -match '[\x00-\x1f]') {
            throw 'TranslateGlossary: use nombres de 1 a 100 caracteres en una sola linea'
        }
        if ($seen.Add($item.Trim())) { $item.Trim() }
    }
}

function Get-TranslationTerms {
    # La lista del usuario para una direccion, como @{ Source; Target }. Una
    # linea es un nombre que no se traduce, o "termino = traduccion", que vale
    # en los dos sentidos. Que lado es de cada idioma lo dicen las palabras; si
    # no lo dicen, el resto de la lista, y si tampoco, la traduccion esta en el
    # idioma principal. Sin el idioma principal en la pareja, solo los nombres.
    param([string[]]$Glossary = @(), [string]$Source, [string]$Target, [string]$Main)
    $detect = [bool](Get-Command Get-LanguageProfile -ErrorAction SilentlyContinue)
    $total = 0
    $pairs = @(foreach ($line in $Glossary) {
        $left, $right = @($line -split '\s+=\s+', 2)
        if ([string]::IsNullOrWhiteSpace($right)) { @{ Left = $line; Right = $line; Lean = 0; Name = $true }; continue }
        if ($Main -notin $Source, $Target) { continue }
        # Positivo: la parte derecha es del idioma al que se traduce.
        $lean = 0.0
        if ($detect) {
            $a = (Get-LanguageProfile -Text $left -Languages $Source, $Target).Scores
            $b = (Get-LanguageProfile -Text $right -Languages $Source, $Target).Scores
            $lean = ([double]$a[$Source] - [double]$a[$Target]) + ([double]$b[$Target] - [double]$b[$Source])
        }
        $lean = [Math]::Sign($lean)
        $total += $lean
        @{ Left = $left.Trim(); Right = $right.Trim(); Lean = $lean; Name = $false }
    })
    foreach ($pair in $pairs) {
        if ($pair.Name) { @{ Source = $pair.Left; Target = $pair.Right }; continue }
        $lean = $pair.Lean
        if (!$lean) { $lean = [Math]::Sign($total) }
        if (!$lean) { $lean = $(if ($Target -eq $Main) { 1 } else { -1 }) }
        if ($lean -gt 0) { @{ Source = $pair.Left; Target = $pair.Right } }
        else { @{ Source = $pair.Right; Target = $pair.Left } }
    }
}

function Get-TermRegex {
    # Un nombre se busca tal cual; un termino corriente, sin mirar mayusculas.
    param([hashtable]$Term)
    $rx = '(?<!\w)' + [regex]::Escape($Term.Source) + '(?!\w)'
    if ($Term.Source -cne $Term.Target) { $rx = '(?i)' + $rx }
    return $rx
}

function Select-TranslationTerms {
    # Solo los que aparecen en el texto.
    param([object[]]$Terms = @(), [string]$Text)
    foreach ($term in $Terms) {
        if ($null -ne $term -and $Text -match ('(?-i)' + (Get-TermRegex $term))) { $term }
    }
}

function Test-TranslationTerms {
    # Cada termino del original aparece como lo quiere el usuario.
    param([string]$Text, [string]$Result, [object[]]$Terms = @())
    foreach ($term in $Terms) {
        if ($null -eq $term) { continue }
        $wanted = '(?<!\w)' + [regex]::Escape($term.Target) + '(?!\w)'
        if ($term.Source -cne $term.Target) {
            # Un termino corriente puede salir en plural.
            $wanted = '(?i)(?<!\w)' + ((($term.Target -split '\s+') | ForEach-Object { [regex]::Escape($_) + '(?:s|es)?' }) -join '\s+') + '(?!\w)'
        }
        if ([regex]::IsMatch($Text, (Get-TermRegex $term)) -and ![regex]::IsMatch($Result, $wanted)) { return $false }
    }
    return $true
}

function Repair-TermArticle {
    # La marca de Bergamot no tiene genero y el articulo sale en masculino:
    # "el solicitud de cambios" -> "la solicitud de cambios". Solo espanol.
    param([string]$Text, [object[]]$Terms = @())
    foreach ($term in $Terms) {
        $first = ($term.Target -split '\s+')[0]
        if ($term.Source -ceq $term.Target -or $first -cmatch '^\p{Lu}' -or $first -notmatch '(?:a|as|ci\u00f3n|si\u00f3n|dad|tud|umbre)$' -or
            $first -match '^(?:d\u00eda|mapa|planeta|\w+grama|\w*ema|\w*oma|clima|drama|agua|\u00e1rea|arma|aula)s?$') { continue }
        $rx = '(?<![\w])(?<art>[Ee]l|[Uu]n|[Dd]el|[Aa]l|[Ee]ste|[Ee]se|[Ll]os|[Uu]nos)(?<adj> \p{Ll}+os?)? (?=' + [regex]::Escape($term.Target) + '(?!\w))'
        $Text = [regex]::Replace($Text, $rx, [Text.RegularExpressions.MatchEvaluator]{
            param($m)
            $art = $m.Groups['art'].Value
            $new = switch ($art.ToLowerInvariant()) {
                'el' { 'la' } 'un' { 'una' } 'del' { 'de la' } 'al' { 'a la' } 'este' { 'esta' } 'ese' { 'esa' } 'los' { 'las' } 'unos' { 'unas' }
            }
            if ([char]::IsUpper($art[0])) { $new = $new.Substring(0, 1).ToUpperInvariant() + $new.Substring(1) }
            $new + ($m.Groups['adj'].Value -replace 'o(s?)$', 'a$1') + ' '
        })
    }
    return $Text
}

function ConvertTo-TermHtml {
    # Cambia cada termino por una palabra inventada dentro de una etiqueta, que
    # Bergamot copia sin traducir. Con el termino mismo dentro, reparte la
    # etiqueta entre varias palabras y salen frases rotas.
    param([string]$Text, [object[]]$Terms)
    if ($Text -match 'RAZX') { return $null }
    $plain = { param($value) $value.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;') }
    $spans = [Collections.Generic.List[object]]::new()
    foreach ($term in ($Terms | Sort-Object { $_.Source.Length } -Descending)) {
        foreach ($hit in [regex]::Matches($Text, (Get-TermRegex $term))) {
            $free = $true
            foreach ($s in $spans) { if ($hit.Index -lt $s.End -and $s.Start -lt $hit.Index + $hit.Length) { $free = $false } }
            if ($free) { $spans.Add(@{ Start = $hit.Index; End = $hit.Index + $hit.Length; Target = $term.Target }) }
        }
    }
    if ($spans.Count -eq 0 -or $spans.Count -gt 26) { return $null }
    $html = [Text.StringBuilder]::new()
    $from = 0
    $targets = [Collections.Generic.List[string]]::new()
    foreach ($s in ($spans | Sort-Object { $_.Start })) {
        [void]$html.Append((& $plain $Text.Substring($from, $s.Start - $from)))
        [void]$html.Append(('<span id="{0}">RAZX{1}</span>' -f $targets.Count, [char](65 + $targets.Count)))
        $targets.Add($s.Target)
        $from = $s.End
    }
    [void]$html.Append((& $plain $Text.Substring($from)))
    return @{ Html = $html.ToString(); Targets = $targets.ToArray() }
}

function ConvertFrom-TermHtml {
    # Pone cada termino en su lugar. $null si falta, sobra o cambio alguna
    # marca: entonces vale la traduccion corriente, que se comprueba igual.
    param([string]$Html, [string[]]$Targets)
    $rx = '<span id="(\d+)">(\s*)RAZX([A-Z])(\s*)</span>'
    $marks = [regex]::Matches($Html, $rx)
    if ($marks.Count -ne $Targets.Count) { return $null }
    $seen = @{}
    foreach ($m in $marks) {
        $id = [int]$m.Groups[1].Value
        if ($id -ge $Targets.Count -or $seen[$id] -or $m.Groups[3].Value -cne [string][char](65 + $id)) { return $null }
        $seen[$id] = $true
    }
    $out = [regex]::Replace($Html, $rx, [Text.RegularExpressions.MatchEvaluator]{
        param($m) $m.Groups[2].Value + [Net.WebUtility]::HtmlEncode($Targets[[int]$m.Groups[1].Value]) + $m.Groups[4].Value
    })
    if ($out -match '</?span\b|RAZX') { return $null }
    return [Net.WebUtility]::HtmlDecode($out)
}

function ConvertFrom-TranslationStreamLine {
    # Una linea del streaming de llama-server ("data: {...}"). Devuelve el
    # texto nuevo, si es el final y los tiempos que informa el servidor, o
    # $null si la linea no trae nada.
    param(
        [string]$Line,
        [string]$Family
    )

    $l = $Line.Trim()
    if (-not $l.StartsWith('data:')) { return $null }
    $carga = $l.Substring(5).Trim()
    if ($carga -eq '[DONE]') { return @{ Text = ''; Done = $true; Timings = $null } }

    try { $d = $carga | ConvertFrom-Json } catch { return $null }

    $texto = ''
    $fin = $false
    $incomplete = $null -ne $d.error
    if ($Family -eq 'tgemma') {
        if ($d.stopped_limit -eq $true -or $d.stop_type -eq 'limit' -or $d.truncated -eq $true) { $incomplete = $true }
        if ($null -ne $d.content) { $texto = [string]$d.content }
        if ($d.stop -eq $true) { $fin = $true }
    } else {
        foreach ($c in @($d.choices)) {
            if ($null -eq $c) { continue }
            if ($null -ne $c.delta -and $null -ne $c.delta.content) { $texto += [string]$c.delta.content }
            if ($c.finish_reason) {
                $fin = $true
                if ($c.finish_reason -ne 'stop') { $incomplete = $true }
            }
        }
    }
    return @{ Text = $texto; Done = $fin; Timings = $d.timings; Incomplete = $incomplete }
}

function ConvertTo-BergamotMessage {
    # translateLocally -p: un JSON en UTF-8 con su largo delante, en 4 bytes
    # little-endian.
    param(
        [int]$Id,
        [string]$Command,
        [hashtable]$Data
    )

    $json = ConvertTo-Json -InputObject ([ordered]@{ id = $Id; command = $Command; data = $Data }) -Compress -Depth 5
    $cuerpo = (New-Object Text.UTF8Encoding($false)).GetBytes($json)
    $largo = [BitConverter]::GetBytes([uint32]$cuerpo.Length)
    if (-not [BitConverter]::IsLittleEndian) { [Array]::Reverse($largo) }
    $mensaje = New-Object byte[] ($largo.Length + $cuerpo.Length)
    [Array]::Copy($largo, 0, $mensaje, 0, 4)
    [Array]::Copy($cuerpo, 0, $mensaje, 4, $cuerpo.Length)
    return ,$mensaje
}

function Get-BergamotTranslateData {
    param([string]$Text, [string]$Source, [string]$Target, [switch]$Html)
    return [ordered]@{ src = $Source; trg = $Target; text = $Text; html = [bool]$Html }
}

function Get-BergamotPairs {
    # Los pares instalados en translateLocally\models ('en-es', 'fr-en'...):
    # las carpetas <xx>-<yy>-base-memory con su configuracion escrita.
    param([string]$ModelsDir)

    $pares = New-Object System.Collections.Generic.List[string]
    if (-not $ModelsDir -or -not (Test-Path -LiteralPath $ModelsDir)) { return ,$pares.ToArray() }
    foreach ($d in (Get-ChildItem -LiteralPath $ModelsDir -Directory -ErrorAction SilentlyContinue | Sort-Object Name)) {
        if ($d.Name -notmatch '^([a-z]{2})-([a-z]{2})-base-memory$') { continue }
        if (-not (Test-Path -LiteralPath (Join-Path $d.FullName 'config.intgemm8bitalpha.yml'))) { continue }
        $pares.Add($Matches[1] + '-' + $Matches[2])
    }
    return ,$pares.ToArray()
}

function Get-BergamotRoute {
    # Los pasos (Source, Target) para traducir con Bergamot de un idioma a
    # otro: el par directo o, si no lo hay, por el ingles (fr -> en -> es).
    # Sin saber que pares hay (Pairs vacio), directo, como en la 1.5. Ningun
    # paso: no se puede. Devuelve una lista (usar .Count; no envolver en @()).
    param([string]$Source, [string]$Target, [string[]]$Pairs = @())

    $de = ([string]$Source).ToLowerInvariant()
    $a = ([string]$Target).ToLowerInvariant()
    $pasos = New-Object System.Collections.Generic.List[object]
    $hay = @($Pairs | Where-Object { $_ })
    if ($hay.Count -eq 0 -or $hay -contains "$de-$a") {
        $pasos.Add(@{ Source = $de; Target = $a })
    } elseif ($de -ne 'en' -and $a -ne 'en' -and $hay -contains "$de-en" -and $hay -contains "en-$a") {
        $pasos.Add(@{ Source = $de; Target = 'en' })
        $pasos.Add(@{ Source = 'en'; Target = $a })
    }
    return ,$pasos.ToArray()
}

# --------------------------------------------------------------------------
# "play" de un audio (1.6.1).
#
# Bergamot traduce frase por frase y sin contexto: en "The first sentence
# plays right away" decia "se juega" y en "He played the message", "toco".
# Medido el 15 dic con 41 frases de audio: 12 asi. Solo se cambia cuando lo
# que se reproduce se nombra junto al verbo (Get-PlaybackMatchCount) y en todos
# los "play" del texto; ante la duda, la traduccion queda como llego. Hy-MT2
# no dijo "jugar" ni "tocar" en ninguna de las 16 que se le pasaron.
# --------------------------------------------------------------------------

$script:RA_PlayVerb = 'play(?:s|ed|ing)?'
$script:RA_PlaySpoken = 'audios?|sounds?|sentences?|phrases?|paragraphs?|words?|texts?|messages?|recordings?|podcasts?|episodes?|audiobooks?|chapters?|videos?|clips?|files?|playlists?|voices?|voicemails?'
$script:RA_PlayMusic = 'songs?|tracks?|music|tunes?|melod(?:y|ies)|albums?'
# Lo que puede ir despues sin que cambie lo que se reproduce ("plays a word
# game" y "plays a voice teacher" no pasan).
$script:RA_PlayAfter = '(?=\s*(?:[^\w\s]|$)|\s+(?:to|for|in|on|at|from|of|by|with|without|when|while|until|before|after|during|again|back|right|immediately|automatically|normally|correctly|slowly|separately|aloud|twice|once|one|two|three|four|five|several|many|every|each|now|next|first|too|and|or|but|as|if|that|which|is|are|was|were|takes?|you|we|they|i|it|over|through|not)\b)'

function Get-PlaybackMatchCount {
    # Cuantos "play" de un texto en ingles reproducen una de las cosas de
    # Things: la cosa es el sujeto ("the audio plays") o el objeto ("play the
    # next sentence"). Con SubjectOnly, solo los del sujeto.
    param([string]$Text, [string]$Things, [switch]$SubjectOnly)

    $cosa = '(?:(?:' + $Things + ')\s+){0,2}(?:' + $Things + ')'
    # "The kids in the video play": el video no es quien se reproduce.
    $sujeto = '(?<!\b(?:in|on|of|from|with|at|by|near|inside|during|about)\s+(?:(?:the|a|an|this|that|these|those|my|your|his|her|its|our|their)\s+)?(?:\w+\s+)?)\b' + $cosa +
        '\s+(?:(?:that|which|is|are|was|were|will|would|can|could|should|may|might|must|to|has|have|had|been|be|does|do|did|not|then|also|now|still|always|never|only|just|automatically|starts?|started|begins?|began|keeps?|kept|stops?|stopped)\s+){0,4}' +
        $script:RA_PlayVerb + '\b' + $script:RA_PlayAfter
    $objeto = '\b' + $script:RA_PlayVerb + '\s+(?:back\s+)?(?:(?:the|a|an|this|that|these|those|each|every|all|any|some|no|my|your|his|her|its|our|their|next|previous|first|second|last|whole|same|current|new|short|long|selected|saved|entire|full|only)\s+){0,4}' +
        $cosa + '\b' + $script:RA_PlayAfter
    # "Select a word and the app plays it": la cosa se nombro antes.
    $pronombre = '(?<=\b(?:' + $Things + ')\b[^.!?]*)\b' + $script:RA_PlayVerb + '\s+(?:it|them)\b' + $script:RA_PlayAfter
    # Un mismo "play" puede cumplir varias formas: se cuenta por su sitio.
    $sitios = New-Object System.Collections.Generic.HashSet[int]
    foreach ($patron in $(if ($SubjectOnly) { , $sujeto } else { $sujeto, $objeto, $pronombre })) {
        foreach ($m in [regex]::Matches($Text, $patron, 'IgnoreCase')) {
            $v = [regex]::Matches($m.Value, '\b' + $script:RA_PlayVerb + '\b', 'IgnoreCase')
            if ($v.Count -gt 0) { [void]$sitios.Add($m.Index + $v[0].Index) }
        }
    }
    return $sitios.Count
}

function Repair-PlaySense {
    # La traduccion al espanol de un texto en ingles, con "reproducir" donde
    # el traductor basico puso "jugar" (o "tocar", si no es musica) y lo que
    # se reproduce es un audio. Vale tambien para un texto con etiquetas.
    param([string]$Source, [string]$Translation)

    if ($Source -notmatch ('(?i)\b' + $script:RA_PlayVerb + '\b')) { return $Translation }
    $fuente = ($Source -replace '<[^>]+>', ' ') -replace '\s+', ' '
    $veces = [regex]::Matches($fuente, '\b' + $script:RA_PlayVerb + '\b', 'IgnoreCase').Count
    if ((Get-PlaybackMatchCount -Text $fuente -Things ($script:RA_PlaySpoken + '|' + $script:RA_PlayMusic)) -ne $veces) { return $Translation }
    $hablado = ((Get-PlaybackMatchCount -Text $fuente -Things $script:RA_PlaySpoken) -eq $veces)

    $a = [string][char]0x00E1; $e = [string][char]0x00E9; $i = [string][char]0x00ED; $o = [string][char]0x00F3
    # Las terminaciones de jugar y tocar, y la forma de reproducir.
    $formas = @{
        'ar' = 'reproducir'; 'arse' = 'reproducirse'; 'arlo' = 'reproducirlo'; 'arla' = 'reproducirla'; 'arlos' = 'reproducirlos'; 'arlas' = 'reproducirlas'
        'ando' = 'reproduciendo'; ($a + 'ndose') = ('reproduci' + $e + 'ndose'); 'ado' = 'reproducido'; 'ada' = 'reproducida'; 'ados' = 'reproducidos'; 'adas' = 'reproducidas'
        'a' = 'reproduce'; 'as' = 'reproduces'; 'an' = 'reproducen'; 'amos' = 'reproducimos'
        $o = 'reprodujo'; 'aron' = 'reprodujeron'; 'aba' = ('reproduc' + $i + 'a'); 'aban' = ('reproduc' + $i + 'an')
        ('ar' + $a) = ('reproducir' + $a); ('ar' + $a + 'n') = ('reproducir' + $a + 'n'); ('ar' + $i + 'a') = ('reproducir' + $i + 'a'); ('ar' + $i + 'an') = ('reproducir' + $i + 'an')
        ('u' + $e) = 'reproduje'; 'ue' = 'reproduzca'; 'uen' = 'reproduzcan'; 'ues' = 'reproduzcas'
    }
    $raices = $(if ($hablado) { 'jue?g|toc|toq' } else { 'jue?g' })
    $cambiar = {
        param($m)
        $fin = $m.Groups[2].Value.ToLowerInvariant()
        $nueva = $formas[$fin]
        if (-not $nueva) { return $m.Value }
        if ([char]::IsUpper($m.Value[0])) { $nueva = $nueva.Substring(0, 1).ToUpperInvariant() + $nueva.Substring(1) }
        return $nueva
    }
    $patron = '\b(' + $raices + ')(\p{L}+)\b'
    $malas = @([regex]::Matches($Translation, $patron, 'IgnoreCase') | Where-Object { $formas.ContainsKey($_.Groups[2].Value.ToLowerInvariant()) })
    if ($malas.Count -eq 0) { return $Translation }
    # Un verbo en espanol por cada "play": si sobran, alguno no viene de ahi
    # ("Touch the screen and the audio plays": toca la pantalla).
    $buenas = [regex]::Matches($Translation, '\b(?:reprodu[cjz]|son[ao]|suen)\p{L}*', 'IgnoreCase').Count
    if ($malas.Count + $buenas -gt $veces) { return $Translation }
    # Con un juego o un instrumento cerca, "play" puede ser jugar o tocar.
    if ($fuente -match '(?i)\b(?:touch|tap|knock|ring|games?|gam(?:e|bl)|piano|guitar|violin|drum|flute|trumpet|cello|keyboard|instrument|band|orchestra)') { return $Translation }

    $texto = [regex]::Replace($Translation, $patron, $cambiar, 'IgnoreCase')
    # "The message is playing": el mensaje no reproduce, se reproduce.
    if ((Get-PlaybackMatchCount -Text $fuente -Things ($script:RA_PlaySpoken + '|' + $script:RA_PlayMusic) -SubjectOnly) -eq $veces -and
        $Translation -notmatch '(?i)\bse\s+(?:<[^>]*>\s*)*(?:\p{L}+\s+){0,3}(?:jue?g|toc|toq)') {
        $texto = [regex]::Replace($texto, '\b((?:est|sigu|segu|contin)\p{L}+\s+reproduciendo|reproduc(?:e|en|' + $i + 'a|' + $i + 'an|ir' + $a + '|ir' + $a + 'n)|reprodujo|reprodujeron)\b', 'se $1', 'IgnoreCase')
        $texto = [regex]::Replace($texto, '\breproducir\b', 'reproducirse', 'IgnoreCase')
    }
    return $texto
}

# --------------------------------------------------------------------------
# Traductores instalados.
#
# Todo vive en read_aloud_piper\traduccion, fuera del repositorio:
#   translateLocally\translateLocally.exe y su carpeta models (Bergamot)
#   llama\llama-server.exe (la version Vulkan de llama.cpp)
#   modelos\*.gguf
# --------------------------------------------------------------------------

function Get-InstalledTranslators {
    # Los traductores del catalogo que estan instalados, con el tamano real de
    # sus archivos (FileMiB) y su ruta. Un GGUF sin llama-server no sirve.
    param([string]$TranslateDir)

    $lista = New-Object System.Collections.Generic.List[object]
    if (-not $TranslateDir -or -not (Test-Path -LiteralPath $TranslateDir)) { return @() }

    $tl = Join-Path $TranslateDir 'translateLocally'
    $tlExe = Join-Path $tl 'translateLocally.exe'
    $tlModelos = Join-Path $tl 'models'
    if ((Test-Path -LiteralPath $tlExe) -and (Test-Path -LiteralPath $tlModelos)) {
        $bytes = (Get-ChildItem -LiteralPath $tl -Recurse -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
        $t = @{} + @($script:RA_TranslatorCatalog | Where-Object { $_.Id -eq 'bergamot' })[0]
        $t.Path = $tlExe
        $t.FileMiB = [Math]::Ceiling([double]$bytes / 1MB)
        $t.Pairs = Get-BergamotPairs -ModelsDir $tlModelos
        [void]$lista.Add($t)
    }

    $servidor = Join-Path $TranslateDir 'llama\llama-server.exe'
    $modelos = Join-Path $TranslateDir 'modelos'
    if ((Test-Path -LiteralPath $servidor) -and (Test-Path -LiteralPath $modelos)) {
        foreach ($f in (Get-ChildItem -LiteralPath $modelos -Filter '*.gguf' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
            foreach ($c in $script:RA_TranslatorCatalog) {
                if ($c.Pattern -eq '' -or $f.Name -notmatch $c.Pattern) { continue }
                if (@($lista | Where-Object { $_.Id -eq $c.Id }).Count -gt 0) { break }
                $t = @{} + $c
                $t.Path = $f.FullName
                $t.Server = $servidor
                $t.FileMiB = [Math]::Ceiling([double]$f.Length / 1MB)
                [void]$lista.Add($t)
                break
            }
        }
    }

    return $lista.ToArray()
}

# --------------------------------------------------------------------------
# Eleccion del traductor, de donde corre y de la voz.
#
# Una combinacion es una voz (qwen, la voz propia, o piper) con un traductor
# en un lugar (cpu o gpu): "qwen+hymt2-1.8b@cpu". Cada una tiene una nota:
# la calidad de la traduccion mas la de la voz, menos lo que tarda el primer
# sonido y lo que se frena la voz. Entre las que caben en la memoria, gana la
# de mejor nota, dentro de lo que permitan la calidad, la prioridad de la
# tarjeta y la seccion avanzada de los ajustes.
# --------------------------------------------------------------------------

function Get-TranslatorThreads {
    # min(4, nucleos fisicos / 2): con 8 hilos la voz propia va un 130 % mas
    # lenta; con 4, un 4 % (ADR 0016).
    param([int]$PhysicalCores)
    return [int][Math]::Max(1, [Math]::Min(4, [Math]::Floor($PhysicalCores / 2)))
}

function Get-ComboId {
    param([string]$Voice, [string]$Translator, [string]$Where)
    return ('{0}+{1}@{2}' -f $Voice, $Translator, $Where)
}

function Get-ComboMetrics {
    # Segundos hasta el primer sonido y cuanto se frena la voz. Primero el
    # perfil de este equipo (runtime\perfil_equipo.json), despues las medidas
    # del ADR 0016 y, si la combinacion no se midio, una estimacion.
    param(
        [string]$Voice,
        [hashtable]$Translator,
        [string]$Where,
        $Perfil = $null
    )

    $id = Get-ComboId -Voice $Voice -Translator $Translator.Id -Where $Where

    if ($null -ne $Perfil) {
        $m = $null
        try { $m = $Perfil.combinaciones.$id } catch { $m = $null }
        if ($null -ne $m -and $null -ne $m.primer_sonido_s) {
            $freno = 0.0
            if ($null -ne $m.freno_voz) { $freno = [double]$m.freno_voz }
            return @{ FirstSound = [double]$m.primer_sonido_s; Slowdown = $freno; Source = 'perfil' }
        }
    }

    if ($script:RA_DefaultComboMetrics.ContainsKey($id)) {
        $d = $script:RA_DefaultComboMetrics[$id]
        return @{ FirstSound = [double]$d.FirstSound; Slowdown = [double]$d.Slowdown; Source = 'adr' }
    }

    # Sin medida: el primer sonido de la voz (3.1 s la propia) mas lo que
    # tarda la primera frase en traducirse, que en el procesador crece con el
    # tamano del modelo.
    $voz = 0.5
    if ($Voice -eq 'qwen') { $voz = 3.1 }
    $traductor = 0.5
    $freno = 0.0
    if ($Translator.Engine -eq 'llama') {
        if ($Where -eq 'gpu') {
            $traductor = 0.3
        } else {
            $traductor = 1.0 + ([double]$Translator.FileMiB / 1024)
            if ($Voice -eq 'qwen') { $freno = 0.05 }
        }
    }
    return @{ FirstSound = $voz + $traductor; Slowdown = $freno; Source = 'estimado' }
}

function Get-ComboScore {
    param([double]$Quality, [string]$Voice, [double]$FirstSound, [double]$Slowdown)
    $espera = [Math]::Max(0.0, $FirstSound - $script:RA_FirstSoundFree)
    return $Quality + $script:RA_VoiceQuality[$Voice] - ($script:RA_FirstSoundPenalty * $espera) - ($script:RA_SlowdownPenalty * $Slowdown)
}

function New-VoiceState {
    # Lo que la eleccion necesita saber de la voz propia. Las cifras por
    # defecto son las del ADR 0016: 5.0 GB en la tarjeta en reposo, 1.4 GB mas
    # al leer, y unos 2.3 GB de RAM.
    param(
        [bool]$Available = $false,
        [bool]$Loaded = $false,
        [double]$ResidentMiB = 5120,
        [double]$ReadingMiB = 1434,
        [double]$RamMiB = 2355
    )
    return @{
        QwenAvailable   = $Available
        QwenLoaded      = $Loaded
        QwenResidentMiB = $ResidentMiB
        QwenReadingMiB  = $ReadingMiB
        QwenRamMiB      = $RamMiB
    }
}

function Test-TranslatorFits {
    # La regla de memoria del ADR 0016, antes de cargar un traductor.
    #  - En la tarjeta: lo libre (nvidia-smi), menos lo que la voz propia toma
    #    al leer, igual o mayor que el modelo, su cache, 400 MiB de calculo y
    #    600 MiB de margen. Si la voz propia aun no esta cargada pero va a
    #    leer, tambien se descuenta lo que ocupa en reposo; si va a ceder la
    #    tarjeta, lo suyo cuenta como libre.
    #  - En el procesador: la RAM disponible igual o mayor que 1.25 veces el
    #    archivo mas 1.5 GB (y lo que tomara la voz propia si aun no carga).
    # Devuelve Fits, NeedMiB, HaveMiB y Reason (vacia si cabe).
    param(
        [hashtable]$Translator,
        [string]$Where,
        [hashtable]$Device,
        [hashtable]$Voice,
        [string]$VoiceName = 'piper'
    )

    # Kind: 'nogpu', 'busy' o 'room' si no cabe.
    $r = @{ Fits = $false; NeedMiB = 0.0; HaveMiB = 0.0; Reason = ''; Kind = '' }
    $usaQwen = ($VoiceName -eq 'qwen') -and $Voice.QwenAvailable

    if ($Where -eq 'gpu') {
        if ($null -eq $Device.GpuFreeMiB -or [double]$Device.GpuFreeMiB -lt 0) { $r.Reason = 'no hay tarjeta NVIDIA'; $r.Kind = 'nogpu'; return $r }
        if ($Device.GpuBusy) { $r.Reason = 'la tarjeta esta ocupada por otro programa'; $r.Kind = 'busy'; return $r }
        $tiene = [double]$Device.GpuFreeMiB
        if ($usaQwen) {
            $tiene -= [double]$Voice.QwenReadingMiB
            if (-not $Voice.QwenLoaded) { $tiene -= [double]$Voice.QwenResidentMiB }
        } elseif ($Voice.QwenAvailable -and $Voice.QwenLoaded) {
            # Lo que devuelve la voz no puede ser mas de lo que hay en uso.
            $suelta = [double]$Voice.QwenResidentMiB
            if ($null -ne $Device.GpuUsedMiB) { $suelta = [Math]::Min($suelta, [double]$Device.GpuUsedMiB) }
            $tiene += $suelta
        }
        $necesita = [double]$Translator.FileMiB + [double]$Translator.CacheMiB + $script:RA_GpuComputeMiB + $script:RA_GpuMarginMiB
    } else {
        $tiene = [double]$Device.RamAvailableMiB
        if ($usaQwen -and -not $Voice.QwenLoaded) { $tiene -= [double]$Voice.QwenRamMiB }
        $necesita = [Math]::Ceiling($script:RA_RamFactor * [double]$Translator.FileMiB) + $script:RA_RamMarginMiB
    }

    $r.NeedMiB = $necesita
    $r.HaveMiB = $tiene
    $r.Fits = ($tiene -ge $necesita)
    if (-not $r.Fits) {
        $r.Kind = 'room'
        $lugar = 'la tarjeta'
        if ($Where -ne 'gpu') { $lugar = 'la RAM' }
        # Lo que toma la voz propia puede dejar el saldo por debajo de cero:
        # "y hay -4,524" confunde, asi que se dice que no queda nada.
        if ($tiene -lt 0) {
            $r.Reason = ('en {0} necesita {1:N0} MiB y no queda nada libre' -f $lugar, $necesita)
        } else {
            $r.Reason = ('en {0} necesita {1:N0} MiB y hay {2:N0}' -f $lugar, $necesita, $tiene)
        }
    }
    return $r
}

function Select-TranslationCombo {
    # Elige la combinacion para la proxima traduccion.
    #
    # Options: Quality ('auto', 'basic' o 'high'), Priority ('auto', 'voice' o
    # 'translation'; solo cuenta si hay voz propia), Model ('' o el Id de un
    # traductor) y Where ('auto', 'cpu' o 'gpu'). Device: RamAvailableMiB,
    # GpuFreeMiB (-1 sin NVIDIA), GpuBusy y PhysicalCores. Loaded es la
    # combinacion que ya esta cargada: esa cabe sin comprobarla.
    #
    # Devuelve Combo (o $null si no hay traductor), Candidates y Notes, lo que
    # se anota en daemon.log: por que no cupo algo mejor.
    param(
        [object[]]$Translators,
        [hashtable]$Device,
        [hashtable]$Voice,
        [hashtable]$Options,
        $Perfil = $null,
        [string]$Loaded = ''
    )

    $calidad = 'auto'; $prioridad = 'auto'; $modelo = ''; $donde = 'auto'
    if ($Options) {
        if ($Options.Quality) { $calidad = [string]$Options.Quality }
        if ($Options.Priority) { $prioridad = [string]$Options.Priority }
        if ($Options.Model) { $modelo = [string]$Options.Model }
        if ($Options.Where) { $donde = [string]$Options.Where }
    }
    if (-not $Voice) { $Voice = New-VoiceState }
    $conQwen = [bool]$Voice.QwenAvailable

    $voces = @('piper')
    if ($conQwen) { $voces = @('qwen', 'piper') }
    $hilos = Get-TranslatorThreads -PhysicalCores ([int]$Device.PhysicalCores)

    $todos = New-Object System.Collections.Generic.List[object]
    foreach ($t in @($Translators)) {
        if ($null -eq $t) { continue }
        $lugares = @('cpu')
        if ($t.Engine -eq 'llama') { $lugares = @('cpu', 'gpu') }
        foreach ($v in $voces) {
            foreach ($w in $lugares) {
                # Soltar la voz propia solo tiene sentido para dejarle la
                # tarjeta al traductor.
                if ($conQwen -and $v -eq 'piper' -and $w -ne 'gpu') { continue }

                $id = Get-ComboId -Voice $v -Translator $t.Id -Where $w
                $m = Get-ComboMetrics -Voice $v -Translator $t -Where $w -Perfil $Perfil
                if ($id -eq $Loaded) {
                    $cabe = @{ Fits = $true; NeedMiB = 0.0; HaveMiB = 0.0; Reason = '' }
                } else {
                    $cabe = Test-TranslatorFits -Translator $t -Where $w -Device $Device -Voice $Voice -VoiceName $v
                }

                $permitido = $true
                if ($calidad -eq 'basic' -and $t.Engine -ne 'bergamot') { $permitido = $false }
                if ($calidad -eq 'high' -and $t.Engine -ne 'llama') { $permitido = $false }
                if ($t.Engine -eq 'llama' -and $modelo -ne '' -and $t.Id -ne $modelo) { $permitido = $false }
                if ($t.Engine -eq 'llama' -and $donde -ne 'auto' -and $w -ne $donde) { $permitido = $false }
                if ($conQwen -and $prioridad -eq 'voice' -and $v -ne 'qwen') { $permitido = $false }
                # Un solo modelo pesado en la tarjeta (perfil Equilibrado).
                if ($Options -and $Options.SingleOwner -and $v -eq 'qwen' -and $w -eq 'gpu') { $permitido = $false }

                [void]$todos.Add(@{
                    Id         = $id
                    Voice      = $v
                    Translator = $t
                    Where      = $w
                    Threads    = $hilos
                    Score      = (Get-ComboScore -Quality $t.Quality -Voice $v -FirstSound $m.FirstSound -Slowdown $m.Slowdown)
                    Metrics    = $m
                    Fits       = [bool]$cabe.Fits
                    Reason     = $cabe.Reason
                    Kind       = $cabe.Kind
                    NeedMiB    = $cabe.NeedMiB
                    HaveMiB    = $cabe.HaveMiB
                    Allowed    = $permitido
                })
            }
        }
    }

    $notas = New-Object System.Collections.Generic.List[string]
    $ordenar = {
        param($Lista)
        return @($Lista | Sort-Object -Property @{ Expression = { $_.Score }; Descending = $true }, @{ Expression = { [double]$_.Translator.FileMiB }; Descending = $false })
    }

    $permitidos = @($todos | Where-Object { $_.Allowed })
    $elegibles = @($permitidos | Where-Object { $_.Fits })

    if ($conQwen -and $prioridad -eq 'translation') {
        $sinVoz = @($elegibles | Where-Object { $_.Voice -eq 'piper' })
        if ($sinVoz.Count -gt 0) {
            $elegibles = $sinVoz
        } elseif ($elegibles.Count -gt 0) {
            [void]$notas.Add('Prioridad de traduccion: ningun traductor cabe en la tarjeta; se traduce junto a la voz propia.')
        }
    }

    if ($Options -and $Options.BestTranslator) {
        # Perfil Maximo: primero la calidad de la traduccion y, entre las
        # combinaciones de ese traductor, la de mejor nota. Sin las que hacen
        # esperar a mitad de la lectura (el 7B en el procesador).
        $seguidos = @($elegibles | Where-Object { [double]$_.Metrics.Slowdown -le 0.25 })
        if ($seguidos.Count -gt 0) {
            $tope = [double](($seguidos | ForEach-Object { [double]$_.Translator.Quality } | Measure-Object -Maximum).Maximum)
            $elegibles = @($seguidos | Where-Object { [double]$_.Translator.Quality -eq $tope })
        }
    }

    $elegido = $null
    if ($elegibles.Count -gt 0) {
        $elegido = @(& $ordenar $elegibles)[0]
    } else {
        # Nada de lo permitido cabe: Bergamot ocupa poco y sirve de ultimo
        # recurso, aunque la calidad pidiera la alta.
        $basicos = @($todos | Where-Object { $_.Translator.Engine -eq 'bergamot' -and ($_.Voice -eq 'qwen' -or -not $conQwen) })
        if ($basicos.Count -gt 0) {
            $elegido = $basicos[0]
            [void]$notas.Add('Ningun traductor elegido cabe en la memoria: se usa el basico (Bergamot).')
        } elseif ($permitidos.Count -gt 0) {
            [void]$notas.Add('Ningun traductor cabe en la memoria y no esta instalado el basico.')
        } else {
            [void]$notas.Add('No hay ningun traductor instalado que se pueda usar con estos ajustes.')
        }
    }

    if ($null -ne $elegido) {
        foreach ($c in @(& $ordenar $permitidos)) {
            if ($c.Score -le $elegido.Score) { break }
            if (-not $c.Fits) { [void]$notas.Add(('No cabe {0}: {1}.' -f $c.Id, $c.Reason)) }
        }
    }

    return @{ Combo = $elegido; Candidates = $todos; Notes = $notas }
}

function Get-TranslationPreview {
    # Para explicar la eleccion en Ajustes, sin textos: con que se traduciria
    # (Id, Voice, Where, Engine) y Blocked, el mejor traductor de mas calidad
    # que no cabe, con su motivo (Kind) y las cifras.
    param([hashtable]$Selection)

    $c = $Selection.Combo
    $r = @{ Id = ''; Voice = ''; Where = ''; Engine = ''; Blocked = $null }
    if ($null -ne $c) { $r.Id = [string]$c.Translator.Id; $r.Voice = [string]$c.Voice; $r.Where = [string]$c.Where; $r.Engine = [string]$c.Translator.Engine }
    $mejor = @($Selection.Candidates | Where-Object { $_.Allowed -and -not $_.Fits -and ($null -eq $c -or [double]$_.Translator.Quality -gt [double]$c.Translator.Quality) } |
            Sort-Object { [double]$_.Score } -Descending) | Select-Object -First 1
    if ($null -ne $mejor) {
        $r.Blocked = @{ Id = [string]$mejor.Translator.Id; Where = [string]$mejor.Where; Kind = [string]$mejor.Kind; NeedMiB = [double]$mejor.NeedMiB; HaveMiB = [double]$mejor.HaveMiB }
    }
    return $r
}

function Test-PriorityChoiceNeeded {
    # La prioridad de la tarjeta solo aparece en los ajustes cuando hay voz
    # propia y el mejor traductor instalado no cabe a su lado, ni en la
    # tarjeta ni en el procesador.
    param(
        [object[]]$Translators,
        [hashtable]$Device,
        [hashtable]$Voice
    )

    if (-not $Voice -or -not $Voice.QwenAvailable) { return $false }
    $mejor = @($Translators | Where-Object { $null -ne $_ } | Sort-Object -Property @{ Expression = { $_.Quality }; Descending = $true })
    if ($mejor.Count -eq 0) { return $false }
    $t = $mejor[0]
    $lugares = @('cpu')
    if ($t.Engine -eq 'llama') { $lugares = @('cpu', 'gpu') }
    foreach ($w in $lugares) {
        if ((Test-TranslatorFits -Translator $t -Where $w -Device $Device -Voice $Voice -VoiceName 'qwen').Fits) { return $false }
    }
    return $true
}

# --------------------------------------------------------------------------
# Vuelta a la voz propia.
# --------------------------------------------------------------------------

function Get-VoiceReturnState {
    # Si la voz propia cedio la tarjeta al traductor, cuando vuelve.
    #  - Con la prioridad Traduccion o Automatica y "Volver sola a la voz
    #    propia" activada, tras Minutes sin traducir.
    #  - Con la prioridad Voz propia, enseguida (se acaba de cambiar).
    #  - Con Unused, en cuanto se pueda: el traductor al que le cedio la
    #    tarjeta se cerro por un fallo y nadie la esta usando.
    #  - Nunca a mitad de una lectura: espera a que termine.
    # Devuelve Due (volver ya), Active (hay una cuenta atras) y SecondsLeft.
    param(
        [bool]$VoiceYielded,
        [string]$Priority = 'auto',
        [bool]$AutoReturn = $true,
        [double]$Minutes = 15,
        [DateTime]$LastTranslation,
        [DateTime]$Now,
        [bool]$Reading = $false,
        [bool]$Unused = $false
    )

    $r = @{ Due = $false; Active = $false; SecondsLeft = -1.0 }
    if (-not $VoiceYielded) { return $r }

    if ($Priority -eq 'voice' -or $Unused) {
        $r.SecondsLeft = 0.0
        $r.Due = -not $Reading
        return $r
    }
    if (-not $AutoReturn) { return $r }
    if ($Priority -ne 'translation' -and $Priority -ne 'auto') { return $r }

    $r.Active = $true
    $quedan = ([Math]::Max(1.0, $Minutes) * 60.0) - ($Now - $LastTranslation).TotalSeconds
    $r.SecondsLeft = [Math]::Max(0.0, $quedan)
    $r.Due = ($quedan -le 0) -and (-not $Reading)
    return $r
}

# --------------------------------------------------------------------------
# Los traductores en el proceso residente: los argumentos de llama-server, la
# memoria de la tarjeta, que abrir o cerrar para cada combinacion, cuando
# cede la tarjeta y el texto traducido entero.
# --------------------------------------------------------------------------

# El traductor en la tarjeta la cede como la voz propia (lib\servidor_qwen.py):
# si tras un minuto sin traducir otro programa usa 1.5 GB mas que al cargar.
$script:RA_YieldQuietSeconds = 60
$script:RA_YieldOthersMiB = 1536

function ConvertFrom-VulkanDeviceList {
    # La salida de "llama-server --list-devices", con lineas como
    # "  Vulkan0: NVIDIA GeForce RTX ... (8151 MiB, 7000 MiB free)". Devuelve
    # el nombre del dispositivo de la NVIDIA, o '' si no hay. Sin fijarlo, la
    # version Vulkan reparte las capas con los graficos integrados, que van
    # cuatro veces mas lentos que el procesador. Con varias NVIDIA, la de Gpu
    # (Get-SelectedGpu), por el nombre: en Vulkan van en otro orden. Si hay dos
    # iguales no se sabe cual es, y no se usa ninguna.
    param([string[]]$Lines, $Gpu = $null)

    $nvidia = @(foreach ($l in @($Lines)) {
        $m = [regex]::Match([string]$l, '^\s*(Vulkan\d+)\s*:\s*(.*?)\s*(\(\d+ MiB.*)?$')
        if ($m.Success -and $m.Groups[2].Value -match 'NVIDIA') { @{ Id = $m.Groups[1].Value; Name = $m.Groups[2].Value } }
    })
    if ($null -ne $Gpu -and $Gpu.Count -gt 1) {
        $nvidia = @($nvidia | Where-Object { $_.Name -eq $Gpu.Name })
        if ($nvidia.Count -ne 1) { return '' }
    }
    if ($nvidia.Count -eq 0) { return '' }
    return $nvidia[0].Id
}

function ConvertFrom-NvidiaSmiMemory {
    # Las lineas de "nvidia-smi --query-gpu=memory.free,memory.used,memory.total
    # --format=csv,noheader,nounits", en MiB. Se piden de una sola tarjeta; si
    # llegan varias, la de menos libre, para no contar con la de otra. Sin ninguna linea valida, FreeMiB es -1 (no hay NVIDIA).
    param([string[]]$Lines)

    $invariante = [Globalization.CultureInfo]::InvariantCulture
    $r = @{ FreeMiB = -1.0; UsedMiB = 0.0; TotalMiB = 0.0 }
    foreach ($l in @($Lines)) {
        $c = @(([string]$l).Split(',') | ForEach-Object { $_.Trim() })
        if ($c.Count -lt 3) { continue }
        $v = @(0.0, 0.0, 0.0)
        $ok = $true
        for ($i = 0; $i -lt 3; $i++) {
            $n = 0.0
            if (-not [double]::TryParse($c[$i], [Globalization.NumberStyles]::Float, $invariante, [ref]$n)) { $ok = $false; break }
            $v[$i] = $n
        }
        if ($ok -and ($r.FreeMiB -lt 0 -or $v[0] -lt $r.FreeMiB)) { $r = @{ FreeMiB = $v[0]; UsedMiB = $v[1]; TotalMiB = $v[2] } }
    }
    return $r
}

function Get-LlamaServerArgs {
    # Los argumentos de llama-server para un traductor (ADR 0016):
    #  - en el procesador, --device none y los hilos de Get-TranslatorThreads;
    #  - en la tarjeta, todas las capas en la NVIDIA (su dispositivo Vulkan) y
    #    sin mapear el archivo, que si no se queda tambien en la RAM;
    #  - --fit off, porque la regla de memoria ya decidio que cabe;
    #  - 4096 posiciones y una sola ranura;
    #  - --cache-ram 0: la cache de prompts en la RAM llega a 8 GB por defecto;
    #  - --jinja para Hy-MT2, que usa la plantilla del propio modelo;
    #  - solo en 127.0.0.1 y --offline: nunca sale a internet.
    param(
        [hashtable]$Translator,
        [string]$Where,
        [int]$Threads,
        [int]$Port,
        [string]$Device = '',
        [string]$LogFile = '',
        [int]$Context = 4096
    )

    $a = New-Object System.Collections.Generic.List[string]
    foreach ($x in @(
        '-m', $Translator.Path, '-c', $Context, '-np', 1, '-t', $Threads, '-tb', $Threads,
        '--host', '127.0.0.1', '--port', $Port, '--no-webui', '--offline',
        '--fit', 'off', '--cache-ram', 0, '--log-colors', 'off'
    )) { [void]$a.Add([string]$x) }

    if ($Where -eq 'gpu') {
        if (-not $Device) { throw 'Falta el dispositivo Vulkan de la tarjeta NVIDIA.' }
        foreach ($x in @('-dev', $Device, '-ngl', 99, '-lm', 'none')) { [void]$a.Add([string]$x) }
    } else {
        foreach ($x in @('-dev', 'none', '-ngl', 0)) { [void]$a.Add([string]$x) }
    }
    if ($Translator.Family -eq 'hymt2') { [void]$a.Add('--jinja') }
    if ($LogFile) { [void]$a.Add('--log-file'); [void]$a.Add($LogFile) }
    return $a.ToArray()
}

function ConvertTo-CommandLine {
    # Une los argumentos en una linea de ordenes de Windows, con comillas en
    # los que tienen espacios (las rutas).
    param([string[]]$Arguments)

    $partes = foreach ($x in @($Arguments)) {
        $s = [string]$x
        if ($s -eq '' -or $s -match '[\s"]') { '"' + ($s -replace '"', '\"') + '"' } else { $s }
    }
    return (@($partes) -join ' ')
}

function Get-TranslatorTransition {
    # Que abrir o cerrar para traducir con la combinacion elegida, segun lo
    # que ya esta cargado. Server es el llama-server abierto (@{ Id; Where })
    # o $null; VoiceHeld, si la voz propia ya le cedio la tarjeta.
    #  - StopServer y StartServer: un llama-server con otro modelo o en otro
    #    lugar se cierra antes de abrir el nuevo. Con Bergamot, el que corre en
    #    el procesador se queda hasta que pase su rato sin uso.
    #  - StartBergamot: translateLocally, si se traduce con el y no esta abierto.
    #  - HoldVoice: la combinacion lee con Piper y hay voz propia, que tiene
    #    que cederle la tarjeta. Hay que esperar a que se cierre antes de
    #    cargar nada en la tarjeta.
    #  - ReleaseVoice: la combinacion vuelve a la voz propia. Con la prioridad
    #    Traduccion no: ahi solo vuelve con Get-VoiceReturnState. Lo que haya
    #    en la tarjeta se cierra antes, para dejarle sitio.
    param(
        [hashtable]$Combo,
        $Server = $null,
        [bool]$BergamotRunning = $false,
        [bool]$VoiceHeld = $false,
        [bool]$QwenAvailable = $false,
        [string]$Priority = 'auto'
    )

    $r = @{ StopServer = $false; StartServer = $false; StartBergamot = $false; HoldVoice = $false; ReleaseVoice = $false }
    if ($null -eq $Combo) { return $r }

    $t = $Combo.Translator
    $mismo = ($null -ne $Server) -and ($t.Engine -eq 'llama') -and ($Server.Id -eq $t.Id) -and ($Server.Where -eq $Combo.Where)
    if ($t.Engine -eq 'llama' -and -not $mismo) {
        $r.StartServer = $true
        if ($null -ne $Server) { $r.StopServer = $true }
    }
    if ($t.Engine -eq 'bergamot' -and -not $BergamotRunning) { $r.StartBergamot = $true }

    if ($QwenAvailable) {
        if ($Combo.Voice -eq 'piper' -and -not $VoiceHeld) { $r.HoldVoice = $true }
        if ($Combo.Voice -eq 'qwen' -and $VoiceHeld -and $Priority -ne 'translation') {
            $r.ReleaseVoice = $true
            if ($null -ne $Server -and $Server.Where -eq 'gpu' -and -not $mismo) { $r.StopServer = $true }
        }
    }
    return $r
}

function Test-GpuServerYield {
    # Si el traductor en la tarjeta debe cederla, como la voz propia: un paso
    # pesado dejo la marca gpu_ocupada, o, tras un minuto sin traducir, otro
    # programa usa 1.5 GB mas que cuando cargo el traductor (o que lo menos
    # que se le vio usar despues). AllowanceMiB es lo que se tolera de mas:
    # lo que la voz propia toma al leer, si esta abierta a la vez.
    # UsedMiB es la memoria usada de la tarjeta (nvidia-smi); BaselineMiB, la
    # base anterior (-1 si aun no hay). Devuelve Yield, Reason y la base
    # nueva.
    param(
        [double]$UsedMiB,
        [double]$BaselineMiB = -1,
        [bool]$Busy = $false,
        [double]$QuietSeconds = 0,
        [double]$AllowanceMiB = 0
    )

    $r = @{ Yield = $false; Reason = ''; Baseline = $BaselineMiB }
    if ($Busy) {
        $r.Yield = $true
        $r.Reason = 'un paso pesado marco la tarjeta como ocupada'
        return $r
    }
    if ($UsedMiB -lt 0) { return $r }
    if ($BaselineMiB -lt 0 -or $UsedMiB -lt $BaselineMiB) { $r.Baseline = $UsedMiB }

    $otros = $UsedMiB - $r.Baseline
    if ($QuietSeconds -ge $script:RA_YieldQuietSeconds -and $otros -ge ($script:RA_YieldOthersMiB + $AllowanceMiB)) {
        $r.Yield = $true
        $r.Reason = ('otro programa usa {0:N0} MiB mas de la tarjeta' -f $otros)
    }
    return $r
}

function Test-TranslatorIdle {
    # El traductor se cierra tras Minutes sin traducir (0 es nunca). Con
    # -Keep no: el que esta en la tarjeta porque la voz propia se la cedio se
    # queda hasta que la voz vuelva.
    param(
        [DateTime]$LastUse,
        [DateTime]$Now,
        [double]$Minutes,
        [bool]$Keep = $false
    )

    if ($Keep -or $Minutes -le 0) { return $false }
    return ($Now - $LastUse).TotalMinutes -ge $Minutes
}

function Get-WordExplainRequests {
    # "Explicar en esta frase" (ADR 0017, parte 4): las dos preguntas a Hy-MT2,
    # medidas el 28 nov con 32 frases (la instruccion directa acierta 32 de 32
    # con el 7B y 25 de 32 con el 1.8B; la plantilla con contexto, menos):
    #  - Translation: la traduccion de la palabra en esa frase, en su forma de
    #    diccionario;
    #  - Explanation: una explicacion corta, en el idioma de la traduccion.
    # Devuelve una lista de @{ Kind; Content; MaxTokens }.
    param([string]$Word, [string]$Sentence, [string]$Target)

    $a = $script:RA_LanguageNames[$Target]
    if (-not $a) { $a = 'Spanish' }
    $w = ([string]$Word).Trim().Replace('"', "'")
    $s = (([string]$Sentence) -replace '\s+', ' ').Trim().Replace('"', "'")
    return @(
        @{ Kind = 'Translation'; MaxTokens = 24
           Content = "In the sentence `"$s`", what is the $a translation of the word `"$w`"? Answer with only the $a word or phrase, in its dictionary form, without any additional explanation." }
        @{ Kind = 'Explanation'; MaxTokens = 96
           Content = "Explain in $a, in one short sentence, what the word `"$w`" means in this sentence: `"$s`"" }
    )
}

function Format-ModelWordAnswer {
    # La respuesta corta del modelo: una linea, sin comillas ni punto final.
    param([string]$Text)
    $t = ((([string]$Text) -split "`r?`n")[0]).Trim()
    $comillas = [char[]]@([char]34, [char]39, [char]0x201C, [char]0x201D, [char]0xAB, [char]0xBB, [char]0x2018, [char]0x2019)
    $t = $t.TrimEnd('.').Trim().Trim($comillas).Trim()
    return $t.TrimEnd('.').Trim()
}

function Get-SentenceWordsQuestion {
    # La segunda pregunta a Hy-MT2, solo cuando su respuesta no aparece en la
    # frase traducida: que palabras de esa traduccion corresponden a la
    # palabra. Medida el 8 dic: en los 3 errores de 95 busquedas respondio bien.
    param([string]$Word, [string]$Sentence, [string]$Translated, [string]$Source, [string]$Target)

    $de = $script:RA_LanguageNames[$Source]
    if (-not $de) { $de = 'English' }
    $a = $script:RA_LanguageNames[$Target]
    if (-not $a) { $a = 'Spanish' }
    $w = ([string]$Word).Trim().Replace('"', "'")
    $s = (([string]$Sentence) -replace '\s+', ' ').Trim().Replace('"', "'")
    $x = (([string]$Translated) -replace '\s+', ' ').Trim().Replace('"', "'")
    return "$de sentence: `"$s`"`n$a translation: `"$x`"`nWhich words of the $a translation correspond to `"$w`"? Answer with only those words, without any additional explanation."
}

function Format-PartTranslation {
    # Lo que devuelve el traductor para una parte: sin espacios en los bordes
    # y en una sola linea, porque cada parte es de un solo bloque.
    param([string]$Text)
    return ((([string]$Text) -replace '\s*[\r\n]+\s*', ' ').Trim())
}

function Join-TranslatedBlocks {
    # El texto traducido entero, para leerlo: un bloque por parrafo, cada
    # vineta con su marca y lo que no se traduce (los arboles de carpetas),
    # tal cual. Translations lleva el texto de cada bloque por su indice; un
    # bloque sin traduccion se deja en el original.
    param(
        [object[]]$Blocks,
        [hashtable]$Translations
    )

    $salida = New-Object System.Collections.Generic.List[string]
    foreach ($b in @($Blocks)) {
        if ($null -eq $b) { continue }
        $texto = [string]$b.Source
        if ($b.Translate -and $null -ne $Translations -and $Translations.ContainsKey([int]$b.Index)) {
            $texto = [string]$Translations[[int]$b.Index]
        }
        if ($b.Prefix) { $texto = $b.Prefix + ' ' + $texto }
        $texto = $texto.Trim()
        if ($texto -ne '') { [void]$salida.Add($texto) }
    }
    return ($salida -join "`n`n")
}

# --------------------------------------------------------------------------
# La lectura de una traduccion (parte 4): que se lee y como crece.
# --------------------------------------------------------------------------

function Get-TranslationReadingMode {
    # Que se lee de una traduccion y con que voz. Normalmente, la traduccion,
    # con la voz del idioma de destino, y el original va debajo. En el modo
    # subtitulos se lee el original con la voz de su idioma, en las dos
    # direcciones, y la traduccion queda debajo, frase por frase.
    # -Practice es el nombre viejo del mismo modo.
    param(
        [string]$Source,
        [string]$Target,
        [Alias('Practice')][bool]$Subtitles = $false
    )

    if ($Subtitles -and $script:RA_LanguageNames.ContainsKey($Source)) {
        return @{ ReadOriginal = $true; Lang = $Source; Requested = (ConvertTo-ReadingRequest -Lang $Source) }
    }
    $pedido = 'Spanish'
    if ($script:RA_LanguageNames.ContainsKey($Target)) { $pedido = ConvertTo-ReadingRequest -Lang $Target }
    return @{ ReadOriginal = $false; Lang = $Target; Requested = $pedido }
}

function ConvertTo-ReadingRequest {
    # El idioma que se pide a la lectura (-Requested de Build-SpeechPlan):
    # 'Spanish' y 'English' como en la 1.5, y el codigo de los demas.
    param([string]$Lang)
    switch ($Lang) {
        'es' { return 'Spanish' }
        'en' { return 'English' }
        default { return ([string]$Lang).ToLowerInvariant() }
    }
}

function Test-EarlyTranslationStart {
    # Si el comienzo de la traduccion se avisa antes de abrir el traductor:
    # en el modo subtitulos se lee el original, que no espera a nada (antes
    # esperaba a que el traductor estuviera listo: 3.4 s con el 1.8B en la
    # tarjeta). Entonces las partes no dependen del traductor (sin la primera
    # frase aparte), para que no cambien si al abrirlo se pasa al basico.
    param(
        [string]$Source,
        [string]$Target,
        [bool]$Subtitles
    )
    return [bool](Get-TranslationReadingMode -Source $Source -Target $Target -Subtitles $Subtitles).ReadOriginal
}

function Test-SubtitlesMode {
    # Si el modo subtitulos esta activo. TranslateSubtitles es el ajuste
    # nuevo; TranslatePractice (el modo practica de la 1.4) se sigue leyendo,
    # y el panel de ajustes guarda los dos con el mismo valor.
    param([hashtable]$Settings)

    if ($null -eq $Settings) { return $false }
    return ([bool]$Settings['TranslateSubtitles'] -or [bool]$Settings['TranslatePractice'])
}

function Get-MarkSegments {
    # El texto pequeno de una frase de una traduccion, en partes, para marcar
    # la que va sonando (1.5.3): sus frases si tiene varias; si es una sola,
    # sus trozos entre comas, punto y coma o dos puntos. Un trozo de menos de
    # MinChars letras se junta con el de al lado. Juntas, con un espacio, dan
    # el texto (sin espacios de mas). Con la coma la lista llega entera.
    param([string]$Text, [int]$MinChars = 25)

    $t = (([string]$Text) -replace '\s+', ' ').Trim()
    $salida = New-Object System.Collections.Generic.List[string]
    if (-not $t) { return ,$salida.ToArray() }
    $frases = [string[]](Split-IntoSentences -Text $t).ToArray()
    $piezas = $(if ($frases.Count -gt 1) { $frases } else { [regex]::Split($t, '(?<=[,;:])\s+') })
    foreach ($pieza in $piezas) {
        $p = ([string]$pieza).Trim()
        if (-not $p) { continue }
        $ultimo = $salida.Count - 1
        if ($ultimo -ge 0 -and ($p.Length -lt $MinChars -or $salida[$ultimo].Length -lt $MinChars)) {
            $salida[$ultimo] = $salida[$ultimo] + ' ' + $p
        } else {
            [void]$salida.Add($p)
        }
    }
    return ,$salida.ToArray()
}

function Get-MarkIndex {
    # Que parte del texto pequeno va con lo que suena, por proporcion (1.5.3).
    # Lengths: el largo de cada fragmento que lee esa frase (o ese trozo);
    # Current: la posicion del que suena entre ellos; Within: cuanto lleva de
    # el, de 0 a 1 (por la palabra resaltada). Segments: el largo de cada
    # parte del texto pequeno (Get-MarkSegments). El espanol y el ingles
    # ordenan parecido las palabras, pero no igual: es una aproximacion. -1
    # si no hay partes.
    param([int[]]$Lengths, [int]$Current, [double]$Within = 0.5, [int[]]$Segments)

    $n = @($Segments).Count
    if ($n -eq 0) { return -1 }
    $total = 0
    foreach ($l in @($Lengths)) { $total += [Math]::Max(0, $l) }
    if ($total -le 0 -or $Current -lt 0 -or $Current -ge @($Lengths).Count) { return 0 }
    $antes = 0
    for ($k = 0; $k -lt $Current; $k++) { $antes += [Math]::Max(0, $Lengths[$k]) }
    $dentro = [Math]::Max(0.0, [Math]::Min(1.0, $Within))
    $f = ($antes + $dentro * [Math]::Max(0, $Lengths[$Current])) / $total
    $totalPartes = 0
    foreach ($s in @($Segments)) { $totalPartes += [Math]::Max(0, $s) }
    $objetivo = $f * $totalPartes
    $acumulado = 0
    for ($k = 0; $k -lt $n; $k++) {
        $acumulado += [Math]::Max(0, $Segments[$k])
        if ($objetivo -lt $acumulado) { return $k }
    }
    return $n - 1
}

# --------------------------------------------------------------------------
# La marca exacta (1.6.0): que trozo de una frase corresponde a cual de su
# traduccion. El traductor basico (Bergamot) traduce texto con etiquetas y las
# pone donde va cada trozo, aunque cambie el orden de las palabras. Con un
# modelo de lenguaje, que no dice la correspondencia, se toma la del basico y
# se pasa a su traduccion comparando las palabras.
# --------------------------------------------------------------------------

function Get-AlignSegments {
    # Los trozos de una frase que se marcan por separado: sus frases y lo que
    # va entre signos de puntuacion. Uno de menos de MinChars letras se junta
    # con el de al lado. Juntos, con un espacio, dan el texto.
    param([string]$Text, [int]$MinChars = 12)

    $t = (([string]$Text) -replace '\s+', ' ').Trim()
    $salida = New-Object System.Collections.Generic.List[string]
    if (-not $t) { return ,$salida.ToArray() }
    foreach ($pieza in [regex]::Split($t, '(?<=[,;:.!?\)\u2014\u2026])\s+')) {
        if (-not $pieza) { continue }
        $ultimo = $salida.Count - 1
        if ($ultimo -ge 0 -and ($pieza.Length -lt $MinChars -or $salida[$ultimo].Length -lt $MinChars)) {
            $salida[$ultimo] = $salida[$ultimo] + ' ' + $pieza
        } else {
            [void]$salida.Add($pieza)
        }
    }
    return ,$salida.ToArray()
}

function ConvertTo-AlignHtml {
    # Los trozos, cada uno en su etiqueta, para traducirlos con html = true.
    # Solo se escapan & < >: con las tildes como entidades el traductor
    # devolvia el texto roto.
    param([string[]]$Segments)

    $i = 0
    $partes = foreach ($s in @($Segments)) {
        '<span id="{0}">{1}</span>' -f $i, $s.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;')
        $i++
    }
    return (@($partes) -join ' ')
}

function ConvertFrom-AlignHtml {
    # La traduccion con etiquetas, en pedazos @{ Text; Id } en su orden. Id es
    # -1 en lo que queda fuera de una etiqueta.
    param([string]$Html)

    $pila = New-Object System.Collections.Generic.Stack[int]
    $salida = New-Object System.Collections.Generic.List[object]
    foreach ($m in [regex]::Matches([string]$Html, '<span id="([0-9]+)">|<span[^>]*>|</span>|<[^>]*>|[^<]+')) {
        $v = $m.Value
        if ($m.Groups[1].Success) { $pila.Push([int]$m.Groups[1].Value) }
        elseif ($v.StartsWith('<span')) { $pila.Push(-1) }
        elseif ($v -eq '</span>') { if ($pila.Count -gt 0) { [void]$pila.Pop() } }
        elseif (-not $v.StartsWith('<')) {
            $id = $(if ($pila.Count -gt 0) { $pila.Peek() } else { -1 })
            [void]$salida.Add(@{ Text = [Net.WebUtility]::HtmlDecode($v); Id = $id })
        }
    }
    return ,$salida.ToArray()
}

function Get-AlignKey {
    # Una palabra para comparar: en minusculas, sin tildes ni signos.
    param([string]$Word)
    $n = ([string]$Word).ToLowerInvariant().Normalize([Text.NormalizationForm]::FormD)
    return ($n -replace '[^\p{L}\p{Nd}]', '')
}

function Get-AlignedPieces {
    # A que trozo del original corresponde cada palabra de Translation, segun
    # Reference (la traduccion del basico, ya en pedazos @{ Text; Id }). Si
    # las dos tienen las mismas palabras (la traduccion es del basico), las
    # etiquetas pasan tal cual. Si no (un modelo de lenguaje), cada palabra
    # toma la de la palabra igual, o con la misma raiz, mas cercana en su
    # posicion, y las que no encuentran ninguna siguen a sus vecinas. Devuelve
    # pedazos @{ Text; Id } que juntos, con un espacio, dan la traduccion; $null
    # si se parecen demasiado poco para fiarse.
    param([object[]]$Reference, [string]$Translation)

    $palabras = @((([string]$Translation) -replace '\s+', ' ').Trim().Split(' ') | Where-Object { $_ })
    if ($palabras.Count -eq 0) { return $null }

    # Las palabras de la referencia con su trozo. Una palabra puede venir
    # repartida en dos pedazos (la palabra en uno y su coma en otro).
    $refTexto = New-Object System.Text.StringBuilder
    $duenos = New-Object System.Collections.Generic.List[int]
    foreach ($p in @($Reference)) {
        foreach ($c in ([string]$p.Text).ToCharArray()) { [void]$refTexto.Append($c); [void]$duenos.Add([int]$p.Id) }
    }
    $refClaves = New-Object System.Collections.Generic.List[string]
    $refIds = New-Object System.Collections.Generic.List[int]
    foreach ($m in [regex]::Matches($refTexto.ToString(), '\S+')) {
        $clave = Get-AlignKey -Word $m.Value
        if (-not $clave) { continue }
        $id = -1
        for ($i = $m.Index; $i -lt $m.Index + $m.Length; $i++) {
            if ($duenos[$i] -ge 0 -and [char]::IsLetterOrDigit($m.Value[$i - $m.Index])) { $id = $duenos[$i]; break }
        }
        [void]$refClaves.Add($clave)
        [void]$refIds.Add($id)
    }
    if ($refClaves.Count -eq 0) { return $null }

    $claves = [string[]]@($palabras | ForEach-Object { Get-AlignKey -Word $_ })
    $ids = New-Object int[] $palabras.Count
    for ($i = 0; $i -lt $ids.Length; $i++) { $ids[$i] = -1 }
    $igual = (@($claves | Where-Object { $_ }) -join ' ') -ceq ($refClaves -join ' ')
    if ($igual) {
        $j = 0
        for ($i = 0; $i -lt $palabras.Count; $i++) {
            if ($claves[$i]) { $ids[$i] = $refIds[$j]; $j++ }
        }
    } else {
        $conLetras = 0
        $halladas = 0
        for ($i = 0; $i -lt $palabras.Count; $i++) {
            $k = $claves[$i]
            # Las palabras cortas (articulos, preposiciones) salen en todas
            # partes: no dicen de que trozo son.
            if ($k.Length -lt 4 -and $k -notmatch '[0-9]') { continue }
            $conLetras++
            $donde = ($i + 0.5) / $palabras.Count
            $mejor = -1; $puntos = 0; $cerca = 1.0
            for ($j = 0; $j -lt $refClaves.Count; $j++) {
                $r = $refClaves[$j]
                $p = 0
                if ($r -ceq $k) { $p = 2 }
                elseif ($k.Length -ge 5 -and $r.Length -ge 5 -and $r.Substring(0, 5) -ceq $k.Substring(0, 5)) { $p = 1 }
                if ($p -eq 0) { continue }
                $d = [Math]::Abs($donde - ($j + 0.5) / $refClaves.Count)
                # El orden de las palabras cambia poco entre dos traducciones.
                if ($d -ge 0.45) { continue }
                if ($p -gt $puntos -or ($p -eq $puntos -and $d -lt $cerca)) { $mejor = $j; $puntos = $p; $cerca = $d }
            }
            if ($mejor -ge 0) { $ids[$i] = $refIds[$mejor]; $halladas++ }
        }
        if ($halladas -eq 0 -or $halladas -lt 0.3 * $conLetras) { return $null }
    }

    # Las que quedan sin trozo: una palabra corta va con la que sigue (un
    # articulo con su nombre), y las demas con la anterior. Despues de un signo
    # de puntuacion, siempre con la que sigue.
    $sigue = New-Object int[] $palabras.Count
    $proximo = -1
    for ($i = $palabras.Count - 1; $i -ge 0; $i--) {
        if ($ids[$i] -ge 0) { $proximo = $ids[$i] }
        $sigue[$i] = $proximo
    }
    $anterior = -1
    for ($i = 0; $i -lt $palabras.Count; $i++) {
        if ($ids[$i] -lt 0) {
            $corta = $claves[$i].Length -le 3
            $trasSigno = ($i -gt 0 -and $palabras[$i - 1] -match '[,;:.!?]$')
            if ($sigue[$i] -ge 0 -and ($anterior -lt 0 -or $trasSigno -or $corta)) { $ids[$i] = $sigue[$i] }
            else { $ids[$i] = $anterior }
        }
        $anterior = $ids[$i]
    }

    # Al pasar de una traduccion a otra por las palabras quedan dos fallos
    # pequenos: una palabra suelta que salta de trozo, y un cambio de trozo
    # unas palabras antes o despues del signo donde de verdad cambia.
    if (-not $igual) { Repair-AlignIds -Ids $ids -Words ([string[]]$palabras) }

    $salida = New-Object System.Collections.Generic.List[object]
    for ($i = 0; $i -lt $palabras.Count; $i++) {
        $n = $salida.Count - 1
        if ($n -ge 0 -and $salida[$n].Id -eq $ids[$i]) { $salida[$n].Text = $salida[$n].Text + ' ' + $palabras[$i] }
        else { [void]$salida.Add(@{ Text = [string]$palabras[$i]; Id = [int]$ids[$i] }) }
    }
    return ,$salida.ToArray()
}

function Repair-AlignIds {
    # Arregla en el sitio las etiquetas pasadas por palabras (Get-AlignedPieces):
    # una sola palabra entre dos del mismo trozo vuelve a ese trozo, y un cambio
    # de trozo a MaxWords palabras o menos de un signo de puntuacion se lleva al
    # signo, sin dejar vacio ningun lado.
    param([int[]]$Ids, [string[]]$Words, [int]$MaxWords = 4)

    $n = $Ids.Length
    for ($i = 1; $i -lt $n - 1; $i++) {
        if ($Ids[$i] -ne $Ids[$i - 1] -and $Ids[$i - 1] -eq $Ids[$i + 1] -and $Words[$i] -notmatch '[,;:.!?]$') { $Ids[$i] = $Ids[$i - 1] }
    }
    for ($i = 1; $i -lt $n; $i++) {
        if ($Ids[$i] -eq $Ids[$i - 1] -or $Words[$i - 1] -match '[,;:.!?]$') { continue }
        $antes = $Ids[$i - 1]
        $despues = $Ids[$i]
        for ($d = 1; $d -le $MaxWords; $d++) {
            # El signo esta despues: esas palabras eran del trozo de antes.
            $p = $i + $d
            if ($p -lt $n -and $Words[$p - 1] -match '[,;:.!?]$' -and $Ids[$p] -eq $despues -and
                -not (@($Ids[$i..($p - 1)]) | Where-Object { $_ -ne $despues })) {
                for ($k = $i; $k -lt $p; $k++) { $Ids[$k] = $antes }
                break
            }
            # El signo esta antes: eran del trozo de despues.
            $p = $i - $d
            if ($p -gt 0 -and $Words[$p - 1] -match '[,;:.!?]$' -and $Ids[$p - 1] -eq $antes -and
                -not (@($Ids[$p..($i - 1)]) | Where-Object { $_ -ne $antes })) {
                for ($k = $p; $k -lt $i; $k++) { $Ids[$k] = $despues }
                break
            }
        }
    }
}

function Get-SentenceAlignment {
    # La correspondencia de una frase con su traduccion: Source, los trozos del
    # original (su Id es su posicion), y Target, pedazos @{ Text; Id } de la
    # traduccion. Translate recibe el texto con etiquetas y devuelve la
    # traduccion del basico. $null con un solo trozo (se marca la linea entera)
    # o si la correspondencia no es fiable.
    param([string]$Original, [string]$Translation, [scriptblock]$Translate)

    $trozos = [string[]](Get-AlignSegments -Text $Original)
    if ($trozos.Count -lt 2) { return $null }
    $etiquetado = [string](& $Translate (ConvertTo-AlignHtml -Segments $trozos))
    $pedazos = Get-AlignedPieces -Reference (ConvertFrom-AlignHtml -Html $etiquetado) -Translation $Translation
    if ($null -eq $pedazos) { return $null }
    $origen = New-Object System.Collections.Generic.List[object]
    for ($i = 0; $i -lt $trozos.Count; $i++) { [void]$origen.Add(@{ Text = $trozos[$i]; Id = $i }) }
    return @{ Source = $origen.ToArray(); Target = @($pedazos) }
}

function Get-AlignedMark {
    # El trozo que va sonando: la posicion dentro de la frase que se lee (los
    # fragmentos ya leidos mas la parte del que suena) llevada a los pedazos de
    # esa misma frase. Lengths, Current y Within como en Get-MarkIndex; Parts,
    # los pedazos @{ Text; Id } de la frase que se lee. -1 si no hay.
    param([int[]]$Lengths, [int]$Current, [double]$Within = 0.5, [object[]]$Parts)

    if (@($Parts).Count -eq 0) { return -1 }
    $largos = [int[]]@(@($Parts) | ForEach-Object { ([string]$_.Text).Length + 1 })
    $k = Get-MarkIndex -Lengths $Lengths -Current $Current -Within $Within -Segments $largos
    if ($k -lt 0) { return -1 }
    return [int]@($Parts)[$k].Id
}

function Get-PairMarkMode {
    # Que se marca en el texto pequeno de la frase que suena (ajuste
    # TranslateMarkOther, 1.5.3): 'none', 'all' (la linea entera) o 'part' (la
    # parte que va sonando). auto: solo si la frase se lee en varios
    # fragmentos (una frase larga, o un trozo que no se pudo separar en
    # frases); una corta ya tiene la suya justo debajo. always: tambien las
    # cortas, enteras. never: nada.
    param([string]$Setting, [int]$ChunkCount, [int]$SegmentCount)

    $varios = ($ChunkCount -gt 1)
    switch (([string]$Setting).ToLowerInvariant()) {
        'never' { return 'none' }
        'always' { if ($varios -and $SegmentCount -gt 1) { return 'part' } else { return 'all' } }
        default {
            if (-not $varios) { return 'none' }
            if ($SegmentCount -gt 1) { return 'part' } else { return 'all' }
        }
    }
}

function Get-TranslationPairAt {
    # La frase de una traduccion (su posicion en Pairs) en que va la lectura:
    # la ultima cuyo primer fragmento (From) ya empezo a sonar (Current, el
    # fragmento que suena). Pairs: @{ From; To } por frase, -1 si la frase no
    # se lee. Default si ninguna empezo o no suena nada. Sirve para seguir en
    # la misma frase al cambiar de modo.
    param([object[]]$Pairs, [int]$Current, [int]$Default = 0)

    if ($Current -lt 0 -or $null -eq $Pairs) { return $Default }
    $mejor = $Default
    for ($k = 0; $k -lt $Pairs.Count; $k++) {
        $desde = [int]$Pairs[$k].From
        if ($desde -ge 0 -and $desde -le $Current) { $mejor = $k }
    }
    return $mejor
}

function ConvertTo-ReadingChunks {
    # Los fragmentos de un trozo de texto (una parte traducida, o el bloque
    # original en el modo practica) para anadirlos a la lectura en curso.
    # PlanChunks sale de Build-SpeechPlan sobre ese trozo: todos pasan al
    # bloque Block del panel, con su tipo, y solo el ultimo lleva la pausa del
    # bloque, si el trozo lo cierra.
    param(
        [object[]]$PlanChunks,
        [int]$Block,
        [string]$Kind = 'parrafo',
        [bool]$ClosesBlock = $true,
        [double]$PauseAfter = 0.0
    )

    $salida = New-Object System.Collections.Generic.List[object]
    foreach ($c in @($PlanChunks)) {
        if ($null -eq $c) { continue }
        $n = @{} + $c
        $n.Block = $Block
        $n.Kind = $Kind
        $n.PauseAfter = 0.0
        [void]$salida.Add($n)
    }
    if ($ClosesBlock -and $salida.Count -gt 0) { $salida[$salida.Count - 1].PauseAfter = $PauseAfter }
    return $salida.ToArray()
}

function Get-PartFirstChunkChars {
    # El primer fragmento de la lectura entera es corto, para que suene
    # pronto. Las partes siguientes ya no empiezan la lectura: con el tope
    # maximo desde su primer fragmento no se trocean de mas.
    param(
        [bool]$StartsReading,
        [int]$FirstChunkChars = 70,
        [int]$MaxChunkChars = 180
    )
    if ($StartsReading) { return $FirstChunkChars }
    return $MaxChunkChars
}

function Format-TranslationBadge {
    # La etiqueta del idioma en el reproductor: "EN > ES" mientras se lee una
    # traduccion.
    param([string]$Source, [string]$Target)
    return ('{0} {1} {2}' -f $Source.ToUpperInvariant(), [char]0x203A, $Target.ToUpperInvariant())
}

function Format-VoiceReturnNotice {
    # El aviso del reproductor cuando la voz propia cedio la tarjeta al
    # traductor. Devuelve el texto en espanol (la clave de la traduccion de
    # la interfaz) y los minutos, o '' si no hay nada que avisar.
    param(
        [bool]$VoiceHeld,
        [bool]$ReturnActive,
        [double]$SecondsLeft = -1
    )

    if (-not $VoiceHeld) { return @{ Text = ''; Minutes = 0 } }
    if ($ReturnActive -and $SecondsLeft -ge 0) {
        $min = [int][Math]::Ceiling($SecondsLeft / 60.0)
        if ($min -le 1) { return @{ Text = 'Voz propia en pausa: vuelve en menos de un minuto'; Minutes = 1 } }
        return @{ Text = 'Voz propia en pausa: vuelve en {0} min'; Minutes = $min }
    }
    return @{ Text = 'Voz propia en pausa mientras traduces'; Minutes = 0 }
}

# --------------------------------------------------------------------------
# Medir este equipo (parte 5): runtime\perfil_equipo.json.
#
# El primer sonido de una combinacion es lo que tarda la voz en dar su primer
# audio mas lo que tarda el traductor en traducir la primera frase. Lo de la
# voz sale de las lecturas normales que ya estan en daemon.log; lo del
# traductor se mide en el momento, con cada traductor que cabe. Cuanto se
# frena la voz no se mide: se toma del ADR 0016 o de la estimacion.
# --------------------------------------------------------------------------

$script:RA_DefaultVoiceFirstSound = @{ qwen = 3.1; piper = 0.5 }

# Tres primeras frases distintas, de un largo parecido: con la misma frase
# tres veces, translateLocally y llama-server reutilizan lo de la vez
# anterior y la medida sale demasiado buena.
$script:RA_MeasureSentences = @(
    'The meeting was moved to Thursday because the room is not available this week.'
    'Please bring your laptop and the latest report before you come to the office.'
    'We will review the deployment plan and the open issues after the short break.'
)

function Get-MeasureSentences {
    return $script:RA_MeasureSentences
}

function Get-Median {
    param([double[]]$Values)
    $v = @($Values | Sort-Object)
    if ($v.Count -eq 0) { return $null }
    $m = [int][Math]::Floor($v.Count / 2)
    if ($v.Count % 2 -eq 1) { return [double]$v[$m] }
    return ([double]$v[$m - 1] + [double]$v[$m]) / 2.0
}

function Get-VoiceFirstSoundFromLog {
    # El primer sonido de cada voz en las lecturas normales del registro: la
    # mediana de las ultimas Last esperas de arranque con ese motor. Las de una
    # traduccion no cuentan (incluyen lo que tarda el traductor) ni las del
    # audio guardado. Con menos de MinSamples, la cifra del ADR 0016.
    param(
        [string[]]$Lines,
        [int]$Last = 20,
        [int]$MinSamples = 3
    )

    $muestras = @{ qwen = New-Object System.Collections.Generic.List[double]; piper = New-Object System.Collections.Generic.List[double] }
    $normales = @{}
    $inv = [Globalization.CultureInfo]::InvariantCulture
    foreach ($l in @($Lines)) {
        if ($null -eq $l) { continue }
        if ($l -match '  Inicio\.') { $normales = @{}; continue }
        $m = [regex]::Match($l, '  Lectura (\d+): ')
        if ($m.Success) { $normales[$m.Groups[1].Value] = $true; continue }
        $m = [regex]::Match($l, 'Espera de audio: lectura (\d+), fragmento 1 de \d+, ([0-9.]+) s \(arranque\), motor (\w+)')
        if ($m.Success -and $normales.ContainsKey($m.Groups[1].Value)) {
            $motor = $m.Groups[3].Value
            if ($muestras.ContainsKey($motor)) { [void]$muestras[$motor].Add([double]::Parse($m.Groups[2].Value, $inv)) }
        }
    }

    $salida = @{}
    foreach ($motor in @('qwen', 'piper')) {
        $lista = $muestras[$motor]
        $desde = [Math]::Max(0, $lista.Count - $Last)
        $ultimas = [double[]]@(for ($i = $desde; $i -lt $lista.Count; $i++) { $lista[$i] })
        if ($ultimas.Count -ge $MinSamples) {
            $salida[$motor] = @{ Seconds = (Get-Median -Values $ultimas); Samples = $ultimas.Count; Source = 'registro' }
        } else {
            $salida[$motor] = @{ Seconds = $script:RA_DefaultVoiceFirstSound[$motor]; Samples = $ultimas.Count; Source = 'adr' }
        }
    }
    return $salida
}

function Get-ReferenceVoiceFirstSound {
    # El primer sonido de cada voz en la prueba controlada del ADR 0016. Es el
    # que se suma al del traductor: las combinaciones que no se miden usan las
    # cifras del ADR, y mezclar con ellas lo que tarda la voz en el uso diario
    # (otros programas, grupos largos) haria parecer peor a la voz propia solo
    # por haberse medido.
    return @{
        qwen  = @{ Seconds = $script:RA_DefaultVoiceFirstSound.qwen; Samples = 0; Source = 'referencia' }
        piper = @{ Seconds = $script:RA_DefaultVoiceFirstSound.piper; Samples = 0; Source = 'referencia' }
    }
}

function New-DeviceProfile {
    # El perfil del equipo con lo medido. Measured: una entrada por traductor
    # y lugar (Translator, el hashtable del catalogo; Where; Seconds, lo que
    # tardo la primera frase). VoiceFirstSound: lo que se suma de la voz
    # (Get-ReferenceVoiceFirstSound). ObservedVoice, opcional, es lo que la
    # voz tarda en el uso diario (Get-VoiceFirstSoundFromLog): queda en el
    # perfil como dato, sin contar en la nota.
    # Solo se escriben las combinaciones que Select-TranslationCombo puede
    # elegir: sin voz propia, todas con Piper; con ella, Piper solo con el
    # traductor en la tarjeta (la voz propia cede la tarjeta).
    param(
        [object[]]$Measured,
        [hashtable]$VoiceFirstSound,
        [bool]$QwenAvailable,
        [hashtable]$ObservedVoice = $null,
        [DateTime]$Now = (Get-Date)
    )

    $combinaciones = [ordered]@{}
    $voces = @('piper')
    if ($QwenAvailable) { $voces = @('qwen', 'piper') }
    foreach ($m in @($Measured)) {
        if ($null -eq $m) { continue }
        foreach ($v in $voces) {
            if ($QwenAvailable -and $v -eq 'piper' -and $m.Where -ne 'gpu') { continue }
            $id = Get-ComboId -Voice $v -Translator $m.Translator.Id -Where $m.Where
            $sinPerfil = Get-ComboMetrics -Voice $v -Translator $m.Translator -Where $m.Where
            $voz = [double]$VoiceFirstSound[$v].Seconds
            $combinaciones[$id] = [ordered]@{
                primer_sonido_s = [Math]::Round($voz + [double]$m.Seconds, 3)
                traductor_s     = [Math]::Round([double]$m.Seconds, 3)
                voz_s           = [Math]::Round($voz, 2)
                freno_voz       = [double]$sinPerfil.Slowdown
                fuente_freno    = [string]$sinPerfil.Source
            }
        }
    }

    $vozPerfil = [ordered]@{}
    foreach ($v in @('qwen', 'piper')) {
        $e = [ordered]@{ primer_sonido_s = [double]$VoiceFirstSound[$v].Seconds; fuente = [string]$VoiceFirstSound[$v].Source }
        if ($null -ne $ObservedVoice -and $null -ne $ObservedVoice[$v]) {
            $e.uso_diario_s = [double]$ObservedVoice[$v].Seconds
            $e.uso_diario_muestras = [int]$ObservedVoice[$v].Samples
            $e.uso_diario_fuente = [string]$ObservedVoice[$v].Source
        }
        $vozPerfil[$v] = $e
    }
    return [ordered]@{
        version       = 1
        fecha         = $Now.ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture)
        voz           = $vozPerfil
        combinaciones = $combinaciones
    }
}
