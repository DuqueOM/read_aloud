#
# ReadAloud.VoiceModels.ps1
# Los modelos de voz que puede usar cada idioma (ADR 0018, "Calidades de voz"):
#
#   basica   las voces de Piper: cualquier equipo.
#   alta     Qwen3-TTS sin entrenar: el mismo modelo que la voz propia, con la
#            huella de una voz sacada de un audio de referencia. Tarjeta
#            NVIDIA.
#   propia   las voces entrenadas con voz_personalizada (crea tu propia voz).
#
# Una voz de Qwen3-TTS es una carpeta con ajuste.json y voz.safetensors (la
# huella); la entrenada trae ademas lora.safetensors. Las propias viven en la
# carpeta de trabajo (modelos\voz_app y modelos\voces\<id>); las de alta
# calidad, en <runtime>\voces_qwen\<id>.
#
# La eleccion de cada persona: el motor de cada idioma (EngineEs, EngineEn y,
# para los demas, Engines), la voz de Qwen de cada idioma (QwenVoices) y los
# nombres que les puso (VoiceNames, por clave: 'piper:<voz>' o 'qwen:<id>').
#
# Solo ASCII.

$script:RA_DefaultOwnVoice = 'voz_app'

function Test-VoiceId {
    # El id de una voz de Qwen es el nombre de su carpeta: sin rutas.
    param([string]$Id)
    return [bool]($Id -cmatch '^[A-Za-z0-9][A-Za-z0-9_\-]{0,40}$')
}

function Get-QwenVoiceInfo {
    # Una carpeta de voz de Qwen3-TTS, o $null si le falta algo. Kind es
    # 'propia' o 'alta'; Lang es el idioma de una voz de alta calidad ('' si
    # sirve para todos); DefaultName, el nombre que trae la carpeta.
    param([string]$Dir, [string]$Kind, [string]$Id)

    if (-not $Dir -or -not (Test-VoiceId -Id $Id)) { return $null }
    $ajuste = [IO.Path]::Combine($Dir, 'ajuste.json')
    if (-not (Test-Path -LiteralPath $ajuste) -or -not (Test-Path -LiteralPath ([IO.Path]::Combine($Dir, 'voz.safetensors')))) { return $null }
    $lang = ''
    $nombre = ''
    try {
        $datos = [IO.File]::ReadAllText($ajuste, [Text.Encoding]::UTF8) | ConvertFrom-Json
        if ($datos.idioma) { $lang = ([string]$datos.idioma).ToLowerInvariant() }
        if ($datos.nombre) { $nombre = [string]$datos.nombre }
    } catch {
        return $null
    }
    return @{
        Id          = $Id
        Dir         = $Dir
        Kind        = $Kind
        Lang        = $(if ($Kind -eq 'alta') { $lang } else { '' })
        Trained     = (Test-Path -LiteralPath ([IO.Path]::Combine($Dir, 'lora.safetensors')))
        DefaultName = $nombre
    }
}

function Get-QwenVoiceFolders {
    # Todas las voces de Qwen3-TTS del equipo: las propias y las de alta
    # calidad, en ese orden. Sin carpeta de trabajo no hay ninguna: el entorno
    # y el modelo base viven en ella.
    param([string]$WorkDir, [string]$RuntimeDir)

    $voces = New-Object System.Collections.Generic.List[hashtable]
    if ([string]::IsNullOrWhiteSpace($WorkDir)) { return $voces.ToArray() }

    $modelos = [IO.Path]::Combine($WorkDir, 'modelos')
    $v = Get-QwenVoiceInfo -Dir ([IO.Path]::Combine($modelos, $script:RA_DefaultOwnVoice)) -Kind 'propia' -Id $script:RA_DefaultOwnVoice
    if ($null -ne $v) { $voces.Add($v) }

    foreach ($grupo in @(@{ Dir = [IO.Path]::Combine($modelos, 'voces'); Kind = 'propia' },
                         @{ Dir = $(if ($RuntimeDir) { [IO.Path]::Combine($RuntimeDir, 'voces_qwen') } else { '' }); Kind = 'alta' })) {
        if (-not $grupo.Dir -or -not (Test-Path -LiteralPath $grupo.Dir)) { continue }
        foreach ($carpeta in @(Get-ChildItem -LiteralPath $grupo.Dir -Directory -ErrorAction SilentlyContinue | Sort-Object Name)) {
            if ($carpeta.Name -eq $script:RA_DefaultOwnVoice) { continue }
            $v = Get-QwenVoiceInfo -Dir $carpeta.FullName -Kind $grupo.Kind -Id $carpeta.Name
            if ($null -ne $v) { $voces.Add($v) }
        }
    }
    return $voces.ToArray()
}

function Test-QwenRuntime {
    # Si esta instalado lo que Qwen3-TTS necesita para leer con cualquier voz:
    # su entorno de Python, el servidor y el modelo base.
    param([hashtable]$QwenVoice)
    if ($null -eq $QwenVoice) { return $false }
    foreach ($ruta in @([string]$QwenVoice.Python, [string]$QwenVoice.Script, [string]$QwenVoice.HfHome)) {
        if (-not $ruta -or -not (Test-Path -LiteralPath $ruta)) { return $false }
    }
    return $true
}

function Test-QwenSpeakerModel {
    # Si esta bajado Qwen3-TTS CustomVoice, el de las voces ya hechas (solo se
    # usa para grabar la muestra de una voz de alta calidad).
    param([string]$HfHome)
    if (-not $HfHome) { return $false }
    $repo = [IO.Path]::Combine($HfHome, 'hub\models--Qwen--Qwen3-TTS-12Hz-1.7B-CustomVoice')
    $ref = [IO.Path]::Combine($repo, 'refs\main')
    if (-not (Test-Path -LiteralPath $ref)) { return $false }
    $revision = ([IO.File]::ReadAllText($ref)).Trim()
    return (Test-Path -LiteralPath ([IO.Path]::Combine($repo, "snapshots\$revision\model.safetensors")))
}

function Get-RequestedEngine {
    # Lo que la persona pidio para un idioma: 'auto', 'piper' o 'qwen'. Sin
    # ajuste, es y en van en 'auto' (la voz propia si se puede) y los demas,
    # en 'piper'.
    param([hashtable]$Settings, [string]$Lang)

    $lang = ([string]$Lang).ToLowerInvariant()
    $pedido = ''
    if ($lang -eq 'es') { $pedido = [string]$Settings['EngineEs'] }
    elseif ($lang -eq 'en') { $pedido = [string]$Settings['EngineEn'] }
    else {
        $motores = ConvertTo-PlainHashtable -Value $Settings['Engines']
        $pedido = [string]$motores[$lang]
    }
    $pedido = $pedido.Trim().ToLowerInvariant()
    if ($pedido -eq 'auto' -or $pedido -eq 'piper' -or $pedido -eq 'qwen') { return $pedido }
    if ($lang -eq 'es' -or $lang -eq 'en') { return 'auto' }
    return 'piper'
}

function Get-ChosenQwenVoice {
    # El id de la voz de Qwen elegida para un idioma: la de QwenVoices o, sin
    # elegir, la propia (voz_app).
    param([hashtable]$Settings, [string]$Lang)

    $elegidas = ConvertTo-PlainHashtable -Value $Settings['QwenVoices']
    $id = [string]$elegidas[([string]$Lang).ToLowerInvariant()]
    if (Test-VoiceId -Id $id) { return $id }
    return $script:RA_DefaultOwnVoice
}

function Resolve-LanguageVoice {
    # Con que motor se lee un idioma y, con Qwen, con que voz: Engine
    # ('qwen' o 'piper'), VoiceId y VoiceDir ('' con Piper) y Reason (por que
    # no se usa lo que se pidio; '' si no hay nada que contar).
    #
    # 'auto' usa la voz propia (voz_app entrenada) en es y en si se puede, y
    # si no Piper, sin avisar. 'qwen' usa la voz elegida.
    param(
        [hashtable]$Settings,
        [string]$Lang,
        [object[]]$Voices = @(),
        [bool]$Runtime,
        [double]$VramGB,
        [double]$MinVramGB
    )

    $lang = ([string]$Lang).ToLowerInvariant()
    $piper = @{ Engine = 'piper'; VoiceId = ''; VoiceDir = ''; Reason = '' }
    $pedido = Get-RequestedEngine -Settings $Settings -Lang $lang
    if ($pedido -eq 'piper') { return $piper }
    if ($pedido -eq 'auto' -and $lang -ne 'es' -and $lang -ne 'en') { return $piper }

    $id = $(if ($pedido -eq 'auto') { $script:RA_DefaultOwnVoice } else { Get-ChosenQwenVoice -Settings $Settings -Lang $lang })
    $voz = @($Voices | Where-Object { $null -ne $_ -and $_.Id -eq $id }) | Select-Object -First 1
    $lista = $Runtime -and $null -ne $voz -and ($pedido -ne 'auto' -or $voz.Trained)
    if (-not $lista) {
        if ($pedido -eq 'qwen') { $piper.Reason = 'no encontre la voz de Qwen elegida' }
        return $piper
    }
    if ($VramGB -lt $MinVramGB) {
        $piper.Reason = 'la tarjeta grafica tiene {0:N1} GB y Qwen pide {1} GB' -f $VramGB, $MinVramGB
        return $piper
    }
    return @{ Engine = 'qwen'; VoiceId = $voz.Id; VoiceDir = $voz.Dir; Reason = '' }
}

function Get-VoiceKey {
    # La clave de una voz para guardar su nombre: 'piper:<voz>' o 'qwen:<id>'.
    param([string]$Engine, [string]$Id)
    return ('{0}:{1}' -f $Engine, $Id)
}

function Get-VoiceName {
    # Como se muestra una voz: el nombre que le puso la persona (VoiceNames) o
    # Default.
    param([hashtable]$Settings, [string]$Key, [string]$Default)

    $nombres = ConvertTo-PlainHashtable -Value $Settings['VoiceNames']
    $nombre = ([string]$nombres[$Key]).Trim()
    if ($nombre) { return $nombre }
    return $Default
}

function ConvertTo-VoiceName {
    # Un nombre escrito por la persona: sin saltos de linea ni espacios de
    # sobra, y de 40 letras como mucho. '' vuelve al nombre de fabrica.
    param([string]$Text)
    $nombre = (([string]$Text) -replace '[\r\n\t]+', ' ' -replace ' {2,}', ' ').Trim()
    if ($nombre.Length -gt 40) { $nombre = $nombre.Substring(0, 40).Trim() }
    return $nombre
}

function Get-VoiceNamesUpdate {
    # VoiceNames con un nombre puesto o, si viene vacio, quitado.
    param([hashtable]$Settings, [string]$Key, [string]$Name)

    $nombres = ConvertTo-PlainHashtable -Value $Settings['VoiceNames']
    $nombre = ConvertTo-VoiceName -Text $Name
    if ($nombre) { $nombres[$Key] = $nombre } else { [void]$nombres.Remove($Key) }
    return $nombres
}
