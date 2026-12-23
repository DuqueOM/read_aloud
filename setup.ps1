#
# setup.ps1
# Instala todo lo que Yomika-Voice necesita y que no cabe en el repositorio:
# el motor Piper y los modelos de voz.
#
#   .\setup.ps1                  Instala el motor y la voz de cada idioma activo
#                                (el ajuste Languages: espanol e ingles si no
#                                se eligio otra cosa)
#   .\setup.ps1 -SkipEnglish     Sin la voz en ingles (no cambia Languages)
#   .\setup.ps1 -UiLanguage en   El idioma de la aplicacion, si no hay otro puesto
#                               (lo pasa el instalador al instalar de cero)
#   .\setup.ps1 -Force           Vuelve a descargar aunque ya este todo
#
# Idiomas (docs\adr\0018-paquetes-de-idiomas.md), los de config\idiomas.psd1:
#   .\setup.ps1 -Languages es,en,fr  Estos idiomas: los guarda en Languages
#                                (runtime\ajustes.json) e instala la voz de
#                                cada uno; el espanol va siempre
#   .\setup.ps1 -AddLanguage fr  Solo lo de ese idioma: su voz (la mide y, si
#                                funciona, lo agrega a Languages) y, si la
#                                traduccion basica esta instalada, sus modelos
#                                de Bergamot con el ingles (unos 52 MB)
#   .\setup.ps1 -RemoveLanguage fr  Lo quita de Languages y borra sus voces y
#                                sus modelos (el espanol no se quita)
#   .\setup.ps1 -ImportVoice <.onnx o ajuste.json>  Agrega una voz propia o bajada.
#   .\setup.ps1 -AddQwenVoice fr  La voz de alta calidad (sin entrenar) de un
#                                idioma, a partir de su voz de Piper. Necesita
#                                la voz de Qwen3-TTS (docs\voz-personalizada.md)
#                                y una tarjeta NVIDIA
#   .\setup.ps1 -PauseOnError    Si algo falla, espera una tecla antes de cerrar
#                                (lo usan el instalador y el aviso del programa,
#                                que abren esta ventana y no queremos que el
#                                error desaparezca antes de poder leerlo)
#
# Traduccion (docs\adr\0016-traduccion-local.md), lo que baja config\traduccion.psd1:
#   (sin nada)                   La basica (Bergamot, 112 MB), y repara la alta
#                                o el 7B si ya estaban
#   .\setup.ps1 -TranslationHigh Tambien la alta: Hy-MT2 1.8B y llama.cpp (1.17 GB)
#   .\setup.ps1 -Translation7B   Tambien Hy-MT2 7B (4.6 GB), para la tarjeta grafica
#   .\setup.ps1 -SkipTranslation Sin traduccion
#   .\setup.ps1 -OnlyTranslation Solo la traduccion, sin el motor ni las voces
#
# Diccionario del panel (docs\adr\0017-diccionario-en-el-panel.md), lo que
# baja config\idiomas.psd1:
#   (sin nada)                   Open English WordNet y WikDict en-es y es-en
#                                (15 MB), con el indice inverso es-en ya armado
#   .\setup.ps1 -SkipDictionary  Sin diccionario
#   .\setup.ps1 -Kokoro          Tambien la voz Kokoro (354 MB), si el equipo
#                                la genera con holgura (docs\adr\0020)
#   .\setup.ps1 -OnlyDictionary  Solo el diccionario
#
#   .\setup.ps1 -LocalSource C:\carpeta   Toma los archivos de esa carpeta (con
#                                su nombre original) en vez de bajarlos; se
#                                comprueban igual
#   .\setup.ps1 -ProgressFile <ruta>       Escribe ahi el avance (paso, MB bajados,
#                                tiempo): lo lee la pagina del instalador, que
#                                corre esto sin consola (lib\ReadAloud.Setup.ps1)
#
# Se descargan unos 200 MB la primera vez, mas la traduccion y el diccionario.
# Despues, nada. Todo lo que se ve aqui queda tambien en
# read_aloud_piper\runtime\setup.log.
#
# Codigo de salida: 0 todo bien; 1 el motor o las voces fallaron; 2 las voces
# estan bien pero alguna parte de la traduccion o del diccionario no se pudo
# instalar.
#
# Si algo falla, se puede volver a ejecutar sin riesgo: lo que ya esta no se
# descarga otra vez.

[CmdletBinding()]
param(
    [switch]$SkipEnglish,
    [switch]$Force,
    [switch]$NoStartupPrompt,
    [switch]$PauseOnError,
    [switch]$TranslationHigh,
    [switch]$Translation7B,
    [switch]$SkipTranslation,
    [switch]$OnlyTranslation,
    [switch]$SkipDictionary,
    # La voz natural para equipos sin tarjeta grafica (Kokoro, ADR 0020).
    [switch]$Kokoro,
    [switch]$OnlyDictionary,
    [string]$LocalSource = '',
    # El archivo de avance para el instalador (lib\ReadAloud.Setup.ps1).
    [string]$ProgressFile = '',
    [ValidatePattern('^[a-f0-9]{32}$')][string]$DownloadId = [Guid]::NewGuid().ToString('N'),
    # Solo esta voz del catalogo, y la mide (el boton "Usar la voz mas
    # rapida" de Ajustes, si no esta instalada).
    [string]$AddVoice = '',
    # Los idiomas (ADR 0018): la lista entera, uno que se agrega o uno que se
    # quita (la seccion Idiomas de Ajustes y la pagina del instalador).
    [string[]]$Languages = @(),
    [string]$AddLanguage = '',
    [string]$RemoveLanguage = '',
    # La voz de alta calidad (Qwen3-TTS sin entrenar) de un idioma.
    [string]$AddQwenVoice = '',
    # Una voz que trae la persona: el .onnx de una voz de Piper o el
    # ajuste.json de una voz de Qwen3-TTS.
    [string]$ImportVoice = '',
    # Una voz de Qwen3-TTS a partir de una grabacion (sin entrenar):
    # -NewVoice <idioma> -Recording <audio> [-VoiceTitle <nombre>]
    # [-BaseModel <carpeta de un Qwen3-TTS Base que se haya bajado>].
    [string]$NewVoice = '',
    [string]$Recording = '',
    [string]$VoiceTitle = '',
    [string]$BaseModel = '',
    # El idioma elegido al empezar el instalador (es o en): pasa a ser el de
    # la aplicacion si la persona no habia puesto otro.
    [string]$UiLanguage = '',
    # Una sola pieza (la pagina "Descargas y reparacion" de Ajustes): voices,
    # basic, high, 7b, dictionary o kokoro. -Repair comprueba todo lo instalado archivo
    # por archivo y vuelve a bajar solo lo danado.
    [string]$Component = '',
    [string]$RemoveComponent = '',
    [switch]$Repair,
    # Se quito la traduccion basica, pero no la alta.
    [switch]$SkipBasicTranslation,
    # Para probar la instalacion en otra carpeta.
    [string]$PiperBaseDir = ''
)

$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'lib\ReadAloud.Core.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Languages.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Text.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Translate.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Translators.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Dictionary.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Setup.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Voices.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.VoiceModels.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Components.ps1')

# En Windows PowerShell 5.1, sin las carpetas de modulos de PowerShell 7 (si
# se abrio desde alli, su Expand-Archive falla aqui): Get-DesktopPSModulePath.
if ($PSVersionTable.PSEdition -ne 'Core') { $env:PSModulePath = Get-DesktopPSModulePath -Path $env:PSModulePath }

$paths = Get-ReadAloudPaths -PiperBaseDir $PiperBaseDir
$settings = Get-ReadAloudSettings -Paths $paths

# Los idiomas y sus voces de Piper (config\idiomas.psd1, ADR 0018).
$languageCatalog = Import-LanguageCatalog -Path (Join-Path $paths.ConfigDir 'idiomas.psd1')
$voiceCatalog = Get-PiperVoiceCatalog -Catalog $languageCatalog
Set-FasterVoices -Map (Get-FasterVoiceMap -Catalog $languageCatalog)

# Que idiomas se instalan, se agregan o se quitan. Un pedido que no sirve
# (un idioma que no esta en el catalogo, quitar el espanol) se dice dentro
# del try de abajo, para que quede en el registro y en el avance.
$errorDeIdiomas = ''
try {
    $planIdiomas = Get-SetupLanguagePlan -Catalog $languageCatalog -Current (Get-ActiveLanguages -Settings $settings -Catalog $languageCatalog) `
        -Languages $Languages -Add $AddLanguage -Remove $RemoveLanguage -SkipEnglish:$SkipEnglish
} catch {
    $errorDeIdiomas = $_.Exception.Message
    $planIdiomas = @{ Mode = 'error'; Install = @(); Active = @(); Save = $false; Remove = '' }
}

# Sin ninguna opcion de traduccion ni de diccionario (el acceso "Instalar o
# reparar las voces", o el aviso del lector cuando faltan las voces): lo que
# se eligio en el asistente, que el instalador guarda en
# runtime\opciones_instalacion.txt. Solo se aceptan estas opciones.
$opcionesElegibles = @('TranslationHigh', 'Translation7B', 'SkipTranslation', 'SkipBasicTranslation', 'SkipDictionary', 'Kokoro')
$conOpciones = @($opcionesElegibles + @('OnlyTranslation', 'OnlyDictionary', 'AddVoice', 'Languages', 'AddLanguage', 'RemoveLanguage', 'AddQwenVoice', 'ImportVoice', 'NewVoice', 'Component', 'RemoveComponent', 'Repair') | Where-Object { $PSBoundParameters.ContainsKey($_) }).Count -gt 0
$archivoOpciones = Join-Path $paths.RuntimeDir 'opciones_instalacion.txt'
if (-not $conOpciones -and (Test-Path -LiteralPath $archivoOpciones)) {
    $guardadas = @(([IO.File]::ReadAllText($archivoOpciones)).Split(@(' ', "`t", "`r", "`n"), [StringSplitOptions]::RemoveEmptyEntries) | ForEach-Object { $_.TrimStart('-') })
    foreach ($o in $guardadas) {
        if ($opcionesElegibles -contains $o) { Set-Variable -Name $o -Value ([switch]$true) }
    }
    if ($guardadas.Count) { Write-Host ('Opciones del asistente: -' + ($guardadas -join ' -')) }
}

# El avance para la pagina del instalador; sin -ProgressFile no se escribe
# nada. El plan sirve para decir "paso 3 de 9".
$planDePasos = Get-SetupStepPlan -Engine (-not $OnlyTranslation -and -not $OnlyDictionary) -English (-not $SkipEnglish) `
    -Translation (-not $SkipTranslation -and -not $OnlyDictionary) -TranslationHigh ([bool]$TranslationHigh) `
    -Translation7B ([bool]$Translation7B) -Dictionary (-not $SkipDictionary -and -not $OnlyTranslation) -Kokoro ([bool]$Kokoro) -Languages $planIdiomas.Install
# -AddVoice instala solo esa voz: ni la traduccion ni el diccionario.
if ($AddVoice) {
    $planDePasos = @('voz_rapida')
    $SkipTranslation = [switch]$true
    $SkipDictionary = [switch]$true
}
if ($AddQwenVoice -or $ImportVoice -or $NewVoice) {
    $planDePasos = @('voz_alta')
    $SkipTranslation = [switch]$true
    $SkipDictionary = [switch]$true
}
# -AddLanguage y -RemoveLanguage, solo lo del idioma: su voz y, si la
# traduccion basica o el diccionario estan instalados, los del idioma.
$conTraduccionDeIdioma = $false
$conDiccionarioDeIdioma = $false
$script:idiomaSinTraduccion = $false
$script:idiomaSinDiccionario = $false
if ($planIdiomas.Mode -ne 'normal') {
    $conTraduccionDeIdioma = $planIdiomas.Mode -eq 'add' -and -not $SkipTranslation -and
        (Test-Path -LiteralPath (Join-Path $paths.TranslateDir 'translateLocally\translateLocally.exe')) -and
        @(Get-TranslationPairNames -Catalog $languageCatalog -Lang $planIdiomas.Install[0]).Count -gt 0
    $conDiccionarioDeIdioma = $planIdiomas.Mode -eq 'add' -and -not $SkipDictionary -and
        (Test-Path -LiteralPath (Join-Path $paths.DictionaryDir 'wikdict-en-es'))
    $planDePasos = switch ($planIdiomas.Mode) {
        'remove' { @('quitar_idioma') }
        'add' {
            @('voz_' + $planIdiomas.Install[0])
            if ($conTraduccionDeIdioma) { 'trad_basica' }
            if ($conDiccionarioDeIdioma) { 'diccionario'; 'indice' }
        }
        default { @('idiomas') }
    }
    $SkipTranslation = [switch]$true
    $SkipDictionary = [switch]$true
}
if ($Component -or $RemoveComponent -or $Repair) {
    $planDePasos = @(if ($Component -eq 'voices') { Get-SetupStepPlan -Translation $false -Dictionary $false -Languages $planIdiomas.Install }
        elseif ($Component -eq 'dictionary') { 'diccionario'; 'indice' }
        elseif ($Component) { @{ basic = 'trad_basica'; high = 'trad_alta'; '7b' = 'trad_7b'; kokoro = 'kokoro' }[$Component] }
        elseif ($RemoveComponent) { 'quitar' }
        else { 'comprobar' })
    $SkipTranslation = [switch]$true
    $SkipDictionary = [switch]$true
}
# Con -Repair: cada pieza se compara con su suma, y se cuenta lo que se cambio.
$script:comprobar = $false
$script:reparados = 0
$script:avance = New-SetupProgress -Path $ProgressFile -Plan $planDePasos
# El ultimo motivo de algo que no se instalo, para el aviso del instalador.
$script:ultimoFallo = ''
# La prueba de la voz: lo ultimo medido en espanol, lo que va al archivo de
# avance si falla, y si el motor ya estaba (no se bajo en esta vez).
$script:pruebaEs = $null
$script:falloPrueba = @{}
$script:motorYaEstaba = $false

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$piperRelease = '2023.11.14-2'
$piperUrl = "https://github.com/rhasspy/piper/releases/download/$piperRelease/piper_windows_amd64.zip"
$vcRedistUrl = 'https://aka.ms/vs/17/release/vc_redist.x64.exe'

# Las voces de Piper estan en config\idiomas.psd1 ($voiceCatalog, arriba):
# se bajan de una version fija del repositorio oficial de voces de Piper
# (Origenes.VocesPiper) y se comprueba el sha256 de los dos archivos de
# cada una.

function Write-Step {
    # Un paso, en la consola y en el archivo de avance (Code es el codigo
    # que la pagina del instalador traduce a su texto).
    param([string]$Message, [string]$Code = '')
    Write-Host ''
    Write-Host "==> $Message" -ForegroundColor Cyan
    if ($Code) { Set-SetupProgressStep -Progress $script:avance -Step $Code }
}

function Get-RemoteFile {
    # Descarga con hasta tres intentos (una red que parpadea no debe dejar la
    # instalacion a medias) y respetando el proxy del sistema.
    param(
        [string]$Url,
        [string]$Destination,
        # Lo que debe pesar, si se sabe: hay archivos buenos de menos de 1 KB.
        [long]$Bytes = 0
    )

    $name = Split-Path -Leaf $Destination
    Set-SetupProgressDetail -Progress $script:avance -Detail $name

    $directory = Split-Path -Parent $Destination
    if (-not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }

    # Con -LocalSource, el archivo se toma de esa carpeta, con el nombre que
    # tiene en su origen (instalar sin conexion, o probar sin descargar).
    if ($LocalSource) {
        $local = Join-Path $LocalSource ([Uri]$Url).Segments[-1]
        if (Test-Path -LiteralPath $local) {
            Write-Host ("    copiando {0} de {1}" -f $name, $LocalSource) -ForegroundColor Gray
            Copy-Item -LiteralPath $local -Destination $Destination -Force
            return
        }
    }

    Write-Host ("    descargando {0}" -f $name) -ForegroundColor Gray

    $temp = "$Destination.part"
    $last = $null

    # Lo bajado va al archivo de avance: en un equipo lento o con una red
    # lenta, ver que los MB suben es lo que dice que no se trabo.
    # Sin GetNewClosure: un cierre no ve las funciones de este script.
    $avance = $script:avance
    $alBajar = { param($hecho, $total) Set-SetupProgressBytes -Progress $script:avance -Done $hecho -Total $total }

    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            [void](Save-UrlToFile -Url $Url -Path $temp -OnProgress $alBajar)
            $largo = (Get-Item -LiteralPath $temp).Length
            Set-SetupProgressBytes -Progress $avance -Done $largo -Total $largo -Force
            if ($Bytes -gt 0) {
                if ($largo -ne $Bytes) { throw ('El archivo descargado pesa {0} bytes y debia pesar {1}.' -f $largo, $Bytes) }
            } elseif ($largo -lt 1024) { throw 'El archivo descargado esta vacio.' }
            Move-Item -LiteralPath $temp -Destination $Destination -Force
            $last = $null
            break
        } catch {
            $last = $_.Exception.Message
            if ($attempt -lt 3) {
                Write-Host ("    fallo ({0}); reintento {1} de 3" -f $last, ($attempt + 1)) -ForegroundColor Yellow
                Start-Sleep -Seconds (3 * $attempt)
            }
        } finally {
            if (Test-Path -LiteralPath $temp) {
                Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue
            }
        }
    }

    if ($null -ne $last) {
        throw ("No pude descargar {0}: {1}`nRevisa tu conexion a internet y que ningun firewall, proxy o antivirus bloquee {2}." -f $name, $last, ([Uri]$Url).Host)
    }

    $size = (Get-Item -LiteralPath $Destination).Length / 1MB
    Write-Host ("    listo  {0:N1} MB" -f $size) -ForegroundColor DarkGray
}

function Stop-PiperInUse {
    # Un piper.exe que sigue vivo (hijo del proceso residente, o huerfano de una
    # instalacion anterior) tiene cargadas las DLL de bin\piper, y Windows no deja
    # sobrescribirlas: la extraccion fallaba con "Acceso denegado" a medias y la
    # instalacion quedaba sin motor. Se cierran antes; el proceso residente los
    # vuelve a abrir solo cuando hace falta.
    # En una carpeta de prueba (-PiperBaseDir) no corre nada nuestro: el lector
    # de esta carpeta sigue con sus procesos.
    if ($PiperBaseDir) { return }
    $script = Join-Path $PSScriptRoot 'parar_read_aloud.ps1'
    if (-not (Test-Path -LiteralPath $script)) { return }
    $cerrados = @(& $script -Root $PSScriptRoot -OnlyPiper)
    if ($cerrados.Count -gt 0) {
        Write-Host ("    se cerraron {0} proceso(s) de Piper que estaban en uso" -f $cerrados.Count) -ForegroundColor DarkGray
    }
}

function Install-Piper {
    param([switch]$Reinstall)

    if ((Test-PiperInstalled -Paths $paths) -and -not $Force -and -not $Reinstall) {
        Write-Host '    ya estaba instalado' -ForegroundColor DarkGray
        $script:motorYaEstaba = $true
        return
    }

    $binDir = Join-Path $paths.BaseDir 'bin'
    $zipPath = Join-Path $env:TEMP 'piper_windows_amd64.zip'
    $trabajo = Join-Path $env:TEMP ('piper_extraer_' + [Guid]::NewGuid().ToString('N').Substring(0, 8))

    Get-RemoteFile -Url $piperUrl -Destination $zipPath

    try {
        # Se extrae primero a una carpeta temporal: si algo sale mal, lo que habia
        # no se toca, y el motor nunca queda a medias.
        Write-Host '    descomprimiendo' -ForegroundColor Gray
        New-Item -ItemType Directory -Path $trabajo -Force | Out-Null
        Expand-Archive -LiteralPath $zipPath -DestinationPath $trabajo -Force

        $nuevo = Join-Path $trabajo 'piper'
        if (-not (Test-Path -LiteralPath (Join-Path $nuevo 'piper.exe')) -or -not (Test-Path -LiteralPath (Join-Path $nuevo 'espeak-ng-data'))) {
            throw 'El paquete descargado no trae piper.exe y espeak-ng-data donde se esperaba.'
        }

        Stop-PiperInUse

        if (-not (Test-Path -LiteralPath $binDir)) {
            New-Item -ItemType Directory -Path $binDir -Force | Out-Null
        }

        $destino = Join-Path $binDir 'piper'
        $anterior = $destino + '.anterior'
        if (Test-Path -LiteralPath $anterior) { Remove-Item -LiteralPath $anterior -Recurse -Force -ErrorAction SilentlyContinue }

        $apartado = $false
        if (Test-Path -LiteralPath $destino) {
            try {
                Move-Item -LiteralPath $destino -Destination $anterior -Force -ErrorAction Stop
                $apartado = $true
            } catch {
                throw ("No pude reemplazar el motor Piper porque algo lo esta usando ({0}). Cierra Yomika-Voice (icono de la bandeja > Salir) y vuelve a intentarlo." -f $_.Exception.Message)
            }
        }

        try {
            Move-Item -LiteralPath $nuevo -Destination $destino -ErrorAction Stop
        } catch {
            if ($apartado -and -not (Test-Path -LiteralPath $destino)) {
                Move-Item -LiteralPath $anterior -Destination $destino -ErrorAction SilentlyContinue
            }
            throw ("No pude instalar el motor Piper: {0}" -f $_.Exception.Message)
        }

        if ($apartado) { Remove-Item -LiteralPath $anterior -Recurse -Force -ErrorAction SilentlyContinue }
    } finally {
        Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $trabajo) { Remove-Item -LiteralPath $trabajo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    if (-not (Test-PiperInstalled -Paths $paths)) {
        throw "El motor se instalo pero no encuentro piper.exe en $($paths.PiperDir)."
    }
}

function Install-Voice {
    param([string]$Name)

    if (-not $voiceCatalog.ContainsKey($Name)) {
        Write-Host ("    no conozco la voz '{0}'. Descargala a mano desde huggingface.co/rhasspy/piper-voices" -f $Name) -ForegroundColor Yellow
        return
    }

    $model = Join-Path $paths.VoicesDir ($Name + '.onnx')
    $config = $model + '.json'
    $v = $voiceCatalog[$Name]

    if ((Test-Path -LiteralPath $model) -and (Test-Path -LiteralPath $config) -and -not $Force) {
        if (Test-VoiceFiles -Name $Name) {
            Write-Host ("    {0} ya estaba instalada" -f $Name) -ForegroundColor DarkGray
            return
        }
        if ($script:comprobar) { $script:reparados++ }
        # Otra copia (una reentrenada que piper.exe no carga) o una a medias.
        Write-Host ("    {0} no es la de la version que usa Yomika-Voice: se baja otra vez" -f $Name) -ForegroundColor Yellow
    }

    # Se baja aparte y se comprueba antes de reemplazar nada.
    $trabajo = Join-Path $paths.VoicesDir ('_descarga_' + $DownloadId + '_' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $trabajo -Force | Out-Null
    try {
        $nuevoModelo = Join-Path $trabajo ($Name + '.onnx')
        $nuevaConfig = $nuevoModelo + '.json'
        Get-RemoteFile -Url $v.ModelUrl -Destination $nuevoModelo
        Get-RemoteFile -Url $v.ConfigUrl -Destination $nuevaConfig
        Write-Host '    comprobando el sha256' -ForegroundColor Gray
        foreach ($par in @(@($nuevoModelo, $v.Sha256), @($nuevaConfig, $v.JsonSha256))) {
            $hash = Get-FileSha256 -Path $par[0]
            if ($hash -ne ([string]$par[1]).ToLowerInvariant()) {
                throw ("{0} no es el archivo esperado (sha256 {1}, se esperaba {2}). No se instala." -f (Split-Path -Leaf $par[0]), $hash, $par[1])
            }
        }
        if (-not (Test-Path -LiteralPath $paths.VoicesDir)) { New-Item -ItemType Directory -Path $paths.VoicesDir -Force | Out-Null }
        Move-Item -LiteralPath $nuevoModelo -Destination $model -Force
        Move-Item -LiteralPath $nuevaConfig -Destination $config -Force
    } finally {
        if (Test-Path -LiteralPath $trabajo) { Remove-Item -LiteralPath $trabajo -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Install-Kokoro {
    # La voz Kokoro, medida en este equipo. Sin -Keep (la instalacion), no se
    # baja si por lo medido no iria sobrada, y se quita si al medirla no lo va:
    # quedaria ocupando sitio sin usarse. Con -Keep (la persona la pidio en
    # Ajustes) se queda, para poder elegirla. Devuelve $false si algo fallo.
    param([switch]$Keep)

    Write-Step 'Voz natural sin tarjeta grafica (Kokoro)' 'kokoro'
    $medidas = Read-VoiceSpeeds -Path $paths.VoiceSpeedFile
    if (-not $Keep) {
        $piper = [string](Get-SetupVoiceName -Lang 'es')
        $factor = $(if ($medidas.ContainsKey($piper)) { [double]$medidas[$piper].factor } else { 0.0 })
        $yaLenta = $medidas.ContainsKey('kokoro-es') -and -not (Test-KokoroFits -Speeds $medidas)
        if ($factor -gt $script:RA_KokoroPiperFactor -or $yaLenta) {
            Write-Host '    este equipo no la generaria con holgura: no se descarga y sigue Piper' -ForegroundColor Yellow
            return $true
        }
    }
    try {
        $archivos = @(Get-KokoroFiles -Catalog $languageCatalog)
        $faltan = @($archivos | Where-Object {
            $f = Join-Path $paths.KokoroDir $_.Name
            $Force -or -not (Test-Path -LiteralPath $f) -or (Get-Item -LiteralPath $f).Length -ne $_.Bytes -or ($script:comprobar -and (Get-FileSha256 -Path $f) -ne $_.Sha256)
        })
        if ($faltan.Count -eq 0) {
            Write-Host '    ya estaba instalada' -ForegroundColor DarkGray
        } else {
            if ($script:comprobar) { $script:reparados++ }
            Assert-FreeSpace -Bytes ([long]($faltan | ForEach-Object { $_.Bytes } | Measure-Object -Sum).Sum)
            $trabajo = Join-Path $paths.KokoroDir ('_descarga_' + $DownloadId + '_' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
            New-Item -ItemType Directory -Path $trabajo -Force | Out-Null
            try {
                foreach ($a in $faltan) {
                    $bajado = Join-Path $trabajo $a.Name
                    Get-RemoteFile -Url $a.Url -Destination $bajado -Bytes $a.Bytes
                    $hash = Get-FileSha256 -Path $bajado
                    if ($hash -ne $a.Sha256) { throw ('{0} no es el archivo esperado (sha256 {1}, se esperaba {2}). No se instala.' -f $a.Name, $hash, $a.Sha256) }
                    # Cada uno pasa a su sitio ya comprobado: si otro falla, al
                    # reintentar solo se baja lo que falta.
                    Move-Item -LiteralPath $bajado -Destination (Join-Path $paths.KokoroDir $a.Name) -Force
                }
            } finally {
                Remove-Item -LiteralPath $trabajo -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        foreach ($lang in $script:RA_KokoroLangs) {
            $r = Measure-KokoroVoice -PiperExe $paths.PiperExe -ModelDir $paths.KokoroDir -Script (Join-Path $paths.LibDir 'servidor_kokoro.ps1') -Lang $lang -WorkDir $paths.TmpDir
            if (-not $r.Ok) { throw ('Kokoro no genero audio: {0} {1}' -f $r.Error, $r.Detail) }
            Write-Host ("    {0}: {1:N1} s de audio en {2:N1} s (factor {3:N2})" -f $r.Voice, $r.Audio, $r.Generate, $r.Factor) -ForegroundColor Green
            Save-VoiceSpeed -Path $paths.VoiceSpeedFile -Result $r -Source 'instalacion'
        }
    } catch {
        $script:ultimoFallo = $_.Exception.Message
        Write-Host ("    no se pudo instalar Kokoro: {0}" -f $_.Exception.Message) -ForegroundColor Yellow
        return $false
    }
    if (-not (Test-KokoroFits -Speeds (Read-VoiceSpeeds -Path $paths.VoiceSpeedFile))) {
        if ($Keep) {
            Write-Host '    en este equipo no va sobrada: en Automatica sigue Piper' -ForegroundColor Yellow
        } else {
            Remove-Item -LiteralPath $paths.KokoroDir -Recurse -Force -ErrorAction SilentlyContinue
            Write-Host '    en este equipo no va sobrada: se quita y sigue Piper' -ForegroundColor Yellow
        }
    }
    return $true
}

function Test-VoiceFiles {
    # Si los dos archivos instalados de la voz son los del catalogo: el
    # tamano y el sha256 del .onnx y el sha256 del .onnx.json.
    param([string]$Name)

    $v = $voiceCatalog[$Name]
    $model = Join-Path $paths.VoicesDir ($Name + '.onnx')
    $config = $model + '.json'
    if (-not (Test-Path -LiteralPath $model) -or -not (Test-Path -LiteralPath $config)) { return $false }
    if ((Get-Item -LiteralPath $model).Length -ne [long]$v.Bytes) { return $false }
    if ((Get-FileSha256 -Path $config) -ne ([string]$v.JsonSha256).ToLowerInvariant()) { return $false }
    return (Get-FileSha256 -Path $model) -eq ([string]$v.Sha256).ToLowerInvariant()
}

function Install-VcRuntime {
    # piper.exe necesita el Visual C++ Redistributable de Microsoft. Casi todos
    # los Windows lo traen (lo instalan muchos programas), pero uno recien
    # instalado puede no tenerlo y entonces piper.exe ni arranca. Si falta, se
    # baja el instalador oficial, se comprueba que esta firmado por Microsoft y
    # se ejecuta (Windows pide permiso de administrador una vez).
    if (Test-VcRuntime) {
        Write-Host '    ya estaba instalado' -ForegroundColor DarkGray
        return
    }

    Write-Host '    falta el Visual C++ Redistributable que necesita Piper' -ForegroundColor Yellow
    $exe = Join-Path $env:TEMP 'vc_redist.x64.exe'
    Get-RemoteFile -Url $vcRedistUrl -Destination $exe

    $firma = Get-AuthenticodeSignature -LiteralPath $exe
    if ($firma.Status -ne 'Valid' -or $firma.SignerCertificate.Subject -notlike '*Microsoft Corporation*') {
        Remove-Item -LiteralPath $exe -Force -ErrorAction SilentlyContinue
        throw 'El instalador descargado del Visual C++ no esta firmado por Microsoft: no se ejecuta.'
    }

    Write-Host '    instalando (Windows pedira permiso de administrador)' -ForegroundColor Gray
    try {
        $proceso = Start-Process -FilePath $exe -ArgumentList '/install', '/quiet', '/norestart' -Verb RunAs -Wait -PassThru
    } catch {
        Write-Host ("    no se pudo ejecutar: {0}" -f $_.Exception.Message) -ForegroundColor Yellow
        Write-Host '    instalalo a mano desde https://aka.ms/vs/17/release/vc_redist.x64.exe y vuelve a ejecutar esto' -ForegroundColor Yellow
        return
    } finally {
        Remove-Item -LiteralPath $exe -Force -ErrorAction SilentlyContinue
    }

    # 3010: instalado, pide reiniciar Windows (no hace falta para probar).
    if ($proceso.ExitCode -ne 0 -and $proceso.ExitCode -ne 3010) {
        Write-Host ("    el instalador del Visual C++ termino con el codigo {0}" -f $proceso.ExitCode) -ForegroundColor Yellow
    }
}

function Test-Installation {
    # La prueba de funcionamiento: cada voz instalada genera audio y se mide
    # cuanto tarda frente a lo que dura (lib\ReadAloud.Voices.ps1; queda en
    # runtime\voces_equipo.json para Ajustes). La voz en espanol tiene que
    # funcionar. Despues, la que tarde mas que su audio pasa a la mas rapida
    # de su idioma.
    if (-not (Test-Path -LiteralPath $paths.TmpDir)) {
        New-Item -ItemType Directory -Path $paths.TmpDir -Force | Out-Null
    }

    $idiomas = @($planIdiomas.Install)
    $script:pruebaEs = $null
    $script:falloPrueba = @{}
    $lentas = New-Object System.Collections.Generic.List[object]
    foreach ($lang in $idiomas) {
        $voice = Get-VoiceModelPath -Paths $paths -Settings $settings -Lang $lang -Default (Get-LanguageDefaultVoice -Catalog $languageCatalog -Lang $lang)
        if (-not $voice.Ready) {
            if ($lang -eq 'es') {
                Write-Host '    no puedo probar: falta la voz en espanol' -ForegroundColor Yellow
                Set-VoiceTestFailure -Voice $voice.Name -Result @{ Error = 'falta la voz'; Cause = 'no_voz'; ExitCode = $null; Detail = '' }
                return $false
            }
            continue
        }
        $r = Test-VoiceSpeed -Name $voice.Name -Model $voice.Model -Lang $lang
        if ($lang -eq 'es') { $script:pruebaEs = $r; if (-not $r.Ok) { Set-VoiceTestFailure -Voice $voice.Name -Result $r } }
        if ($lang -eq 'es' -and -not $r.Ok) { return $false }
        if ($r.Ok -and (Test-VoiceTooSlow -Factor $r.Factor)) { $lentas.Add(@{ Lang = $lang; Result = $r }) }
    }
    foreach ($l in $lentas) { Use-FasterVoice -Lang $l.Lang -Slow $l.Result }
    return $true
}

function Set-VoiceTestFailure {
    # Lo que fallo en la prueba, en campos sueltos para el archivo de avance:
    # el aviso del instalador los dice en el idioma del asistente.
    param([string]$Voice, [hashtable]$Result)

    $campos = [ordered]@{
        error_tipo    = 'prueba'
        error_voz     = $Voice
        error_causa   = [string]$Result.Cause
        error_salida  = (Format-ExitCode $Result.ExitCode)
        error_detalle = [string]$Result.Detail
    }
    # Solo si piper.exe no llego a generar nada: con el audio vacio o sin la
    # voz, el Visual C++ no tiene que ver.
    if (-not (Test-VcRuntime) -and @('se_cerro', 'no_arranca') -contains $campos.error_causa) { $campos.error_vc = 'falta' }
    if (-not $campos.error_detalle -and $campos.error_causa -eq 'otro') { $campos.error_detalle = [string]$Result.Error }
    $script:falloPrueba = $campos
}

function Get-VoiceTestFailureText {
    # La misma falla en una linea (el error de setup.ps1 y setup.log).
    $texto = 'La prueba de funcionamiento no genero audio.'
    if (-not $script:falloPrueba.Count) { return $texto }
    if ($null -ne $script:pruebaEs -and -not $script:pruebaEs.Ok) {
        return ('{0} Voz {1}: {2}' -f $texto, $script:falloPrueba.error_voz, (Get-PiperFailureText -Result $script:pruebaEs))
    }
    return ('{0} Falta la voz {1}.' -f $texto, $script:falloPrueba.error_voz)
}

function Repair-PiperEngine {
    # La voz espanola no genera audio con un motor que ya estaba (no se bajo
    # en esta vez): puede estar incompleto (un antivirus le quito un archivo,
    # una actualizacion a medias) e "Instalar o reparar" nunca lo cambiaba. Se
    # instala de nuevo una vez y se repite la prueba. Devuelve $true si ahora
    # pasa; si no se puede, queda el fallo de la prueba.
    if (-not $script:motorYaEstaba -or $null -eq $script:pruebaEs) { return $false }
    $antes = $script:pruebaEs
    $fallo = $script:falloPrueba
    Write-Step 'La prueba fallo con el motor que ya estaba: se instala de nuevo' 'motor_reparar'
    try {
        Install-Piper -Reinstall
    } catch {
        Write-Host ("    no se pudo instalar de nuevo: {0}" -f $_.Exception.Message) -ForegroundColor Yellow
        $script:pruebaEs = $antes
        $script:falloPrueba = $fallo
        return $false
    }
    Write-Step 'Prueba de funcionamiento, otra vez' 'prueba'
    return (Test-Installation)
}

function Get-SetupSynth {
    # Las opciones de Piper que usa el lector, para medir como suena de verdad.
    return @{ LengthScale = $settings.LengthScale; SentenceSilence = $settings.SentenceSilence; NoiseScale = $settings.NoiseScale; NoiseW = $settings.NoiseW }
}

function Test-VoiceSpeed {
    # Genera con una voz y la mide; lo guarda en voces_equipo.json. Devuelve
    # lo de Measure-PiperVoice.
    param([string]$Name, [string]$Model, [string]$Lang)

    Set-SetupProgressDetail -Progress $script:avance -Detail $Name
    $r = Measure-PiperVoice -PiperExe $paths.PiperExe -EspeakData $paths.EspeakData -Model $Model -Lang $Lang -WorkDir $paths.TmpDir -Synth (Get-SetupSynth)
    if ($r.Ok) {
        Write-Host ("    {0}: {1:N1} s de audio en {2:N1} s (factor {3:N2})" -f $Name, $r.Audio, $r.Generate, $r.Factor) -ForegroundColor Green
        if (Test-VoiceTooSlow -Factor $r.Factor) {
            Write-Host '    en este equipo tarda mas que su audio: la lectura esperaria entre frases' -ForegroundColor Yellow
        }
        try { Save-VoiceSpeed -Path $paths.VoiceSpeedFile -Result $r -Source 'instalacion' } catch { Write-Host ("    no pude guardar la medida: {0}" -f $_.Exception.Message) -ForegroundColor Yellow }
    } else {
        Write-Host ("    {0}: la prueba no genero audio ({1})" -f $Name, (Get-PiperFailureText -Result $r)) -ForegroundColor Red
        if (-not (Test-VcRuntime)) {
            Write-Host '    probable causa: falta el Visual C++ Redistributable (https://aka.ms/vs/17/release/vc_redist.x64.exe)' -ForegroundColor Yellow
        }
    }
    return $r
}

function Use-FasterVoice {
    # La voz de Lang tarda mas que su audio en este equipo: se instala la mas
    # rapida de su idioma, se mide y, si de verdad es mas rapida, pasa a ser
    # la de ese idioma (runtime\ajustes.json). La otra queda instalada. Si la
    # persona ya eligio la voz en Ajustes no se cambia: Ajustes avisa con el
    # boton "Usar la voz mas rapida". Si algo falla, sigue la que estaba.
    param([string]$Lang, [hashtable]$Slow)

    $rapida = Get-FasterVoice -Name $Slow.Voice
    if (-not $rapida) { return }
    if (Test-UserVoiceChoice -UserSettings (Get-UserSettings -Paths $paths) -Lang $Lang) {
        Write-Host ("    esa voz se eligio en Ajustes: no la cambio (Ajustes ofrece {0})" -f $rapida) -ForegroundColor Gray
        return
    }
    Write-Step ("Voz mas rapida para este equipo: {0}" -f $rapida) 'voz_rapida'
    try {
        Install-Voice -Name $rapida
        $r = Test-VoiceSpeed -Name $rapida -Model (Join-Path $paths.VoicesDir ($rapida + '.onnx')) -Lang $Lang
        if ($r.Ok -and $r.Factor -lt $Slow.Factor) {
            Save-UserVoice -Paths $paths -Lang $Lang -Voice $rapida -Settings $settings
            Write-Host ("    desde ahora lee con {0}; {1} sigue instalada (Ajustes, Voz)" -f $rapida, $Slow.Voice) -ForegroundColor Green
        } else {
            Write-Host ("    {0} no resulto mas rapida: sigue {1}" -f $rapida, $Slow.Voice) -ForegroundColor Yellow
        }
    } catch {
        Write-Host ("    no se pudo instalar la voz mas rapida: {0}" -f $_.Exception.Message) -ForegroundColor Yellow
    }
}

# --------------------------------------------------------------------------
# Los idiomas (docs\adr\0018-paquetes-de-idiomas.md).
# --------------------------------------------------------------------------

function Get-SetupVoiceName {
    # La voz de Piper de un idioma: la de los ajustes o la del catalogo.
    param([string]$Lang)
    return Get-LanguageVoiceName -Settings $settings -Lang $Lang -Default (Get-LanguageDefaultVoice -Catalog $languageCatalog -Lang $Lang)
}

function Clear-VoiceStaging {
    # Lo que dejo una importacion cortada a medias (se fue la luz, se cerro la
    # ventana): solo las carpetas que crea esta instalacion, con mas de un dia.
    param([string]$Parent)
    Get-ChildItem -LiteralPath $Parent -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^prueba_[0-9a-f]{32}$' -and $_.LastWriteTimeUtc -lt [datetime]::UtcNow.AddDays(-1) } |
        ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }
}

function Add-SetupImportedVoice {
    # La voz que la persona eligio: se comprueba (Get-VoiceImport), se copia y,
    # si es de Piper, dice una frase; si no suena, se borra.
    param([string]$Path)

    Write-Step 'Agregar una voz desde un archivo' 'voz_alta'
    $idiomas = @(@('es') + @($settings.Languages) | Where-Object { $_ } | ForEach-Object { ([string]$_).ToLowerInvariant() } | Select-Object -Unique)
    $qwen = Get-QwenVoice -Paths $paths -Settings $settings
    $carpetaVoces = ''
    $tomados = @(Get-ChildItem -LiteralPath $paths.VoicesDir -Filter '*.onnx' -ErrorAction SilentlyContinue | ForEach-Object { $_.BaseName })
    if ($Path -like '*.json') {
        if (-not $qwen.HfHome -or -not (Test-QwenRuntime -QwenVoice $qwen)) { throw 'Falta la voz de Qwen3-TTS: una voz de ese tipo no se puede usar en este equipo.' }
        $carpetaVoces = [IO.Path]::Combine([string]$settings.QwenWorkDir, 'modelos\voces')
        $tomados = @('voz_app') + @(Get-ChildItem -LiteralPath $carpetaVoces -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
    }
    $voz = Get-VoiceImport -Path $Path -Languages $idiomas -Taken $tomados
    if ($voz.Error) { throw $voz.Error }

    if ($voz.Kind -eq 'qwen') {
        $final = Join-Path $carpetaVoces $voz.Id
        $idPrueba = [guid]::NewGuid().ToString('N')
        $destino = Join-Path (Split-Path -Parent $carpetaVoces) ("prueba_$idPrueba")
        [void][IO.Directory]::CreateDirectory($carpetaVoces)
        Clear-VoiceStaging (Split-Path -Parent $carpetaVoces)
        New-Item -ItemType Directory -Path $destino -Force | Out-Null
        # ajuste.json al final: sin el, la carpeta no cuenta como voz.
        try {
            foreach ($a in @($voz.Files | Sort-Object { $_.To -eq 'ajuste.json' })) { Copy-Item -LiteralPath $a.From -Destination (Join-Path $destino $a.To) -Force -ErrorAction Stop }
        } catch {
            Remove-Item -LiteralPath $destino -Recurse -Force -ErrorAction SilentlyContinue
            throw ('Esa voz no se agrego: no se pudo copiar. {0}' -f $_.Exception.Message)
        }
        # Como con Piper: si no lee una frase, no se agrega.
        Write-Host '    probando la voz con la tarjeta grafica (cerca de un minuto)' -ForegroundColor Gray
        if (-not (Test-Path -LiteralPath $paths.TmpDir)) { New-Item -ItemType Directory -Path $paths.TmpDir -Force | Out-Null }
        $prueba = Join-Path $paths.TmpDir "prueba_$idPrueba.wav"
        $registro = Join-Path $paths.TmpDir "prueba_$idPrueba.log"
        $argumentos = @('--voz', $destino, '--hf-home', $qwen.HfHome, '--registro', $registro, '--prueba', $prueba)
        if ($qwen.BusyFile) { $argumentos += @('--marca', $qwen.BusyFile) }
        $r = Invoke-SetupVoicePython -Qwen $qwen -Script 'servidor_qwen.py' -Arguments $argumentos
        Remove-Item -LiteralPath $prueba, $registro -Force -ErrorAction SilentlyContinue
        if ($r.Code -ne 0) {
            foreach ($a in $voz.Files) { Remove-Item -LiteralPath (Join-Path $destino $a.To) -Force -ErrorAction SilentlyContinue }
            Remove-Item -LiteralPath $destino -ErrorAction SilentlyContinue
            throw ('Esa voz no se agrego. {0}' -f [string](@($r.Lines) | Select-Object -Last 1))
        }
        [IO.Directory]::Move($destino, $final)
        Write-Host ('    agregada la voz {0}' -f $voz.Id) -ForegroundColor Gray
        return
    }

    if (-not (Test-Path -LiteralPath $paths.PiperExe)) { throw 'Falta Piper: instala primero Yomika-Voice.' }
    foreach ($d in @($paths.VoicesDir, $paths.TmpDir)) { if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null } }
    # Se copia y se prueba en una carpeta aparte, en el mismo disco: a la de las
    # voces solo pasa entera y ya probada.
    $aparte = Split-Path -Parent $paths.VoicesDir
    Clear-VoiceStaging $aparte
    $destino = Join-Path $aparte ('prueba_' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $destino -Force | Out-Null
    $modelo = Join-Path $destino ($voz.Id + '.onnx')
    $prueba = Join-Path $paths.TmpDir 'prueba_voz.wav'
    try {
        foreach ($a in $voz.Files) { Copy-Item -LiteralPath $a.From -Destination (Join-Path $destino $a.To) -Force -ErrorAction Stop }
        $texto = [string]$languageCatalog.Idiomas[$voz.Lang].Datos.Referencia
        if (-not $texto) { $texto = '1, 2, 3.' }
        Save-PiperSample -PiperExe $paths.PiperExe -EspeakData $paths.EspeakData -Model $modelo -Text (($texto -split '(?<=\.)\s')[0]) -OutFile $prueba -TimeoutSeconds 90
        # El .onnx al final: sin el no hay voz. La marca .agregada hace que se
        # muestre siempre en Ajustes.
        [IO.File]::WriteAllText((Join-Path $paths.VoicesDir ($voz.Id + '.agregada')), '')
        foreach ($a in @($voz.Files | Sort-Object { $_.To -like '*.onnx' })) { Move-Item -LiteralPath (Join-Path $destino $a.To) -Destination (Join-Path $paths.VoicesDir $a.To) -ErrorAction Stop }
    } catch {
        foreach ($a in $voz.Files) { Remove-Item -LiteralPath (Join-Path $paths.VoicesDir $a.To) -Force -ErrorAction SilentlyContinue }
        Remove-Item -LiteralPath (Join-Path $paths.VoicesDir ($voz.Id + '.agregada')) -Force -ErrorAction SilentlyContinue
        throw ('Esa voz no se agrego: {0}' -f $_.Exception.Message)
    } finally {
        Remove-Item -LiteralPath $destino -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $prueba -Force -ErrorAction SilentlyContinue
    }
    Write-Host ('    agregada la voz {0}' -f $voz.Id) -ForegroundColor Gray
}

function Add-SetupOwnVoice {
    # Una voz de Qwen3-TTS a partir de una grabacion, sin entrenar: queda en
    # <carpeta de trabajo>\modelos\voces\<id> y aparece en "Tus voces".
    param([string]$Lang, [string]$Recording, [string]$Title, [string]$BaseModel)

    $lang = ([string]$Lang).Trim().ToLowerInvariant()
    if (@($languageCatalog.Codigos) -notcontains $lang) { throw ("No conozco el idioma '{0}'." -f $lang) }
    if (-not $Recording -or -not (Test-Path -LiteralPath $Recording -PathType Leaf)) { throw 'No encuentro la grabacion.' }
    $qwen = Get-QwenVoice -Paths $paths -Settings $settings
    if (-not (Test-QwenRuntime -QwenVoice $qwen)) {
        throw 'Falta la voz de Qwen3-TTS (su entorno y el modelo base): docs\voz-personalizada.md, instalar.ps1 -SoloLectura, y QwenWorkDir en los ajustes.'
    }
    if ($BaseModel) {
        $motivo = Test-BaseModelFolder -Dir $BaseModel
        if ($motivo) { throw $motivo }
    }
    Write-Step ('Crear una voz a partir de una grabacion ({0})' -f $lang) 'voz_alta'
    $carpetaVoces = [IO.Path]::Combine([string]$settings.QwenWorkDir, 'modelos\voces')
    $nombre = (ConvertTo-VoiceName -Text $Title).Replace('"', '')
    if (-not $nombre) { $nombre = 'Mi voz nueva' }
    $tomados = @('voz_app') + @(Get-ChildItem -LiteralPath $carpetaVoces -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
    $salida = Join-Path $carpetaVoces (New-VoiceId -Text $nombre -Taken $tomados)
    $argumentos = @('--referencia', $Recording, '--salida', $salida, '--idioma', $lang, '--nombre', $nombre)
    if ($BaseModel) { $argumentos += @('--modelo', $BaseModel.TrimEnd('\')) }
    Invoke-SetupQwenVoiceScript -Qwen $qwen -Arguments $argumentos
}

function Add-SetupQwenVoice {
    # Las voces de alta calidad de un idioma: el modelo de la voz propia, sin
    # entrenar, con la huella de una muestra. Si esta bajado Qwen3-TTS
    # CustomVoice, la muestra la dicen las voces ya hechas que indica el idioma
    # (VocesQwen), una carpeta alta-<idioma>-<voz> cada una; si no, la voz de
    # Piper, en alta-<idioma>. Todo en runtime\voces_qwen.
    param([string]$Lang)

    $lang = ([string]$Lang).Trim().ToLowerInvariant()
    if (@($languageCatalog.Codigos) -notcontains $lang) { throw ("No conozco el idioma '{0}'." -f $lang) }
    $qwen = Get-QwenVoice -Paths $paths -Settings $settings
    if (-not (Test-QwenRuntime -QwenVoice $qwen)) {
        throw 'Falta la voz de Qwen3-TTS (su entorno y el modelo base): docs\voz-personalizada.md, instalar.ps1 -SoloLectura, y QwenWorkDir en los ajustes.'
    }
    $texto = [string]$languageCatalog.Idiomas[$lang].Datos.Referencia
    if (-not $texto) { throw ("No hay texto de referencia para '{0}'." -f $lang) }
    if (-not (Test-Path -LiteralPath $paths.TmpDir)) { New-Item -ItemType Directory -Path $paths.TmpDir -Force | Out-Null }
    $voces = Join-Path $paths.RuntimeDir 'voces_qwen'

    $hablantes = @($languageCatalog.Idiomas[$lang].Datos.VocesQwen | Where-Object { $_ })
    if ($hablantes.Count -and (Test-QwenSpeakerModel -HfHome $qwen.HfHome)) {
        $archivo = Join-Path $paths.TmpDir ('referencia_{0}.txt' -f $lang)
        [IO.File]::WriteAllText($archivo, $texto, (New-Object Text.UTF8Encoding($false)))
        try {
            foreach ($h in $hablantes) {
                Write-Step ("Voz de alta calidad ({0}): {1}" -f $lang, $h) 'voz_alta'
                $nombre = (Get-Culture).TextInfo.ToTitleCase(([string]$h).Replace('_', ' '))
                Invoke-SetupQwenVoiceScript -Qwen $qwen -Arguments @('--hablante', $h, '--texto-archivo', $archivo,
                    '--salida', (Join-Path $voces "alta-$lang-$h"), '--idioma', $lang, '--nombre', $nombre)
            }
        } finally {
            Remove-Item -LiteralPath $archivo -Force -ErrorAction SilentlyContinue
        }
        return
    }

    $nombre = Get-SetupVoiceName -Lang $lang
    $modelo = Join-Path $paths.VoicesDir ($nombre + '.onnx')
    if (-not (Test-Path -LiteralPath $modelo)) { throw ("Falta la voz de Piper {0}: instala primero el idioma." -f $nombre) }
    Write-Step ("Voz de alta calidad ({0}), a partir de {1}" -f $lang, $nombre) 'voz_alta'
    $referencia = Join-Path $paths.TmpDir ('referencia_{0}.wav' -f $lang)
    Save-PiperSample -PiperExe $paths.PiperExe -EspeakData $paths.EspeakData -Model $modelo -Text $texto -OutFile $referencia
    $corto = $(if ($nombre -match '^[a-z]{2}_[A-Z]{2}-(.+)-[a-z_]+$') { $Matches[1] } else { $nombre })
    try {
        Invoke-SetupQwenVoiceScript -Qwen $qwen -Arguments @('--referencia', $referencia,
            '--salida', (Join-Path $voces "alta-$lang"), '--idioma', $lang, '--nombre', $corto)
    } finally {
        Remove-Item -LiteralPath $referencia -Force -ErrorAction SilentlyContinue
    }
}

function Invoke-SetupVoicePython {
    # Un guion de lib con el Python de la voz: Code y Lines, lo que escribio.
    # Carga el modelo: con menos RAM libre que QwenMinFreeRamMB no se abre.
    param([hashtable]$Qwen, [string]$Script, [string[]]$Arguments)

    $minimo = [double]$settings.QwenMinFreeRamMB
    $libre = Get-RamAvailableMiB
    if (-not (Test-RamForVoice -FreeMiB $libre -NeedMiB $minimo -Blocked $false)) {
        $aviso = $(if ($libre -gt 0) { 'Falta memoria: hay {0:N0} MB libres y hacen falta {1:N0}. Cierra otros programas y vuelve a intentarlo.' -f $libre, $minimo }
            else { 'Windows no dijo cuanta memoria hay libre. Vuelve a intentarlo.' })
        return @{ Code = 1; Lines = @($aviso) }
    }
    $argumentos = @(Join-Path $paths.LibDir $Script) + $Arguments
    # Los avisos de las librerias (SoX, flash-attn) van por la salida de error:
    # que no corten, y se ven solo si algo falla.
    $antes = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $lineas = @(& $Qwen.Python @argumentos 2>&1 | ForEach-Object {
                $(if ($_ -is [Management.Automation.ErrorRecord]) { $_.Exception.Message } else { [string]$_ })
            } | Where-Object { $_.Trim() })
    } finally { $ErrorActionPreference = $antes }
    return @{ Code = $LASTEXITCODE; Lines = $lineas }
}

function Invoke-SetupQwenVoiceScript {
    # lib\crear_voz_qwen.py con el Python de la voz.
    param([hashtable]$Qwen, [string[]]$Arguments)

    $argumentos = @('--hf-home', $Qwen.HfHome) + $Arguments
    if ($Qwen.BusyFile) { $argumentos += @('--marca', $Qwen.BusyFile) }
    Write-Host '    calculando la voz con la tarjeta grafica (unos minutos)' -ForegroundColor Gray
    $r = Invoke-SetupVoicePython -Qwen $Qwen -Script 'crear_voz_qwen.py' -Arguments $argumentos
    $ver = $(if ($r.Code -ne 0) { @($r.Lines | Select-Object -Last 20) } else { @($r.Lines | Where-Object { $_ -like 'Voz creada*' }) })
    foreach ($l in $ver) { Write-Host ('    ' + $l) -ForegroundColor DarkGray }
    if ($r.Code -ne 0) { throw ("No se pudo crear la voz (codigo {0}). {1}" -f $r.Code, [string]($r.Lines | Where-Object { $_ -match 'memoria' } | Select-Object -Last 1)).Trim() }
}

function Get-LanguageStepTitle {
    # El titulo del paso de la voz de un idioma, en la consola.
    param([string]$Lang)
    switch ($Lang) {
        'es' { return 'Voz en espanol' }
        'en' { return 'Voz en ingles' }
        default { return ("Voz en {0} ({1}, demo)" -f (Get-LanguageName -Catalog $languageCatalog -Lang $Lang -English), $Lang) }
    }
}

function Save-ActiveLanguages {
    # Guarda el ajuste Languages en runtime\ajustes.json.
    param([string[]]$Active)
    if (-not (Test-Path -LiteralPath $paths.RuntimeDir)) { New-Item -ItemType Directory -Path $paths.RuntimeDir -Force | Out-Null }
    Save-UserSetting -Paths $paths -Name 'Languages' -Value ([string[]]@($Active))
    $settings.Languages = [string[]]@($Active)
    Write-Host ("    idiomas activos: {0}" -f (@($Active) -join ', ')) -ForegroundColor Gray
}

function Add-SetupLanguage {
    # -AddLanguage: la voz del idioma, medida; si genera audio, el idioma
    # entra en Languages. Si no, no se guarda nada y es un error (Ajustes lo
    # muestra).
    param([string]$Lang)

    Write-Step (Get-LanguageStepTitle -Lang $Lang) ('voz_' + $Lang)
    if (-not (Test-PiperInstalled -Paths $paths)) { throw 'Falta el motor Piper: ejecuta primero .\setup.ps1 sin opciones.' }
    $nombre = Get-SetupVoiceName -Lang $Lang
    if (-not $voiceCatalog.ContainsKey($nombre)) { throw ("No conozco la voz '{0}' del idioma {1}." -f $nombre, $Lang) }
    Install-Voice -Name $nombre
    $r = Test-VoiceSpeed -Name $nombre -Model (Join-Path $paths.VoicesDir ($nombre + '.onnx')) -Lang $Lang
    if (-not $r.Ok) { throw ("La voz {0} no genero audio: {1}" -f $nombre, $r.Error) }
    if (Test-VoiceTooSlow -Factor $r.Factor) { Use-FasterVoice -Lang $Lang -Slow $r }
    Save-ActiveLanguages -Active $planIdiomas.Active

    # Su traduccion, si la basica esta instalada. Si falla, la voz ya sirve.
    if ($conTraduccionDeIdioma) {
        Write-Step ("Traduccion de {0}" -f (Get-LanguageName -Catalog $languageCatalog -Lang $Lang -English)) 'trad_basica'
        if (-not (Install-LanguageTranslation -Langs @($Lang))) { $script:idiomaSinTraduccion = $true }
    }
    # Y sus diccionarios, si el diccionario esta instalado.
    if ($conDiccionarioDeIdioma -and -not (Install-Dictionary -Langs $planIdiomas.Active)) { $script:idiomaSinDiccionario = $true }
}

function Remove-SetupLanguage {
    # -RemoveLanguage: el idioma sale de Languages y se borran sus voces (las
    # que ningun otro idioma activo usa). Una voz que piper.exe tiene abierta
    # no se deja borrar: se cierran los Piper de este lector (el proceso
    # residente los vuelve a abrir cuando hace falta) y se intenta otra vez.
    param([string]$Lang)

    Write-Step ("Quitar el idioma {0}" -f $Lang) 'quitar_idioma'
    Save-ActiveLanguages -Active $planIdiomas.Active
    Remove-LanguageTranslation -Lang $Lang
    Remove-LanguageDictionary -Lang $Lang
    $voces = @(Get-VoicesToRemove -Catalog $languageCatalog -Settings $settings -Lang $Lang -Active $planIdiomas.Active)
    $cerrados = $false
    foreach ($nombre in $voces) {
        foreach ($archivo in @((Join-Path $paths.VoicesDir ($nombre + '.onnx')), (Join-Path $paths.VoicesDir ($nombre + '.onnx.json')), (Join-Path $paths.VoicesDir ($nombre + '.agregada')))) {
            if (-not (Test-Path -LiteralPath $archivo)) { continue }
            try {
                Remove-Item -LiteralPath $archivo -Force -ErrorAction Stop
            } catch {
                if (-not $cerrados) {
                    Stop-PiperInUse
                    $cerrados = $true
                    try { Remove-Item -LiteralPath $archivo -Force -ErrorAction Stop } catch { Write-Host ("    no pude borrar {0}: {1}" -f (Split-Path -Leaf $archivo), $_.Exception.Message) -ForegroundColor Yellow; continue }
                } else {
                    Write-Host ("    no pude borrar {0}: {1}" -f (Split-Path -Leaf $archivo), $_.Exception.Message) -ForegroundColor Yellow
                    continue
                }
            }
            Write-Host ("    borrada {0}" -f (Split-Path -Leaf $archivo)) -ForegroundColor Gray
        }
    }
    # Las voces de alta calidad que se crearon para este idioma (-AddQwenVoice):
    # alta-<idioma> y alta-<idioma>-<voz>.
    $altas = @(Get-ChildItem -LiteralPath (Join-Path $paths.RuntimeDir 'voces_qwen') -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -eq "alta-$Lang" -or $_.Name -like "alta-$Lang-*" })
    foreach ($alta in $altas) {
        Remove-Item -LiteralPath $alta.FullName -Recurse -Force -ErrorAction SilentlyContinue
        Write-Host ('    borrada su voz de alta calidad {0}' -f $alta.Name) -ForegroundColor Gray
    }
}

# --------------------------------------------------------------------------
# Traduccion (docs\adr\0016-traduccion-local.md).
# --------------------------------------------------------------------------
$translateCatalog = Read-PowerShellDataFile -Path (Join-Path $paths.ConfigDir 'traduccion.psd1')

function Get-FileSha256 {
    param([string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Test-TranslationItem {
    # Si una pieza ya esta instalada. Un archivo copiado tal cual se compara
    # por su tamano; uno descomprimido, solo con que exista; un zip, con que
    # este llama-server.exe. Al reparar, ademas, con su suma: la del catalogo,
    # o la que se anoto al extraerlo.
    param([hashtable]$Item)

    $destino = Join-Path $paths.TranslateDir $Item.Destino
    if ($script:comprobar -and (Test-Path -LiteralPath $destino)) {
        Set-SetupProgressDetail -Progress $script:avance -Detail 'comprobando'
        $bien = $(if ($Item.Tipo -eq 'zip' -or $Item.Tipo -eq 'gz') { (Test-ComponentSums -Dir $paths.TranslateDir -Item $Item.Destino) -ne 'mal' }
            else { (Get-FileSha256 -Path $destino) -eq ([string]$Item.Sha256).ToLowerInvariant() })
        if (-not $bien) { return $false }
    }
    switch ($Item.Tipo) {
        'zip' { return Test-Path -LiteralPath (Join-Path $destino 'llama-server.exe') }
        'gz' { return Test-Path -LiteralPath $destino }
        default { return (Test-Path -LiteralPath $destino) -and ((Get-Item -LiteralPath $destino).Length -eq [long]$Item.Bytes) }
    }
}

function Assert-FreeSpace {
    # Antes de bajar algo grande: el disco necesita el archivo, lo que ocupa
    # al descomprimirlo y un margen.
    param([long]$Bytes)

    $raiz = [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($paths.BaseDir))
    $libre = (New-Object IO.DriveInfo($raiz)).AvailableFreeSpace
    $necesita = (2 * $Bytes) + 512MB
    if ($libre -lt $necesita) {
        throw ('No hay sitio en el disco {0}: hacen falta {1:N1} GB y quedan {2:N1} GB.' -f $raiz, ($necesita / 1GB), ($libre / 1GB))
    }
}

function Install-TranslationItem {
    # Baja (o copia de -LocalSource) una pieza, comprueba su sha256 y la deja
    # en su sitio. Lo que no coincide no se instala.
    param([hashtable]$Item)

    $destino = Join-Path $paths.TranslateDir $Item.Destino
    $nombre = ([Uri]$Item.Url).Segments[-1]
    if ((Test-TranslationItem -Item $Item) -and -not $Force) {
        Write-Host ("    {0} ya estaba" -f $nombre) -ForegroundColor DarkGray
        return
    }

    if ($script:comprobar) { $script:reparados++ }
    Assert-FreeSpace -Bytes ([long]$Item.Bytes)
    $trabajo = Join-Path $paths.TranslateDir ('_descarga_' + $DownloadId + '_' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $trabajo -Force | Out-Null
    try {
        $bajado = Join-Path $trabajo $nombre
        Get-RemoteFile -Url $Item.Url -Destination $bajado

        Write-Host '    comprobando el sha256' -ForegroundColor Gray
        $hash = Get-FileSha256 -Path $bajado
        if ($hash -ne ([string]$Item.Sha256).ToLowerInvariant()) {
            throw ("{0} no es el archivo esperado (sha256 {1}, se esperaba {2}). No se instala." -f $nombre, $hash, $Item.Sha256)
        }

        $carpeta = Split-Path -Parent $destino
        if ($Item.Tipo -ne 'zip' -and -not (Test-Path -LiteralPath $carpeta)) { New-Item -ItemType Directory -Path $carpeta -Force | Out-Null }

        switch ($Item.Tipo) {
            'gz' {
                $parcial = $destino + '.part'
                $entrada = [IO.File]::OpenRead($bajado)
                try {
                    $gz = New-Object IO.Compression.GZipStream($entrada, [IO.Compression.CompressionMode]::Decompress)
                    $salida = [IO.File]::Create($parcial)
                    try { $gz.CopyTo($salida) } finally { $salida.Dispose(); $gz.Dispose() }
                } finally {
                    $entrada.Dispose()
                }
                Move-Item -LiteralPath $parcial -Destination $destino -Force
            }
            'zip' {
                # Se extrae aparte y se cambia de golpe: un llama.cpp a medias
                # no sirve. Si el lector lo tiene abierto, se cierra antes.
                $extraido = Join-Path $trabajo 'zip'
                Expand-Archive -LiteralPath $bajado -DestinationPath $extraido -Force
                if (-not (Test-Path -LiteralPath (Join-Path $extraido 'llama-server.exe'))) { throw 'El paquete de llama.cpp no trae llama-server.exe.' }
                Stop-TranslatorsInUse
                if (Test-Path -LiteralPath $destino) { Remove-Item -LiteralPath $destino -Recurse -Force }
                Move-Item -LiteralPath $extraido -Destination $destino
            }
            default {
                if ($Item.Id -eq 'translatelocally') { Stop-TranslatorsInUse }
                Move-Item -LiteralPath $bajado -Destination $destino -Force
            }
        }
        if ($Item.Tipo -eq 'gz' -or $Item.Tipo -eq 'zip') { Save-ComponentSums -Dir $paths.TranslateDir -Item $Item.Destino }
        Write-Host ("    {0} instalado" -f $nombre) -ForegroundColor DarkGray
    } finally {
        if (Test-Path -LiteralPath $trabajo) { Remove-Item -LiteralPath $trabajo -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Stop-TranslatorsInUse {
    # Un llama-server o translateLocally de esta carpeta tiene sus archivos
    # abiertos: se cierran, y el lector los vuelve a abrir cuando hagan falta.
    try { [void](Stop-OrphanTranslators -TranslateDir $paths.TranslateDir) } catch { }
}

function Initialize-BergamotModels {
    # Los modelos de Mozilla de cada par instalado (es-en y los de los demas
    # idiomas) como modelos de translateLocally. El de es-en siempre.
    $modelos = Join-Path $paths.TranslateDir 'translateLocally\models'
    $pares = New-Object System.Collections.Generic.List[string]
    $pares.Add('en-es'); $pares.Add('es-en')
    foreach ($d in (Get-ChildItem -LiteralPath $modelos -Directory -ErrorAction SilentlyContinue)) {
        if ($d.Name -match '^([a-z]{2}-[a-z]{2})-base-memory$' -and -not $pares.Contains($Matches[1])) { $pares.Add($Matches[1]) }
    }
    foreach ($par in $pares) {
        $origen, $destino = $par -split '-'
        $carpeta = Join-Path $modelos "$par-base-memory"
        try {
            Write-BergamotModel -Folder $carpeta -Source $origen -Target $destino `
                -SourceName (Get-LanguageName -Catalog $languageCatalog -Lang $origen -English) `
                -TargetName (Get-LanguageName -Catalog $languageCatalog -Lang $destino -English)
        } catch {
            if ($par -eq 'en-es' -or $par -eq 'es-en') { throw }
            # Un idioma a medias no debe dejar sin traduccion a los demas: sin
            # su configuracion, el lector no lo cuenta.
            Write-Host ("    el modelo {0} esta incompleto: {1}" -f $par, $_.Exception.Message) -ForegroundColor Yellow
            Remove-Item -LiteralPath (Join-Path $carpeta 'config.intgemm8bitalpha.yml') -Force -ErrorAction SilentlyContinue
        }
    }
}

function Test-BergamotWorks {
    # Una traduccion de prueba con translateLocally, como la hara el lector: de
    # ingles a espanol y, con cada idioma nuevo (Langs), de ida y vuelta con
    # el ingles.
    param([string[]]$Langs = @())

    $exe = Join-Path $paths.TranslateDir 'translateLocally\translateLocally.exe'
    $cliente = $null
    try {
        $cliente = Start-BergamotProcess -Exe $exe -Threads (Get-TranslatorThreads -PhysicalCores (Get-PhysicalCoreCount))
        $pruebas = New-Object System.Collections.Generic.List[object]
        $pruebas.Add(@{ Text = 'The installation is complete.'; Source = 'en'; Target = 'es' })
        foreach ($lang in @($Langs)) {
            $fila = Get-LanguageEntry -Catalog $languageCatalog -Lang $lang
            $frase = ''
            if ($null -ne $fila -and $null -ne $fila.Datos.TextosDeMedida) { $frase = [string]$fila.Datos.TextosDeMedida.Corta }
            if ($frase) { $pruebas.Add(@{ Text = $frase; Source = $lang; Target = 'en' }) }
            $pruebas.Add(@{ Text = 'The installation is complete.'; Source = 'en'; Target = $lang })
        }
        foreach ($p in $pruebas) {
            $texto = Invoke-BergamotTranslate -Client $cliente -Text $p.Text -Source $p.Source -Target $p.Target -TimeoutMs 60000
            if (-not ([string]$texto).Trim()) { throw ("la traduccion de {0} a {1} salio vacia" -f $p.Source, $p.Target) }
            Write-Host ("    prueba correcta ({0} a {1}): ""{2}""" -f $p.Source, $p.Target, $texto) -ForegroundColor Green
        }
        return $true
    } catch {
        Write-Host ("    la prueba de la traduccion fallo: {0}" -f $_.Exception.Message) -ForegroundColor Red
        return $false
    } finally {
        if ($null -ne $cliente) { Stop-TranslatorProcess -Process $cliente.Process -Stdin $cliente.In }
    }
}

function Install-LanguageTranslation {
    # Los modelos de Bergamot de los idiomas nuevos (Langs), con su prueba.
    # Necesita translateLocally (la traduccion basica). Devuelve $true si
    # quedaron bien.
    param([string[]]$Langs)

    $nuevos = @($Langs | Where-Object { @(Get-TranslationPieces -Catalog $languageCatalog -Lang $_).Count -gt 0 })
    if ($nuevos.Count -eq 0) { return $true }
    $ok = $true
    $instalados = New-Object System.Collections.Generic.List[string]
    foreach ($lang in $nuevos) {
        $nombre = Get-LanguageName -Catalog $languageCatalog -Lang $lang -English
        Write-Host ("    traduccion de {0} (Bergamot de Mozilla, MPL 2.0)" -f $nombre) -ForegroundColor Gray
        if (Install-TranslationLevel -Nombre ("la traduccion de {0}" -f $nombre) -Items @(Get-TranslationPieces -Catalog $languageCatalog -Lang $lang)) {
            $instalados.Add($lang)
        } else {
            $ok = $false
        }
    }
    if ($instalados.Count -eq 0) { return $false }
    try {
        # translateLocally lee sus modelos al arrancar: el que este abierto se
        # cierra, y el lector lo vuelve a abrir cuando haga falta.
        Stop-TranslatorsInUse
        Initialize-BergamotModels
        Set-SetupProgressDetail -Progress $script:avance -Detail 'prueba'
        if (-not (Test-BergamotWorks -Langs $instalados.ToArray())) { $ok = $false; $script:ultimoFallo = 'la prueba de la traduccion fallo' }
    } catch {
        Write-Host ("    no se pudieron preparar los modelos de Bergamot: {0}" -f $_.Exception.Message) -ForegroundColor Yellow
        $script:ultimoFallo = $_.Exception.Message
        $ok = $false
    }
    return $ok
}

function Remove-LanguageTranslation {
    # Borra los modelos de Bergamot de un idioma que se quita.
    param([string]$Lang)

    $modelos = Join-Path $paths.TranslateDir 'translateLocally\models'
    $pares = @(Get-TranslationPairNames -Catalog $languageCatalog -Lang $Lang)
    $carpetas = @($pares | ForEach-Object { Join-Path $modelos "$_-base-memory" } | Where-Object { Test-Path -LiteralPath $_ })
    if ($carpetas.Count -eq 0) { return }
    Stop-TranslatorsInUse
    foreach ($c in $carpetas) {
        try {
            Remove-Item -LiteralPath $c -Recurse -Force -ErrorAction Stop
            Write-Host ("    borrado el modelo {0}" -f (Split-Path -Leaf $c)) -ForegroundColor Gray
        } catch {
            Write-Host ("    no pude borrar {0}: {1}" -f (Split-Path -Leaf $c), $_.Exception.Message) -ForegroundColor Yellow
        }
    }
}

function Install-TranslationLevel {
    # Instala un nivel entero. Devuelve $true si quedo bien; si algo falla lo
    # dice y sigue: la lectura no depende de la traduccion.
    param([string]$Nombre, [object[]]$Items)

    try {
        foreach ($item in $Items) { Install-TranslationItem -Item $item }
        return $true
    } catch {
        Write-Host ("    no se pudo instalar {0}: {1}" -f $Nombre, $_.Exception.Message) -ForegroundColor Yellow
        $script:ultimoFallo = $_.Exception.Message
        return $false
    }
}

function Install-BasicTranslation {
    # Bergamot, con su prueba y los modelos de los idiomas activos.
    Write-Step 'Traduccion basica (Bergamot, unos 112 MB)' 'trad_basica'
    if (-not (Install-TranslationLevel -Nombre 'la traduccion basica' -Items @($translateCatalog.Basica))) { return $false }
    try {
        Initialize-BergamotModels
        Set-SetupProgressDetail -Progress $script:avance -Detail 'prueba'
        if (-not (Test-BergamotWorks)) { $script:ultimoFallo = 'la prueba de la traduccion fallo'; return $false }
    } catch {
        Write-Host ("    no se pudieron preparar los modelos de Bergamot: {0}" -f $_.Exception.Message) -ForegroundColor Yellow
        $script:ultimoFallo = $_.Exception.Message
        return $false
    }
    # Los idiomas nuevos activos, encima de la basica.
    return (Install-LanguageTranslation -Langs $planIdiomas.Active)
}

function Install-HighTranslation {
    Write-Step 'Traduccion alta (Hy-MT2 1.8B y llama.cpp, unos 1.17 GB)' 'trad_alta'
    Write-Host '    Hy-MT2 de Tencent, licencia Apache 2.0: https://huggingface.co/tencent/Hy-MT2-1.8B-GGUF' -ForegroundColor DarkGray
    return (Install-TranslationLevel -Nombre 'la traduccion alta' -Items @($translateCatalog.Alta))
}

function Install-7BTranslation {
    # Con llama.cpp, que lo hace andar: sirve sin el 1.8B.
    Write-Step 'Hy-MT2 7B para la tarjeta grafica (unos 4.6 GB)' 'trad_7b'
    Write-Host '    licencia Apache 2.0: https://huggingface.co/tencent/Hy-MT2-7B-GGUF' -ForegroundColor DarkGray
    return (Install-TranslationLevel -Nombre 'Hy-MT2 7B' -Items (@($translateCatalog.Alta | Where-Object { $_.Tipo -eq 'zip' }) + @($translateCatalog.Modelo7B)))
}

function Install-Translation {
    # La basica siempre (salvo -SkipTranslation, o -SkipBasicTranslation si se
    # quito en Ajustes). La alta y el 7B si se piden o si ya estaban, para que
    # "Instalar o reparar" tambien los repare.
    $ok = $true
    if (-not (Test-Path -LiteralPath $paths.TranslateDir)) { New-Item -ItemType Directory -Path $paths.TranslateDir -Force | Out-Null }
    if (-not $SkipBasicTranslation -and -not (Install-BasicTranslation)) { $ok = $false }

    $modelos = Join-Path $paths.TranslateDir 'modelos'
    $tenia18 = Test-Path -LiteralPath (Join-Path $modelos 'Hy-MT2-1.8B-Q4_K_M.gguf')
    $tenia7 = Test-Path -LiteralPath (Join-Path $modelos 'Hy-MT2-7B-Q4_K_M.gguf')

    # Con el 7B ya instalado y sin el 1.8B, es que no se quiso el 1.8B. Y
    # llama.cpp sin ningun modelo es una descarga que se cancelo: no se sigue.
    if ($TranslationHigh -or $tenia18 -or ($Translation7B -and -not $tenia7)) {
        if (-not (Install-HighTranslation)) { $ok = $false }
    }
    if ($Translation7B -or $tenia7) {
        if (-not (Install-7BTranslation)) { $ok = $false }
    }
    return $ok
}

# --------------------------------------------------------------------------
# Diccionario del panel (docs\adr\0017-diccionario-en-el-panel.md).
# --------------------------------------------------------------------------
$dictionaryCatalog = Read-PowerShellDataFile -Path (Join-Path $paths.ConfigDir 'idiomas.psd1')

function Install-DictionaryItem {
    # Baja (o copia de -LocalSource) una pieza del diccionario y la instala
    # con Install-DictionaryPiece, que comprueba el sha256 antes de extraer:
    # lo que no coincide no se instala.
    param([hashtable]$Item)

    $nombre = ([Uri]$Item.Url).Segments[-1]
    if ((Test-DictionaryPiece -Piece $Item -DictionaryDir $paths.DictionaryDir) -and -not $Force -and
        -not ($script:comprobar -and (Test-ComponentSums -Dir $paths.DictionaryDir -Item $Item.Destino) -eq 'mal')) {
        Write-Host ("    {0} ya estaba" -f $nombre) -ForegroundColor DarkGray
        return
    }

    if ($script:comprobar) { $script:reparados++ }
    Assert-FreeSpace -Bytes ([long]$Item.Bytes)
    $trabajo = Join-Path $paths.DictionaryDir ('_descarga_' + $DownloadId + '_' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $trabajo -Force | Out-Null
    try {
        $bajado = Join-Path $trabajo $nombre
        Get-RemoteFile -Url $Item.Url -Destination $bajado
        Write-Host '    comprobando el sha256 y descomprimiendo' -ForegroundColor Gray
        Install-DictionaryPiece -ZipPath $bajado -Piece $Item -DictionaryDir $paths.DictionaryDir -DownloadId $DownloadId
        Save-ComponentSums -Dir $paths.DictionaryDir -Item $Item.Destino
        Write-Host ("    {0} instalado en diccionario\{1}" -f $nombre, $Item.Destino) -ForegroundColor DarkGray
    } finally {
        if (Test-Path -LiteralPath $trabajo) { Remove-Item -LiteralPath $trabajo -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Remove-LanguageDictionary {
    # Los diccionarios de ese idioma (los pares con el) y sus indices
    # inversos. El ingles y el espanol siguen.
    param([string]$Lang)

    if ($Lang -eq 'es' -or $Lang -eq 'en' -or -not (Test-Path -LiteralPath $paths.DictionaryDir)) { return }
    $catalogo = Read-PowerShellDataFile -Path (Join-Path $paths.ConfigDir 'idiomas.psd1')
    $delIdioma = { param($par) (([string]$par) -split '-') -contains $Lang }
    foreach ($p in @(Get-DictionaryPieces -Catalog $catalogo | Where-Object { $_.Pair -and (& $delIdioma $_.Pair) })) {
        $carpeta = Join-Path $paths.DictionaryDir $p.Destino
        if (Test-Path -LiteralPath $carpeta) {
            Remove-Item -LiteralPath $carpeta -Recurse -Force
            Write-Host ("    diccionario {0} borrado" -f $p.Pair) -ForegroundColor DarkGray
        }
    }
    foreach ($i in @(Get-DictionaryReverseIndexes -Catalog $catalogo -DictionaryDir $paths.DictionaryDir | Where-Object { & $delIdioma $_.Pair })) {
        foreach ($f in @(Get-ChildItem -LiteralPath (Split-Path -Parent $i.Path) -Filter ($i.Pair + '.*') -File -ErrorAction SilentlyContinue)) {
            Remove-Item -LiteralPath $f.FullName -Force
        }
    }
}

function Install-Dictionary {
    # Cada pieza por su lado: si una falla, las otras se instalan igual. Al
    # final, los indices inversos cuyo diccionario de origen quedo instalado.
    # Devuelve $true si quedo todo. Langs: los idiomas (es y en van siempre,
    # como antes aun sin las voces en ingles).
    param([string[]]$Langs = @())

    $idiomas = @(@('es', 'en') + @($Langs) | Where-Object { $_ } | Select-Object -Unique)
    Write-Step 'Diccionario del panel (Open English WordNet, Wikcionario y WikDict)' 'diccionario'
    Write-Host '    Open English WordNet, licencia CC BY 4.0: https://en-word.net' -ForegroundColor DarkGray
    Write-Host '    Wikcionario, extraido por kaikki.org, licencia CC BY-SA 4.0: https://es.wiktionary.org' -ForegroundColor DarkGray
    Write-Host '    WikDict de Karl Bartel, con datos de Wiktionary via DBnary, licencia CC BY-SA 4.0: https://www.wikdict.com' -ForegroundColor DarkGray
    if (-not (Test-Path -LiteralPath $paths.DictionaryDir)) { New-Item -ItemType Directory -Path $paths.DictionaryDir -Force | Out-Null }

    $ok = $true
    $piezas = @(Get-DictionaryPieces -Catalog $dictionaryCatalog -Langs $idiomas)
    foreach ($p in $piezas) {
        try {
            Install-DictionaryItem -Item $p
        } catch {
            Write-Host ("    no se pudo instalar {0}: {1}" -f $p.Id, $_.Exception.Message) -ForegroundColor Yellow
            $script:ultimoFallo = $_.Exception.Message
            $ok = $false
        }
    }

    Set-SetupProgressStep -Progress $script:avance -Step 'indice'

    foreach ($i in @(Get-DictionaryReverseIndexes -Catalog $dictionaryCatalog -DictionaryDir $paths.DictionaryDir -Langs $idiomas)) {
        $origen = @($piezas | Where-Object { $_.Pair -eq $i.From })[0]
        if ($null -eq $origen -or -not (Test-DictionaryPiece -Piece $origen -DictionaryDir $paths.DictionaryDir)) {
            Write-Host ("    sin el indice inverso {0}: falta el diccionario {1}" -f $i.Pair, $i.From) -ForegroundColor Yellow
            $ok = $false
            continue
        }
        if ((Test-DictionaryReverseIndex -Index $i -Source $origen) -and -not $Force) {
            Write-Host ("    el indice inverso {0} ya estaba" -f $i.Pair) -ForegroundColor DarkGray
            continue
        }
        # Primero el ya armado del release de datos (menos de 1 MB): armarlo
        # aqui tarda 21 s en un equipo normal y 6.5 min en uno lento.
        if (Test-DictionaryReversePrebuilt -Index $i -Source $origen) {
            if (Install-DictionaryReverseDownload -Index $i -Source $origen) { continue }
        }
        Set-SetupProgressStep -Progress $script:avance -Step 'indice_armar' -Replace
        Write-Host ("    armando el indice inverso {0} con {1} (unos 20 segundos; en un equipo lento, varios minutos)" -f $i.Pair, $i.From) -ForegroundColor Gray
        try {
            $reloj = [Diagnostics.Stopwatch]::StartNew()
            $claves = Install-DictionaryReverseIndex -Index $i -Source $origen -DictionaryDir $paths.DictionaryDir
            Write-Host ("    indice inverso {0}: {1} palabras en {2:N1} s" -f $i.Pair, $claves, $reloj.Elapsed.TotalSeconds) -ForegroundColor DarkGray
        } catch {
            Write-Host ("    no se pudo armar el indice inverso {0}: {1}" -f $i.Pair, $_.Exception.Message) -ForegroundColor Yellow
            $script:ultimoFallo = $_.Exception.Message
            $ok = $false
        }
    }
    if ($ok -and (Test-Path -LiteralPath (Join-Path $paths.DictionaryDir 'inverso'))) { Save-ComponentSums -Dir $paths.DictionaryDir -Item 'inverso' }
    return $ok
}

function Install-DictionaryReverseDownload {
    # Baja el indice ya armado y lo instala (Install-DictionaryReverseIndexFile
    # comprueba el sha256). Devuelve $false si algo falla: entonces se arma aqui.
    param([hashtable]$Index, [hashtable]$Source)

    $nombre = ([Uri]$Index.Prebuilt.Url).Segments[-1]
    $trabajo = Join-Path $paths.DictionaryDir ('_descarga_' + $DownloadId + '_' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $trabajo -Force | Out-Null
    try {
        $bajado = Join-Path $trabajo $nombre
        Get-RemoteFile -Url $Index.Prebuilt.Url -Destination $bajado
        Write-Host '    comprobando el sha256 y descomprimiendo' -ForegroundColor Gray
        $claves = Install-DictionaryReverseIndexFile -Index $Index -Source $Source -GzPath $bajado
        Write-Host ("    indice inverso {0} instalado ya armado: {1} palabras" -f $Index.Pair, $claves) -ForegroundColor DarkGray
        return $true
    } catch {
        Write-Host ("    no se pudo usar el indice inverso ya armado ({0}); se arma en este equipo" -f $_.Exception.Message) -ForegroundColor Yellow
        return $false
    } finally {
        if (Test-Path -LiteralPath $trabajo) { Remove-Item -LiteralPath $trabajo -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

# --------------------------------------------------------------------------
# Una pieza (Ajustes, "Descargas y reparacion").
# --------------------------------------------------------------------------
function Install-SetupVoices {
    # Piper, la voz de cada idioma activo (el espanol primero) y su prueba.
    # Visual C++ va primero: si falta, Windows pide permiso, y tras bajar las
    # voces quien instala ya no suele estar delante y el permiso caduca.
    Write-Step 'Visual C++ (lo que necesita Piper para arrancar)' 'vcredist'
    Install-VcRuntime
    Write-Step 'Motor Piper' 'motor'
    Install-Piper
    foreach ($lang in @($planIdiomas.Install)) {
        Write-Step (Get-LanguageStepTitle -Lang $lang) ('voz_' + $lang)
        if ($lang -eq 'en') { Write-Host '    sin esta voz, el texto en ingles se lee con acento espanol' -ForegroundColor DarkGray }
        Install-Voice -Name (Get-SetupVoiceName -Lang $lang)
    }

    Write-Step 'Prueba de funcionamiento' 'prueba'
    if (-not (Test-Installation) -and -not (Repair-PiperEngine)) { throw (Get-VoiceTestFailureText) }
}

function Save-SetupOptions {
    param([hashtable]$Wanted = @{})
    [IO.File]::WriteAllText($archivoOpciones, (Get-SetupOptionsText -Paths $paths -Wanted $Wanted))
}

function Install-SetupComponent {
    param([string]$Id)
    $ok = switch ($Id) {
        'voices'     { Install-SetupVoices; return }
        'basic'      { Install-BasicTranslation }
        'high'       { Install-HighTranslation }
        '7b'         { Install-7BTranslation }
        'dictionary' { Install-Dictionary -Langs $planIdiomas.Active }
        'kokoro'     { Install-Kokoro -Keep }
        default      { throw ("No conozco la pieza '{0}'." -f $Id) }
    }
    if (-not $ok) { throw $(if ($script:ultimoFallo) { $script:ultimoFallo } else { 'no se pudo instalar' }) }
    Save-SetupOptions -Wanted @{ $Id = $true }
}

function Remove-SetupComponent {
    # A la Papelera. Las voces no se quitan asi: sin ellas no se lee nada.
    param([string]$Id)
    if ($Id -notin 'basic', 'high', '7b', 'dictionary', 'kokoro') { throw ("La pieza '{0}' no se puede quitar." -f $Id) }
    Write-Step ('Quitar {0}' -f $Id) 'quitar'
    if ($Id -notin 'dictionary', 'kokoro') { Stop-TranslatorsInUse }
    Remove-ToRecycleBin -Path (Get-ComponentPaths -Id $Id -Paths $paths)
    Save-SetupOptions -Wanted @{ $Id = $false }
}

function Test-ExtractedPieces {
    # Lo extraido que se instalo antes de que se anotaran las sumas (1.7.0):
    # se prueba que funcione y se anotan; si no funciona, se baja otra vez.
    param([string]$Dir, [string[]]$Items, [scriptblock]$Works, [scriptblock]$Reinstall)

    $sin = @($Items | Where-Object { (Test-Path -LiteralPath (Join-Path $Dir $_)) -and (Test-ComponentSums -Dir $Dir -Item $_) -eq 'sin' })
    if ($sin.Count -eq 0) { return }
    if (-not (& $Works)) {
        $script:Force = [switch]$true
        try { if (-not (& $Reinstall)) { throw $script:ultimoFallo } } finally { $script:Force = [switch]$false }
        return
    }
    foreach ($i in $sin) { Save-ComponentSums -Dir $Dir -Item $i }
}

function Repair-SetupComponents {
    # Todo lo instalado, archivo por archivo. Lo que no esta, no se baja.
    $script:comprobar = $true
    $hay = { param($id) @(Get-ComponentPaths -Id $id -Paths $paths).Count -gt 0 }
    $fallos = New-Object System.Collections.Generic.List[string]
    $porExtraer = { param($lista) @($lista | Where-Object { $_.Tipo -eq 'gz' -or $_.Tipo -eq 'zip' } | ForEach-Object { $_.Destino }) }

    try { Install-SetupVoices } catch { $fallos.Add($_.Exception.Message) }
    $conModelo = @{ high = (Test-Path -LiteralPath (Join-Path $paths.TranslateDir 'modelos\Hy-MT2-1.8B-Q4_K_M.gguf')); '7b' = (Test-Path -LiteralPath (Join-Path $paths.TranslateDir 'modelos\Hy-MT2-7B-Q4_K_M.gguf')) }
    if ((Test-KokoroInstalled -Dir $paths.KokoroDir) -and -not (Install-Kokoro -Keep)) { $fallos.Add([string]$script:ultimoFallo) }
    if (& $hay 'basic') {
        # La prueba de Install-BasicTranslation ya dice si funciona: si falla
        # con las sumas sin anotar, se baja entera.
        $bien = Install-BasicTranslation
        $items = & $porExtraer $translateCatalog.Basica
        try { Test-ExtractedPieces -Dir $paths.TranslateDir -Items $items -Works { $bien } -Reinstall { $script:bienAhora = Install-BasicTranslation; $script:bienAhora } } catch { $bien = $false }
        if (-not $bien -and -not $script:bienAhora) { $fallos.Add([string]$script:ultimoFallo) }
    }
    foreach ($id in 'high', '7b') {
        if (-not $conModelo[$id]) { continue }
        $instalar = $(if ($id -eq 'high') { { Install-HighTranslation } } else { { Install-7BTranslation } })
        if (-not (& $instalar)) { $fallos.Add([string]$script:ultimoFallo); continue }
        try {
            Test-ExtractedPieces -Dir $paths.TranslateDir -Items (& $porExtraer $translateCatalog.Alta) -Reinstall $instalar -Works {
                try { $null = & (Join-Path $paths.TranslateDir 'llama\llama-server.exe') --version 2>&1; $LASTEXITCODE -eq 0 } catch { $false }
            }
        } catch { $fallos.Add($_.Exception.Message) }
    }
    if (& $hay 'dictionary') {
        $instalar = { Install-Dictionary -Langs $planIdiomas.Active }
        # Un indice inverso danado se vuelve a armar (o a bajar) entero.
        if ((Test-ComponentSums -Dir $paths.DictionaryDir -Item 'inverso') -eq 'mal') {
            Remove-Item -LiteralPath (Join-Path $paths.DictionaryDir 'inverso') -Recurse -Force
            $script:reparados++
        }
        if (-not (& $instalar)) { $fallos.Add([string]$script:ultimoFallo) }
        $piezas = @(Get-DictionaryPieces -Catalog $dictionaryCatalog -Langs (@(@('es', 'en') + @($planIdiomas.Active)) | Select-Object -Unique))
        try {
            Test-ExtractedPieces -Dir $paths.DictionaryDir -Items @($piezas | ForEach-Object { $_.Destino }) -Reinstall $instalar -Works {
                try { $null -ne (Open-DictionarySources -Catalog $dictionaryCatalog -DictionaryDir $paths.DictionaryDir -FormsDir (Join-Path $paths.ConfigDir 'idiomas')) } catch { $false }
            }
        } catch { $fallos.Add($_.Exception.Message) }
    }
    Write-Host ("    piezas reparadas: {0}" -f $script:reparados) -ForegroundColor Green
    if ($fallos.Count) { throw ($fallos -join ' / ') }
}

# Lo que se ve aqui queda tambien en un archivo, para poder ver despues que fallo
# (por ejemplo, en el equipo de otra persona).
if (-not (Test-Path -LiteralPath $paths.RuntimeDir)) {
    New-Item -ItemType Directory -Path $paths.RuntimeDir -Force | Out-Null
}
$logFile = Join-Path $paths.RuntimeDir 'setup.log'
[void](Invoke-LogRotation -Path $logFile -MaxBytes 524288)
$transcript = $false
try { Start-Transcript -Path $logFile -Append -Force | Out-Null; $transcript = $true } catch { }

$exitCode = 0
try {
    Write-Host 'Yomika-Voice - instalacion' -ForegroundColor White
    Write-Host ("Carpeta destino: {0}" -f $paths.BaseDir) -ForegroundColor Gray
    if ($errorDeIdiomas) { throw $errorDeIdiomas }

    if ($planIdiomas.Mode -eq 'remove') {
        Remove-SetupLanguage -Lang $planIdiomas.Remove
    } elseif ($planIdiomas.Mode -eq 'add') {
        Add-SetupLanguage -Lang $planIdiomas.Install[0]
        if ($script:idiomaSinTraduccion) {
            $exitCode = 2
            Write-Host ''
            Write-Host 'El idioma se lee, pero su traduccion no se pudo instalar (arriba esta el motivo).' -ForegroundColor Yellow
        }
        if ($script:idiomaSinDiccionario) {
            $exitCode = 2
            Write-Host ''
            Write-Host 'El idioma se lee, pero su diccionario no se pudo instalar (arriba esta el motivo).' -ForegroundColor Yellow
        }
    } elseif ($Component) {
        Install-SetupComponent -Id $Component
    } elseif ($RemoveComponent) {
        Remove-SetupComponent -Id $RemoveComponent
    } elseif ($Repair) {
        Repair-SetupComponents
    } elseif ($AddQwenVoice) {
        Add-SetupQwenVoice -Lang $AddQwenVoice
    } elseif ($ImportVoice) {
        Add-SetupImportedVoice -Path $ImportVoice
    } elseif ($NewVoice) {
        Add-SetupOwnVoice -Lang $NewVoice -Recording $Recording -Title $VoiceTitle -BaseModel $BaseModel
    } elseif ($AddVoice) {
        # Solo esa voz, medida (el boton "Usar la voz mas rapida" de Ajustes).
        Write-Step ("Voz {0}" -f $AddVoice) 'voz_rapida'
        if (-not $voiceCatalog.ContainsKey($AddVoice)) { throw ("No conozco la voz '{0}'." -f $AddVoice) }
        Install-Voice -Name $AddVoice
        $medida = Test-VoiceSpeed -Name $AddVoice -Model (Join-Path $paths.VoicesDir ($AddVoice + '.onnx')) -Lang (Get-VoiceLang -Name $AddVoice)
        if (-not $medida.Ok) {
            Set-VoiceTestFailure -Voice $AddVoice -Result $medida
            throw ("La voz {0} no genero audio: {1}" -f $AddVoice, (Get-PiperFailureText -Result $medida))
        }
    } elseif (-not $OnlyTranslation -and -not $OnlyDictionary) {
        $idiomaApp = Get-UiLanguageToSave -Settings $settings -UserSettings (Get-UserSettings -Paths $paths) -UiLanguage $UiLanguage
        if ($idiomaApp) {
            if (-not (Test-Path -LiteralPath $paths.RuntimeDir)) { New-Item -ItemType Directory -Path $paths.RuntimeDir -Force | Out-Null }
            Save-UserSetting -Paths $paths -Name 'Language' -Value $idiomaApp
        }

        # Con -Languages, los idiomas se guardan antes de bajar sus voces: si
        # una descarga falla, "Instalar o reparar las voces" la completa.
        if ($planIdiomas.Save) { Save-ActiveLanguages -Active $planIdiomas.Active }

        Install-SetupVoices
        # Con Piper ya probado: si Kokoro falla, la lectura funciona igual.
        if ($Kokoro -and -not (Install-Kokoro)) { $exitCode = 2 }
    }

    # La traduccion va despues de las voces: si falla, la lectura funciona.
    if (-not $SkipTranslation -and -not $OnlyDictionary) {
        if (-not (Install-Translation)) {
            $exitCode = 2
            Write-Host ''
            Write-Host 'La lectura funciona, pero alguna parte de la traduccion no se pudo instalar (arriba esta el motivo).' -ForegroundColor Yellow
            Write-Host 'Se puede reintentar: menu Inicio, "Instalar o reparar las voces", o .\setup.ps1' -ForegroundColor Yellow
        }
    }

    # El diccionario, al final: si falla, la lectura y la traduccion funcionan.
    if (-not $SkipDictionary -and -not $OnlyTranslation) {
        if (-not (Install-Dictionary -Langs $planIdiomas.Active)) {
            $exitCode = 2
            Write-Host ''
            Write-Host 'La lectura funciona, pero alguna parte del diccionario no se pudo instalar (arriba esta el motivo).' -ForegroundColor Yellow
            Write-Host 'Se puede reintentar: menu Inicio, "Instalar o reparar las voces", o .\setup.ps1' -ForegroundColor Yellow
        }
    }

    Write-Host ''
    Write-Host 'Todo listo.' -ForegroundColor Green
    if (-not $NoStartupPrompt) {
        # A mano, desde el repositorio: el instalador crea los suyos.
        try {
            $accesos = @(New-AppShortcuts -Root $PSScriptRoot -IconPath (Join-Path $PSScriptRoot 'iconos\yomika-voice.ico') -Folders ([Environment]::GetFolderPath('Desktop')), ([Environment]::GetFolderPath('Programs')))
            if ($accesos.Count -gt 0) { Write-Host '    "Yomika-Voice" quedo en el escritorio y en el menu Inicio.' -ForegroundColor Gray }
        } catch { Write-Host ('    no se pudo crear el acceso directo: {0}' -f $_.Exception.Message) -ForegroundColor Yellow }
        Write-Host ''
        Write-Host 'Siguiente paso:' -ForegroundColor White
        Write-Host '  .\install_startup.ps1     deja los atajos activos al iniciar Windows'
        Write-Host ''
        Write-Host 'O pruebalo ahora mismo:'
        Write-Host '  .\read_aloud.ps1 -InputText "Hola, ya quedo funcionando."'
    }
} catch {
    $exitCode = 1
    $script:ultimoFallo = $_.Exception.Message
    Write-Host ''
    Write-Host 'La instalacion quedo incompleta:' -ForegroundColor Red
    Write-Host ('  ' + $_.Exception.Message) -ForegroundColor Red
    Write-Host ''
    Write-Host 'Se puede reintentar: menu Inicio, "Instalar o reparar las voces", o .\setup.ps1' -ForegroundColor Yellow
    Write-Host ("El detalle queda en {0}" -f $logFile) -ForegroundColor Yellow
} finally {
    if ($transcript) { try { Stop-Transcript | Out-Null } catch { } }
}

# La pagina del instalador termina con esto: el codigo y, si algo fallo, el
# ultimo motivo, para decirlo en el aviso.
Complete-SetupProgress -Progress $script:avance -Code $exitCode -ErrorText $(if ($exitCode -ne 0) { $script:ultimoFallo } else { '' }) `
    -Fields $(if ($exitCode -eq 1) { $script:falloPrueba } elseif ($Repair) { @{ reparados = $script:reparados } } else { @{} })

if ($exitCode -ne 0 -and $PauseOnError) {
    Write-Host ''
    [void](Read-Host 'Pulsa Enter para cerrar esta ventana')
}
exit $exitCode
