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
# que es otra voz mexicana. Es lo que dice el catalogo (Voz y VozRapida de
# config\idiomas.psd1; una prueba lo comprueba): setup.ps1 la cambia por la
# del catalogo con Set-FasterVoices, y quien no lee el catalogo usa esta.
$script:RA_FasterVoices = @{
    'en_US-lessac-high' = 'en_US-lessac-medium'
    'es_MX-claude-high' = 'es_MX-ald-medium'
    'de_DE-thorsten-high' = 'de_DE-thorsten-medium'
}

function Set-FasterVoices {
    # La voz mas liviana de cada voz, del catalogo (Get-FasterVoiceMap de
    # lib\ReadAloud.Languages.ps1).
    param([hashtable]$Map)
    $copia = @{}
    if ($null -ne $Map) { foreach ($k in @($Map.Keys)) { if ([string]$Map[$k]) { $copia[[string]$k] = [string]$Map[$k] } } }
    $script:RA_FasterVoices = $copia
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
    # sigue en ASCII. Los demas idiomas (ADR 0018) las traen en su .json
    # (TextosDeMedida: Corta y Larga, en config\idiomas); sin ellas, las del
    # ingles.
    param([string]$Lang, [string]$DataDir = '')
    if ($Lang -ne 'en' -and $Lang -ne 'es') {
        if (-not $DataDir -and $PSScriptRoot) { $DataDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'config\idiomas' }
        $archivo = $(if ($DataDir -and $Lang -cmatch '^[a-z]{2}$') { Join-Path $DataDir ($Lang + '.json') } else { '' })
        if ($archivo -and (Test-Path -LiteralPath $archivo)) {
            try {
                $t = ([IO.File]::ReadAllText($archivo, [Text.Encoding]::UTF8) | ConvertFrom-Json).TextosDeMedida
                if ($null -ne $t -and [string]$t.Corta -and [string]$t.Larga) { return @{ Short = [string]$t.Corta; Long = [string]$t.Larga } }
            } catch { Write-Verbose ("TextosDeMedida de {0}: {1}" -f $Lang, $_.Exception.Message) }
        }
        $Lang = 'en'
    }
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

function Get-PiperArgPath {
    # La ruta que se le pasa a piper.exe 2023.11.14-2 en su linea de ordenes.
    # Con caracteres fuera de ASCII (la carpeta de un usuario con tilde o
    # enie) no abre ni el modelo ni los datos de espeak: con --model se cierra
    # sin decir nada (codigo 0xC0000409) y con --espeak_data dice "Illegal
    # byte sequence". La ruta relativa desde la carpeta en la que corre (From)
    # si le sirve, y en una instalacion normal solo tiene ASCII. Una ruta que
    # ya es ASCII queda igual.
    param([string]$Path, [string]$From)

    if (-not $Path -or -not $From -or $Path -notmatch '[^\x00-\x7F]') { return $Path }
    $desdeEntera = [IO.Path]::GetFullPath($From)
    $haciaEntera = [IO.Path]::GetFullPath($Path)
    # Otra unidad u otra carpeta compartida: no hay ruta relativa.
    if (-not [string]::Equals([IO.Path]::GetPathRoot($desdeEntera), [IO.Path]::GetPathRoot($haciaEntera), [StringComparison]::OrdinalIgnoreCase)) { return $Path }
    $desde = @($desdeEntera.TrimEnd('\').Split('\'))
    $hacia = @($haciaEntera.Split('\'))
    $comun = 0
    while ($comun -lt $desde.Count -and $comun -lt $hacia.Count - 1 -and [string]::Equals($desde[$comun], $hacia[$comun], [StringComparison]::OrdinalIgnoreCase)) { $comun++ }
    $partes = New-Object System.Collections.Generic.List[string]
    for ($i = $comun; $i -lt $desde.Count; $i++) { $partes.Add('..') }
    for ($i = $comun; $i -lt $hacia.Count; $i++) { $partes.Add($hacia[$i]) }
    $relativa = $partes.ToArray() -join '\'
    if ($relativa -match '[^\x00-\x7F]') { return $Path }
    return $relativa
}

function Get-PiperFailureText {
    # El fallo de Measure-PiperVoice en una linea, para los registros: el
    # error y, si se saben, el codigo de salida de piper.exe y lo ultimo que
    # escribio.
    param([hashtable]$Result)

    $partes = New-Object System.Collections.Generic.List[string]
    $partes.Add([string]$Result.Error)
    if ($null -ne $Result.ExitCode) { $partes.Add('codigo de salida ' + (Format-ExitCode $Result.ExitCode)) }
    if ($Result.Detail) { $partes.Add([string]$Result.Detail) }
    return ($partes.ToArray() -join '; ')
}

function Format-ExitCode {
    # El codigo de salida como lo muestra Windows: -1073740791 es 0xC0000409.
    # Sin codigo, '?'.
    param($Code)
    if ($null -eq $Code) { return '?' }
    $n = [int]$Code
    if ($n -ge 0 -and $n -lt 256) { return [string]$n }
    return ('0x{0:X8}' -f $n)
}

function Get-LastLine {
    # La ultima linea con algo, recortada.
    param([string]$Text, [int]$MaxChars = 240)
    $lineas = @(([string]$Text) -split "`r?`n" | Where-Object { $_.Trim() })
    if ($lineas.Count -eq 0) { return '' }
    $linea = $lineas[$lineas.Count - 1].Trim()
    if ($linea.Length -gt $MaxChars) { $linea = $linea.Substring(0, $MaxChars) }
    return $linea
}

function Measure-PiperVoice {
    # Genera con una voz, ya cargada (como en el lector, que deja Piper
    # abierto), una frase corta y una larga, y mide cuanto tarda frente a lo
    # que dura el audio. Devuelve @{ Ok; Voice; First (s de la frase corta,
    # lo que tarda el primer sonido); Generate y Audio (s, las dos frases);
    # Factor (Generate / Audio); Error; Cause; ExitCode; Detail }. No lanza:
    # un fallo va en Error, con Cause (no_piper, no_voz, no_arranca, se_cerro,
    # sin_audio, tiempo u otro), el codigo de salida de piper.exe si se cerro
    # solo (ExitCode) y lo ultimo que escribio o dijo Windows (Detail).
    param(
        [string]$PiperExe,
        [string]$EspeakData,
        [string]$Model,
        [string]$Lang,
        [string]$WorkDir,
        [hashtable]$Synth = @{},
        [int]$TimeoutSeconds = 180,
        # Otro programa con el mismo protocolo (Kokoro): su ProcessStartInfo y
        # el nombre con que se guarda la medida.
        $StartInfo = $null,
        [string]$Name = ''
    )

    $nombre = $(if ($Name) { $Name } else { [IO.Path]::GetFileNameWithoutExtension($Model) })
    $r = @{ Ok = $false; Voice = $nombre; First = 0.0; Generate = 0.0; Audio = 0.0; Factor = 0.0; Error = ''; Cause = ''; ExitCode = $null; Detail = '' }
    if (-not (Test-Path -LiteralPath $PiperExe)) { $r.Error = 'no esta piper.exe'; $r.Cause = 'no_piper'; return $r }
    if ($null -eq $StartInfo -and -not (Test-Path -LiteralPath $Model)) { $r.Error = 'no esta la voz'; $r.Cause = 'no_voz'; return $r }

    $inv = [Globalization.CultureInfo]::InvariantCulture
    $carpetaPiper = Split-Path -Parent $PiperExe
    $modeloArg = $(if ($null -eq $StartInfo) { Get-PiperArgPath -Path $Model -From $carpetaPiper })
    $espeakArg = $(if ($null -eq $StartInfo) { Get-PiperArgPath -Path $EspeakData -From $carpetaPiper })
    $argumentos = New-Object System.Collections.Generic.List[string]
    foreach ($a in @('--model', ('"' + $modeloArg + '"'), '--espeak_data', ('"' + $espeakArg + '"'))) { $argumentos.Add($a) }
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
    $salidaError = $null
    $arrancado = $false
    try {
        $psi = $StartInfo
        if ($null -eq $psi) {
            $psi = New-Object Diagnostics.ProcessStartInfo
            $psi.FileName = $PiperExe
            $psi.Arguments = $argumentos.ToArray() -join ' '
            $psi.WorkingDirectory = $carpetaPiper
        }
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        $proceso = [Diagnostics.Process]::Start($psi)
        $arrancado = $true
        $salidaError = $proceso.StandardError.ReadToEndAsync()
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
            $linea = @{ text = $texto; output_file = $wavs[$k]; lang = $Lang } | ConvertTo-Json -Compress
            $reloj = [Diagnostics.Stopwatch]::StartNew()
            $escritor.WriteLine($linea)
            $leer = $proceso.StandardOutput.ReadLineAsync()
            if (-not $leer.Wait($TimeoutSeconds * 1000)) { $r.Cause = 'tiempo'; throw ('no termino en {0} s' -f $TimeoutSeconds) }
            if ($null -eq $leer.Result) { $r.Cause = 'se_cerro'; throw 'piper.exe se cerro sin generar el audio' }
            $segundos = $reloj.Elapsed.TotalSeconds
            if ($k -eq 'Warm') { continue }
            $dura = Get-WavSeconds -Path $wavs[$k]
            if ($dura -le 0) { $r.Cause = 'sin_audio'; throw 'la prueba no genero audio' }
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
        if (-not $arrancado) {
            $r.Cause = 'no_arranca'
            if ($null -ne $_.Exception.InnerException) { $r.Detail = $_.Exception.InnerException.Message }
        } elseif ($r.Cause -eq '' -or $r.Cause -eq 'se_cerro') {
            # Si piper ya se cerro, eso es lo que paso (escribirle despues
            # lanza otro error, el de la tuberia rota).
            try { if ($proceso.WaitForExit(3000)) { $r.Cause = 'se_cerro'; $r.ExitCode = $proceso.ExitCode } } catch { }
        }
        if ($r.Cause -eq '') { $r.Cause = 'otro' }
    } finally {
        if ($null -ne $proceso) {
            try { if (-not $proceso.WaitForExit(5000)) { $proceso.Kill() } } catch { }
            if (-not $r.Ok -and $null -ne $salidaError) {
                try { if ($salidaError.Wait(2000)) { $r.Detail = Get-LastLine $salidaError.Result } } catch { }
            }
            $proceso.Dispose()
        }
        foreach ($w in $wavs.Values) { Remove-Item -LiteralPath $w -Force -ErrorAction SilentlyContinue }
    }
    return $r
}

function Save-PiperSample {
    # Un WAV con Text dicho por una voz de Piper: la referencia de una voz de
    # Qwen sin entrenar (lib\crear_voz_qwen.py). Lanza si no sale audio.
    param(
        [string]$PiperExe,
        [string]$EspeakData,
        [string]$Model,
        [string]$Text,
        [string]$OutFile,
        [int]$TimeoutSeconds = 180
    )

    $carpetaPiper = Split-Path -Parent $PiperExe
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $PiperExe
    $psi.Arguments = @(
        '--model', ('"' + (Get-PiperArgPath -Path $Model -From $carpetaPiper) + '"')
        '--espeak_data', ('"' + (Get-PiperArgPath -Path $EspeakData -From $carpetaPiper) + '"')
        '--json-input', '--quiet'
    ) -join ' '
    $psi.WorkingDirectory = $carpetaPiper
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.CreateNoWindow = $true
    $proceso = [Diagnostics.Process]::Start($psi)
    try {
        $escritor = New-Object IO.StreamWriter($proceso.StandardInput.BaseStream, (New-Object Text.UTF8Encoding($false)))
        $escritor.WriteLine((@{ text = $Text; output_file = $OutFile } | ConvertTo-Json -Compress))
        $escritor.Close()
        $leer = $proceso.StandardOutput.ReadLineAsync()
        if (-not $leer.Wait($TimeoutSeconds * 1000)) { throw ('Piper no termino en {0} s' -f $TimeoutSeconds) }
        [void]$proceso.WaitForExit(10000)
    } finally {
        try { if (-not $proceso.HasExited) { $proceso.Kill() } } catch { }
        $proceso.Dispose()
    }
    if ((Get-WavSeconds -Path $OutFile) -le 0) { throw 'La voz de Piper no genero el audio de referencia.' }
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

# --------------------------------------------------------------------------
# Kokoro, la voz natural para equipos sin tarjeta grafica (ADR 0020). Cuesta
# de 5 a 9 veces lo que Piper, asi que solo lee donde va sobrada: en 'auto',
# si lo medido en este equipo no pasa de RA_KokoroMaxFactor. Piper queda
# siempre instalado: lee los demas idiomas y lo que Kokoro no pueda.
# --------------------------------------------------------------------------
$script:RA_KokoroMaxFactor = 0.5
# Con Piper por encima de esto, Kokoro no bajaria de su tope: no se descarga.
$script:RA_KokoroPiperFactor = 0.1
$script:RA_KokoroLangs = @('es', 'en')

function Get-KokoroFiles {
    # Los archivos de Kokoro, del catalogo: Name, Url, Bytes y Sha256.
    param([hashtable]$Catalog)
    if ($null -eq $Catalog -or $null -eq $Catalog.Kokoro -or -not $Catalog.Origenes.Kokoro) { return }
    foreach ($a in @($Catalog.Kokoro.Archivos)) {
        @{ Name = [string]$a.Nombre; Url = ([string]$Catalog.Origenes.Kokoro).TrimEnd('/') + '/' + $a.Nombre; Bytes = [long]$a.Bytes; Sha256 = [string]$a.Sha256 }
    }
}

function Test-KokoroInstalled {
    param([string]$Dir)
    if (-not $Dir) { return $false }
    foreach ($a in 'model.onnx', 'voices.bin', 'tokens.txt') { if (-not [IO.File]::Exists([IO.Path]::Combine($Dir, $a))) { return $false } }
    return $true
}

function Test-KokoroFits {
    # Si Kokoro va sobrada en este equipo, por lo medido. Sin medir, $false.
    param([hashtable]$Speeds)
    if ($null -eq $Speeds) { return $false }
    $medidas = @(foreach ($l in $script:RA_KokoroLangs) { if ($Speeds.ContainsKey("kokoro-$l")) { [double]$Speeds["kokoro-$l"].factor } })
    return $medidas.Count -gt 0 -and ($medidas | Measure-Object -Maximum).Maximum -le $script:RA_KokoroMaxFactor
}

function Test-KokoroUse {
    # Si Kokoro lee lo que no lee Qwen. Choice: el ajuste BasicVoice.
    param([string]$Choice, [string]$Dir, [hashtable]$Speeds)
    if ($Choice -eq 'piper' -or -not (Test-KokoroInstalled -Dir $Dir)) { return $false }
    if ($Choice -eq 'kokoro') { return $true }
    return (Test-KokoroFits -Speeds $Speeds)
}

function New-KokoroStartInfo {
    # El proceso de lib\servidor_kokoro.ps1. La carpeta de trabajo es la de
    # Piper, que tiene espeak-ng y onnxruntime. Sin el PSModulePath heredado:
    # el de PowerShell 7 deja a la 5.1 sin Add-Type.
    param([string]$PiperDir, [string]$ModelDir, [string]$Script, [string]$SentenceSilence = '')

    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = [IO.Path]::Combine([Environment]::GetFolderPath('System'), 'WindowsPowerShell\v1.0\powershell.exe')
    $psi.Arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" -ModelDir "{1}"' -f $Script, $ModelDir
    if ($SentenceSilence) { $psi.Arguments += ' -SentenceSilence ' + $SentenceSilence }
    $psi.WorkingDirectory = $PiperDir
    $psi.EnvironmentVariables.Remove('PSModulePath')
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.CreateNoWindow = $true
    $psi.StandardOutputEncoding = New-Object Text.UTF8Encoding($false)
    return $psi
}

function Measure-KokoroVoice {
    # Como Measure-PiperVoice, con Kokoro; Voice es 'kokoro-<idioma>'.
    param([string]$PiperExe, [string]$ModelDir, [string]$Script, [string]$Lang, [string]$WorkDir)
    $psi = New-KokoroStartInfo -PiperDir (Split-Path -Parent $PiperExe) -ModelDir $ModelDir -Script $Script
    return (Measure-PiperVoice -PiperExe $PiperExe -Lang $Lang -WorkDir $WorkDir -StartInfo $psi -Name "kokoro-$Lang")
}
