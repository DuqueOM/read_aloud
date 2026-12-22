#
# ReadAloud.Player.ps1
# La logica del reproductor que no depende de la ventana: duraciones, posicion
# en la linea de tiempo, saltos, orden de generacion y pasos de velocidad y
# volumen. Sale de read_aloud_daemon.ps1 para poder probarla con Pester; la
# ventana solo llama a estas funciones y pinta el resultado.
#
# Un fragmento ($chunk) es un objeto con estas propiedades:
#   Text, Duration, PauseAfter, Offset, Ready
# Duration incluye la pausa del final (PauseAfter). Mientras el audio no se
# genera, Duration es una estimacion; Ready dice cuando ya es la medida real.
#
# Todo el archivo es ASCII, como ReadAloud.Text.ps1.

# Caracteres por segundo de estas voces, mientras no hay audio real que medir.
$script:RA_DefaultCharsPerSecond = 14.0

function Format-Time {
    param([double]$Seconds)

    if ($Seconds -lt 0) { $Seconds = 0 }
    $span = [timespan]::FromSeconds($Seconds)
    # Floor y no [int]: el [int] de PowerShell redondea, y a partir de los 30 s
    # de cada minuto el reloj mostraba un minuto de mas (0:45 como 1:45).
    return ('{0}:{1:00}' -f [int][Math]::Floor($span.TotalMinutes), $span.Seconds)
}

function Format-Speed {
    param([double]$Value)
    return ($Value.ToString('0.##', [Globalization.CultureInfo]::InvariantCulture) + 'x')
}

function Format-VolumePercent {
    param([double]$Value)
    return ('{0} %' -f [int][Math]::Round($Value * 100))
}

function Get-EstimatedDuration {
    # Estimacion mientras el fragmento aun no se genera; se corrige apenas
    # llega el WAV con su duracion exacta.
    param([string]$Text, [double]$CharsPerSecond = 14.0)

    if ($CharsPerSecond -le 0) { $CharsPerSecond = $script:RA_DefaultCharsPerSecond }
    return [Math]::Max(0.6, $Text.Length / $CharsPerSecond)
}

function Get-SpeechRate {
    # Caracteres por segundo que lleva esta lectura, medidos en los fragmentos
    # que ya tienen audio. Cada voz y cada velocidad de lectura dan un ritmo
    # distinto, y asi la barra de posicion no se mueve a saltos cuando llega el
    # audio real. Con muy poco audio medido (menos de $MinChars caracteres) no
    # hay base para fiarse, y se usa el ritmo por defecto.
    param($Chunks, [double]$Default = 14.0, [int]$MinChars = 120)

    $chars = 0
    $seconds = 0.0
    foreach ($c in $Chunks) {
        if (-not $c.Ready) { continue }
        $habla = $c.Duration - $c.PauseAfter
        if ($habla -le 0.2) { continue }
        $chars += $c.Text.Length
        $seconds += $habla
    }

    if ($chars -lt $MinChars -or $seconds -le 0) { return $Default }
    return [Math]::Max(8.0, [Math]::Min(30.0, $chars / $seconds))
}

function Update-ChunkEstimates {
    # Recalcula la duracion de lo que aun no se genero con el ritmo medido.
    # Devuelve ese ritmo.
    param($Chunks)

    $rate = Get-SpeechRate -Chunks $Chunks
    foreach ($c in $Chunks) {
        if ($c.Ready) { continue }
        $c.Duration = (Get-EstimatedDuration -Text $c.Text -CharsPerSecond $rate) + $c.PauseAfter
    }
    return $rate
}

function Update-ChunkOffsets {
    # La primera pieza pendiente limita la barra aunque haya audio posterior.
    # Aprovechar el recorrido de offsets cuando cambian las duraciones.
    param($Chunks, [ref]$ReadyDuration)

    $offset = 0.0
    $pending = $null
    $measure = $null -ne $ReadyDuration
    foreach ($c in $Chunks) {
        $c.Offset = $offset
        if ($measure -and !$c.Ready) {
            $pending = $offset
            $measure = $false
        }
        $offset += $c.Duration
    }
    if ($null -ne $ReadyDuration) {
        $ReadyDuration.Value = if ($null -eq $pending) { $offset } else { $pending }
    }
    return $offset
}

function Find-ChunkAt {
    # El fragmento que suena en el segundo dado, o -1 si no hay ninguno.
    param($Chunks, [double]$Seconds)

    for ($i = $Chunks.Count - 1; $i -ge 0; $i--) {
        if ($Seconds -ge $Chunks[$i].Offset) { return $i }
    }
    if ($Chunks.Count -gt 0) { return 0 }
    return -1
}

function Get-SeekTarget {
    # A donde lleva un salto al segundo dado: el fragmento, el punto dentro de
    # el y si ya tiene audio. Se puede saltar a cualquier parte, tenga o no
    # audio ya generado: si no lo tiene, Ready es falso y la ventana espera a
    # que llegue (la generacion de ese fragmento pasa a ser la primera).
    param($Chunks, [double]$Seconds, [double]$Margin = 0.15)

    $n = $Chunks.Count
    if ($n -eq 0) { return $null }

    $ultimo = $Chunks[$n - 1]
    $total = $ultimo.Offset + $ultimo.Duration
    $limite = [Math]::Max(0.0, $total - $Margin)
    $Seconds = [Math]::Max(0.0, [Math]::Min($Seconds, $limite))

    $i = Find-ChunkAt -Chunks $Chunks -Seconds $Seconds
    $c = $Chunks[$i]

    $dentro = 0.0
    if ($c.Ready) {
        $dentro = [Math]::Max(0.0, [Math]::Min($Seconds - $c.Offset, $c.Duration - $Margin))
    }

    return @{ Index = $i; Offset = $dentro; Seconds = $Seconds; Ready = [bool]$c.Ready }
}

function Get-SentenceTarget {
    # La frase anterior (-1) o la siguiente (+1), como en un reproductor de
    # musica: la anterior, si ya llevas mas de $Restart segundos de la frase
    # actual, vuelve primero a su comienzo. Devuelve -1 si no hay a donde ir.
    param($Chunks, [int]$PlayIndex, [double]$Position, [int]$Direction, [double]$Restart = 2.0)

    if ($Chunks.Count -eq 0 -or $PlayIndex -lt 0 -or $PlayIndex -ge $Chunks.Count) { return -1 }

    if ($Direction -lt 0) {
        if (($Position - $Chunks[$PlayIndex].Offset) -gt $Restart) { return $PlayIndex }
        return [Math]::Max(0, $PlayIndex - 1)
    }

    if ($PlayIndex + 1 -ge $Chunks.Count) { return -1 }
    return $PlayIndex + 1
}

function Get-JobOrder {
    # En que orden se generan los fragmentos que faltan. Normalmente, de
    # primero a ultimo. Si el usuario salta a un fragmento que aun no existe
    # ($Priority), se genera ese primero y sigue hacia delante; lo que quedo
    # atras se genera despues, para poder volver.
    param([int[]]$Pending = @(), [int]$Priority = -1)

    $orden = @($Pending | Sort-Object)
    if ($Priority -lt 0) { return $orden }

    $desde = @($orden | Where-Object { $_ -ge $Priority })
    $antes = @($orden | Where-Object { $_ -lt $Priority })
    return @($desde) + @($antes)
}

function Read-EngineLine {
    # La siguiente linea de un motor de voz, sin esperarla para siempre.
    # Progress devuelve una cuenta que solo crece mientras el motor trabaja (su
    # procesador, en ms, o la hora de su latido): uno lento pero sano no se
    # toma por colgado. Se rinde tras Seconds sin avanzar, tras MaxSeconds
    # aunque avance, o antes si Abandoned (ya nadie espera ese audio) o Closing
    # (el lector se cierra). Cuenta tramos y no reloj: con el equipo suspendido
    # no pasa el tiempo.
    param([IO.TextReader]$Reader, [double]$Seconds, [double]$MaxSeconds = 600, [scriptblock]$Progress = $null,
          [scriptblock]$Abandoned = { $false }, [double]$AbandonedSeconds = 3, [scriptblock]$Closing = { $false })
    $linea = $Reader.ReadLineAsync()
    $tramo = 250
    $total = 0
    $quieto = 0
    $antes = $(if ($Progress) { [long](& $Progress) } else { 0 })
    while (-not $linea.Wait($tramo)) {
        $total += $tramo
        $quieto += $tramo
        if (& $Closing) { throw 'El lector se cierra.' }
        if ($Progress -and $total % 1000 -eq 0) {
            $ahora = [long](& $Progress)
            # Menos de 50 ms de trabajo en un segundo es estar parado.
            if ($ahora - $antes -ge 50) { $quieto = 0 }
            $antes = $ahora
        }
        if ($quieto -ge 1000 * $Seconds -or $total -ge 1000 * $MaxSeconds) { throw 'El motor de voz no responde.' }
        if (($quieto -ge 1000 * $AbandonedSeconds -or $total -ge 10000 * $AbandonedSeconds) -and (& $Abandoned)) { throw 'El motor de voz no responde.' }
    }
    return $linea.Result
}

# --------------------------------------------------------------------------
# El disco. El hilo de voz mira el espacio antes de cada grupo y el
# reproductor, antes de copiar audio guardado (docs\adr\0023).
# --------------------------------------------------------------------------
# MB que quedan libres siempre: con lo que se prepara por adelantado, y con las
# frases que tocan ya. Por debajo del segundo no se escribe nada.
$script:RA_DiskAheadMiB = 512
$script:RA_DiskMinimumMiB = 256

function Get-FreeMiB {
    # Espacio libre del disco de esa carpeta, o -1 si no se sabe.
    param([string]$Path)
    try { return [double]((New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($Path))).AvailableFreeSpace / 1MB) } catch { return -1.0 }
}

function Get-AudioNeedMiB {
    # Lo que ocupan esos segundos de audio. Las voces escriben 16 bits mono: a
    # 24 kHz la propia y Kokoro (48000 bytes por segundo), a 22 kHz Piper. Cada
    # frase tiene ademas su copia en el audio guardado, hasta CacheMiB (0, no se
    # guarda; negativo, sin tope).
    param([double]$Seconds, [double]$CacheMiB = 0)
    $audio = [Math]::Max(0.0, $Seconds) * 48000 / 1MB
    if ($CacheMiB -lt 0) { return 2 * $audio }
    return $audio + [Math]::Min($audio, $CacheMiB)
}

function Test-AudioRoom {
    # Si cabe lo que se va a escribir. Near: hace falta para seguir oyendo. Sin
    # saber el espacio (-1) no se restringe.
    param([double]$FreeMiB, [double]$NeedMiB, [bool]$Near)
    if ($FreeMiB -lt 0) { return $true }
    return ($FreeMiB - $NeedMiB) -ge $(if ($Near) { $script:RA_DiskMinimumMiB } else { $script:RA_DiskAheadMiB })
}

function Test-JobTooFar {
    # Si un fragmento de la lectura en curso aun no toca: esta mas alla de lo
    # que se prepara por delante (ReadAhead) o quedo atras tras un salto.
    param($Job, [int]$Generation, [int]$Floor, [int]$Limit)
    return $Job.Generation -eq $Generation -and $Job.Index -ge 0 -and ($Job.Index -gt $Limit -or $Job.Index -lt $Floor)
}

function Get-NextAllowedJob {
    # El primer fragmento de la cola que si toca, o -1. Lo que quedo sin
    # generar detras de un salto no detiene lo que falta por delante.
    param($Jobs, [int]$Generation, [int]$Floor, [int]$Limit)
    $mejor = -1
    foreach ($j in $Jobs) {
        if ($j.Generation -ne $Generation -or $j.Index -lt $Floor -or $j.Index -gt $Limit) { continue }
        if ($mejor -lt 0 -or $j.Index -lt $mejor) { $mejor = [int]$j.Index }
    }
    return $mejor
}

function Test-BatchFits {
    # Si otro fragmento cabe en el grupo que se manda junto a la voz propia:
    # hasta $MaxCount fragmentos y hasta $Budget caracteres (0 = sin tope).
    # Con $SoftCount, los fragmentos que pasan de esa cantidad solo entran si
    # lo que ya hay en el grupo suma menos de $SoftChars: el primer grupo se
    # arma de dos y, si son cortos, de tres (ver Get-BatchLimit en el daemon).
    # Generar en grupo es mas rapido por frase, pero cada grupo tarda lo que su
    # frase mas larga; el tope evita que un grupo de frases largas retrase a las
    # que esperan detras.
    param([int]$Count, [int]$Chars, [int]$NextChars, [int]$MaxCount, [int]$Budget = 0, [int]$SoftCount = 0, [int]$SoftChars = 0)

    if ($Count -ge $MaxCount) { return $false }
    if ($SoftCount -gt 0 -and $Count -ge $SoftCount -and $Chars -ge $SoftChars) { return $false }
    if ($Budget -gt 0 -and ($Chars + $NextChars) -gt $Budget) { return $false }
    return $true
}

function Test-GroupUseless {
    # Si el grupo que la voz propia esta generando ya no hace falta: es de otra
    # lectura, o la persona salto a un fragmento que no esta en el. $Group es
    # @{ Generation; Indexes }; $Target, el fragmento que se espera (-1 = ninguno).
    param($Group, [int]$Generation, [int]$Target = -1)

    if ($null -eq $Group) { return $false }
    if ([int]$Group.Generation -ne $Generation) { return $true }
    return ($Target -ge 0 -and @($Group.Indexes) -notcontains $Target)
}

function Add-ToVoiceGroup {
    # Lectura por bloques (docs\adr\0021): si otra frase cabe en el grupo que
    # se manda a la voz propia, y en que bloque. Las frases seguidas de un
    # parrafo van en un bloque, que se genera de corrido; un grupo lleva hasta
    # tres bloques. Devuelve el numero de bloque, o -1 si no cabe.
    #
    # El grupo tarda lo que su bloque mas largo, y casi lo mismo con uno que
    # con tres. Por eso los primeros son cortos, para empezar a sonar pronto, y
    # crecen cuando ya hay audio que suena mientras tanto.
    # $Group es un @{} que guarda la cuenta; $Number, el grupo de la lectura (0
    # es el primero, o el de despues de un salto).
    param([hashtable]$Group, [int]$Number, $Paragraph, [int]$Chars)

    $bloques = $(if ($Number -le 0) { 2 } else { 3 })
    $letras = $(if ($Number -le 0) { 110 } elseif ($Number -eq 1) { 90 } elseif ($Number -eq 2) { 130 } else { 180 })
    if (-not $Group.ContainsKey('Block')) {
        $Group.Block = 0
    } elseif ($Group.Paragraph -ne $Paragraph -or ($Group.Chars + $Chars) -gt $letras -or $Group.Count -ge 4) {
        if ($Group.Block + 1 -ge $bloques) { return -1 }
        $Group.Block++
    } else {
        $Group.Chars += $Chars
        $Group.Count++
        return $Group.Block
    }
    $Group.Paragraph = $Paragraph
    $Group.Chars = $Chars
    $Group.Count = 1
    return $Group.Block
}

function Get-NextStep {
    # Un paso mas arriba (+1) o mas abajo (-1) en una lista de valores, partiendo
    # del paso mas cercano al valor actual: sirve aunque el valor guardado no
    # sea exactamente uno de los pasos.
    param([double[]]$Steps, [double]$Current, [int]$Direction)

    $mejor = 0
    $distancia = [double]::MaxValue
    for ($i = 0; $i -lt $Steps.Count; $i++) {
        $d = [Math]::Abs($Steps[$i] - $Current)
        if ($d -lt $distancia) {
            $distancia = $d
            $mejor = $i
        }
    }

    $nuevo = [Math]::Max(0, [Math]::Min($Steps.Count - 1, $mejor + $Direction))
    return $Steps[$nuevo]
}

function Get-SynthReloadPlan {
    # Que procesos de voz hay que tocar al cambiar ajustes, comparando el antes y
    # el despues (@{ Models; Silence; QwenIdle; Engines; QwenBase }). Cada recarga de Qwen
    # cuesta de 15 a 60 s, asi que solo se hace si cambio algo que el servidor lee
    # al arrancar. Cambiar solo el motor no reinicia nada: si ninguna voz usa ya
    # Qwen, se cierra para liberar la tarjeta; si pasa a usarse, se carga.
    #   Piper: $true si hay que reabrir los procesos de Piper.
    #   Qwen:  'none', 'restart', 'stop' o 'start'.
    param($Before, $After)

    $piper = $false
    # Los idiomas de antes y de despues: uno que entra o sale tambien cuenta.
    $idiomas = @(@('es', 'en') + @($Before.Models.Keys) + @($After.Models.Keys) | Where-Object { $_ } | Select-Object -Unique)
    foreach ($lang in $idiomas) {
        if ([string]$Before.Models[$lang] -ne [string]$After.Models[$lang]) { $piper = $true }
    }
    if ([string]$Before.Silence -ne [string]$After.Silence) { $piper = $true }
    # Kokoro y Piper son la misma voz basica: al cambiar de una a otra.
    if ([bool]$Before.Kokoro -ne [bool]$After.Kokoro) { $piper = $true }

    $usedBefore = @($Before.Engines.Values) -contains 'qwen'
    $usedAfter = @($After.Engines.Values) -contains 'qwen'
    $qwenArgs = ([string]$Before.Silence -ne [string]$After.Silence) -or ([string]$Before.QwenIdle -ne [string]$After.QwenIdle) -or
        # Otro modelo base: el servidor carga uno solo.
        ([string]$Before.QwenBase -ne [string]$After.QwenBase)

    $qwen = 'none'
    if (-not $usedAfter) {
        if ($usedBefore) { $qwen = 'stop' }
    } elseif (-not $usedBefore) {
        $qwen = 'start'
    } elseif ($qwenArgs) {
        $qwen = 'restart'
    }
    return @{ Piper = $piper; Qwen = $qwen }
}

# --------------------------------------------------------------------------
# Arranque a otra velocidad. Con una velocidad distinta de 1x,
# MediaPlayer a veces se salta el principio de un archivo al arrancarlo: entre
# 0.4 y 0.9 s (una o dos palabras), mas o menos la mitad de las veces, se ponga
# la velocidad antes o despues de Play. A 1x no pasa, ni al seguir tras una
# pausa, ni al cambiar la velocidad con el audio sonando. Por eso, a otra
# velocidad, cada archivo arranca callado; cuando ya empezo a sonar (el salto,
# si lo hay, llega en ese momento) se pausa y vuelve al punto pedido: el que
# debe sonar sigue con su volumen y el de la frase siguiente queda pausado
# ahi, listo para el relevo.
# --------------------------------------------------------------------------

function Test-SettleNeeded {
    # Si arrancar un reproductor a Speed necesita el arranque callado: a 1x
    # nunca; a otra velocidad, salvo que desde que se abrio su archivo ya haya
    # sonado a esa misma velocidad (SettledSpeed; $null si aun no sono).
    param([double]$Speed, $SettledSpeed)
    if ([Math]::Abs($Speed - 1.0) -lt 0.001) { return $false }
    if ($null -eq $SettledSpeed) { return $true }
    return [Math]::Abs([double]$SettledSpeed - $Speed) -ge 0.001
}

function Test-SettleDone {
    # Si el arranque callado ya puede volver al punto pedido (Target): paso
    # al menos MinMs y el audio ya empezo a sonar (la posicion dejo Target),
    # o se agoto MaxMs (un equipo muy cargado que tarda en arrancarlo).
    param(
        [double]$ElapsedMs,
        [double]$Position,
        [double]$Target,
        [double]$MinMs = 150,
        [double]$MaxMs = 1000
    )
    if ($ElapsedMs -ge $MaxMs) { return $true }
    if ($ElapsedMs -lt $MinMs) { return $false }
    return [Math]::Abs($Position - $Target) -gt 0.02
}

# --------------------------------------------------------------------------
# Cerrar al terminar: un ajuste para las lecturas y otro para las
# traducciones (PlayerAutoClose y PlayerAutoCloseTranslation).
# --------------------------------------------------------------------------

function Get-AutoCloseKey {
    # El ajuste que decide si se cierra el reproductor al terminar.
    param([bool]$Translation)
    if ($Translation) { return 'PlayerAutoCloseTranslation' }
    return 'PlayerAutoClose'
}

function Test-PlayerAutoClose {
    # Si el reproductor se cierra solo al terminar una lectura o una
    # traduccion. Sin el ajuste de las traducciones (una configuracion
    # anterior a la 1.5), las traducciones no se cierran: el panel queda a la
    # vista para leerlo, como antes.
    param([hashtable]$Settings, [bool]$Translation)

    if ($null -eq $Settings) { return (-not $Translation) }
    $clave = Get-AutoCloseKey -Translation $Translation
    if (-not $Settings.ContainsKey($clave)) { return (-not $Translation) }
    return [bool]$Settings[$clave]
}

# --------------------------------------------------------------------------
# "Preparando el audio...": la primera frase se hace esperar.
# --------------------------------------------------------------------------

# Desde cuantos segundos sin el primer audio se avisa en el reproductor.
$script:RA_PrepNoticeSeconds = 1.0

function Test-PrepNoticeDue {
    # Si ya paso el tiempo para decir "Preparando el audio...".
    param([TimeSpan]$Elapsed)
    return $Elapsed.TotalSeconds -gt $script:RA_PrepNoticeSeconds
}

function Test-RepeatWhilePreparing {
    # Una orden de leer (o traducir) el mismo texto mientras su primera frase
    # todavia se prepara: se ignora. Empezar de nuevo tiraria lo que ya se
    # esta generando y la espera seria mas larga. En la beta.1, en un equipo
    # lento, se pulso tres veces el atajo porque no se veia que habia llegado.
    param(
        [string]$Text,
        [string]$CurrentText,
        [string]$WaitKind,
        [bool]$SameKind
    )
    if (-not $SameKind -or -not $Text -or $Text -ne $CurrentText) { return $false }
    return $WaitKind -eq 'arranque'
}

# --------------------------------------------------------------------------
# El alfiler y la etiqueta del modo (diseno de la beta.2, 30 nov).
# --------------------------------------------------------------------------

function Get-PinState {
    # El alfiler del reproductor: "no cerrar al terminar" del modo que se
    # esta viendo. Clavado = ese modo no se cierra al terminar. Key es el
    # ajuste que cambia el clic.
    param([hashtable]$Settings, [bool]$Translation)
    return @{
        Pinned      = -not (Test-PlayerAutoClose -Settings $Settings -Translation $Translation)
        Key         = Get-AutoCloseKey -Translation $Translation
        Translation = $Translation
    }
}

function Get-RequestedLangCode {
    # El idioma pedido para una lectura, para la etiqueta: 'auto' si se
    # detecta, o el codigo en mayusculas si se forzo (-Language English).
    param([string]$Requested)
    $r = ([string]$Requested).Trim().ToLowerInvariant()
    if (-not $r -or $r -eq 'auto') { return 'auto' }
    if ($r -eq 'english' -or $r -eq 'ingles' -or $r -like 'en-*' -or $r -eq 'en') { return 'EN' }
    if ($r -eq 'spanish' -or $r -eq 'espanol' -or $r -like 'es-*' -or $r -eq 'es') { return 'ES' }
    if ($r.Length -ge 2) { return $r.Substring(0, 2).ToUpperInvariant() }
    return 'auto'
}

function Get-ModeBadgeDetail {
    # Lo que va despues del modo en la etiqueta del reproductor, que ocupa
    # el lugar de la del idioma. Dice como se elige el idioma, no el que se
    # detecto (decision del usuario, 30 nov):
    #   - Lectura: "auto" si hay voz de mas de un idioma (Languages) y se
    #     detecta; el idioma si solo hay uno ("ES") o si se forzo.
    #   - Traduccion: el origen es "auto" si el traductor acepta mas de un
    #     idioma (Languages), o ese idioma si solo uno; despues, el destino
    #     cuando se sabe: "auto > ES" (con el angulo de comillas). Antes de
    #     saberlo, solo el origen, salvo que el destino sea uno solo.
    param(
        [bool]$Translation,
        [string]$Requested = 'Auto',
        [string]$Source = '',
        [string]$Target = '',
        [string[]]$Languages = @('es', 'en'),
        [string[]]$Targets = @()
    )
    $idiomas = @($Languages | Where-Object { $_ } | ForEach-Object { $_.ToLowerInvariant() } | Select-Object -Unique)
    if (-not $Translation) {
        $pedido = Get-RequestedLangCode -Requested $Requested
        if ($pedido -ne 'auto') { return $pedido }
        if ($idiomas.Count -eq 1) { return $idiomas[0].ToUpperInvariant() }
        return 'auto'
    }
    $origen = $(if ($idiomas.Count -eq 1) { $idiomas[0].ToUpperInvariant() } else { 'auto' })
    $destino = ''
    if ($Target) { $destino = $Target.ToUpperInvariant() }
    else {
        $destinos = @($Targets | Where-Object { $_ } | Select-Object -Unique)
        if ($destinos.Count -eq 1) { $destino = ([string]$destinos[0]).ToUpperInvariant() }
    }
    if (-not $destino) { return $origen }
    return ('{0} {1} {2}' -f $origen, [char]0x203A, $destino)
}

# --------------------------------------------------------------------------
# La barra del reproductor (1.5.6): como se reparte en un ancho.
# --------------------------------------------------------------------------

# Medidas sin la escala del reproductor. La posicion ocupa, ademas de la barra,
# un margen a cada lado de ella (SeekGap) y el reloj.
$script:RA_SeekNatural = 170.0
$script:RA_SeekMin = 100.0
$script:RA_SeekGap = 8.0
$script:RA_TimeWidth = 86.0

function Get-PlayerBarLayout {
    # Como queda la barra de controles en un ancho. En una fila (etiqueta,
    # botones, posicion y reloj, botones) mientras la barra de posicion no
    # baje de su minimo: es lo primero que se achica. Mas angosta, en dos
    # filas: arriba la etiqueta, la posicion y el reloj; abajo los botones, sin
    # achicarlos. Si los botones tampoco caben, los menos usados pasan al menu
    # "...".
    # Badge, Left, Right y RightCompact son los anchos de cada grupo con sus
    # margenes (RightCompact: los de la derecha con el menu "..." en lugar de
    # los que se esconden). Width es el ancho pedido; 0, el natural. MaxWidth,
    # el de la pantalla; el minimo manda sobre el.
    param(
        [double]$Width = 0,
        [double]$Badge,
        [double]$Left,
        [double]$Right,
        [double]$RightCompact,
        [double]$MaxWidth = 0
    )

    $reloj = $script:RA_SeekGap + $script:RA_TimeWidth
    $unaFila = $Badge + $Left + $script:RA_SeekGap + $reloj + $Right
    $natural = $unaFila + $script:RA_SeekNatural
    $compacta = [Math]::Min($Right, $RightCompact)

    # Lo mas angosto: la fila de arriba con la posicion en su minimo, o la de
    # los botones con el menu.
    $minimo = [Math]::Ceiling([Math]::Max($Badge + $script:RA_SeekMin + $reloj, $Left + $compacta))

    $ancho = $(if ($Width -gt 0) { $Width } else { [Math]::Ceiling($natural) })
    if ($MaxWidth -gt 0) { $ancho = [Math]::Min($ancho, $MaxWidth) }
    $ancho = [Math]::Max($ancho, $minimo)

    $filas = $(if ($ancho -ge $unaFila + $script:RA_SeekMin) { 1 } else { 2 })
    $menu = ($filas -eq 2) -and ($ancho -lt $Left + $Right) -and ($compacta -lt $Right)

    return @{
        Width        = [double]$ancho
        Rows         = [int]$filas
        Overflow     = [bool]$menu
        MinWidth     = [double]$minimo
        NaturalWidth = [double][Math]::Ceiling($natural)
    }
}

function Get-VoiceLanguages {
    # Los idiomas que tienen su propia voz instalada (Ready de
    # Get-VoiceModelPath): con uno solo, la lectura no detecta nada. El
    # espanol y el ingles primero; los demas (ADR 0018), por codigo.
    param([hashtable]$Voices)
    $orden = @('es', 'en') + @(@($Voices.Keys) | Where-Object { $_ -ne 'es' -and $_ -ne 'en' } | Sort-Object)
    return @(foreach ($k in $orden) { if ($Voices.ContainsKey($k) -and $Voices[$k]) { $k } })
}

# --------------------------------------------------------------------------
# La palabra que se lee (1.5.1): Piper y la voz propia no dicen cuando suena
# cada palabra, asi que se estima por lo que tarda cada una en decirse.
# --------------------------------------------------------------------------

function Get-DisplayTokens {
    # Lo que se muestra de un fragmento, en palabras y espacios, en orden:
    # @{ Text; Word } (Word = $true si no es espacio). Juntos dan el texto
    # tal cual.
    param([string]$Text)
    $salida = New-Object System.Collections.Generic.List[object]
    foreach ($m in [regex]::Matches([string]$Text, '\S+|\s+')) {
        [void]$salida.Add(@{ Text = $m.Value; Word = -not [string]::IsNullOrWhiteSpace($m.Value) })
    }
    return $salida.ToArray()
}

function Get-WordWeight {
    # Lo que tarda en decirse una palabra del panel, en "letras": cada letra
    # cuenta una; cada cifra, tres (2026 se dice "dos mil veintiseis"); una
    # sigla en mayusculas se deletrea (GB, "ge be"). Mas uno por el paso de
    # una palabra a otra.
    param([string]$Word)
    $letras = ([regex]::Matches([string]$Word, '\p{L}')).Count
    $cifras = ([regex]::Matches([string]$Word, '\p{Nd}')).Count
    $peso = [double]($letras + 3 * $cifras)
    if ([string]$Word -cmatch '^\W*\p{Lu}{2,5}\W*$') { $peso = 2.5 * $letras }
    return $peso + 1.0
}

function Get-WordTimeline {
    # Cuando empieza cada palabra de un fragmento, en segundos desde el
    # principio de su audio. El tiempo de voz se reparte por el peso de cada
    # palabra (Get-WordWeight), despues de quitar los silencios que se
    # conocen: el del final (EndSilence: el de la frase mas la pausa del
    # bloque), el de cada final de frase de dentro (SentenceSilence) y una
    # pausa corta despues de cada coma, punto y coma o dos puntos
    # (CommaPause). Si los silencios no dejan tiempo de voz razonable (un
    # audio mas corto de lo esperado), se reparte casi todo por igual.
    param(
        [string[]]$Words,
        [double]$Duration,
        [double]$EndSilence = 0,
        [double]$SentenceSilence = 0,
        [double]$CommaPause = 0.15
    )

    $n = @($Words).Count
    if ($n -eq 0 -or $Duration -le 0) { return [double[]]@() }
    $pesos = New-Object double[] $n
    $total = 0.0
    $comas = 0
    $finales = 0
    for ($k = 0; $k -lt $n; $k++) {
        $pesos[$k] = Get-WordWeight -Word $Words[$k]
        $total += $pesos[$k]
        if ($k -lt $n - 1) {
            if ($Words[$k] -match '[,;:]["'')\]]*$') { $comas++ }
            elseif ($Words[$k] -match '[.!?]["'')\]]*$') { $finales++ }
        }
    }

    $voz = $Duration - $EndSilence - $finales * $SentenceSilence - $comas * $CommaPause
    if ($voz -lt 0.3 * $Duration) {
        $voz = 0.85 * $Duration
        $SentenceSilence = 0
        $CommaPause = 0
    }
    $ritmo = $voz / $total

    $inicios = New-Object double[] $n
    $t = 0.0
    for ($k = 0; $k -lt $n; $k++) {
        $inicios[$k] = $t
        $t += $pesos[$k] * $ritmo
        if ($k -lt $n - 1) {
            if ($Words[$k] -match '[,;:]["'')\]]*$') { $t += $CommaPause }
            elseif ($Words[$k] -match '[.!?]["'')\]]*$') { $t += $SentenceSilence }
        }
    }
    return $inicios
}

function Get-WordIndexAt {
    # La palabra que suena en Position (segundos del audio del fragmento):
    # la ultima que ya empezo. -1 si no hay palabras.
    param([double[]]$Starts, [double]$Position)
    $n = @($Starts).Count
    if ($n -eq 0) { return -1 }
    $i = 0
    for ($k = 1; $k -lt $n; $k++) {
        if ($Starts[$k] -le $Position) { $i = $k } else { break }
    }
    return $i
}
