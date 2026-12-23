#
# ReadAloud.Reading.ps1
# Lo que falta de una lectura en curso: el resto del plan, que se hace por
# tramos mientras ya suena el principio, y que audio se genera primero. Son
# funciones del residente y usan sus variables ($state, $sync, $ui...). Todo el
# archivo es ASCII.
#

function Test-MoreToCome {
    # Si a la lectura aun le van a llegar frases: el final de las que hay no
    # es el final de la lectura.
    if ($null -ne $state.Plan) { return $true }
    return ($null -ne $state.Translation -and -not $state.Translation.Done)
}

function Get-PlanTail {
    # Segundos estimados del texto que aun no tiene fragmentos.
    if ($null -eq $state.Plan) { return 0.0 }
    $c = $state.Plan.Cursor
    return [Math]::Max(0, $c.Chars - $c.CharsDone) / [double]$state.Estimates.Rate
}

function New-ReadingEstimates {
    # El ritmo de la voz en caracteres por segundo, si hay que volver a medirlo
    # y a partir de cuando.
    return @{ Rate = 14.0; Dirty = $false; Next = 0; Version = 0; Clock = [Diagnostics.Stopwatch]::StartNew() }
}

function Update-ReadingEstimates {
    # Con audio nuevo, el ritmo de la voz se mide otra vez y lo que falta se
    # estima con el: la barra no se mueve a saltos. Recorre la lectura entera,
    # y en un documento largo llegan varios audios por segundo: se hace como
    # mucho una decima parte del tiempo, salvo que se vaya a saltar (-Force).
    param([switch]$Force)
    $e = $state.Estimates
    if (-not $e.Dirty) { return }
    if (-not $Force -and $e.Clock.ElapsedMilliseconds -lt $e.Next) { return }
    $desde = $e.Clock.ElapsedMilliseconds
    $e.Rate = Update-ChunkEstimates -Chunks $state.Chunks
    Update-Offsets
    $e.Dirty = $false
    $e.Version++
    $ahora = $e.Clock.ElapsedMilliseconds
    $e.Next = $ahora + 9 * ($ahora - $desde)
}

function Request-NextAudio {
    # Que el hilo de voz siga por lo primero que falta desde donde va la
    # lectura. Hace falta tras volver de un salto o al rehacer un audio: lo que
    # quedo sin generar en medio estaba detras de todo lo demas. Con -Urgent ya
    # se espera ese audio, y la voz propia lo hace en un grupo corto.
    param([switch]$Urgent)
    $i = [Math]::Max(0, $state.PlayIndex)
    if ($state.WaitTarget -ge 0) { $i = $state.WaitTarget }
    for (; $i -lt $state.Chunks.Count; $i++) {
        $c = $state.Chunks[$i]
        if ($c.Ready -or $c.AudioFailed) { continue }
        $sync.PriorityJump = [bool]$Urgent
        $sync.PriorityGen = $state.Generation
        $sync.Priority = $i
        [void]$sync.SynthSignal.Set()
        return
    }
}

function Add-PlannedChunks {
    # Pasa a la lectura los fragmentos que el plan ya tiene y ella no.
    $p = $state.Plan
    $nuevos = 0
    $pedidos = 0
    for (; $p.Next -lt $p.Cursor.Chunks.Count; $p.Next++) {
        $item = $p.Cursor.Chunks[$p.Next]
        $p.Pauses += [double]$item.PauseAfter
        $fresh = $p.Redo -and $state.Chunks.Count -eq $p.Redo.Index -and
            $item.Lang -eq $p.Redo.Lang -and $item.Text -ceq $p.Redo.Text
        if (Add-ReadingChunk -Item $item -Fresh:$fresh) { $p.Reused++ } else { $pedidos++ }
        $nuevos++
    }
    if ($pedidos -gt 0) {
        if ($null -eq $p.FirstMs) { $p.FirstMs = Get-ReadingMs }
        [void]$sync.SynthSignal.Set()
    }
    return $nuevos
}

function Complete-ReadingPlan {
    # El plan llego al final (o, con -Cut, la lectura se corta antes): quedan
    # en los registros los datos de la lectura.
    param([switch]$Cut)
    $p = $state.Plan
    $state.Plan = $null
    Write-DaemonLog ("Lectura {0}: {1} fragmentos{5}, {2:N1} s de pausas, idioma {3}, {4} con audio guardado" -f
        $state.Generation, $state.Chunks.Count, $p.Pauses, $p.Cursor.DocumentLang, $p.Reused, $(if ($Cut) { ' (sin terminar de preparar)' } else { '' }))
    Write-ReadingEvent -Text $p.Text -Requested $p.Requested -Lang $p.Cursor.DocumentLang -Pauses $p.Pauses -PlanMs (Get-ReadingMs) `
        -Reused $p.Reused -FirstBatchMs $p.FirstMs -WindowMs $p.WindowMs -Via $p.Via -Cut:$Cut
}

function Set-PlanSeek {
    # Salto a una parte que aun no tiene fragmentos: el sonido se detiene, el
    # plan se da prisa y Step-ReadingPlan salta cuando llega.
    param([double]$Seconds, [string]$Origen)
    Write-DaemonLog ('Salto a {0:N1} s, sin preparar todavia: el plan va por {1} fragmentos' -f $Seconds, $state.Chunks.Count)
    $state.Plan.SeekTo = $Seconds
    $state.Plan.SeekFrom = $Origen
    Suspend-Settle -Slot $state.Active
    (Get-ActivePlayer).Pause()
    Stop-Settle -Slot (1 - $state.Active)
    (Get-IdlePlayer).Stop()
    if ($null -ne $state.AudioWait) { Complete-AudioWait -Cut }
    $state.PreloadIndex = -1
    $state.PendingSeek = $null
    $state.ActivePcm = $null
    $state.PlayIndex = $state.Chunks.Count - 1
    $state.WaitTarget = -1
    $state.WaitingForNext = $true
    $state.Finished = $false
    $ui.LangBadge.MinWidth = $ui.LangBadge.ActualWidth
    $ui.LangBadge.Text = '...'
}

function Step-ReadingPlan {
    # En cada pulso, un tramo corto del plan: la ventana sigue respondiendo
    # mientras se prepara un documento largo.
    $p = $state.Plan
    if ($null -eq $p) { return }
    try {
        $desde = $state.Chunks.Count
        Step-SpeechPlan -Plan $p.Cursor -MinChunks ($desde + 1) -Milliseconds $(if ($null -ne $p.SeekTo) { 120 } else { 30 })
        if ((Add-PlannedChunks) -gt 0) {
            for ($i = $desde; $i -lt $state.Chunks.Count; $i++) { Add-PanelChunk -Index $i }
            $state.Estimates.Dirty = $true
        }
        Update-Offsets
    } catch {
        # Un prefijo sin documento completo no debe sobrevivir al error.
        $state.Plan = $null
        Stop-Playback
        throw
    }
    if ($p.Cursor.Done) { Complete-ReadingPlan }

    if ($null -ne $p.SeekTo) {
        Update-ReadingEstimates -Force
        $ultimo = $state.Chunks[$state.Chunks.Count - 1]
        if ($null -eq $state.Plan -or ($ultimo.Offset + $ultimo.Duration) -gt $p.SeekTo) {
            $hasta = $p.SeekTo
            $p.SeekTo = $null
            Invoke-Seek -TargetSeconds $hasta -Origen $p.SeekFrom
        }
    } elseif ($null -eq $state.Plan -and $state.WaitingForNext -and $state.WaitTarget -lt 0 -and
        ($state.PlayIndex + 1) -ge $state.Chunks.Count) {
        # Ya se habia oido todo y lo que faltaba no tenia nada que leer.
        Complete-Playback
    }
}

# --------------------------------------------------------------------------
# Generacion anticipada (ReadAhead, docs\adr\0023): cuanto audio se prepara por
# delante del punto en que va la lectura. El hilo de voz no pasa de
# $sync.AheadLimit; aqui se decide cual es.
# --------------------------------------------------------------------------
$script:RA_ReadAhead = [ordered]@{ full = 0; balanced = 900; limited = 180; demand = 30 }

function New-ReadAhead {
    return @{ Policy = $null; Next = 0; Clock = [Diagnostics.Stopwatch]::StartNew(); Key = ''; Current = -1; Limit = 2; Count = 0 }
}

function Get-ReadAheadPolicy {
    # La modalidad que vale ahora. Seconds, cuanto por delante (0, todo) y Why,
    # por que no es la pedida o, en Automatica, por que no es todo:
    #   profile  equipo limitado          battery  sin corriente
    #   size     mas de 2 GB de audio     disk     queda poco espacio
    # Lo elegido a mano solo cede ante el disco. FreeMiB, el espacio libre (-1,
    # no se sabe); NeedMiB, lo que ocuparia todo lo que falta.
    param([string]$Mode, [hashtable]$DeviceProfile = @{}, [bool]$OnBattery, [double]$FreeMiB = -1, [double]$NeedMiB = 0)

    $ids = @($script:RA_ReadAhead.Keys)
    $id = ([string]$Mode).ToLowerInvariant()
    if ($ids -notcontains $id) { $id = 'auto' }
    $vale = $id
    $por = ''
    if ($id -eq 'auto') {
        $vale = 'full'
        if ($DeviceProfile.Limited) { $vale = 'limited'; $por = 'profile' }
        elseif ($OnBattery -and $DeviceProfile.Id -ne 'maximum') { $vale = 'balanced'; $por = 'battery' }
        elseif ($NeedMiB -gt 2048) { $vale = 'balanced'; $por = 'size' }
    }
    if ($FreeMiB -ge 0) {
        # Siempre queda 1 GB libre; por debajo, cada vez menos por delante.
        $tope = 'full'
        if ($FreeMiB -lt 512) { $tope = 'demand' } elseif ($FreeMiB -lt 1024) { $tope = 'limited' } elseif ($FreeMiB - $NeedMiB -lt 1024) { $tope = 'balanced' }
        if ([array]::IndexOf($ids, $tope) -gt [array]::IndexOf($ids, $vale)) { $vale = $tope; $por = 'disk' }
    }
    return @{ Mode = $id; Effective = $vale; Seconds = $script:RA_ReadAhead[$vale]; Why = $por }
}

function Get-AheadLimit {
    # Hasta que fragmento se genera, inclusive: los que cubren Seconds desde
    # Current, y al menos los dos siguientes. No se rellena frase a frase: el
    # limite de antes (Limit) vale hasta que se gasta el 40 %, para que la voz
    # propia siga generando en grupos y la tarjeta descanse entre uno y otro.
    # Moved: se salto a otro punto y el de antes ya no cuenta.
    param($Chunks, [int]$Current, [double]$Seconds, [int]$Limit = -1, [bool]$Moved)

    $suma = 0.0
    $hastaLimite = 0.0
    $i = $Current
    for (; $i -lt $Chunks.Count; $i++) {
        $suma += $Chunks[$i].Duration
        if ($i -le $Limit) { $hastaLimite = $suma }
        if ($suma -ge $Seconds -and $i -ge $Current + 2) { break }
    }
    $i = [Math]::Min($i, $Chunks.Count - 1)
    if (-not $Moved -and $Limit -ge $Current + 2 -and $hastaLimite -ge 0.6 * $Seconds) { return $Limit }
    return $i
}

function Get-AudioCacheRoomMiB {
    # Hasta cuanto puede ocupar el audio guardado: 0 si no se guarda, -1 sin tope.
    if ([double]$settings.AudioCacheMinutes -le 0) { return 0.0 }
    if ([double]$settings.AudioCacheMB -le 0) { return -1.0 }
    return [double]$settings.AudioCacheMB
}

function Update-ReadAheadPolicy {
    # Vuelve a decidir la modalidad: al empezar, al cambiar el ajuste y cada
    # 15 s, por si se desenchufa el equipo o se llena el disco.
    $a = $state.Ahead
    $a.Next = $a.Clock.ElapsedMilliseconds + 15000
    $libre = Get-FreeMiB $paths.TmpDir
    $bateria = $false
    try { $bateria = [string][Windows.Forms.SystemInformation]::PowerStatus.PowerLineStatus -eq 'Offline' } catch { }
    $falta = Get-AudioNeedMiB -Seconds ($state.Total - $state.ReadyDuration) -CacheMiB (Get-AudioCacheRoomMiB)
    $p = Get-ReadAheadPolicy -Mode ([string]$settings.ReadAhead) -DeviceProfile $script:perfil -OnBattery $bateria -FreeMiB $libre -NeedMiB $falta
    $antes = $a.Policy
    $a.Policy = $p
    if ($null -eq $antes -or $antes.Effective -ne $p.Effective -or $antes.Why -ne $p.Why) {
        $a.Key = ''
        $a.Current = -1
        Write-DaemonLog ('Generacion anticipada: {0}{1}.' -f $p.Effective, $(if ($p.Why) { " ($($p.Why), libres $([int]$libre) MB)" }))
    }
}

function Update-ReadAhead {
    # En cada pulso: hasta donde puede llegar el hilo de voz. Solo rehace la
    # cuenta si cambio la frase, las duraciones o la modalidad.
    $a = $state.Ahead
    if ($state.Chunks.Count -eq 0) { return }
    if ($null -eq $a.Policy -or $a.Clock.ElapsedMilliseconds -ge $a.Next) { Update-ReadAheadPolicy }
    $i = [Math]::Max(0, $state.PlayIndex)
    if ($state.WaitTarget -ge 0) { $i = $state.WaitTarget } elseif ($state.WaitingForNext) { $i = [Math]::Min($state.PlayIndex + 1, $state.Chunks.Count - 1) }
    $sync.AheadAt = $i
    if ($a.Policy.Seconds -eq 0) {
        if ($sync.AheadLimit -ne [int]::MaxValue) {
            $sync.AheadFloor = 0
            $sync.AheadLimit = [int]::MaxValue
            [void]$sync.SynthSignal.Set()
        }
        return
    }
    # En segundos de escucha: al doble de velocidad se gasta el doble.
    $segundos = $a.Policy.Seconds * [Math]::Max(1.0, [double]$script:speed)
    $clave = '{0}/{1}/{2}/{3}' -f $i, $state.Chunks.Count, $state.Estimates.Version, $segundos
    if ($clave -eq $a.Key) { return }
    $a.Key = $clave
    # Si el tope era el final de lo planeado y ya hay mas texto, se rehace.
    $corto = $a.Limit -eq $a.Count - 1 -and $state.Chunks.Count -gt $a.Count
    $a.Limit = Get-AheadLimit -Chunks $state.Chunks -Current $i -Seconds $segundos -Limit $a.Limit -Moved ($corto -or $a.Current -lt 0 -or ($i -ne $a.Current -and $i -ne $a.Current + 1))
    $a.Count = $state.Chunks.Count
    $a.Current = $i
    $sync.AheadFloor = $i
    if ($sync.AheadLimit -ne $a.Limit) {
        $sync.AheadLimit = $a.Limit
        [void]$sync.SynthSignal.Set()
    }
}

function Reset-ReadAhead {
    # Sin lectura: la siguiente empieza por las primeras frases hasta que se
    # sepa cuanto toca. Con -Apply (cambio el ajuste) vale para la de ahora.
    param([switch]$Apply)
    $a = $state.Ahead
    $a.Policy = $null
    $a.Key = ''
    $a.Current = -1
    $a.Limit = 2
    if ($Apply -and $state.Chunks.Count -gt 0) { Update-ReadAhead; Request-NextAudio; return }
    $sync.AheadAt = 0
    $sync.AheadFloor = 0
    $sync.AheadLimit = 2
}

function Test-BasicPlaying {
    # Si lo que suena no es la voz que se pidio.
    $i = $state.PlayIndex
    return -not $state.Finished -and $i -ge 0 -and $i -lt $state.Chunks.Count -and [bool]$state.Chunks[$i].AlternateVoice
}

function Get-VoiceWaitNotice {
    # Lo que dice el reproductor cuando la lectura se quedo sin audio porque
    # espera a la voz propia. Lo ya generado sigue sonando sin avisar.
    $w = $sync.VoiceWait
    if ($null -eq $w -or $w.Generation -ne $state.Generation -or -not $state.WaitingForNext -or $state.Finished) { return '' }
    switch ($w.Reason) {
        'ram_justa' { return (T 'Tu voz espera a que haya memoria libre') }
        'cedida_al_traductor' { return (T 'Tu voz vuelve al terminar la traduccion') }
        'qwen_fallo' { return (T 'Tu voz fallo: se vuelve a intentar') }
        'qwen_cargando' { return (T 'Tu voz se esta cargando') }
    }
    return (T 'Tu voz espera a que se libere la tarjeta grafica')
}

function Get-ReadAheadNotice {
    # El aviso del reproductor si el disco no deja seguir, o si se pidio
    # Completa y no la permite. Es una linea fija: no se repite.
    if ($sync.DiskWait -eq 'next' -and $state.Chunks.Count -gt 0 -and -not $state.Finished) { return (T 'Sin espacio en el disco: sigue en cuanto lo haya') }
    # La RAM, solo mientras se oye la basica: no antes de que suene.
    if ($sync.VoiceRamWait -and (Test-BasicPlaying)) { return (T ('Poca memoria libre: lee la voz b' + [char]0xE1 + 'sica')) }
    $p = $state.Ahead.Policy
    if ($null -eq $p -or $p.Mode -ne 'full' -or $p.Why -ne 'disk' -or $state.Finished) { return '' }
    if ($p.Seconds -ge 60) { return (T 'Queda poco espacio en el disco: se preparan {0} min por delante') -f [int]($p.Seconds / 60) }
    return (T 'Queda poco espacio en el disco: se preparan {0} s por delante') -f $p.Seconds
}
