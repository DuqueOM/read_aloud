#
# ReadAloud.Voices.ps1
# Cuanto tarda cada voz de Piper en este equipo frente a lo que dura su audio,
# y la voz mas rapida de un idioma para un equipo lento.
#
# En el equipo de la prueba de la beta.1 (i3-2375M, sin AVX2), la voz inglesa
# en_US-lessac-high tardaba de 4 a 8 veces lo que dura su audio: cada frase
# inglesa de 7 s tardaba unos 50 s en generarse, y la lectura esperaba. La
# media de la misma voz es mas liviana. Por eso:
#   - setup.ps1 mide cada voz al instalar (la prueba de funcionamiento ya
#     genera audio) y, si una "high" tarda mas que su audio, instala y usa la
#     "media" de ese idioma (salvo que la persona ya haya elegido voz);
#   - "Medir este equipo" mide las voces de verdad;
#   - Ajustes avisa si la voz elegida tarda mas que su audio, con el boton
#     "Usar la voz mas rapida".
# Lo medido queda en runtime\voces_equipo.json.
#
# Solo ASCII: el archivo se carga tambien desde Windows PowerShell 5.1, y
# desde el hilo de traduccion del proceso residente.

# Mas de esto (tiempo de generar / duracion del audio) es una voz que no
# alcanza a su propio audio: la lectura espera entre frases.
$script:RA_SlowVoiceFactor = 1.0

# La voz mas liviana de cada voz alta que se instala por defecto. La inglesa
# es la misma persona en calidad media; la espanola alta no tiene media, asi
# que es otra voz mexicana.
$script:RA_FasterVoices = @{
    'en_US-lessac-high' = 'en_US-lessac-medium'
    'es_MX-claude-high' = 'es_MX-ald-medium'
}

function Get-FasterVoice {
    # La voz mas rapida para Name, o '' si no hay.
    param([string]$Name)
    if ($Name -and $script:RA_FasterVoices.ContainsKey($Name)) { return [string]$script:RA_FasterVoices[$Name] }
    return ''
}

function Test-VoiceTooSlow {
    param([double]$Factor)
    return $Factor -gt $script:RA_SlowVoiceFactor
}

function Get-VoiceLang {
    # 'es' o 'en' por el nombre de la voz (es_MX-..., en_US-...); '' si no.
    param([string]$Name)
    if ($Name -match '^([a-z]{2})_') { return $Matches[1] }
    return ''
}

function Get-VoiceMeasureTexts {
    # Una frase corta, del tamano del primer fragmento de una lectura, y una
    # larga, del tamano de los demas. Sin tildes: no se oyen y asi el archivo
    # sigue en ASCII.
    param([string]$Lang)
    if ($Lang -eq 'en') {
        return @{
            Short = 'This is a short test to see how fast this voice speaks.'
            Long  = 'The installation is complete. This longer sentence measures how fast this computer turns text into speech with this voice, compared with how long the audio lasts.'
        }
    }
    return @{
        Short = 'Esta es una prueba corta para ver que tan rapido habla esta voz.'
        Long  = 'La instalacion termino. Esta frase mas larga mide que tan rapido convierte este equipo el texto en voz con esta voz, frente a lo que dura el audio.'
    }
}

function Get-WavSeconds {
    # Lo que dura un WAV, por su cabecera: el tamano de los datos entre los
    # bytes por segundo. 0 si no se puede leer.
    param([string]$Path)
    try {
        $bytes = [IO.File]::ReadAllBytes($Path)
    } catch {
        return 0.0
    }
    if ($bytes.Length -lt 44) { return 0.0 }
    $porSegundo = 0
    $i = 12
    while ($i + 8 -le $bytes.Length) {
        $id = [Text.Encoding]::ASCII.GetString($bytes, $i, 4)
        $largo = [BitConverter]::ToInt32($bytes, $i + 4)
        if ($id -eq 'fmt ' -and $i + 20 -le $bytes.Length) { $porSegundo = [BitConverter]::ToInt32($bytes, $i + 16) }
        if ($id -eq 'data') {
            if ($porSegundo -le 0) { return 0.0 }
            $datos = [Math]::Min([long]$largo, [long]($bytes.Length - $i - 8))
            return [double]$datos / $porSegundo
        }
        if ($largo -lt 0) { return 0.0 }
        $i += 8 + $largo + ($largo % 2)
    }
    return 0.0
}

function Get-PiperErrorLine {
    # La ultima linea que piper.exe escribio en error, para decir por que
    # fallo (" - ..."), o vacio. Espera como mucho 2 s a que termine de leerla.
    param($Task)

    if ($null -eq $Task) { return '' }
    try {
        if (-not $Task.Wait(2000)) { return '' }
        $lineas = @(([string]$Task.Result) -split "`r?`n" | Where-Object { $_.Trim() -ne '' })
        if ($lineas.Count -eq 0) { return '' }
        $ultima = $lineas[-1].Trim()
        if ($ultima.Length -gt 200) { $ultima = $ultima.Substring(0, 200) }
        return (' - piper: ' + $ultima)
    } catch {
        return ''
    }
}

function Measure-PiperVoice {
    # Genera con una voz, ya cargada (como en el lector, que deja Piper
    # abierto), una frase corta y una larga, y mide cuanto tarda frente a lo
    # que dura el audio. Devuelve @{ Ok; Voice; First (s de la frase corta,
    # lo que tarda el primer sonido); Generate y Audio (s, las dos frases);
    # Factor (Generate / Audio); Error }. No lanza: un fallo va en Error.
    param(
        [string]$PiperExe,
        [string]$EspeakData,
        [string]$Model,
        [string]$Lang,
        [string]$WorkDir,
        [hashtable]$Synth = @{},
        [int]$TimeoutSeconds = 180
    )

    # Code: por que fallo, en una palabra (el asistente lo traduce): no_piper,
    # no_voice, closed, timeout, no_audio, error. Detalle: lo que dijo piper
    # (en ingles), para el aviso del instalador.
    $nombre = [IO.Path]::GetFileNameWithoutExtension($Model)
    $r = @{ Ok = $false; Voice = $nombre; First = 0.0; Generate = 0.0; Audio = 0.0; Factor = 0.0; Error = ''; Code = ''; Detalle = '' }
    if (-not (Test-Path -LiteralPath $PiperExe)) { $r.Error = 'no esta piper.exe'; $r.Code = 'no_piper'; return $r }
    if (-not (Test-Path -LiteralPath $Model)) { $r.Error = 'no esta la voz'; $r.Code = 'no_voice'; return $r }

    $inv = [Globalization.CultureInfo]::InvariantCulture
    $argumentos = New-Object System.Collections.Generic.List[string]
    foreach ($a in @('--model', ('"' + $Model + '"'), '--espeak_data', ('"' + $EspeakData + '"'))) { $argumentos.Add($a) }
    foreach ($par in @(@('LengthScale', '--length_scale'), @('SentenceSilence', '--sentence_silence'), @('NoiseScale', '--noise_scale'), @('NoiseW', '--noise_w'))) {
        if ($Synth.ContainsKey($par[0]) -and "$($Synth[$par[0]])" -ne '') {
            $argumentos.Add($par[1])
            $argumentos.Add(([double]$Synth[$par[0]]).ToString($inv))
        }
    }
    $argumentos.Add('--json-input')
    $argumentos.Add('--quiet')

    if (-not (Test-Path -LiteralPath $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null }
    $marca = [Guid]::NewGuid().ToString('N').Substring(0, 8)
    $wavs = @{
        Warm  = Join-Path $WorkDir ("medir_{0}_0.wav" -f $marca)
        Short = Join-Path $WorkDir ("medir_{0}_1.wav" -f $marca)
        Long  = Join-Path $WorkDir ("medir_{0}_2.wav" -f $marca)
    }
    $textos = Get-VoiceMeasureTexts -Lang $Lang
    $proceso = $null
    try {
        $psi = New-Object Diagnostics.ProcessStartInfo
        $psi.FileName = $PiperExe
        $psi.Arguments = $argumentos.ToArray() -join ' '
        $psi.WorkingDirectory = Split-Path -Parent $PiperExe
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        $proceso = [Diagnostics.Process]::Start($psi)
        # Lo que piper escribe en error: antes se tiraba y no se sabia por que fallo.
        $errorPiper = $proceso.StandardError.ReadToEndAsync()
        $escritor = New-Object IO.StreamWriter($proceso.StandardInput.BaseStream, (New-Object Text.UTF8Encoding($false)))
        $escritor.AutoFlush = $true

        # La primera (la que carga el modelo) no cuenta. Si la corta ya tarda
        # mas del doble de su audio, la voz es lenta sin duda y la larga no
        # se mide: en un equipo lento tardaria un minuto mas.
        $generar = 0.0
        $audio = 0.0
        foreach ($k in @('Warm', 'Short', 'Long')) {
            if ($k -eq 'Long' -and $audio -gt 0 -and ($generar / $audio) -gt (2 * $script:RA_SlowVoiceFactor)) { break }
            $texto = $(if ($k -eq 'Warm') { $(if ($Lang -eq 'en') { 'Hello.' } else { 'Hola.' }) } else { $textos[$k] })
            $linea = @{ text = $texto; output_file = $wavs[$k] } | ConvertTo-Json -Compress
            $reloj = [Diagnostics.Stopwatch]::StartNew()
            $escritor.WriteLine($linea)
            $leer = $proceso.StandardOutput.ReadLineAsync()
            if (-not $leer.Wait($TimeoutSeconds * 1000)) { $r.Code = 'timeout'; throw ('no termino en {0} s' -f $TimeoutSeconds) }
            if ($null -eq $leer.Result) {
                $r.Code = 'closed'
                $codigoSalida = '?'
                try { [void]$proceso.WaitForExit(2000); $codigoSalida = $proceso.ExitCode } catch { }
                $r.Detalle = ('exit code {0}{1}' -f $codigoSalida, (Get-PiperErrorLine -Task $errorPiper))
                throw ('piper.exe se cerro sin generar el audio (codigo {0})' -f $codigoSalida)
            }
            $segundos = $reloj.Elapsed.TotalSeconds
            if ($k -eq 'Warm') { continue }
            $dura = Get-WavSeconds -Path $wavs[$k]
            if ($dura -le 0) { $r.Code = 'no_audio'; throw 'la prueba no genero audio (WAV vacio)' }
            if ($k -eq 'Short') { $r.First = [Math]::Round($segundos, 3) }
            $generar += $segundos
            $audio += $dura
        }
        $escritor.Close()

        $r.Generate = [Math]::Round($generar, 3)
        $r.Audio = [Math]::Round($audio, 3)
        $r.Factor = [Math]::Round($generar / $audio, 2)
        $r.Ok = $true
    } catch {
        $r.Error = $_.Exception.Message
        if ($r.Code -eq '') { $r.Code = 'error'; $r.Detalle = $r.Error }
    } finally {
        if ($null -ne $proceso) {
            try { if (-not $proceso.WaitForExit(5000)) { $proceso.Kill() } } catch { }
            if ($r.Code -eq 'timeout') { $r.Detalle = (Get-PiperErrorLine -Task $errorPiper) }
            $proceso.Dispose()
        }
        foreach ($w in $wavs.Values) { Remove-Item -LiteralPath $w -Force -ErrorAction SilentlyContinue }
    }
    return $r
}

# --------------------------------------------------------------------------
# Lo medido, en runtime\voces_equipo.json.
# --------------------------------------------------------------------------

function Read-VoiceSpeeds {
    # Lo medido de cada voz: nombre -> @{ factor; primera_s; generar_s;
    # audio_s; fecha; fuente }. Vacio si no hay archivo o esta roto.
    param([string]$Path)

    $salida = @{}
    if (-not $Path -or -not [IO.File]::Exists($Path)) { return $salida }
    try {
        $json = [IO.File]::ReadAllText($Path) | ConvertFrom-Json
    } catch {
        return $salida
    }
    if ($null -eq $json -or $null -eq $json.voces) { return $salida }
    foreach ($p in $json.voces.PSObject.Properties) {
        $v = @{}
        foreach ($q in $p.Value.PSObject.Properties) { $v[$q.Name] = $q.Value }
        $salida[$p.Name] = $v
    }
    return $salida
}

function Save-VoiceSpeed {
    # Agrega (o cambia) lo medido de una voz, sin tocar las demas.
    param(
        [string]$Path,
        [hashtable]$Result,
        [string]$Source,
        [DateTime]$Now = (Get-Date)
    )

    if (-not $Result.Ok) { return }
    $todas = Read-VoiceSpeeds -Path $Path
    $todas[[string]$Result.Voice] = [ordered]@{
        factor    = [double]$Result.Factor
        primera_s = [double]$Result.First
        generar_s = [double]$Result.Generate
        audio_s   = [double]$Result.Audio
        fecha     = $Now.ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture)
        fuente    = $Source
    }
    # Las que ya estaban vuelven como tablas sin orden: los campos, en el de
    # siempre.
    $voces = [ordered]@{}
    foreach ($k in @($todas.Keys | Sort-Object)) {
        $v = [ordered]@{}
        foreach ($campo in @('factor', 'primera_s', 'generar_s', 'audio_s', 'fecha', 'fuente')) {
            if ($todas[$k].Contains($campo)) { $v[$campo] = $todas[$k][$campo] }
        }
        $voces[$k] = $v
    }
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $json = ConvertTo-Json -InputObject ([ordered]@{ version = 1; voces = $voces }) -Depth 4
    [IO.File]::WriteAllText($Path, $json, (New-Object Text.UTF8Encoding($false)))
}

function Get-SlowVoiceAdvice {
    # Las voces elegidas (Voices: idioma -> nombre) que en este equipo tardan
    # mas que su audio y tienen una mas rapida que no se sabe mas lenta:
    # @{ Lang; Voice; Factor; Faster; FasterInstalled; FasterFactor (-1 sin
    # medir) }, para el aviso de Ajustes.
    param(
        [hashtable]$Voices,
        [hashtable]$Speeds,
        [string[]]$Installed = @()
    )

    $salida = New-Object System.Collections.Generic.List[object]
    foreach ($lang in @('es', 'en')) {
        if (-not $Voices.ContainsKey($lang)) { continue }
        $voz = [string]$Voices[$lang]
        if (-not $voz -or -not $Speeds.ContainsKey($voz)) { continue }
        $factor = [double]$Speeds[$voz].factor
        if (-not (Test-VoiceTooSlow -Factor $factor)) { continue }
        $rapida = Get-FasterVoice -Name $voz
        if (-not $rapida) { continue }
        $factorRapida = -1.0
        if ($Speeds.ContainsKey($rapida)) { $factorRapida = [double]$Speeds[$rapida].factor }
        if ($factorRapida -ge 0 -and $factorRapida -ge $factor) { continue }
        $salida.Add(@{ Lang = $lang; Voice = $voz; Factor = $factor; Faster = $rapida; FasterInstalled = (@($Installed) -contains $rapida); FasterFactor = $factorRapida })
    }
    return $salida.ToArray()
}
