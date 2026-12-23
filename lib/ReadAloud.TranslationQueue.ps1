# Cola de traduccion para un consumidor serializado. Requiere ReadAloud.Text.ps1.
# Sin dependencias de WPF, modelos, almacenamiento ni utilidades de auditoria.
function New-TranslationQueue {
    param([ValidateRange(1,128)][int]$Capacity = 32, [switch]$Subtitles,
          [ValidateSet('A1','A2','B')][string]$ReviewMode)
    @{
        Turn = [guid]::NewGuid().ToString('N')
        Next = 0
        Subtitles = [bool]$Subtitles
        Pending = @{}
        Reviews = @{}
        ReviewMode = $ReviewMode
        Ready = @{}
        Capacity = $Capacity
        Cache = [Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
    }
}

function Reset-TranslationQueue {
    param([hashtable]$Queue, [ValidateRange(0,2147483646)][int]$Index = 0, [switch]$Forget)
    $Queue.Turn = [guid]::NewGuid().ToString('N')
    $Queue.Next = $Index
    $Queue.Pending.Clear()
    $Queue.Ready.Clear()
    $Queue.Reviews.Clear()
    if ($Forget) { $Queue.Cache.Clear() }
}

# Cantidades de un texto, para comprobar que la traduccion no las cambia. Se
# compara el valor, no la escritura: "8 billion" y "8 mil millones", "1,200" y
# "1.200", "$5" y "5 dolares". Los textos llegan sin tildes a estos patrones.
$script:RA_Scales = [ordered]@{
    'thousand|mil|mille|tausend|mila' = 1e3
    'hundred|hundert' = 1e2
    'millions?|millon(?:es)?|milion[ei]|millionen|milhao|milhoes' = 1e6
    'milliards?|milliarden?|miliard[oi]|bilhao|bilhoes' = 1e9
    'billion|billions' = 1e9
    'billon(?:es)?|billionen|bilion[ei]|trillions?|trilhao|trilhoes' = 1e12
}
$script:RA_Units = @(
    ,@('%', 'percent|prozent')
    ,@('kg', 'kilograms?|kilogramos?|kilos?|kilogrammes?|kilogramm|chilogramm[oi]|quilogramas?|quilos?')
    ,@('mg', 'milligrams?|miligramos?|milligrammes?|milligramm[oi]?|miligramas?')
    ,@('g', 'grams?|gramos?|grammes?|gramm[oi]?|gramas?')
    ,@('mL', 'milliliters?|millilitres?|mililitros?|millilitr[oi]')
    ,@('L', 'liters?|litres?|litros?|litr[oi]')
    ,@('km/h', '(?:km|kilomet(?:er|re)s?|kilometros?|chilometr[oi]|quilometros?) (?:per|an|por|par|pro|all.|a la) ?(?:hour|hora|heure|stunde|ora)|kph')
    ,@('km', 'kilomet(?:er|re)s?|kilometros?|kilometern?|chilometr[oi]|quilometros?')
    ,@('cm', 'centimet(?:er|re)s?|centimetros?|zentimetern?|centimetr[oi]')
    ,@('mm', 'millimet(?:er|re)s?|milimetros?|millimetern?|millimetr[oi]')
    ,@('m', 'met(?:er|re)s?|metros?|metern?|metr[oi]')
    ,@('ms', 'milliseconds?|milisegundos?|millisecondes?|millisekunden?|millisecond[oi]')
    ,@('s', 'seconds?|segundos?|secondes?|sekunden?|second[oi]')
    ,@('min', 'minutes?|minutos?|minuten?|minut[oi]')
    ,@('h', 'hours?|horas?|heures?|stunden?|or[ae]')
    ,@('day', 'days?|dias?|jours?|tage?n?|giorn[oi]')
    ,@('week', 'weeks?|semanas?|semaines?|wochen?|settiman[ae]')
    ,@('month', 'months?|mes(?:es)?|mois|monate?n?|mes[ei]')
    ,@('year', 'years?|anos?|ans?|annees?|jahre?n?|ann[oi]')
    ,@('mile', 'miles?|millas?|milles|meilen?|migli[ao]|milhas?|mph')
    ,@('foot', 'feet|foot|ft|pies?|pieds?|pied[ei]|pes')
    ,@('inch', 'inch(?:es)?|pulgadas?|pouces?|zoll|pollic[ei]|polegadas?')
    ,@('ounce', 'ounces?|oz|onzas?|onces?|unzen?|onc[ei]')
    ,@('gallon', 'gallons?|galones|galon|gallon[ei]|galoes|galao')
    ,@('pound', 'pounds?|lbs?|libras?|livres?|pfund|libbr[ae]|sterline|gbp')
    ,@('dollar', 'dollars?|dolar(?:es)?|dollar[oi]|usd')
    ,@('peso', 'pesos?|mxn')
    ,@('EUR', 'euros?|eur')
    ,@('yen', 'yen(?:es|s)?|jpy')
    ,@('GB', 'gigabytes?')
    ,@('MB', 'megabytes?')
    ,@('Mb', 'megabits?')
)
# Numeros escritos con letras: valor = palabras. Solo sirven para reconocer la
# cifra que la traduccion escribio con letras, o al reves; nunca se exigen.
$script:RA_NumberWords = @{
    en = '1=a an one first once|2=two twice second|3=three third|4=four fourth|5=five fifth|6=six sixth|7=seven seventh|8=eight eighth|9=nine ninth|10=ten tenth|11=eleven|12=twelve dozen|13=thirteen|14=fourteen|15=fifteen|16=sixteen|17=seventeen|18=eighteen|19=nineteen|20=twenty|30=thirty|40=forty|50=fifty|60=sixty|70=seventy|80=eighty|90=ninety'
    es = '1=un una uno primer primero primera|2=dos segundo segunda|3=tres tercer tercero tercera|4=cuatro cuarto cuarta|5=cinco quinto quinta|6=seis sexto sexta|7=siete septimo septima|8=ocho octavo octava|9=nueve noveno novena|10=diez decimo decima|11=once|12=doce docena|13=trece|14=catorce|15=quince|16=dieciseis|17=diecisiete|18=dieciocho|19=diecinueve|20=veinte|21=veintiuno veintiun veintiuna|22=veintidos|23=veintitres|24=veinticuatro|25=veinticinco|26=veintiseis|27=veintisiete|28=veintiocho|29=veintinueve|30=treinta|40=cuarenta|50=cincuenta|60=sesenta|70=setenta|80=ochenta|90=noventa|100=cien ciento|200=doscientos doscientas|300=trescientos trescientas|400=cuatrocientos cuatrocientas|500=quinientos quinientas'
    fr = '1=un une premier premiere|2=deux deuxieme|3=trois troisieme|4=quatre|5=cinq|6=six|7=sept|8=huit|9=neuf|10=dix|11=onze|12=douze douzaine|15=quinze|20=vingt|30=trente|40=quarante|50=cinquante|60=soixante|100=cent'
    de = '1=ein eine einen einem einer eins erste ersten|2=zwei zweite zweiten|3=drei dritte dritten|4=vier|5=funf|6=sechs|7=sieben|8=acht|9=neun|10=zehn|11=elf|12=zwolf|20=zwanzig|30=dreissig|40=vierzig|50=funfzig|60=sechzig|70=siebzig|80=achtzig|90=neunzig'
    it = '1=un uno una primo prima|2=due secondo seconda|3=tre terzo terza|4=quattro|5=cinque|6=sei|7=sette|8=otto|9=nove|10=dieci|11=undici|12=dodici|20=venti|30=trenta|40=quaranta|50=cinquanta|60=sessanta|70=settanta|80=ottanta|90=novanta|100=cento'
    pt = '1=um uma primeiro primeira|2=dois duas segundo segunda|3=tres terceiro terceira|4=quatro|5=cinco|6=seis|7=sete|8=oito|9=nove|10=dez|11=onze|12=doze|20=vinte|30=trinta|40=quarenta|50=cinquenta|60=sessenta|70=setenta|80=oitenta|90=noventa|100=cem'
}
$script:RA_NumberWordMaps = @{}
$script:RA_QuantityRegex = $null

function Get-NumberWordMap {
    param([string]$Lang)
    if (!$script:RA_NumberWords.ContainsKey($Lang)) { return }
    if (!$script:RA_NumberWordMaps.ContainsKey($Lang)) {
        $map = @{}
        foreach ($row in $script:RA_NumberWords[$Lang].Split('|')) {
            $value, $words = $row.Split('=')
            foreach ($word in $words.Split(' ')) { $map[$word] = [int]$value }
        }
        $all = ($map.Keys | Sort-Object Length -Descending) -join '|'
        # No tocar "5 second" ni "5 segundos": ahi la palabra es la unidad.
        $rx = '(?i)(?<!\d[\s\-]*|[\w''])(?<a>' + $all + ')(?:(?:-| y | e | und )(?<b>' + $all + '))?(?![\w''])'
        $script:RA_NumberWordMaps[$Lang] = @{ Map = $map; Regex = [regex]::new($rx) }
    }
    return $script:RA_NumberWordMaps[$Lang]
}

function ConvertFrom-NumberWords {
    # Cambia los numeros con letras por cifras entre \u0001 y \u0002 (opcionales).
    param([string]$Text, [string]$Lang)
    $words = Get-NumberWordMap $Lang
    if ($null -eq $words) { return $Text }
    $map = $words.Map
    $mark = [string][char]1
    $end = [string][char]2
    $out = [Text.StringBuilder]::new()
    $from = 0
    foreach ($hit in $words.Regex.Matches($Text)) {
        [void]$out.Append($Text.Substring($from, $hit.Index - $from))
        $a = $map[$hit.Groups['a'].Value]
        if (!$hit.Groups['b'].Success) { [void]$out.Append($mark + $a + $end) }
        else {
            $b = $map[$hit.Groups['b'].Value]
            if ($a -ge 20 -and $a -lt 100 -and $b -lt 10) { [void]$out.Append($mark + ($a + $b) + $end) }
            else {
                $link = $hit.Value.Substring($hit.Groups['a'].Length, $hit.Groups['b'].Index - $hit.Index - $hit.Groups['a'].Length)
                [void]$out.Append($mark + $a + $end + $link + $mark + $b + $end)
            }
        }
        $from = $hit.Index + $hit.Length
    }
    [void]$out.Append($Text.Substring($from))
    $plain = $out.ToString()
    # "mil" y "hundred" sin una cifra delante valen por si solos.
    $plain = [regex]::Replace($plain, '(?i)(?<![\d\u0002]\s*|\w)(?:mil|mille|tausend)\b', $mark + '1000' + $end)
    return [regex]::Replace($plain, '(?i)(?<![\d\u0002]\s*|\w)hundred\b', $mark + '100' + $end)
}

function ConvertFrom-RomanNumeral {
    param([string]$Text)
    $values = @{ I = 1; V = 5; X = 10; L = 50; C = 100 }
    $total = 0
    for ($i = 0; $i -lt $Text.Length; $i++) {
        $v = $values[[string]$Text[$i]]
        if ($i + 1 -lt $Text.Length -and $v -lt $values[[string]$Text[$i + 1]]) { $total -= $v } else { $total += $v }
    }
    return $total
}

function ConvertTo-NumericDates {
    # "May 12, 1987" y "12 de mayo de 1987" como 12/5/1987. Solo hace falta si
    # la otra version escribio la fecha con barras.
    param([string]$Text)
    $months = 'jan(?:uary)?|ene(?:ro)?|feb(?:ruary|rero)?|mar(?:ch|zo)?|apr(?:il)?|abr(?:il)?|may(?:o)?|june?|junio|july?|julio|aug(?:ust)?|ago(?:sto)?|sept?(?:ember|iembre)?|oct(?:ober|ubre)?|nov(?:ember|iembre)?|dec(?:ember)?|dic(?:iembre)?'
    $order = @{ jan = 1; ene = 1; feb = 2; mar = 3; apr = 4; abr = 4; may = 5; jun = 6; jul = 7; aug = 8; ago = 8; sep = 9; oct = 10; nov = 11; dec = 12; dic = 12 }
    $rx = '(?i)\b(?:(?<m>' + $months + ')\.? (?<d>\d{1,2})(?:st|nd|rd|th)?,?|(?<d>\d{1,2})(?:st|nd|rd|th)?(?: de)? (?<m>' + $months + ')\.?(?: del?|,)?) (?<y>\d{4})\b'
    return [regex]::Replace($Text, $rx, [Text.RegularExpressions.MatchEvaluator]{
        param($hit)
        '{0:00}/{1:00}/{2}' -f [int]$hit.Groups['d'].Value, $order[$hit.Groups['m'].Value.Substring(0, 3).ToLowerInvariant()], $hit.Groups['y'].Value
    })
}

function Get-NumberReadings {
    # Los valores que puede tener una cifra escrita en ese idioma. La escritura
    # literal siempre cuenta. Sin idioma no se equipara 1.234 a 1,234.
    param([string]$Number, [string]$Lang, [bool]$Measured)
    $Number
    $solo = $Number -replace '[ \u00a0\u202f]', ''
    if ($solo -cne $Number) { $solo }
    if (($Lang -or $Measured) -and $solo -match '^\d+[.,]\d{1,2}$') { $solo -replace ',', '.' }
    elseif ($solo -match '^\d{1,3}(?:([.,])\d{3})(?:\1\d{3})*(?!\1)[.,]\d+$') {
        $last = [Math]::Max($solo.LastIndexOf('.'), $solo.LastIndexOf(','))
        ($solo.Substring(0, $last) -replace '[.,]', '') + '.' + $solo.Substring($last + 1)
    } elseif ($Lang -and $solo -match '^\d{1,3}(?:([.,])\d{3})(?:\1\d{3})*$') {
        $one = $solo.IndexOfAny([char[]]'.,') -eq $solo.LastIndexOfAny([char[]]'.,')
        # En ingles el punto es decimal. En espanol valen las dos costumbres:
        # la de Espana (1.200) y la de Mexico (1,200).
        if ($Lang -ne 'en' -or $Matches[1] -eq ',') { $solo -replace '[.,]', '' }
        if ($one -and $solo -notmatch '0$' -and ($Matches[1] -eq ',') -eq ($Lang -ne 'en')) { $solo -replace ',', '.' }
    } elseif ($Lang -and $solo -match '^\d+[.,]\d{4,}$') { $solo -replace ',', '.' }
    elseif ($Lang -and $solo -match '^(\d{1,2})/(\d{1,2})/(\d{2}|\d{4})$' -and [int]$Matches[1] -le 31 -and [int]$Matches[2] -le 31) {
        # Fecha: el ingles suele poner el mes delante y los demas el dia.
        $Matches[2] + '/' + $Matches[1] + '/' + $Matches[3]
    }
}

function Get-TranslationQuantities {
    param([string]$Text, [string]$Lang = '')
    $plain = [regex]::Replace($Text.Normalize([Text.NormalizationForm]::FormD), '\p{Mn}', '')
    $plain = $plain -replace '(?i)\b(?:por ciento|pour cent|per cent|per cento|por cento)\b', '%'
    $plain = ConvertFrom-NumberWords $plain $Lang
    $mark = [string][char]1
    # Los siglos y los reyes: "siglo XXI" es "21st century".
    $plain = [regex]::Replace($plain, '(?<![\w.])(?:[XVI][IVXLC]+|(?<=(?i:siglos?|siecle|secolo|seculo) )[IVX])(?![\w])',
        [Text.RegularExpressions.MatchEvaluator]{ param($m) $mark + (ConvertFrom-RomanNumeral $m.Value) + [char]2 })
    # "Las 3 y media" son las 3:30.
    $plain = $plain -replace '(?i)(?<=\blas? )(\d{1,2}) y media\b', '$1:30' -replace '(?i)(?<=\blas? )(\d{1,2}) y cuarto\b', '$1:15'
    # 15h30, a la francesa.
    $plain = $plain -replace '(?<!\d)(\d{1,2}) ?h ?(\d{2})(?!\d)', '$1:$2'
    if ($plain -notmatch '\d') { return }
    if ($null -eq $script:RA_QuantityRegex) {
        $gap = '[ \t\u00a0\u202f]*'
        $scales = @($script:RA_Scales.Keys) -join '|'
        $words = @(foreach ($row in $script:RA_Units) { $row[1] }) -join '|'
        $speed = @($script:RA_Units | Where-Object { $_[0] -eq 'km/h' })[0][1]
        $links = 'to|through|until|and|by|times|y|e|a|al|hasta|por|bis|und|mal|au|et|par|per'
        $symbols = 'km/h|km|kg|[kKMGT]?[bB](?:/s)?|[kMG]?Hz|[kMG]?Wh|ms|s|mL|L|mg|cm|mm|m|g|ml|min|h'
        $script:RA_QuantityRegex = [regex]::new(
            '(?:(?<sign>[+\-=/\u2212\u2010-\u2014\u00d7\u00f7\u00b1]|(?<=\d ?)[xX](?= ?\d)|(?i:\b(?:minus|(?<!\b(?:al|lo|au|du|ao|pelo) )(?:menos|moins)|meno)\b)|' +
            '\b(?i:' + $links + ')\b)' + $gap + ')?' +
            '(?:(?<coin>[$\u20ac\u00a3\u00a5])' + $gap + ')?(?<opt>\u0001)?' +
            '(?<num>(?<!\d)\d{1,3}(?:[ \u00a0\u202f]\d{3})+(?![\d])(?:[.,]\d+)?|\d+(?:[.,:/]\d+)*)\u0002?' +
            '(?:' + $gap + '(?<short>[KMB]|bn)\b(?<=[$\u20ac\u00a3\u00a5]' + $gap + '[\d.,]+' + $gap + '(?:[KMB]|bn))' +
            '|(?:' + $gap + '|-)(?<scale>(?i:' + $scales + '))\b(?:\s+(?<scale2>(?i:' + $scales + '))\b)?(?:\s+(?:(?i:de|di)(?=\s)|d''))?)?' +
            '(?:(?:' + $gap + '|-)(?<unit>%|\u00b0[CF]|[$\u20ac\u00a3\u00a5]|(?i:' + $speed + ')\b|(?:' + $symbols + ')\b(?!/)|(?i:' + $words + ')\b|(?![xX]\b|(?i:' + $links + ')\b[ \u00a0]*\d)\p{L}+\b))?')
    }
    $half = '^[ \u00a0]?p\.? ?m\b|^ (?:de la|da|du|de l.|della|del) (?:tarde|noche|noite|soir|apres|sera|pomeriggio)'
    $previous = -1
    foreach ($hit in $script:RA_QuantityRegex.Matches($plain)) {
        $number = $hit.Groups['num'].Value
        $after = $hit.Groups['num'].Index + $hit.Groups['num'].Length
        $rest = $plain.Substring($after, [Math]::Min(24, $plain.Length - $after)).TrimStart([char]2)
        $readings = [Collections.Generic.List[string]]::new()
        foreach ($r in (Get-NumberReadings $number $Lang ($hit.Groups['unit'].Success -or $hit.Groups['scale'].Success -or $hit.Groups['coin'].Success))) { if (!$readings.Contains($r)) { $readings.Add($r) } }

        $factor = [decimal]1
        foreach ($name in 'scale', 'scale2') {
            $word = $hit.Groups[$name].Value
            if (!$word) { continue }
            foreach ($rx in $script:RA_Scales.Keys) {
                if ($word -notmatch ('^(?:' + $rx + ')$')) { continue }
                $times = [decimal]$script:RA_Scales[$rx]
                # "billion" es un millon de millones en frances y aleman.
                if ($rx -eq 'billion|billions' -and $Lang -in 'fr', 'de') { $times = [decimal]1e12 }
                $factor *= $times
                break
            }
        }
        switch -CaseSensitive ($hit.Groups['short'].Value) { 'K' { $factor = [decimal]1e3 } 'M' { $factor = [decimal]1e6 } 'B' { $factor = [decimal]1e9 } 'bn' { $factor = [decimal]1e9 } }
        if ($factor -ne 1) {
            $scaled = [Collections.Generic.List[string]]::new()
            # Con otra lectura, la literal engana: "3.200 millones" no son 3,2.
            if ($readings.Count -gt 1) { $readings.RemoveAt(0) }
            foreach ($r in $readings) {
                $value = [decimal]0
                if ($r -match '^\d+(?:\.\d+)?$' -and [decimal]::TryParse($r, [Globalization.NumberStyles]::Number, [Globalization.CultureInfo]::InvariantCulture, [ref]$value) -and $value -lt 1e12) {
                    $scaled.Add(($value * $factor).ToString('0.############', [Globalization.CultureInfo]::InvariantCulture))
                }
            }
            $readings = $scaled
        }

        $raw = $hit.Groups['unit'].Value
        $unit = ''
        $loose = $false
        $before = $plain.Substring(0, $hit.Groups['num'].Index)
        if ($raw -ceq 's' -and $rest -cmatch '^s\b' -and ($number -match '^(?:1[5-9]|20)\d0$' -or
            ($number -match '^[2-9]0$' -and $before -match '[''\u2019]$|\b(?i:the) $'))) {
            # "1990s": la decada, que en espanol son los noventa.
            if ($number.Length -eq 4) { $readings.Add($number.Substring(2)) } else { $readings.Add('19' + $number) }
        } elseif ($raw) {
            if ($raw -match '^(?:' + 'km/h|km|kg|[kKMGT]?[bB](?:/s)?|[kMG]?Hz|[kMG]?Wh|ms|s|mL|L|mg|cm|mm|m|g|min|h|%|\u00b0[CF]' + ')$' -and $raw -cne 'ml') { $unit = $raw }
            elseif ($raw -ceq 'ml') { $unit = 'mL' }
            elseif ($raw -match '^[$\u20ac\u00a3\u00a5]$') { $unit = Get-CoinUnit $raw }
            else {
                foreach ($row in $script:RA_Units) {
                    if ($raw -match ('^(?:' + $row[1] + ')$')) { $unit = $row[0]; break }
                }
            }
        }
        $coin = $hit.Groups['coin'].Value
        if ($coin -and $unit -notin 'peso', 'dollar', 'EUR', 'pound', 'yen') { $unit = (Get-CoinUnit $coin) + $(if ($unit) { '/' + $unit } else { '' }) }
        if ($number -match '^(\d{1,2})(?::(\d{2}))?$' -and [int]$Matches[1] -le 12) {
            $hour = [int]$Matches[1]
            $minutes = [string]$Matches[2]
            $pm = $rest -match $half -or $rest -match '^:\d\d[ \u00a0]?p'
            if ($pm -or $rest -match '^[ \u00a0]?a\.? ?m\b') {
                # 3 PM puede salir como 15:00 o 15 h.
                $loose = $true
                foreach ($h in $hour, $(if ($pm) { $hour % 12 + 12 } else { $hour % 12 })) {
                    if ($minutes) { $readings.Add("${h}:$minutes") } else { $readings.Add([string]$h); $readings.Add("${h}:00") }
                }
            }
        }

        # "Children under 12" son los menores de 12 anos.
        $age = !$unit -and $Lang -and $number -match '^\d{1,2}$' -and
            $before -match '\b(?i:under|over|aged?|age of|than|turned|menor(?:es)?(?: de)?|mayor(?:es)?(?: de)?|edad de)\s$'

        $sign = $hit.Groups['sign'].Value
        if ($sign -match '^[\u2212\u2010-\u2014\-]$') {
            # Un guion es un signo menos o un rango; en "COVID-19" y en una
            # raya de puntuacion no dice nada de la cifra.
            $at = $hit.Groups['sign'].Index
            $glued = $at + 1 -eq $hit.Groups['num'].Index -or $hit.Groups['coin'].Index -eq $at + 1
            $joined = $previous -ge 0 -and [string]::IsNullOrWhiteSpace($plain.Substring($previous, $at - $previous))
            $starts = $at -eq 0 -or $plain[$at - 1] -match '[\s(\[]'
            $sign = $(if ($joined -or ($glued -and $starts -and $hit.Groups['sign'].Value -notmatch '\u2014')) { '-' } else { '' })
        } elseif ($sign -match '^(?:minus|menos|moins|meno)$') { $sign = '-' }
        elseif ($sign -match '^[xX\u00d7]$') { $sign = 'x' }
        elseif ($sign -match '^\p{L}') { $sign = '?' }
        $previous = $hit.Index + $hit.Length
        [pscustomobject]@{ Readings = $readings.ToArray(); Sign = $sign; Unit = $unit; Clock = $loose; Age = $age; Optional = $hit.Groups['opt'].Success }
    }
}

function Get-CoinUnit {
    param([string]$Symbol)
    switch ([int][char]$Symbol) { 0x24 { 'dollar' } 0x20ac { 'EUR' } 0xa3 { 'pound' } 0xa5 { 'yen' } }
}

function Test-SameQuantity {
    param($A, $B)
    if ($A.Unit -cne $B.Unit -and !(($A.Clock -or $B.Clock) -and ($A.Unit + $B.Unit) -ceq 'h') -and
        !(($A.Age -or $B.Age) -and ($A.Unit + $B.Unit) -ceq 'year')) { return $false }
    if ($A.Sign -cne $B.Sign -and !(($A.Sign -eq '?' -and $B.Sign -in '-', 'x', '') -or ($B.Sign -eq '?' -and $A.Sign -in '-', 'x', ''))) { return $false }
    foreach ($r in $A.Readings) { if ($B.Readings -ccontains $r) { return $true } }
    return $false
}

function Compare-TranslationQuantities {
    # 'same', 'order' (las mismas cifras en otro orden) o 'changed'. Un numero
    # escrito con letras puede faltar en la otra version; una cifra, no.
    param([object[]]$Source, [object[]]$Target)
    $Source = @($Source | Where-Object { $null -ne $_ })
    $Target = @($Target | Where-Object { $null -ne $_ })
    $a = @($Source | Where-Object { !$_.Optional })
    $b = @($Target | Where-Object { !$_.Optional })
    if ($a.Count -eq $b.Count) {
        $same = $true
        for ($i = 0; $same -and $i -lt $a.Count; $i++) { $same = Test-SameQuantity $a[$i] $b[$i] }
        if ($same) { return 'same' }
    }
    # Alineacion en orden, saltando solo los opcionales.
    $n = $Source.Count
    $m = $Target.Count
    if ($n * $m -gt 10000) { return 'changed' }
    $row = New-Object bool[] ($m + 1)
    $row[0] = $true
    for ($j = 1; $j -le $m; $j++) { $row[$j] = $row[$j - 1] -and $Target[$j - 1].Optional }
    for ($i = 1; $i -le $n; $i++) {
        $x = $Source[$i - 1]
        $new = New-Object bool[] ($m + 1)
        $new[0] = $row[0] -and $x.Optional
        for ($j = 1; $j -le $m; $j++) {
            $y = $Target[$j - 1]
            $new[$j] = ($x.Optional -and $row[$j]) -or ($y.Optional -and $new[$j - 1]) -or ($row[$j - 1] -and (Test-SameQuantity $x $y))
        }
        $row = $new
    }
    if ($row[$m]) { return 'same' }
    foreach ($pair in @(@($a, $Target), @($b, $Source))) {
        $free = [Collections.Generic.List[object]]::new()
        foreach ($item in $pair[1]) { $free.Add($item) }
        foreach ($item in $pair[0]) {
            $found = -1
            for ($k = 0; $k -lt $free.Count; $k++) { if (Test-SameQuantity $item $free[$k]) { $found = $k; break } }
            if ($found -lt 0) { return 'changed' }
            $free.RemoveAt($found)
        }
    }
    return 'order'
}

function Test-StableTranslation {
    param([string]$Text, [string]$Result, [string[]]$Glossary, [string]$From = '', [string]$To = '')
    if (!(Test-TranslationContent $Text $Result $Glossary $From $To)) { return $false }
    if ($Text -notmatch '[.!?]\s|[\r\n]') { return $true }
    $source = Split-IntoSentences -Text $Text
    if ($source.Count -lt 2) { return $true }
    # El panel normaliza espacios en las partes de varias frases.
    $target = Split-IntoSentences -Text ($Result -replace '\s+', ' ')
    if ($source.Count -ne $target.Count) {
        # Conservar la parte unida solo si no se pierde la atribucion de
        # cantidades o terminos protegidos a una frase concreta.
        if ($Text -match '\d') { return $false }
        foreach ($term in $Glossary) {
            if ($Text -cmatch ('(?<!\w)' + [regex]::Escape($term) + '(?!\w)')) { return $false }
        }
        return $true
    }
    for ($i = 0; $i -lt $source.Count; $i++) {
        if (!(Test-TranslationContent $source[$i] $target[$i] $Glossary $From $To)) { return $false }
    }
    return $true
}

function Test-TranslationContent {
    # Con -AnyOrder vale que las mismas cantidades cambien de sitio.
    param([string]$Text, [string]$Result, [string[]]$Glossary, [string]$From = '', [string]$To = '', [switch]$AnyOrder)
    if ([string]::IsNullOrWhiteSpace($Result) -or $Result.Length -gt 8192 -or
        $Result -match 'RAZX|</?span\b|[\x00-\x08\x0b\x0c\x0e-\x1f]') { return $false }
    if ($Text.Length -gt 4096) { return $false }
    if ($Text -match '\d' -or $Result -match '\d') {
        $a = $Text
        $b = $Result
        if ($From -and $To) {
            $slash = '\b\d{1,2}/\d{1,2}/\d{4}\b'
            if ($a -match $slash -and $b -notmatch $slash) { $b = ConvertTo-NumericDates $b }
            elseif ($b -match $slash -and $a -notmatch $slash) { $a = ConvertTo-NumericDates $a }
        }
        $change = Compare-TranslationQuantities @(Get-TranslationQuantities $a $From) @(Get-TranslationQuantities $b $To)
        if ($change -eq 'changed' -or ($change -eq 'order' -and !$AnyOrder)) { return $false }
    }
    foreach ($term in $Glossary) {
        $rx = '(?<!\w)' + [regex]::Escape($term) + '(?!\w)'
        if ([regex]::Matches($Text,$rx).Count -ne [regex]::Matches($Result,$rx).Count) { return $false }
    }
    return $true
}

function Start-TranslationUnit {
    param([hashtable]$Queue, [int]$Index, [string]$Text, [hashtable]$Profile,
          [string]$Context = '', [string[]]$Glossary = @(), [switch]$Stable,
          [ValidateRange(0,2147483647)][int]$TimeoutMs = 0,
          [ValidateRange(0,5)][int]$Retries = 0, [long]$NowMs = 0, [switch]$RetrySentences)
    if ($RetrySentences -and (!$TimeoutMs -or !$Retries)) { throw 'Se requiere plazo y presupuesto' }
    if ($NowMs -lt 0 -or ($Retries -and !$TimeoutMs)) { throw 'Reloj o limite no valido' }
    if (!$Stable) { return }
    if ($Index -lt $Queue.Next -or $Index -ge ($Queue.Next + 8) -or $Queue.Ready.ContainsKey($Index) -or
        $Queue.Reviews.ContainsKey($Index) -or $Queue.Pending.ContainsKey($Index)) { return }
    if ([string]::IsNullOrWhiteSpace($Text) -or $Text.Length -gt 4096 -or $Context.Length -gt 512 -or
        $Glossary.Count -gt 32) { throw 'Entrada fuera de limites' }
    if ($null -eq $Glossary) { $Glossary = @() }
    $parts = @($Text, $Context)
    foreach ($field in 'From','To','Engine','Revision','Model','Normalizer') {
        $value = $Profile[$field]
        if ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value) -or $value.Length -gt 128) {
            throw 'Perfil incompleto'
        }
        $parts += $value
    }
    foreach ($term in $Glossary) {
        if ([string]::IsNullOrWhiteSpace($term) -or $term.Length -gt 100) { throw 'Glosario no valido' }
        $parts += $term
    }
    $key = ($parts | ForEach-Object { [string]$_.Length + ':' + $_ }) -join ''
    if ($Queue.Cache.Contains($key)) {
        $Queue.Ready[$Index] = @{Original=$Text;Text=$Queue.Cache[$key]}
        return [pscustomobject]@{Cached=$true;Index=$Index}
    }
    $id = [guid]::NewGuid().ToString('N')
    $Queue.Pending[$Index] = @{Id=$id;Key=$key;From=$Profile.From;To=$Profile.To;Text=$Text;Glossary=$Glossary.Clone()
        Started=$NowMs;Last=$NowMs;Timeout=$TimeoutMs;Remaining=$Retries;RetrySentences=[bool]$RetrySentences}
    [pscustomobject]@{Cached=$false;Turn=$Queue.Turn;Index=$Index;Id=$id}
}

# El supervisor envia el ticket original al vencer el plazo de un intento.
function Stop-TranslationUnit {
    param([hashtable]$Queue, $Ticket)
    if ($Ticket.Cached -or $Ticket.Turn -cne $Queue.Turn) { return 'stale' }
    $entry = $Queue.Pending[$Ticket.Index]
    if (!$entry -or $entry.Id -cne $Ticket.Id) { return 'stale' }
    $Queue.Pending.Remove($Ticket.Index)
    return 'cancelled'
}

function Complete-TranslationUnit {
    param([hashtable]$Queue, $Ticket, [string]$Result)
    $entry = $Queue.Pending[$Ticket.Index]
    if (!$Ticket.Cached -and $entry -and $entry.Timeout -and $Ticket.Turn -ceq $Queue.Turn -and
        $entry.Id -ceq $Ticket.Id) { throw 'Usar Update-TranslationAttempt con reloj' }
    Submit-TranslationResult $Queue $Ticket $Result
}

function Submit-TranslationResult {
    param([hashtable]$Queue, $Ticket, [string]$Result)
    if ($Ticket.Cached -or $Ticket.Turn -cne $Queue.Turn) { return 'stale' }
    $entry = $Queue.Pending[$Ticket.Index]
    if (!$entry -or $entry.Id -cne $Ticket.Id) { return 'stale' }
    if (!(Test-StableTranslation $entry.Text $Result $entry.Glossary $entry.From $entry.To)) {
        return Set-TranslationReview $Queue $Ticket.Index $entry
    }
    $Queue.Pending.Remove($Ticket.Index)
    $Queue.Ready[$Ticket.Index] = @{Original=$entry.Text;Text=$Result}
    # La recuperacion frase a frase no equivale a traducir con el contexto original.
    if ($entry.Segments) { return 'ready' }
    if (!$Queue.Cache.Contains($entry.Key) -and $Queue.Cache.Count -ge $Queue.Capacity) { $Queue.Cache.RemoveAt(0) }
    $Queue.Cache[$entry.Key] = $Result
    return 'ready'
}

# El consumidor serializado conserva solo la mejor opcion admisible.
# Nunca colocar una revision en Ready ni en Cache.
function Set-TranslationReview {
    param([hashtable]$Queue, [int]$Index, [hashtable]$Entry, [hashtable[]]$Candidates = @())
    if ($Queue.ReviewMode -and !$Queue.Subtitles) {
        $view = Resolve-TranslationReview -Original $Entry.Text -Mode A2 -Glossary $Entry.Glossary -Candidates $Candidates -From $Entry.From -To $Entry.To
        $Queue.Reviews[$Index] = @{
            Id = $Entry.Id; Original = $Entry.Text; From = $Entry.From; To = $Entry.To
            View = $view; Mode = $Queue.ReviewMode; Prompted = $false
        }
    }
    $Queue.Pending.Remove($Index)
    return 'review'
}

# Entrada del evaluador para un bloque completo al terminar los reintentos.
# Un ticket de segmento nunca puede presentar una respuesta de bloque.
function Submit-TranslationReview {
    param([hashtable]$Queue, $Ticket, [hashtable[]]$Candidates, [long]$NowMs = 0)
    $entry = $Queue.Pending[$Ticket.Index]
    if ($Ticket.Cached -or $Ticket.Turn -cne $Queue.Turn -or !$entry -or $entry.Id -cne $Ticket.Id) {
        return @{Status='stale'}
    }
    if ($entry.Segments -or $Candidates.Count -gt 8) { throw 'Entrada de revision no valida' }
    if ($entry.Timeout) {
        if (!$PSBoundParameters.ContainsKey('NowMs') -or $NowMs -lt $entry.Last) { throw 'Reloj no valido' }
        if (($NowMs - $entry.Started) -ge $entry.Timeout) {
            return Update-TranslationAttempt $Queue $Ticket $NowMs
        }
    }
    return @{Status=(Set-TranslationReview $Queue $Ticket.Index $entry $Candidates)}
}

function Confirm-TranslationReview {
    param([hashtable]$Queue, $Prompt, [Parameter(Mandatory)][ValidateSet('A1','A2')][string]$Choice)
    $row = $Queue.Reviews[$Queue.Next]
    if (!$Prompt -or !$row -or !$row.Prompted -or $row.Mode -ne 'B' -or $Prompt.Turn -cne $Queue.Turn -or
        $Prompt.Index -ne $Queue.Next -or $Prompt.ReviewId -cne $row.Id) { return 'stale' }
    if ($Choice -eq 'A2' -and $row.View.Action -ne 'translation') { return 'unavailable' }
    $row.Mode = $Choice
    return 'confirmed'
}

function Receive-TranslationUnit {
    param([hashtable]$Queue)
    if ($Queue.Subtitles) { throw 'Usar Get-TranslationSubtitle con el turno y la frase activa' }
    $index = $Queue.Next
    $review = $Queue.Reviews[$index]
    if ($review) {
        if ($review.Mode -eq 'B') {
            if ($review.Prompted) { return }
            $review.Prompted = $true
            return [pscustomobject]@{
                Turn=$Queue.Turn; Index=$index; ReviewId=$review.Id; Action='pause'
                Text=$null; Original=$review.Original; Warning=$review.View.Warning
                CanTranslate=($review.View.Action -eq 'translation'); Cacheable=$false
                Preview=$(if ($review.View.Action -eq 'translation') { $review.View.Text } else { $null })
            }
        }
        $view = $review.View
        if ($review.Mode -eq 'A1') {
            $view = Resolve-TranslationReview -Original $review.Original -Mode A1
            $view.Warning = $review.View.Warning
        }
        $lang = if ($view.Action -eq 'translation') { $review.To } else { $review.From }
        $Queue.Reviews.Remove($index)
        $Queue.Next++
        return [pscustomobject]@{
            Turn=$Queue.Turn; Index=$index; Action=$view.Action; Language=$lang
            Text=$view.Text; Original=$review.Original; Warning=$view.Warning; Cacheable=$false
        }
    }
    if (!$Queue.Ready.ContainsKey($index)) { return }
    $row = [pscustomobject]@{Turn=$Queue.Turn;Index=$index;Text=$Queue.Ready[$index].Text}
    $Queue.Ready.Remove($index)
    $Queue.Next++
    return $row
}

# Reloj monotono inyectado por el consumidor. El vencimiento gana en el limite.
function Update-TranslationAttempt {
    param([hashtable]$Queue, $Ticket, [long]$NowMs, [string]$Result)
    $entry = $Queue.Pending[$Ticket.Index]
    if ($Ticket.Cached -or $Ticket.Turn -cne $Queue.Turn -or !$entry -or $entry.Id -cne $Ticket.Id) {
        return @{Status='stale'}
    }
    if (!$entry.Timeout -or $NowMs -lt $entry.Last) { throw 'Reloj no valido' }
    $entry.Last = $NowMs
    if (($NowMs - $entry.Started) -lt $entry.Timeout) {
        if ($PSBoundParameters.ContainsKey('Result')) {
            if ($entry.Segments) {
                $n = $entry.Output.Count
                if (!(Test-StableTranslation $entry.Segments[$n] $Result $entry.Glossary $entry.From $entry.To)) {
                    return @{Status=(Set-TranslationReview $Queue $Ticket.Index $entry)}
                }
                $entry.Output.Add($Result.Trim())
                if ($entry.Output.Count -lt $entry.Segments.Count) {
                    return New-TranslationSegmentRequest $Queue $Ticket.Index
                }
                $Result = $entry.Output -join ' '
            } elseif ($entry.RetrySentences -and $entry.Remaining -gt 0 -and
                !(Test-StableTranslation $entry.Text $Result $entry.Glossary $entry.From $entry.To)) {
                $pieces = Split-IntoSentences -Text $entry.Text
                if ($pieces.Count -ge 2 -and $pieces.Count -le 8) {
                    $entry.Remaining--
                    $entry.Started = $NowMs
                    $entry.Segments = $pieces.ToArray()
                    $entry.Output = [Collections.Generic.List[string]]::new()
                    return New-TranslationSegmentRequest $Queue $Ticket.Index
                }
            }
            return @{Status=(Submit-TranslationResult $Queue $Ticket $Result)}
        }
        return @{Status='waiting'}
    }
    if ($entry.Segments -or !$entry.Remaining) {
        return @{Status=(Set-TranslationReview $Queue $Ticket.Index $entry)}
    }
    $entry.Remaining--
    $entry.Started = $NowMs
    $entry.Id = [guid]::NewGuid().ToString('N')
    $next = [pscustomobject]@{Cached=$false;Turn=$Queue.Turn;Index=$Ticket.Index;Id=$entry.Id}
    return @{Status='retry';Ticket=$next}
}

# El reproductor lleva el reloj. Un salto manual requiere Reset-TranslationQueue.
function Get-TranslationSubtitle {
    param(
        [Parameter(Mandatory)][hashtable]$Queue,
        [Parameter(Mandatory)][string]$Turn,
        [Parameter(Mandatory)][ValidateRange(0,2147483646)][int]$Index,
        [Parameter(Mandatory)][string]$Original
    )
    if (!$Queue.Subtitles) { throw 'Se requiere una cola de subtitulos' }
    $view = [pscustomobject]@{Turn=$Turn;Index=$Index;Status='stale';Text=$null}
    if ($Turn -cne $Queue.Turn -or $Index -lt $Queue.Next) { return $view }
    $ready = $Queue.Ready[$Index]
    $pending = $Queue.Pending[$Index]
    if (($ready -and ![string]::Equals($ready.Original,$Original,[StringComparison]::Ordinal)) -or
        ($pending -and ![string]::Equals($pending.Text,$Original,[StringComparison]::Ordinal))) {
        $view.Status = 'mismatch'
        return $view
    }
    # Eliminar solo indices anteriores. Conservar traducciones adelantadas.
    foreach ($map in @($Queue.Pending,$Queue.Ready)) {
        foreach ($key in @($map.Keys)) {
            if ($key -lt $Index) { $map.Remove($key) }
        }
    }
    $Queue.Next = $Index
    $view.Status = 'waiting'
    if ($ready) {
        $view.Status = 'ready'
        $view.Text = $ready.Text
    }
    return $view
}


# Solo el consumidor genera estos tickets. El motor recibe una frase por turno.
function New-TranslationSegmentRequest {
    param([hashtable]$Queue, [int]$Index)
    $entry = $Queue.Pending[$Index]
    $entry.Id = [guid]::NewGuid().ToString('N')
    $next = [pscustomobject]@{Cached=$false;Turn=$Queue.Turn;Index=$Index;Id=$entry.Id}
    return @{Status='segment';Ticket=$next;Text=$entry.Segments[$entry.Output.Count]}
}

# Politica pura para el consumidor de review. Solo candidatos del bloque
# vigente, ya ordenados por el evaluador. No escribe en la cola ni en cache.
function Resolve-TranslationReview {
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Original,
        [ValidateSet('A1','A2','B')][string]$Mode = 'A2',
        [hashtable[]]$Candidates = @(),
        [string[]]$Glossary = @(),
        [switch]$Subtitles,
        [string]$From = '',
        [string]$To = ''
    )
    $view = [pscustomobject]@{
        Action = 'original'; Text = $Original; Original = $Original
        Warning = 'unverified'; Cacheable = $false
    }
    if ($Subtitles) {
        $view.Action = 'hide-subtitle'
        $view.Text = $null
    } elseif ($Mode -eq 'B') {
        $view.Action = 'pause'
        $view.Text = $null
    } elseif ($Mode -eq 'A2') {
        foreach ($candidate in $Candidates) {
            if (!$candidate -or $candidate.Original -isnot [string] -or
                $candidate.Text -isnot [string] -or $candidate.Reason -isnot [string] -or
                $candidate.Complete -isnot [bool] -or !$candidate.Complete -or
                ![string]::Equals($candidate.Original,$Original,[StringComparison]::Ordinal) -or
                $candidate.Reason -cnotin @('style','ambiguity')) { continue }
            if (!(Test-TranslationContent $Original $candidate.Text $Glossary $From $To -AnyOrder:($candidate.Reason -ceq 'ambiguity'))) { continue }
            $view.Action = 'translation'
            $view.Text = $candidate.Text
            $view.Warning = $candidate.Reason
            break
        }
    }
    return $view
}

# Negaciones por idioma, sin tildes. Lost: las que no pueden desaparecer sin
# cambiar el sentido. Kept: todo lo que en la traduccion las puede expresar.
$script:RA_Negation = @{
    en = @{
        Lost = "\b(?:not|never|nobody|nothing|neither|without|cannot|no one|none)\b|\w+n['\u2019]t\b|\bno (?=\p{Ll})"
        Kept = "\b(?:not?|never|nobody|nothing|neither|nor|none|nowhere|without|cannot|hardly|barely|scarcely|rarely|seldom|unless|lack\w*|fail\w*|refus\w*|declin\w*|den(?:y|ie)\w*|avoid\w*|prevent\w*|forb\w*|prohibit\w*|ban(?:s|ned)?|absen\w*|far from|un(?!der|til|i|less)\w{4,}|(?:in|im|ir|il)\w{2,}(?:able|ible|bly)|dis(?:agree|like|appear|allow|able|trust|regard)\w*|\w{3,}less|\w+-free|free (?:of|from))\b|\w+n['\u2019]t\b"
    }
    es = @{
        Lost = '\b(?:no|nunca|jamas|nadie|ningun[oa]?|tampoco|sin)\b'
        Kept = '\b(?:no|nunca|jamas|nadie|nada|ningun[oa]?|tampoco|ni|sin|apenas|falt\w*|carec\w*|careci\w*|neg(?:ar|o|aron|aba|ado)\w*|nieg\w*|evit\w*|imped\w*|impid\w*|deja(?:r|n|ron)? de|dejo de|prohib\w*|rechaz\w*|rehus\w*|ausen\w*|lejos de|en (?:vez|lugar) de|(?:in|im|ir)\w{2,}bles?|(?:in|im|ir)\w{2,}blemente|incapa\w*|inutil\w*|des(?:conoc|aparec|conf|activ|obed|habil|cuid)\w*)\b'
    }
    fr = @{
        Lost = "\b(?:ne|n['\u2019]\w+|jamais|personne ne|rien|aucune?|sans)\b"
        Kept = "\b(?:ne|n['\u2019]\w+|non|pas|jamais|personne|rien|aucune?|sans|ni|manqu\w*|refus\w*|evit\w*|empech\w*|interdi\w*|(?:in|im|ir)\w{2,}(?:able|ible)s?|incapable)\b"
    }
    de = @{
        Lost = '\b(?:nicht|nie|niemals|niemand\w*|nichts|kein\w*|ohne)\b'
        Kept = '\b(?:nicht|nie|niemals|niemand\w*|nichts|nein|kein\w*|ohne|weder|noch|kaum|fehl\w*|weiger\w*|vermeid\w*|verhinder\w*|verbot\w*|un(?!d|ter|s)\w{4,}|\w{3,}(?:los|frei)\w{0,2})\b'
    }
    it = @{
        Lost = '\b(?:non|mai|nessun\w*|niente|nulla|senza|neanche|nemmeno)\b'
        Kept = '\b(?:non?|mai|nessun\w*|niente|nulla|senza|neanche|nemmeno|manc\w*|rifiut\w*|evit\w*|imped\w*|viet\w*|(?:in|im|ir)\w{2,}bil[ei]|incapac\w*)\b'
    }
    pt = @{
        Lost = '\b(?:nao|nunca|jamais|ninguem|nenhum\w*|sem|tampouco)\b'
        Kept = '\b(?:nao|nunca|jamais|ninguem|nada|nenhum\w*|nem|sem|tampouco|falt\w*|recus\w*|evit\w*|imped\w*|proib\w*|(?:in|im|ir)\w{2,}(?:vel|veis)|incapa\w*)\b'
    }
}

function Test-TranslationLoss {
    # Si a la traduccion le falta algo que cambia el sentido: una negacion,
    # buena parte del texto o la traduccion misma (sale el original igual).
    # Mira palabras, no significado: una negacion mal puesta no la ve.
    param([string]$Original, [string]$Text, [string]$From, [string]$To)
    if (!$From -or !$To -or $From -eq $To) { return $false }
    $clean = foreach ($value in $Original, $Text) { [regex]::Replace($value.Normalize([Text.NormalizationForm]::FormD), '\p{Mn}', '').Trim() }
    $words = [regex]::Matches($clean[0], '\p{L}{2,}').Count
    $lower = [regex]::Matches($clean[0], '(?<![\p{L}/\\._-])\p{Ll}{2,}(?![/\\_]|\.\w)').Count
    if ($lower -ge 4 -and [string]::Equals($clean[0], $clean[1], [StringComparison]::OrdinalIgnoreCase)) { return $true }
    if ($words -ge 10) {
        $rate = [regex]::Matches($clean[1], '\p{L}').Count / [double][regex]::Matches($clean[0], '\p{L}').Count
        if ($rate -lt 0.45 -or $rate -gt 2.6) { return $true }
    }
    $source = $script:RA_Negation[$From]
    $target = $script:RA_Negation[$To]
    if ($null -eq $source -or $null -eq $target) { return $false }
    # "It is cheap, isn't it?": la coletilla no niega la frase.
    $body = $clean[0] -replace "(?i),\s*(?:\w+n['\u2019]t \w+|no|verdad|nicht wahr|n['\u2019]est-ce pas|non e vero|nao e)\s*\?", '?'
    # "Nothing but the truth" es solo la verdad.
    $body = $body -replace '(?i)\bnothing but\b|\bnada mas que\b|\bno mas que\b', ''
    return ($body -match ('(?i)' + $source.Lost) -and $clean[1] -notmatch ('(?i)' + $target.Kept))
}

# Clasificacion conservadora para el productor serial:
#  - 'unverified': cambia una cifra, una unidad o un nombre protegido, o falta
#    una negacion o parte del texto. Se vuelve al original.
#  - 'ambiguity': las mismas cifras, en otro orden o en otra frase, que puede
#    ser la gramatica del otro idioma, o un termino del usuario traducido de
#    otra manera. Se lee la traduccion con aviso.
#  - 'style': falta el signo inicial de una pregunta en espanol.
function Get-TranslationPartCheck {
    param([string]$Original, [string]$Text, [string]$Target, [string[]]$Glossary = @(), [string]$Source = '', [object[]]$Terms = @())
    $to = $(if ($Source) { $Target } else { '' })
    $stable = Test-StableTranslation $Original $Text $Glossary $Source $to
    if (!$stable -and !(Test-TranslationContent $Original $Text $Glossary $Source $to -AnyOrder)) { return 'unverified' }
    if (Test-TranslationLoss $Original $Text $Source $Target) { return 'unverified' }
    if (!$stable -or ($Terms.Count -and !(Test-TranslationTerms $Original $Text $Terms))) { return 'ambiguity' }
    if ($Target -eq 'es' -and $Original -match '\?\s*$' -and $Text -match '\?\s*$' -and
        $Text -notmatch '\u00bf' -and $Text -match '\p{L}' -and $Text -cne $Original -and
        $Original -notmatch '[.!?]\s+\S' -and $Text -notmatch '[.!?]\s+\S') {
        return 'style'
    }
    return ''
}

function Get-TranslationPartDecision {
    param([string]$Original, [string]$Text, [string]$Target, [string]$Mode, [switch]$Subtitles, [string]$Source = '')
    $reason = Get-TranslationPartCheck $Original $Text $Target @() $Source
    if (!$reason) {
        return [pscustomobject]@{Action='translation';Text=$Text;Warning='';Cacheable=$true}
    }
    $candidate = @{Original=$Original;Text=$Text;Reason=$reason;Complete=($reason -ne 'unverified')}
    # Para B, la interfaz conserva la decision. Solo se ofrece texto elegible.
    $policy = if ($Mode -eq 'A1') { 'A1' } else { 'A2' }
    $view = Resolve-TranslationReview -Original $Original -Mode $policy -Candidates @($candidate) -Subtitles:$Subtitles -From $Source -To $(if ($Source) { $Target } else { '' })
    $view.Warning = $reason
    return $view
}
