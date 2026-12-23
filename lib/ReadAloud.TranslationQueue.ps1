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

function Get-TranslationSignature {
    param([string]$Text)
    # Conservar cada grupo, el signo y su unidad. No equiparar 1.234 a 1,234.
    # Las operaciones y las unidades se comparan junto al valor. Los signos
    # separados por espacios tampoco deben desaparecer.
    if ($Text -notmatch '\d') { return }
    $number = '(?:(?:[+\-=/\u2212\u2010-\u2014\u00d7\u00f7\u00b1]|(?<=\d)[xX]|(?<=\d )[xX])[ \t\u00a0\u202f]*)?(?:[$\u20ac\u00a3\u00a5][ \t\u00a0\u202f]*)?\d+(?:[.,:/]\d+)*'
    $space = '[ \t\u00a0\u202f]*'
    $scale = '(?i:millions?|mill\u00f3n|millones|billions?|bill\u00f3n|billones|trillions?|thousand|mil)\b'
    $symbol = 'km/h|km|kg|[kKMGT]?[bB](?:/s)?|[kMG]?Hz|[kMG]?Wh|ms|s|mL|L|mg|cm|mm|m|g|ml|USD|EUR|MXN|min|h'
    $pattern = '(?<amount>' + $number + ')' + '(?:' + $space + '(?<scale>' + $scale + ')(?:\s+(?i:de)\b)?)?' +
        '(?:' + $space + '(?<unit>%|\u00b0[CF]|(?:' + $symbol + '|(?![xX]\b)\p{L}+)\b))?'
    foreach ($hit in [regex]::Matches($Text,$pattern,'None',[timespan]::FromMilliseconds(100))) {
        $v = $hit.Groups['amount'].Value -replace '[ \t\u00a0\u202f]',''
        $scaleName = switch -Regex ($hit.Groups['scale'].Value) {
            '^(millions?|mill\u00f3n|millones)$' { 'million'; break }
            '^(thousand|mil)$' { 'thousand'; break }
            '^billions?$' { 'billion'; break }
            '^(bill\u00f3n|billones|trillions?)$' { 'trillion'; break }
            default { '' }
        }
        $v += $scaleName
        $unit = $hit.Groups['unit'].Value
        if ($unit) {
            # Simbolos sensibles a mayusculas. Solo traducir palabras conocidas.
            $canonical = switch -Regex ($unit) {
                '^(kilograms?|kilogramos?)$' { 'kg'; break }
                '^(milligrams?|miligramos?)$' { 'mg'; break }
                '^(grams?|gramos?)$' { 'g'; break }
                '^(milliliters?|mililitros?)$' { 'mL'; break }
                '^(liters?|litros?)$' { 'L'; break }
                '^(kilometers?|kil\u00f3metros?)$' { 'km'; break }
                '^(centimeters?|cent\u00edmetros?)$' { 'cm'; break }
                '^(millimeters?|mil\u00edmetros?)$' { 'mm'; break }
                '^(meters?|metros?)$' { 'm'; break }
                '^(milliseconds?|milisegundos?)$' { 'ms'; break }
                '^(seconds?|segundos?)$' { 's'; break }
                '^(minutes?|minutos?)$' { 'min'; break }
                '^(hours?|horas?)$' { 'h'; break }
                '^(days?|d\u00edas?)$' { 'day'; break }
                '^(months?|mes(?:es)?)$' { 'month'; break }
                '^(years?|a\u00f1os?)$' { 'year'; break }
                '^(dollars?|d\u00f3lar(?:es)?)$' { 'dollar'; break }
                '^pesos?$' { 'peso'; break }
                '^euros?$' { 'EUR'; break }
                '^gigabytes?$' { 'GB'; break }
                '^megabytes?$' { 'MB'; break }
                '^megabits?$' { 'Mb'; break }
                default {
                    if ($unit -ceq 'ml') { 'mL' }
                    elseif ($unit -match ('^(?:' + $symbol + '|%|\u00b0[CF])$')) { $unit }
                    else { '' }
                }
            }
            $v += $canonical
        }
        if ($v -match '^([+\-\u2212]?\d+)[.,](\d{1,2})([^\d.,:/].*)$') {
            $v = $Matches[1]+'.'+$Matches[2]+$Matches[3]
        } elseif ($v -match '^([+\-\u2212]?\d{1,3})([.,])(\d{3})(?!\2)[.,](\d{2})(.*)$') {
            $v = $Matches[1]+$Matches[3]+'.'+$Matches[4]+$Matches[5]
        }
        $v
    }
}

function Test-StableTranslation {
    param([string]$Text, [string]$Result, [string[]]$Glossary)
    if (!(Test-TranslationContent $Text $Result $Glossary)) { return $false }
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
        if (!(Test-TranslationContent $source[$i] $target[$i] $Glossary)) { return $false }
    }
    return $true
}

function Test-TranslationContent {
    param([string]$Text, [string]$Result, [string[]]$Glossary)
    if ([string]::IsNullOrWhiteSpace($Result) -or $Result.Length -gt 8192 -or
        $Result -match 'RAZX|</?span\b|[\x00-\x08\x0b\x0c\x0e-\x1f]') { return $false }
    if ($Text.Length -gt 4096) { return $false }
    if ((@(Get-TranslationSignature $Text) -join '|') -cne (@(Get-TranslationSignature $Result) -join '|')) {
        return $false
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
    if (!(Test-StableTranslation $entry.Text $Result $entry.Glossary)) {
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
        $view = Resolve-TranslationReview -Original $Entry.Text -Mode A2 -Glossary $Entry.Glossary -Candidates $Candidates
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
                if (!(Test-StableTranslation $entry.Segments[$n] $Result $entry.Glossary)) {
                    return @{Status=(Set-TranslationReview $Queue $Ticket.Index $entry)}
                }
                $entry.Output.Add($Result.Trim())
                if ($entry.Output.Count -lt $entry.Segments.Count) {
                    return New-TranslationSegmentRequest $Queue $Ticket.Index
                }
                $Result = $entry.Output -join ' '
            } elseif ($entry.RetrySentences -and $entry.Remaining -gt 0 -and
                !(Test-StableTranslation $entry.Text $Result $entry.Glossary)) {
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
        [switch]$Subtitles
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
            if (!(Test-StableTranslation $Original $candidate.Text $Glossary)) { continue }
            $view.Action = 'translation'
            $view.Text = $candidate.Text
            $view.Warning = $candidate.Reason
            break
        }
    }
    return $view
}

# Clasificacion conservadora para el productor serial. No estima fidelidad
# semantica. Solo la falta del signo inicial en una pregunta completa en
# espanol se admite como duda de estilo.
function Get-TranslationPartCheck {
    param([string]$Original, [string]$Text, [string]$Target, [string[]]$Glossary = @())
    if (!(Test-StableTranslation $Original $Text $Glossary)) { return 'unverified' }
    if ($Target -eq 'es' -and $Original -match '\?\s*$' -and $Text -match '\?\s*$' -and
        $Text -notmatch '\u00bf' -and $Text -match '\p{L}' -and $Text -cne $Original -and
        $Original -notmatch '[.!?]\s+\S' -and $Text -notmatch '[.!?]\s+\S') {
        return 'style'
    }
    return ''
}

function Get-TranslationPartDecision {
    param([string]$Original, [string]$Text, [string]$Target, [string]$Mode, [switch]$Subtitles)
    $reason = Get-TranslationPartCheck $Original $Text $Target
    if (!$reason) {
        return [pscustomobject]@{Action='translation';Text=$Text;Warning='';Cacheable=$true}
    }
    $candidate = @{Original=$Original;Text=$Text;Reason=$reason;Complete=($reason -eq 'style')}
    # Para B, la interfaz conserva la decision. Solo se ofrece texto elegible.
    $policy = if ($Mode -eq 'A1') { 'A1' } else { 'A2' }
    $view = Resolve-TranslationReview -Original $Original -Mode $policy -Candidates @($candidate) -Subtitles:$Subtitles
    $view.Warning = $reason
    return $view
}
