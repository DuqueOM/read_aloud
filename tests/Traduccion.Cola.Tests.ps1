# La cola de traduccion: orden, plazos, reintentos, cache y politica de dudas.
BeforeAll {
    . "$PSScriptRoot/../lib/ReadAloud.Text.ps1"
    . "$PSScriptRoot/../lib/ReadAloud.TranslationQueue.ps1"
    $pairs = Import-Csv "$PSScriptRoot/fixtures/traduccion/casos.tsv" -Delimiter ([char]9) -Encoding UTF8
}
Describe 'Entrega estable al lector' {
    BeforeEach {
        $q = New-TranslationQueue 2
        $p = @{From='en';To='es';Engine='cpu';Revision='r1';Model='local';Normalizer='n1'}
    }
    It 'admite el corpus bilingue de referencia en ambas direcciones' {
        foreach ($pair in $pairs) {
            foreach ($lang in 'es','en') {
                $other = if ($lang -eq 'es') {'en'} else {'es'}
                Test-StableTranslation $pair.$lang $pair.$other @('OpenAI','git pull --ff-only') | Should -BeTrue -Because $pair.id
            }
        }
    }
    It 'no entrega borradores, huecos ni respuestas fuera de ventana' {
        Start-TranslationUnit $q 0 'draft' $p | Should -BeNullOrEmpty
        Start-TranslationUnit $q 8 'too far' $p -Stable | Should -BeNullOrEmpty
        $b = Start-TranslationUnit $q 1 'second' $p -Stable
        $a = Start-TranslationUnit $q 0 'first' $p -Stable
        Complete-TranslationUnit $q $b 'segunda' | Should -Be 'ready'
        Receive-TranslationUnit $q | Should -BeNullOrEmpty
        Complete-TranslationUnit $q $a 'primera' | Should -Be 'ready'
        (Receive-TranslationUnit $q).Text | Should -BeExactly 'primera'
        Complete-TranslationUnit $q $a 'cambiada' | Should -Be 'stale'
        (Receive-TranslationUnit $q).Text | Should -BeExactly 'segunda'
        Receive-TranslationUnit $q | Should -BeNullOrEmpty
    }
    It 'descarta solicitudes anteriores y audio preparado al saltar' {
        $a = Start-TranslationUnit $q 0 'before' $p -Stable
        $b = Start-TranslationUnit $q 1 'later' $p -Stable
        Complete-TranslationUnit $q $b 'despues' | Should -Be 'ready'
        Reset-TranslationQueue $q
        $actual = Start-TranslationUnit $q 0 'now' $p -Stable
        Complete-TranslationUnit $q $a 'antes' | Should -Be 'stale'
        Complete-TranslationUnit $q $actual 'ahora' | Should -Be 'ready'
        (Receive-TranslationUnit $q).Text | Should -Be 'ahora'
        Receive-TranslationUnit $q | Should -BeNullOrEmpty
    }
    It 'exige validacion tambien al reintentar' {
        $a = Start-TranslationUnit $q 0 'Pay 24 euros' $p -Stable
        Complete-TranslationUnit $q $a 'Paga 42 euros' | Should -Be 'review'
        $q.Cache.Count | Should -Be 0
        $b = Start-TranslationUnit $q 0 'Pay 24 euros' $p -Stable
        Complete-TranslationUnit $q $a 'Paga 24 euros' | Should -Be 'stale'
        Complete-TranslationUnit $q $b 'Paga 24 euros' | Should -Be 'ready'
    }
    It 'separa los perfiles, el contexto y los glosarios sin filtrar entre sesiones' {
        $ticket = Start-TranslationUnit $q 0 'Hello' $p -Stable
        Complete-TranslationUnit $q $ticket 'Hola' | Should -Be 'ready'
        Reset-TranslationQueue $q
        (Start-TranslationUnit $q 0 'Hello' $p -Stable).Cached | Should -BeTrue
        foreach ($field in $p.Keys) {
            $copy = $p.Clone()
            $copy[$field] += '2'
            Reset-TranslationQueue $q
            (Start-TranslationUnit $q 0 'Hello' $copy -Stable).Cached | Should -BeFalse
        }
        Reset-TranslationQueue $q
        (Start-TranslationUnit $q 0 'Hello' $p -Stable -Context 'a').Cached | Should -BeFalse
        (Start-TranslationUnit $q 1 'Hello' $p -Stable -Glossary 'a').Cached | Should -BeFalse
        (Start-TranslationUnit $q 2 'hello' $p -Stable).Cached | Should -BeFalse
        Reset-TranslationQueue $q -Forget
        $q.Cache.Count | Should -Be 0
        (Start-TranslationUnit $q 0 'Hello' $p -Stable).Cached | Should -BeFalse
    }
    It 'acota la memoria de traducciones' {
        foreach ($i in 1..4) {
            Reset-TranslationQueue $q
            $t = Start-TranslationUnit $q 0 "Line $i" $p -Stable
            Complete-TranslationUnit $q $t "Linea $i" | Should -Be 'ready'
        }
        $q.Cache.Count | Should -Be 2
        Reset-TranslationQueue $q
        (Start-TranslationUnit $q 0 'Line 1' $p -Stable).Cached | Should -BeFalse
    }
    It 'bloquea cambios numericos, marcadores y nombres' {
        foreach ($bad in '5 kg','50 km','5 KM','5 km 5 km','RAZXA 5 km','<span>5 km</span>','') {
            Test-StableTranslation '5 km' $bad | Should -BeFalse
        }
        Test-StableTranslation 'OpenAI 24 MB' 'Openai 24 MB' @('OpenAI') | Should -BeFalse
        Test-StableTranslation '5%-10%' '5%10%' | Should -BeFalse
        Test-StableTranslation '1.10.3' '1103' | Should -BeFalse
        Test-StableTranslation '1.234' '1,234' | Should -BeFalse
        Test-StableTranslation '1.234,56 euros' '1,234.56 euros' | Should -BeTrue
    }
    It 'comprueba la operacion y la unidad cuando hay espacios' {
        Test-StableTranslation '12 + 7 = 19' '12 - 7 = 19' | Should -BeFalse
        Test-StableTranslation '5% - 10%' '5% 10%' | Should -BeFalse
        Test-StableTranslation '5% - 10%' '5%-10%' | Should -BeTrue
        Test-StableTranslation '24 meters' '24 metros' | Should -BeTrue
        Test-StableTranslation '24 meters' '24 km' | Should -BeFalse
        Test-StableTranslation '12 x 20 cm' '12 20 cm' | Should -BeFalse
        Test-StableTranslation ('32 '+[char]176+'F') ('32 '+[char]176+'C') | Should -BeFalse
        Test-StableTranslation '1/2' '12' | Should -BeFalse
    }
    It 'protege frente a cambios del glosario despues de pedir la frase' {
        $g = [string[]]@('OpenAI')
        $ticket = Start-TranslationUnit $q 0 'OpenAI' $p -Stable -Glossary $g
        $g[0] = 'Other'
        Complete-TranslationUnit $q $ticket 'reemplazo' | Should -Be 'review'
        Receive-TranslationUnit $q | Should -BeNullOrEmpty
    }
    It 'no admite un perfil incompleto ni una frase enorme' {
        { Start-TranslationUnit $q 0 'a' @{} -Stable } | Should -Throw
        { Start-TranslationUnit $q 0 ('a'*4097) $p -Stable } | Should -Throw
        { Start-TranslationUnit $q 0 'a' $p -Stable -Context ('b'*513) } | Should -Throw
        $q.Pending.Count | Should -Be 0
    }
    It 'verifica las 64 entradas numericas sin cambiar los valores' {
        $casos = Import-Csv "$PSScriptRoot/fixtures/traduccion/cifras.tsv" -Delimiter ([char]9) -Encoding UTF8
        $casos.Count | Should -Be 64
        foreach ($c in $casos) {
            Test-StableTranslation $c.texto $c.texto | Should -BeTrue
            $bad = ([regex]'[0-9]').Replace($c.texto, { param($m) ([int]$m.Value+1)%10 }, 1)
            Test-StableTranslation $c.texto $bad | Should -BeFalse -Because $c.id
        }
    }
    It 'soporta entregas mezcladas con saltos y repeticiones sin crecer' {
        $rng = [Random]::new(4919)
        $q = New-TranslationQueue 7
        $old = $null
        for ($batch=0; $batch -lt 30; $batch++) {
            $base = $batch * 8
            Reset-TranslationQueue $q $base
            $requests = foreach ($i in 0..7) {
                Start-TranslationUnit $q ($base+$i) ("item " + ($base+$i)) $p -Stable
            }
            if ($null -ne $old) { Complete-TranslationUnit $q $old 'tarde' | Should -Be 'stale' }
            $old = $requests[0]
            $received = @()
            foreach ($t in ($requests | Sort-Object { $rng.Next() })) {
                $answer = "fila " + $t.Index
                Complete-TranslationUnit $q $t $answer | Should -Be 'ready'
                while ($null -ne ($unit = Receive-TranslationUnit $q)) {
                    if ($unit.Text -cne ("fila " + $unit.Index)) { throw 'contenido fuera de orden' }
                    $received += $unit.Index
                }
            }
            $received | Should -Be @($base..($base+7))
            $q.Cache.Count | Should -Be 7
            $q.Pending.Count | Should -Be 0
            $q.Ready.Count | Should -Be 0
        }
    }

    It 'reconoce unidades traducidas y distingue escalas escritas con palabras' {
        Test-StableTranslation '2.5 kilograms' '2,5 kg' | Should -BeTrue
        Test-StableTranslation '3 million dollars' "3 millones de d$([char]0xf3)lares" | Should -BeTrue
        Test-StableTranslation '3 million dollars' '3 millones de pesos' | Should -BeFalse
        Test-StableTranslation '3 billion' '3 billones' | Should -BeFalse
        Test-StableTranslation '3 hours' '3 segundos' | Should -BeFalse
    }

    It 'bloquea cambios de escala, moneda, signo y unidad en ambos sentidos' {
        foreach ($pair in '5 kg|5 mg','5 mL|5 L','2 MB|2 Mb','3 GHz|3 MHz','4 ms|4 s','5 kWh|5 Wh','-5%|5%','$10|10','10 km/h|10 km','+2|2') {
            $a,$b = $pair.Split('|')
            Test-StableTranslation $a $b | Should -BeFalse -Because $pair
            Test-StableTranslation $b $a | Should -BeFalse -Because $pair
            Test-StableTranslation "value $a" "valor $a" | Should -BeTrue
        }
    }
    It 'caduca una sola peticion sin perder lo preparado ni aceptar un resultado tardio' {
        $a = Start-TranslationUnit $q 0 'first' $p -Stable
        $b = Start-TranslationUnit $q 1 'second' $p -Stable
        Complete-TranslationUnit $q $b 'segundo' | Should -Be 'ready'
        Stop-TranslationUnit $q $a | Should -Be 'cancelled'
        Receive-TranslationUnit $q | Should -BeNullOrEmpty
        $retry = Start-TranslationUnit $q 0 'first' $p -Stable
        Stop-TranslationUnit $q $a | Should -Be 'stale'
        Complete-TranslationUnit $q $a 'tarde' | Should -Be 'stale'
        Complete-TranslationUnit $q $retry 'primero' | Should -Be 'ready'
        Stop-TranslationUnit $q $retry | Should -Be 'stale'
        (Receive-TranslationUnit $q).Text | Should -Be 'primero'
        (Receive-TranslationUnit $q).Text | Should -Be 'segundo'
        $hit = Start-TranslationUnit $q 2 'first' $p -Stable
        $hit.Cached | Should -BeTrue
        Stop-TranslationUnit $q $hit | Should -Be 'stale'
        (Receive-TranslationUnit $q).Text | Should -Be 'primero'
    }
}

Describe 'Plazos de traduccion con reloj simulado' {
    BeforeEach {
        $q = New-TranslationQueue
        $p = @{From='en';To='es';Engine='cpu';Revision='r1';Model='local';Normalizer='n1'}
        $ticket = Start-TranslationUnit $q 0 'first' $p -Stable -TimeoutMs 10 -Retries 1 -NowMs 100
    }
    It 'descarta la respuesta en el limite y conserva el orden' {
        $later = Start-TranslationUnit $q 1 'second' $p -Stable
        Complete-TranslationUnit $q $later 'segundo' | Should -Be 'ready'
        (Update-TranslationAttempt $q $ticket 109).Status | Should -Be 'waiting'
        $event = Update-TranslationAttempt $q $ticket 110 'tarde'
        $event.Status | Should -Be 'retry'
        (Update-TranslationAttempt $q $ticket 111 'vieja').Status | Should -Be 'stale'
        Receive-TranslationUnit $q | Should -BeNullOrEmpty
        (Update-TranslationAttempt $q $event.Ticket 119 'primero').Status | Should -Be 'ready'
        (Receive-TranslationUnit $q).Text | Should -Be 'primero'
        (Receive-TranslationUnit $q).Text | Should -Be 'segundo'
    }
    It 'agota el presupuesto sin aceptar ni guardar texto tardio' {
        $retry = (Update-TranslationAttempt $q $ticket 110).Ticket
        (Update-TranslationAttempt $q $retry 120 'tarde').Status | Should -Be 'review'
        (Update-TranslationAttempt $q $retry 121).Status | Should -Be 'stale'
        $q.Pending.Count | Should -Be 0
        $q.Cache.Count | Should -Be 0
        $q.Next | Should -Be 0
    }
    It 'rechaza retrocesos y descarta el temporizador tras cambiar de turno' {
        { Complete-TranslationUnit $q $ticket 'sin reloj' } | Should -Throw
        $null = Update-TranslationAttempt $q $ticket 105
        { Update-TranslationAttempt $q $ticket 104 } | Should -Throw
        Reset-TranslationQueue $q
        (Update-TranslationAttempt $q $ticket 110).Status | Should -Be 'stale'
    }
    It 'respeta cero reintentos y el validador numerico' {
        $other = Start-TranslationUnit $q 1 '5 mL' $p -Stable -TimeoutMs 10
        (Update-TranslationAttempt $q $other 9 '5 L').Status | Should -Be 'review'
        $other = Start-TranslationUnit $q 1 '5 mL' $p -Stable -TimeoutMs 10
        (Update-TranslationAttempt $q $other 10).Status | Should -Be 'review'
    }
}

Describe 'Subtitulos por turno e indice de la voz original' {
    BeforeEach {
        $q = New-TranslationQueue -Subtitles
        $p = @{From='en';To='es';Engine='cpu';Revision='r1';Model='local';Normalizer='n1'}
    }
    It 'descarta el retraso anterior y conserva la frase adelantada' {
        $a = Start-TranslationUnit $q 0 'one' $p -Stable
        $b = Start-TranslationUnit $q 1 'two' $p -Stable
        $c = Start-TranslationUnit $q 2 'three' $p -Stable
        Complete-TranslationUnit $q $c 'tres' | Should -Be 'ready'
        (Get-TranslationSubtitle $q $q.Turn 1 'two').Status | Should -Be 'waiting'
        Complete-TranslationUnit $q $a 'uno' | Should -Be 'stale'
        Complete-TranslationUnit $q $b 'dos' | Should -Be 'ready'
        (Get-TranslationSubtitle $q $q.Turn 1 'two').Text | Should -BeExactly 'dos'
        (Get-TranslationSubtitle $q $q.Turn 1 'two').Text | Should -BeExactly 'dos'
        (Get-TranslationSubtitle $q $q.Turn 2 'three').Text | Should -BeExactly 'tres'
        (Get-TranslationSubtitle $q $q.Turn 1 'two').Status | Should -Be 'stale'
        $q.Ready.Count | Should -Be 1
    }
    It 'un evento de otro turno no adelanta el reloj ni muestra la misma frase' {
        $old = $q.Turn
        $a = Start-TranslationUnit $q 0 'again' $p -Stable
        Reset-TranslationQueue $q
        $b = Start-TranslationUnit $q 0 'again' $p -Stable
        Complete-TranslationUnit $q $a 'vieja' | Should -Be 'stale'
        Complete-TranslationUnit $q $b 'otra vez' | Should -Be 'ready'
        (Get-TranslationSubtitle $q $old 7 'again').Status | Should -Be 'stale'
        $q.Next | Should -Be 0
        (Get-TranslationSubtitle $q $q.Turn 0 'again').Text | Should -BeExactly 'otra vez'
    }
    It 'no mezcla originales distintos ni siquiera desde cache' {
        $a = Start-TranslationUnit $q 0 'May' $p -Stable
        (Get-TranslationSubtitle $q $q.Turn 0 'may').Status | Should -Be 'mismatch'
        Complete-TranslationUnit $q $a 'Mayo' | Should -Be 'ready'
        Reset-TranslationQueue $q -Index 20
        (Start-TranslationUnit $q 20 'May' $p -Stable).Cached | Should -BeTrue
        $wrong = Get-TranslationSubtitle $q $q.Turn 20 'may'
        $wrong.Status | Should -Be 'mismatch'
        $wrong.Text | Should -BeNullOrEmpty
        (Get-TranslationSubtitle $q $q.Turn 20 'May').Text | Should -BeExactly 'Mayo'
    }
    It 'no reutiliza el subtitulo previo si falla el control de unidades' {
        $a = Start-TranslationUnit $q 0 '5 mL' $p -Stable
        Complete-TranslationUnit $q $a '5 L' | Should -Be 'review'
        (Get-TranslationSubtitle $q $q.Turn 0 '5 mL').Text | Should -BeNullOrEmpty
        (Get-TranslationSubtitle $q $q.Turn 1 'next').Status | Should -Be 'waiting'
        Start-TranslationUnit $q 0 '5 mL' $p -Stable | Should -BeNullOrEmpty
    }
    It 'no permite que un modo consuma la cola del otro' {
        { Receive-TranslationUnit $q } | Should -Throw
        $normal = New-TranslationQueue
        { Get-TranslationSubtitle $normal $normal.Turn 0 'one' } | Should -Throw
    }
    It 'acota la ventana al avanzar con reintentos y sin traduccion' {
        foreach ($i in 0..31) {
            $a = Start-TranslationUnit $q $i "item $i" $p -Stable -TimeoutMs 1 -Retries 1
            $retry = (Update-TranslationAttempt $q $a 1).Ticket
            (Get-TranslationSubtitle $q $q.Turn ($i+1) 'next').Status | Should -Be 'waiting'
            (Update-TranslationAttempt $q $retry 2).Status | Should -Be 'stale'
            $q.Pending.Count | Should -Be 0
        }
        $q.Next | Should -Be 32
    }
}

Describe 'Integridad de cada frase dentro del mismo bloque' {
    It 'impide atribuir las dos cantidades al primer sujeto aunque coincida la firma global' {
        $src = 'Ana needs 5 mL. Bob needs 10 mL.'
        $bad = 'Ana necesita 5 mL y 10 mL. Bob espera.'
        Test-TranslationContent $src $bad | Should -BeTrue
        $q = New-TranslationQueue
        $p = @{From='en';To='es';Engine='cpu';Revision='r1';Model='local';Normalizer='n1'}
        $ticket = Start-TranslationUnit $q 0 $src $p -Stable
        Complete-TranslationUnit $q $ticket $bad | Should -Be 'review'
        $q.Cache.Count | Should -Be 0
        Receive-TranslationUnit $q | Should -BeNullOrEmpty
        $retry = Start-TranslationUnit $q 0 $src $p -Stable
        Complete-TranslationUnit $q $retry 'Ana necesita 5 mL. Bob necesita 10 mL.' | Should -Be 'ready'
    }
    It 'detecta el traslado de un nombre protegido' {
        Test-StableTranslation 'Visit Roma. Then return.' 'Viaja. Luego vuelve a Roma.' @('Roma') | Should -BeFalse
    }
    It 'pide revision al perder los limites de una frase con cifras o nombres' {
        Test-StableTranslation 'Pay 20 euros. Keep the change.' 'Paga 20 euros y guarda el cambio.' | Should -BeFalse
        Test-StableTranslation 'Visit Roma. Then return.' 'Visita Roma y vuelve.' @('Roma') | Should -BeFalse
        Test-StableTranslation 'Go home. Then return.' 'Ve a casa y vuelve.' @('Roma') | Should -BeTrue
    }
    It 'conserva las cantidades validas con decimales y abreviaturas' {
        Test-StableTranslation 'Rate: 5.5%. Total: 20 euros.' 'Tasa: 5,5 %. Total: 20 euros.' | Should -BeTrue
    }
}

Describe 'Recuperacion acotada de un bloque dudoso' {
    BeforeEach {
        $q = New-TranslationQueue
        $profile = @{From='en';To='es';Engine='cpu';Revision='r1';Model='local';Normalizer='n1'}
        $src = 'Ana needs 5 mL. Bob needs 10 mL.'
        $bad = 'Ana necesita 5 mL y 10 mL. Bob espera.'
        $ticket = Start-TranslationUnit $q 0 $src $profile -Stable -TimeoutMs 100 -Retries 1 -RetrySentences
        $first = Update-TranslationAttempt $q $ticket 25 $bad
    }
    It 'solo entrega el bloque completo y no contamina la cache contextual' {
        $first.Status | Should -Be 'segment'
        $first.Text | Should -BeExactly 'Ana needs 5 mL.'
        (Update-TranslationAttempt $q $ticket 26 'tarde').Status | Should -Be 'stale'
        $next = Update-TranslationAttempt $q $first.Ticket 40 'Ana necesita 5 mL.'
        $next.Text | Should -BeExactly 'Bob needs 10 mL.'
        Receive-TranslationUnit $q | Should -BeNullOrEmpty
        (Update-TranslationAttempt $q $first.Ticket 41 'duplicado').Status | Should -Be 'stale'
        (Update-TranslationAttempt $q $next.Ticket 80 'Bob necesita 10 mL.').Status | Should -Be 'ready'
        (Receive-TranslationUnit $q).Text | Should -BeExactly 'Ana necesita 5 mL. Bob necesita 10 mL.'
        $q.Cache.Count | Should -Be 0
    }
    It 'conserva un solo plazo para todas las frases' {
        $next = Update-TranslationAttempt $q $first.Ticket 120 'Ana necesita 5 mL.'
        (Update-TranslationAttempt $q $next.Ticket 125 'Bob necesita 10 mL.').Status | Should -Be 'review'
        $q.Pending.Count | Should -Be 0
        $q.Ready.Count | Should -Be 0
    }
    It 'rechaza una segunda discrepancia sin bucles ni datos parciales' {
        $next = Update-TranslationAttempt $q $first.Ticket 50 'Ana necesita 5 mL.'
        (Update-TranslationAttempt $q $next.Ticket 55 'Bob necesita 10 L.').Status | Should -Be 'review'
        (Update-TranslationAttempt $q $next.Ticket 56 'Bob necesita 10 mL.').Status | Should -Be 'stale'
        $q.Ready.Count | Should -Be 0
        $q.Cache.Count | Should -Be 0
    }
    It 'olvida las frases de otro turno' {
        Reset-TranslationQueue $q -Forget
        (Update-TranslationAttempt $q $first.Ticket 50 'Ana necesita 5 mL.').Status | Should -Be 'stale'
        $q.Pending.Count | Should -Be 0
    }
    It 'no inicia peticiones adicionales sin tiempo ni presupuesto' {
        { Start-TranslationUnit $q 1 $src $profile -Stable -RetrySentences } | Should -Throw
        $limited = Start-TranslationUnit $q 1 $src $profile -Stable -RetrySentences -TimeoutMs 5 -Retries 1
        $retry = Update-TranslationAttempt $q $limited 5
        $retry.Status | Should -Be 'retry'
        (Update-TranslationAttempt $q $retry.Ticket 6 $bad).Status | Should -Be 'review'
    }
    It 'no multiplica un bloque largo en mas de ocho solicitudes' {
        $many = ('Ana needs 5 mL. ' * 9).Trim()
        $long = Start-TranslationUnit $q 1 $many $profile -Stable -RetrySentences -TimeoutMs 5 -Retries 1
        (Update-TranslationAttempt $q $long 1 'Error').Status | Should -Be 'review'
    }
}

Describe 'Politica tras agotar la recuperacion' {
    It 'A2 respeta el orden entre opciones completas sin cambiar cifras' {
        $text = 'Use 5 mL.'
        $bad = @{Original=$text;Text='Use 50 mL.';Reason='style';Complete=$true}
        $ok = @{Original=$text;Text='Utilice 5 mL.';Reason='ambiguity';Complete=$true}
        $view = Resolve-TranslationReview $text -Candidates @($bad,$ok)
        $view.Action | Should -Be 'translation'
        $view.Text | Should -BeExactly $ok.Text
        $view.Warning | Should -Be 'ambiguity'
        $view.Cacheable | Should -BeFalse
        (Resolve-TranslationReview $text -Candidates @($bad)).Action | Should -Be 'original'
        (Resolve-TranslationReview $text -Candidates @($ok) -Mode A1).Action | Should -Be 'original'
    }

    It 'rechaza origen ajeno, negacion, piezas incompletas y terminos perdidos' {
        $text = 'Do not open Git.'
        $options = @(
            @{Original='Open Git.';Text='Abra Git.';Reason='style';Complete=$true}
            @{Original=$text;Text='Abra Git.';Reason='negation';Complete=$true}
            @{Original=$text;Text='Git';Reason='style';Complete=$false}
            @{Original=$text;Text='No abra.';Reason='style';Complete=$true}
        )
        (Resolve-TranslationReview $text -Candidates $options -Glossary Git).Action | Should -Be 'original'
        (Resolve-TranslationReview $text -Mode B).Action | Should -Be 'pause'
        (Resolve-TranslationReview $text -Mode B -Subtitles).Action | Should -Be 'hide-subtitle'
    }
}

Describe 'Revision ordenada antes de la voz' {
    BeforeEach {
        $q = New-TranslationQueue -ReviewMode A2
        $profile = @{From='en';To='es';Engine='cpu';Revision='r1';Model='local';Normalizer='n1'}
        $option = @{Original='Pay 24 euros';Text='Pague 24 euros';Reason='style';Complete=$true}
    }

    It 'espera el hueco, conserva solo la opcion validada y no reutiliza la duda' {
        $a = Start-TranslationUnit $q 0 'Start' $profile -Stable
        $b = Start-TranslationUnit $q 1 $option.Original $profile -Stable
        (Submit-TranslationReview $q $b @($option)).Status | Should -Be 'review'
        $option.Text = 'Pague 42 euros'
        Receive-TranslationUnit $q | Should -BeNullOrEmpty
        Complete-TranslationUnit $q $a 'Inicio' | Should -Be 'ready'
        (Receive-TranslationUnit $q).Text | Should -Be 'Inicio'
        $item = Receive-TranslationUnit $q
        $item.Text | Should -BeExactly 'Pague 24 euros'
        $item.Language | Should -Be 'es'
        $item.Warning | Should -Be 'style'
        $q.Cache.Count | Should -Be 1
        (Start-TranslationUnit $q 2 $option.Original $profile -Stable).Cached | Should -BeFalse
    }

    It 'una cifra alterada vuelve al original sin cambiar el idioma del siguiente bloque' {
        $a = Start-TranslationUnit $q 0 $option.Original $profile -Stable
        Complete-TranslationUnit $q $a 'Pague 42 euros' | Should -Be 'review'
        Start-TranslationUnit $q 0 'other' $profile -Stable | Should -BeNullOrEmpty
        $item = Receive-TranslationUnit $q
        $item.Text | Should -BeExactly $option.Original
        $item.Language | Should -Be 'en'
        $b = Start-TranslationUnit $q 1 $option.Original $profile -Stable
        (Submit-TranslationReview $q $b @($option)).Status | Should -Be 'review'
        (Receive-TranslationUnit $q).Language | Should -Be 'es'
    }

    It 'B solicita una sola decision y rechaza confirmaciones duplicadas' {
        $q = New-TranslationQueue -ReviewMode B
        $a = Start-TranslationUnit $q 0 $option.Original $profile -Stable
        (Submit-TranslationReview $q $a @($option)).Status | Should -Be 'review'
        $prompt = Receive-TranslationUnit $q
        $prompt.Action | Should -Be 'pause'
        $prompt.Text | Should -BeNullOrEmpty
        $prompt.Preview | Should -BeExactly $option.Text
        Receive-TranslationUnit $q | Should -BeNullOrEmpty
        $q.Next | Should -Be 0
        Confirm-TranslationReview $q $prompt A2 | Should -Be 'confirmed'
        Confirm-TranslationReview $q $prompt A1 | Should -Be 'stale'
        (Receive-TranslationUnit $q).Text | Should -BeExactly $option.Text
    }

    It 'un salto invalida el aviso aunque se repita el indice' {
        $q = New-TranslationQueue -ReviewMode B
        $a = Start-TranslationUnit $q 0 $option.Original $profile -Stable
        Complete-TranslationUnit $q $a '42 euros' | Should -Be 'review'
        $prompt = Receive-TranslationUnit $q
        Confirm-TranslationReview $q $prompt A2 | Should -Be 'unavailable'
        Reset-TranslationQueue $q
        $q.Reviews.Count | Should -Be 0
        Confirm-TranslationReview $q $prompt A1 | Should -Be 'stale'
        (Submit-TranslationReview $q $a @($option)).Status | Should -Be 'stale'
    }

    It 'el vencimiento devuelve ticket nuevo y descarta candidatas tardias' {
        $a = Start-TranslationUnit $q 0 $option.Original $profile -Stable -TimeoutMs 10 -Retries 1
        $retry = Submit-TranslationReview $q $a @($option) 10
        $retry.Status | Should -Be 'retry'
        (Submit-TranslationReview $q $retry.Ticket @($option) 20).Status | Should -Be 'review'
        (Receive-TranslationUnit $q).Action | Should -Be 'original'
        $q.Cache.Count | Should -Be 0
    }

    It 'A1 descarta la propuesta y los subtitulos no bloquean la voz' {
        $q = New-TranslationQueue -ReviewMode A1
        $a = Start-TranslationUnit $q 0 $option.Original $profile -Stable
        (Submit-TranslationReview $q $a @($option)).Status | Should -Be 'review'
        (Receive-TranslationUnit $q).Action | Should -Be 'original'
        $q = New-TranslationQueue -ReviewMode B -Subtitles
        $a = Start-TranslationUnit $q 0 $option.Original $profile -Stable
        (Submit-TranslationReview $q $a @($option)).Status | Should -Be 'review'
        $q.Reviews.Count | Should -Be 0
        (Get-TranslationSubtitle $q $q.Turn 0 $option.Original).Text | Should -BeNullOrEmpty
    }
}

Describe 'Revision del productor serial' {
    It 'conserva respuestas limpias y permite su cache' {
        $view = Get-TranslationPartDecision 'Use 5 mL.' 'Use 5 mL.' 'es' 'B'
        $view.Cacheable | Should -BeTrue
        $view.Warning | Should -BeNullOrEmpty
    }
    It 'A2 ofrece una pregunta sin apertura y A1 conserva el original' {
        $view = Get-TranslationPartDecision 'Ready?' 'Listo?' 'es' 'A2'
        $view.Text | Should -BeExactly 'Listo?'
        $view.Warning | Should -BeExactly 'style'
        $view.Cacheable | Should -BeFalse
        (Get-TranslationPartDecision 'Ready?' 'Listo?' 'es' 'A1').Text | Should -BeExactly 'Ready?'
        (Get-TranslationPartDecision 'Ready?' "$([char]191)Listo?" 'es' 'A2').Cacheable | Should -BeTrue
    }
    It 'el cambio de unidad manda sobre la puntuacion' {
        $view = Get-TranslationPartDecision 'Use 5 mL?' 'Usar 5 L?' 'es' 'A2'
        $view.Action | Should -BeExactly 'original'
        $view.Text | Should -BeExactly 'Use 5 mL?'
        $view.Cacheable | Should -BeFalse
    }
    It 'en subtitulos nunca se entrega un resultado dudoso' {
        $view = Get-TranslationPartDecision 'Ready?' 'Listo?' 'es' 'B' -Subtitles
        $view.Action | Should -BeExactly 'hide-subtitle'
        $view.Text | Should -BeNullOrEmpty
    }
}
