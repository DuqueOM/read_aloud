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
    return @{ Rate = 14.0; Dirty = $false; Next = 0; Clock = [Diagnostics.Stopwatch]::StartNew() }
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
