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
# El modelo base con el que se entrenan y crean las voces de Yomika-Voice. Una
# voz puede pedir otro: la carpeta de un Qwen3-TTS Base que la persona bajo.
$script:RA_BaseModel = 'Qwen/Qwen3-TTS-12Hz-1.7B-Base'
# La version del paquete de voz que se sabe importar (paquete.json).
$script:RA_VoicePackage = 1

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
    $base = $script:RA_BaseModel
    try {
        $datos = [IO.File]::ReadAllText($ajuste, [Text.Encoding]::UTF8) | ConvertFrom-Json
        if ($datos.idioma) { $lang = ([string]$datos.idioma).ToLowerInvariant() }
        if ($datos.nombre) { $nombre = [string]$datos.nombre }
        if ($datos.modelo_base) { $base = [string]$datos.modelo_base }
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
        Base        = $base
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
        [double]$MinVramGB,
        # El modelo base que se va a cargar; '' si todavia no se sabe. En la
        # tarjeta cabe uno solo: una voz de otro se lee con Piper.
        [string]$Base = ''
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
    $baseVoz = $(if ($voz.Base) { [string]$voz.Base } else { $script:RA_BaseModel })
    if ($Base -and $baseVoz -ne $Base) {
        $piper.Reason = 'su voz usa otro modelo base que la del idioma principal'
        return $piper
    }
    return @{ Engine = 'qwen'; VoiceId = $voz.Id; VoiceDir = $voz.Dir; Base = $baseVoz; Reason = '' }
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

# --------------------------------------------------------------------------
# Voces que trae la persona: una de Piper (.onnx y .onnx.json), una carpeta de
# Qwen3-TTS (ajuste.json y voz.safetensors) o un modelo base de Qwen3-TTS para
# crear voces. Solo se aceptan formatos de datos (onnx, json, safetensors):
# los .pt y .bin de PyTorch pueden ejecutar codigo al abrirse.
# --------------------------------------------------------------------------

function Get-SafetensorsHeader {
    # La cabecera de un .safetensors: nombre -> @{ shape }, o $null si el
    # archivo no tiene esa forma. No lee los datos.
    param([string]$Path)

    try {
        $f = [IO.File]::OpenRead($Path)
        try {
            $largo = New-Object byte[] 8
            if ($f.Read($largo, 0, 8) -ne 8) { return $null }
            $n = [BitConverter]::ToInt64($largo, 0)
            if ($n -le 2 -or $n -gt 20MB -or $n -gt ($f.Length - 8)) { return $null }
            $bytes = New-Object byte[] ([int]$n)
            $leidos = 0
            while ($leidos -lt $n) {
                $k = $f.Read($bytes, $leidos, [int]$n - $leidos)
                if ($k -le 0) { return $null }
                $leidos += $k
            }
        } finally {
            $f.Dispose()
        }
        $datos = [Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json
    } catch {
        return $null
    }
    $cabecera = @{}
    foreach ($p in $datos.PSObject.Properties) {
        if ($p.Name -ne '__metadata__') { $cabecera[$p.Name] = @{ shape = @($p.Value.shape) } }
    }
    return $cabecera
}

function Test-BaseModelFolder {
    # '' si Dir es un Qwen3-TTS Base que se puede usar; si no, por que no.
    param([string]$Dir)

    $config = [IO.Path]::Combine([string]$Dir, 'config.json')
    if (-not $Dir -or -not (Test-Path -LiteralPath $config)) { return 'En esa carpeta no hay un modelo (falta config.json).' }
    try { $tipo = [string]([IO.File]::ReadAllText($config) | ConvertFrom-Json).tts_model_type } catch { $tipo = '' }
    if ($tipo -ne 'base') { return 'No es un Qwen3-TTS Base: solo esos pueden imitar una voz.' }
    $archivos = @(Get-ChildItem -LiteralPath $Dir -Recurse -File -ErrorAction SilentlyContinue)
    if (@($archivos | Where-Object { $_.Extension -in @('.bin', '.pt', '.pth', '.ckpt', '.pkl') }).Count) {
        return 'El modelo trae archivos de PyTorch que pueden ejecutar codigo: usa uno solo con .safetensors.'
    }
    $pesos = @(Get-ChildItem -LiteralPath $Dir -Filter '*.safetensors' -File -ErrorAction SilentlyContinue)
    $voz = @(Get-ChildItem -LiteralPath ([IO.Path]::Combine($Dir, 'speech_tokenizer')) -Filter '*.safetensors' -File -ErrorAction SilentlyContinue)
    if (-not $pesos.Count -or -not $voz.Count) { return 'Al modelo le faltan archivos (.safetensors y la carpeta speech_tokenizer).' }
    return ''
}

function New-VoiceId {
    # El nombre de carpeta o de archivo de una voz a partir de como la llamo la
    # persona: letras, cifras y guion bajo, sin repetir uno de Taken.
    param([string]$Text, [string[]]$Taken = @())

    $plano = ([string]$Text).Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', ''
    $id = (($plano.ToLowerInvariant() -replace '[^a-z0-9]+', '_').Trim('_'))
    if ($id.Length -gt 30) { $id = $id.Substring(0, 30).Trim('_') }
    if (-not $id) { $id = 'voz' }
    $nuevo = $id
    for ($n = 2; $Taken -contains $nuevo; $n++) { $nuevo = "${id}_$n" }
    return $nuevo
}

function Test-VoicePackage {
    # El paquete.json que deja el motor de voces al exportar: la version del
    # formato y la suma SHA-256 de cada archivo. Devuelve '' si todo coincide.
    # Files: los archivos que se van a copiar; ninguno puede quedar sin suma.
    param([string]$Path, [string[]]$Files)

    try { $p = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8) | ConvertFrom-Json } catch { $p = $null }
    if (-not $p -or [string]$p.formato -cnotmatch '^paquete-voz/([0-9]{1,4})$' -or -not $p.archivos) { return 'El paquete.json de la voz no se puede leer.' }
    if ([int]$Matches[1] -ne $script:RA_VoicePackage) { return 'Esa voz se exporto con otro formato, que esta version de Yomika-Voice no conoce.' }
    if ([string]$p.motor -cne 'qwen3-tts') { return 'Esa voz es de un motor que Yomika-Voice no puede usar.' }
    $anotados = @($p.archivos.PSObject.Properties | ForEach-Object { $_.Name })
    if (@(Compare-Object $anotados $Files -CaseSensitive).Count) { return 'A la voz le falta un archivo o le sobra uno: vuelve a exportarla.' }
    foreach ($nombre in $Files) {
        $suma = (Get-FileHash -LiteralPath ([IO.Path]::Combine((Split-Path -Parent $Path), $nombre)) -Algorithm SHA256).Hash
        if ($suma -ne [string]$p.archivos.$nombre) { return 'Un archivo de la voz cambio despues de exportarla: vuelve a exportarla.' }
    }
    return ''
}

function Get-VoiceImport {
    # Comprueba, sin tocar nada, la voz que la persona eligio: su .onnx o su
    # ajuste.json. Devuelve Error ('' si sirve), Kind ('piper' o 'qwen'), Lang,
    # Id (con el nombre que tendra aqui) y Files (@{ From; To }, con To
    # relativo a la carpeta de voces que corresponda).
    param([string]$Path, [string[]]$Languages = @('es', 'en'), [string[]]$Taken = @())

    $r = @{ Error = ''; Kind = ''; Lang = ''; Id = ''; Files = @() }
    function Deny-Import { param($Motivo) $r.Error = $Motivo; return $r }
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return (Deny-Import 'No encuentro ese archivo.') }
    $carpeta = Split-Path -Parent $Path
    $archivo = Split-Path -Leaf $Path

    if ($archivo -like '*.onnx') {
        $r.Kind = 'piper'
        $json = "$Path.json"
        if (-not (Test-Path -LiteralPath $json)) { return (Deny-Import 'Falta el archivo .onnx.json junto a la voz.') }
        try { $c = [IO.File]::ReadAllText($json, [Text.Encoding]::UTF8) | ConvertFrom-Json } catch { $c = $null }
        if (-not $c -or -not $c.audio.sample_rate -or -not $c.phoneme_id_map -or -not $c.espeak.voice) {
            return (Deny-Import 'El .onnx.json no es el de una voz de Piper.')
        }
        $codigo = [string]$c.language.code
        if (-not $codigo) { $codigo = ([string]$c.espeak.voice).Replace('-', '_') }
        $r.Lang = ($codigo -split '_')[0].ToLowerInvariant()
        if ($Languages -notcontains $r.Lang) { return (Deny-Import 'Esa voz es de un idioma que no esta instalado: agregalo primero.') }
        $base = $archivo.Substring(0, $archivo.Length - 5)
        $region = $(if ($codigo -cmatch '^[a-z]{2}_([A-Z]{2})$') { $Matches[1] } else { 'XX' })
        $calidad = [string]$c.audio.quality
        if ($calidad -notin @('x_low', 'low', 'medium', 'high')) { $calidad = 'medium' }
        if ($base -cmatch "^$($r.Lang)_[A-Z]{2}-(.+)-(x_low|low|medium|high)$") {
            $corto = $Matches[1]
            $calidad = $Matches[2]
            $region = $base.Substring(3, 2)
        } else {
            $corto = $base
        }
        $corto = New-VoiceId -Text $corto
        $r.Id = '{0}_{1}-{2}-{3}' -f $r.Lang, $region, $corto, $calidad
        for ($n = 2; $Taken -contains $r.Id; $n++) { $r.Id = '{0}_{1}-{2}_{3}-{4}' -f $r.Lang, $region, $corto, $n, $calidad }
        $r.Files = @(@{ From = $Path; To = "$($r.Id).onnx" }, @{ From = $json; To = "$($r.Id).onnx.json" })
        return $r
    }

    if ($archivo -ne 'ajuste.json') { return (Deny-Import 'Elige el .onnx de una voz de Piper o el ajuste.json de una voz de Qwen3-TTS.') }
    $r.Kind = 'qwen'
    try { $a = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8) | ConvertFrom-Json } catch { $a = $null }
    if (-not $a) { return (Deny-Import 'El ajuste.json no se puede leer.') }
    $huella = [IO.Path]::Combine($carpeta, 'voz.safetensors')
    $forma = $null
    if (Test-Path -LiteralPath $huella) { $forma = Get-SafetensorsHeader -Path $huella }
    if (-not $forma -or -not $forma['voz'] -or $forma['voz'].shape.Count -ne 2 -or $forma['voz'].shape[0] -ne 1) {
        return (Deny-Import 'Falta voz.safetensors o no es la huella de una voz.')
    }
    $base = [string]$a.modelo_base
    if ($base -and $base -ne $script:RA_BaseModel -and (Test-BaseModelFolder -Dir $base)) {
        return (Deny-Import 'Esa voz usa un modelo base que no esta en este equipo.')
    }
    $r.Files = @(@{ From = $Path; To = 'ajuste.json' }, @{ From = $huella; To = 'voz.safetensors' })
    $lora = [IO.Path]::Combine($carpeta, 'lora.safetensors')
    if (Test-Path -LiteralPath $lora) {
        $capas = Get-SafetensorsHeader -Path $lora
        if (-not $capas -or -not @($capas.Keys | Where-Object { $_ -like '*lora_A*' }).Count -or -not $a.r -or -not $a.lora_alpha -or -not $a.target_modules) {
            return (Deny-Import 'El entrenamiento (lora.safetensors) no corresponde a su ajuste.json.')
        }
        $r.Files += @{ From = $lora; To = 'lora.safetensors' }
    }
    $paquete = [IO.Path]::Combine($carpeta, 'paquete.json')
    if (Test-Path -LiteralPath $paquete) {
        $motivo = Test-VoicePackage -Path $paquete -Files @($r.Files | ForEach-Object { $_.To })
        if ($motivo) { return (Deny-Import $motivo) }
        $r.Files += @{ From = $paquete; To = 'paquete.json' }
    }
    $r.Lang = ([string]$a.idioma).ToLowerInvariant()
    $r.Id = New-VoiceId -Text (Split-Path -Leaf $carpeta) -Taken $Taken
    return $r
}
