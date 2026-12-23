#
# read_aloud_daemon.ps1
# Proceso residente: mantiene Piper cargado en memoria, escucha ordenes por una
# tuberia con nombre y muestra el reproductor flotante.
#
# No se ejecuta a mano en el uso diario. read_aloud.ps1 lo arranca solo la
# primera vez, o lo arranca Windows al iniciar sesion si instalaste el arranque
# automatico con install_startup.ps1.
#
# Para verlo trabajar mientras depuras:
#   .\read_aloud_daemon.ps1 -Verbose

[CmdletBinding()]
param(
    [switch]$NoWarmup,
    # Lo usa el panel de ajustes para reiniciar el lector: el proceso nuevo
    # espera a que termine el viejo, que todavia tiene la instancia unica.
    [int]$EsperarA = 0
)

$ErrorActionPreference = 'Stop'

# Lo heredan los motores que abre: ninguno manda telemetria de ONNX Runtime.
$env:ORT_DISABLE_TELEMETRY = '1'

. (Join-Path $PSScriptRoot 'lib\ReadAloud.Core.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Languages.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Text.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Translate.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Player.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Profiles.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Reading.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Dictionary.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Voices.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.VoiceModels.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Cache.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Events.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Hotkeys.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Update.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Theme.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Strings.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Components.ps1')
. (Join-Path $PSScriptRoot 'lib\ReadAloud.SettingsDownloads.ps1')

# powershell.exe se declara para un .NET anterior al 4.7.1 y WPF arranca con la
# accesibilidad de entonces, que no sabe avisar de un texto que cambia
# (Enable-LiveRegion). Hay que decirlo antes de cargarla; solo toca este proceso.
[AppContext]::SetSwitch('Switch.UseLegacyAccessibilityFeatures', $false)
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

$paths = Get-ReadAloudPaths
$atajosMigrados = New-Object System.Collections.Generic.List[string]
$settings = Get-ReadAloudSettings -Paths $paths -Migrados $atajosMigrados
$script:idiomaInterfaz = Resolve-UiLanguage -Setting ([string]$settings.Language)
Set-UiLanguage $script:idiomaInterfaz

# --------------------------------------------------------------------------
# Una sola instancia. Sin esto, dos daemons pelean por la tuberia y el audio
# se escucha duplicado, que es justo el sintoma que se quiere eliminar.
# --------------------------------------------------------------------------
if ($EsperarA -gt 0) {
    try { Wait-Process -Id $EsperarA -Timeout 20 -ErrorAction Stop } catch { }
}

$mutexCreated = $false
$mutex = New-Object Threading.Mutex($true, 'Global\read_aloud_daemon_v2', [ref]$mutexCreated)
if (-not $mutexCreated) {
    Write-Verbose 'Ya hay un proceso residente activo. Salgo.'
    # Si el que esta abierto es de otra carpeta (otra copia, otra
    # instalacion), se avisa: si no, tras actualizar se sigue viendo la
    # version anterior sin saber por que. Si es de esta carpeta, nada.
    $otra = ''
    try {
        $lineas = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" -ErrorAction Stop |
            Where-Object { $_.ProcessId -ne $PID } | ForEach-Object { $_.CommandLine })
        $otra = Find-OtherReaderRoot -Root $paths.Root -CommandLines $lineas
    } catch { }
    if ($otra) {
        try {
            if (-not (Test-Path -LiteralPath $paths.RuntimeDir)) { New-Item -ItemType Directory -Path $paths.RuntimeDir -Force | Out-Null }
            Add-Content -LiteralPath $paths.LogFile -Value ('{0}  No arranca: ya hay otro Yomika-Voice abierto, de otra carpeta: {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $otra) -Encoding UTF8
        } catch { }
        $texto = (T 'Ya hay otro Yomika-Voice abierto, de otra carpeta: {0}. Por eso se sigue viendo esa version. Cierralo (su icono junto al reloj, Salir de Yomika-Voice) y vuelve a abrir Yomika-Voice.') -f $otra
        try { [void][Windows.Forms.MessageBox]::Show($texto, 'Yomika-Voice', [Windows.Forms.MessageBoxButtons]::OK, [Windows.Forms.MessageBoxIcon]::Warning) } catch { }
    }
    exit 0
}

foreach ($dir in @($paths.RuntimeDir, $paths.TmpDir)) {
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
}

# Los registros no crecen sin fin: el viejo pasa a .1 al pasar de 1 MB.
[void](Invoke-LogRotation -Path $paths.LogFile)
[void](Invoke-LogRotation -Path (Join-Path $paths.RuntimeDir 'qwen.log') -MaxBytes 2097152)

function Write-DaemonLog {
    param([string]$Message)

    $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Write-Verbose $line

    # El log nunca debe tumbar la lectura (Add-LogLine no lanza).
    [void](Add-LogLine -Path $paths.LogFile -Line $line)
}

# --------------------------------------------------------------------------
# Registro de eventos (lib\ReadAloud.Events.ps1, ajustes EventLog*). Lo escribe
# solo este hilo: Write-Event guarda el evento con su hora y el pulso los
# escribe todos juntos despues de arrancar el audio que llego, para no
# retrasarlo. El hilo de sintesis deja los suyos en $sync.Events.
# --------------------------------------------------------------------------
$script:eventLog = [bool]$settings.EventLog
$script:eventText = [bool]$settings.EventLogText
$script:pendingEvents = New-Object System.Collections.Generic.List[object]
# Por donde llego la orden que se esta atendiendo: 'raton' (un boton, la
# barra o el panel de texto), 'atajo' o 'tuberia' (read_aloud.ps1).
$script:origenAccion = 'raton'

function Write-Event {
    param([string]$Type, [System.Collections.IDictionary]$Data)
    if (-not $script:eventLog) { return }
    $script:pendingEvents.Add(@{ Type = $Type; Data = $Data; Now = Get-Date })
}

function Write-PendingEventLog {
    $evento = $null
    while ($sync.Events.TryDequeue([ref]$evento)) { $script:pendingEvents.Add($evento) }
    if ($script:pendingEvents.Count -eq 0) { return }
    # Un evento que no se pueda convertir se pierde solo; los demas se escriben.
    $lineas = foreach ($e in $script:pendingEvents) {
        try { ConvertTo-EventLine -Type $e.Type -Data $e.Data -Now $e.Now } catch { }
    }
    $script:pendingEvents.Clear()
    if ($lineas) { [void](Write-EventLine -Path (Get-EventLogPath -RuntimeDir $paths.RuntimeDir) -Line (@($lineas) -join "`n")) }
}

if ($script:eventLog) {
    [void](Remove-OldEventLog -RuntimeDir $paths.RuntimeDir -KeepMonths ([int]$settings.EventLogMonths))
}

function Get-ConfiguredPauses {
    # Las pausas estructurales salen de los ajustes, con los valores por
    # defecto de la libreria como red de seguridad.
    $pausas = Get-DefaultPauses

    foreach ($par in @(
        @{ Clave = 'Paragraph';     Ajuste = 'PauseParagraph' }
        @{ Clave = 'BeforeHeading'; Ajuste = 'PauseBeforeHeading' }
        @{ Clave = 'AfterHeading';  Ajuste = 'PauseAfterHeading' }
        @{ Clave = 'TableRow';      Ajuste = 'PauseTableRow' }
    )) {
        if ($settings.ContainsKey($par.Ajuste)) {
            $pausas[$par.Clave] = [double]$settings[$par.Ajuste]
        }
    }

    return $pausas
}

$purged = Clear-OldTempAudio -TmpDir $paths.TmpDir -MaxAgeHours $settings.MaxTmpAgeHours
# El audio guardado de cada frase (ADR 0016) vive en tmp\cache, que la
# limpieza de arriba no toca: caduca por minutos sin usarse y tiene un tope.
$audioCacheBytes = [long]([double]$settings.AudioCacheMB * 1MB)
$purgedCache = Clear-AudioCache -CacheDir $paths.AudioCacheDir -Minutes ([double]$settings.AudioCacheMinutes) -MaxBytes $audioCacheBytes
Write-DaemonLog "Inicio. Temporales eliminados: $purged; audio guardado caducado: $purgedCache"

# Los idiomas que se detectan al leer (ADR 0018): el espanol y el ingles hasta
# saber que voces hay (Set-ReaderLanguages, mas abajo).
$script:idiomasLectura = @('es', 'en')

function Update-SpeechDictionary {
    Initialize-SpeechTerms -Paths $paths -Languages $script:idiomasLectura
}
Update-SpeechDictionary

# La expresion regular del diccionario se compila la primera vez que se usa, y
# esa compilacion tardaba cerca de medio segundo justo en la primera lectura
# del dia. Ejercerla aqui la paga por adelantado.
[void](Expand-EnglishTerms -Text 'deploy cache pull request')

function Show-ForegroundMessage {
    # Un cuadro de aviso que se ve aunque el proceso no tenga ventanas: este
    # proceso arranca oculto, y un MessageBox sin dueno puede quedar detras de
    # las demas ventanas sin que nadie lo vea. Se le da un dueno invisible que
    # esta por encima de todo.
    param([string]$Text, [string]$Buttons = 'OK', [string]$Image = 'Information', [string]$Default = 'OK')

    $dueno = New-Object Windows.Window -Property @{
        Topmost = $true; WindowStyle = 'None'; ShowInTaskbar = $false; ShowActivated = $true
        Width = 1; Height = 1; Left = -10000; Top = -10000; Opacity = 0
    }
    $dueno.Show()
    try {
        return [Windows.MessageBox]::Show($dueno, $Text, 'Yomika-Voice', $Buttons, $Image, $Default)
    } finally {
        $dueno.Close()
    }
}

function Invoke-VoiceRepair {
    # Falta el motor Piper o la voz en espanol (una instalacion cuya descarga
    # fallo, o archivos borrados): se ofrece bajarlos ahora, en una ventana que
    # muestra el avance, en vez de dejar un lector que no suena y no dice por que.
    Write-DaemonLog 'Falta el motor Piper o la voz en espanol: se ofrece descargarlos.'
    $respuesta = Show-ForegroundMessage -Buttons 'YesNo' -Image 'Question' -Default 'Yes' -Text (T 'Yomika-Voice no encontro el motor de voz o la voz en espanol (unos 200 MB). Descargarlos ahora? Se abrira una ventana que muestra el avance.')
    if ($respuesta -ne 'Yes') { return $false }

    $setup = Start-Process -FilePath 'powershell.exe' -Wait -PassThru -ArgumentList @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $PSScriptRoot 'setup.ps1') + '"'),
        '-NoStartupPrompt', '-PauseOnError')
    Write-DaemonLog ('setup.ps1 termino con el codigo {0}.' -f $setup.ExitCode)
    return ($setup.ExitCode -eq 0)
}

$voiceEs = Get-VoiceModelPath -Paths $paths -Settings $settings -Lang 'es'
$voiceEn = Get-VoiceModelPath -Paths $paths -Settings $settings -Lang 'en'

if (-not (Test-PiperInstalled -Paths $paths) -or -not $voiceEs.Ready) {
    $reparado = Invoke-VoiceRepair
    $voiceEs = Get-VoiceModelPath -Paths $paths -Settings $settings -Lang 'es'
    $voiceEn = Get-VoiceModelPath -Paths $paths -Settings $settings -Lang 'en'
    if (-not $reparado -or -not (Test-PiperInstalled -Paths $paths) -or -not $voiceEs.Ready) {
        Write-DaemonLog 'Piper o la voz en espanol siguen sin estar instalados.'
        [void](Show-ForegroundMessage -Image 'Warning' -Text (T 'Yomika-Voice no puede leer sin el motor de voz y la voz en espanol. Abre Instalar o reparar las voces en el menu Inicio, o mira read_aloud_piper\runtime\setup.log.'))
        exit 1
    }
}

if (-not $voiceEs.Ready) {
    Write-DaemonLog "Falta la voz en espanol: $($voiceEs.Model)"
}
if (-not $voiceEn.Ready) {
    Write-DaemonLog "Falta la voz en ingles: $($voiceEn.Model). El texto en ingles se leera con la voz en espanol."
}

# Motor de cada idioma y, con Qwen, la carpeta de su voz (lib\ReadAloud.
# VoiceModels.ps1). Sin la voz pedida o sin una tarjeta que la mueva, se lee
# con Piper: el lector nunca debe quedarse mudo por una voz de Qwen.
$qwenVoice = Get-QwenVoice -Paths $paths -Settings $settings
$vramGB = 0.0
$ramTotalMiB = 0.0
try { Add-Type -AssemblyName Microsoft.VisualBasic; $ramTotalMiB = (New-Object Microsoft.VisualBasic.Devices.ComputerInfo).TotalPhysicalMemory / 1MB } catch { }

$procesadores = [Environment]::ProcessorCount
Update-ProfilePolicy
$engines = [hashtable]::Synchronized(@{})
$preferredQwen = @{}
$qwenDirs = [hashtable]::Synchronized(@{})
$qwenRevisions = [hashtable]::Synchronized(@{})
# Con que voz arranca el servidor de Qwen y que modelo base carga: en la
# tarjeta cabe uno solo, el de la voz del idioma principal.
$qwenStart = [hashtable]::Synchronized(@{ Dir = ''; Base = '' })

function Set-LanguageEngines {
    # Las dos tablas se cambian en su lugar: las lee el hilo de voz. es y en
    # estan siempre; los demas, solo si se leen.
    param([string[]]$Languages, [switch]$Log)

    $voces = @(Get-QwenVoiceFolders -WorkDir ([string]$settings.QwenWorkDir) -RuntimeDir $paths.RuntimeDir)
    $conQwen = Test-QwenRuntime -QwenVoice $qwenVoice
    if ($conQwen -and $script:vramGB -le 0) {
        $script:vramGB = Get-NvidiaVramGB
        # Con varias tarjetas, la voz propia y la preparacion de voces cargan en
        # la misma cuya memoria se mira: las heredan estas dos variables.
        $gpu = Get-SelectedGpu -Smi ([string](Get-Command 'nvidia-smi' -ErrorAction SilentlyContinue).Source)
        if ($null -ne $gpu -and $gpu.Count -gt 1) {
            $env:CUDA_DEVICE_ORDER = 'PCI_BUS_ID'
            $env:CUDA_VISIBLE_DEVICES = $gpu.Uuid
            Write-DaemonLog ('Hay {0} tarjetas NVIDIA: se usa {1}.' -f $gpu.Count, $gpu.Name)
        }
    }
    $todos = @(@('es', 'en') + @($Languages) | Where-Object { $_ } | Select-Object -Unique)
    foreach ($l in @($engines.Keys)) {
        if ($todos -notcontains $l) { $engines.Remove($l); $qwenDirs.Remove($l) }
    }
    $principal = ([string]$settings.MainLanguage).ToLowerInvariant()
    $orden = @(@($principal) + $todos | Where-Object { $todos -contains $_ } | Select-Object -Unique)
    $base = ''
    $inicio = ''
    foreach ($l in $orden) {
        $r = Resolve-LanguageVoice -Settings $settings -Lang $l -Voices $voces -Runtime $conQwen `
            -VramGB $script:vramGB -MinVramGB ([double]$settings.QwenMinVramGB) -Base $base
        $r = Limit-VoiceToProfile -Policy $script:perfil -Voice $r
        if ($Log -and $r.Reason) { Write-DaemonLog "Voz Qwen no disponible para '$l' ($($r.Reason)): se lee con Piper." }
        $preferredQwen[$l] = ($r.Engine -eq 'qwen' -or [bool]$r.Reason)
        $engines[$l] = $r.Engine
        if ($r.VoiceDir) {
            # El servidor conserva voces cargadas hasta el reinicio.
            if (!$qwenRevisions.ContainsKey($r.VoiceDir)) {
                $qwenRevisions[$r.VoiceDir] = Get-QwenVoiceRevision $r.VoiceDir
            }
            $qwenDirs[$l] = $r.VoiceDir
        } else { $qwenDirs.Remove($l) }
        if ($r.Engine -eq 'qwen' -and -not $base) { $base = $r.Base; $inicio = $r.VoiceDir }
    }
    $qwenStart.Base = $base
    $qwenStart.Dir = $inicio
}
Set-LanguageEngines -Languages @() -Log

# Los idiomas (ADR 0018): los activos (Languages) con su voz de Piper. Un
# idioma nuevo se detecta solo si su voz esta instalada, y siempre va con
# Piper (la voz propia existe solo en es y en). Con es y en, como en la 1.5.
$languageCatalog = $null
try {
    $languageCatalog = Import-LanguageCatalog -Path (Join-Path $paths.ConfigDir 'idiomas.psd1')
} catch {
    Write-DaemonLog ('No pude leer config\idiomas.psd1 ({0}): se lee solo en espanol e ingles.' -f $_.Exception.Message)
}

function Set-ReaderLanguages {
    # Los idiomas que se detectan al leer y sus diccionarios de pronunciacion.
    param([string[]]$Languages)
    $antes = @($script:idiomasLectura) -join ','
    Set-DetectionLanguages -Languages $Languages
    $script:idiomasLectura = @($Languages)
    if ((@($Languages) -join ',') -ne $antes) { Update-SpeechDictionary }
}

function Get-EnginesForLog {
    # Los motores para el registro: es y en primero, despues los demas.
    $m = [ordered]@{ es = $engines['es']; en = $engines['en'] }
    foreach ($k in @(@($engines.Keys) | Sort-Object)) { if (-not $m.Contains($k)) { $m[$k] = $engines[$k] } }
    return $m
}

$lectorIdiomas = Get-ReaderLanguages -Paths $paths -Settings $settings -Catalog $languageCatalog
foreach ($l in @($lectorIdiomas.Missing)) {
    Write-DaemonLog ("Falta la voz de '{0}' ({1}): no se detecta hasta instalarla (setup.ps1 -AddLanguage {0})." -f $l, $lectorIdiomas.Voices[$l].Name)
}
foreach ($l in @($lectorIdiomas.OnlyHigh)) {
    Write-DaemonLog ("'{0}' se lee solo con la voz de alta calidad y no hay una elegida: no se detecta (Ajustes, Idiomas)." -f $l)
}
Set-LanguageEngines -Languages $lectorIdiomas.Detect
Set-ReaderLanguages -Languages $lectorIdiomas.Detect
Write-DaemonLog ('Idiomas que se detectan: {0}' -f (@($lectorIdiomas.Detect) -join ', '))
Write-DaemonLog ('Motores: {0}' -f (@((Get-EnginesForLog).GetEnumerator() | ForEach-Object { '{0}={1}' -f $_.Key, $_.Value }) -join ', '))

# Rendimiento. 'rapido': la voz de Qwen se carga al arrancar y se queda
# cargada, asi cada lectura empieza en 1 o 2 s, a cambio de unos 5 GB de la
# tarjeta y 2.3 GB de RAM. 'ahorro': no se carga hasta la primera lectura, que
# espera unos 20 s, y se cierra tras SaverIdleMinutes sin leer; sin lecturas
# no ocupa nada.
$ahorro = ([string](Get-ProfileValue $script:perfil $settings 'Performance')).ToLowerInvariant() -eq 'ahorro'
if ($ahorro) { Write-DaemonLog "Rendimiento: ahorro de recursos ($($settings.SaverIdleMinutes) min sin leer)." }

Write-Event 'inicio' ([ordered]@{
    version         = Get-ReadAloudVersion -Root $paths.Root
    powershell      = $PSVersionTable.PSVersion.ToString()
    motores         = Get-EnginesForLog
    rendimiento     = [string](Get-ProfileValue $script:perfil $settings 'Performance')
    perfil          = $script:perfil.Id
    qwen_lote       = [int]$settings.QwenBatch
    qwen_caracteres = [int]$settings.QwenBatchChars
    qwen_bloques    = [bool]$settings.QwenBlocks
    vram_gb         = ConvertTo-EventNumber $vramGB 1
    silencio_s      = ConvertTo-EventNumber $settings.SentenceSilence 2
    escala          = ConvertTo-EventNumber $settings.LengthScale 2
    texto           = $script:eventText
    energia         = Get-PowerState
})

# --------------------------------------------------------------------------
# Estado compartido entre hilos.
# Generation identifica la lectura actual: cuando llega una orden nueva, sube
# el contador y todo el audio de la lectura anterior se descarta al vuelo.
# --------------------------------------------------------------------------
$sync = [hashtable]::Synchronized(@{})
$sync.Requests  = New-Object 'Collections.Concurrent.ConcurrentQueue[string]'
$sync.SynthJobs = New-Object 'Collections.Concurrent.ConcurrentQueue[object]'
$sync.SynthDone = New-Object 'Collections.Concurrent.ConcurrentQueue[object]'
# Despierta al hilo de sintesis cuando hay trabajo, para que no tenga que mirar
# la cola cada pocos milisegundos mientras no hay nada que leer.
$sync.SynthSignal = New-Object Threading.AutoResetEvent($false)
$sync.Generation = 0
# Fragmento al que el usuario salto y que aun no tiene audio: se genera primero
# (PriorityGen dice a que lectura corresponde).
$sync.Priority = -1
$sync.PriorityGen = 0
# Si ese fragmento ya se espera (un salto) o solo es el siguiente que falta.
$sync.PriorityJump = $false
# Los fragmentos que toca generar: de Floor a Limit (ReadAhead).
$sync.AheadFloor = 0
$sync.AheadLimit = 2
# El que suena o se espera, y si el disco detiene la voz: 'next', no cabe ni lo
# que toca oir; 'ahead', solo se espera con lo que va por delante; '', no.
$sync.AheadAt = 0
# Si la voz propia espera a que haya RAM para cargar (Test-QwenRam).
$sync.VoiceRamWait = $false
# Una lectura que ya sono con la voz propia no cambia a otra sin que la persona
# lo pida. VoiceWait: @{ Generation; Reason } mientras la espera, o $null.
# VoiceBasic: la lectura (y su RouteVersion) que la persona sigue con la basica.
$sync.VoiceWait = $null
$sync.VoiceBasic = ''
$sync.OwnVoiceGen = -1
$sync.DiskWait = ''
# El grupo que la voz propia esta generando: @{ Turno; Generation; Indexes }, o
# $null. Si deja de hacer falta, se cancela (Stop-UselessGroup).
$sync.SynthGroup = $null
$sync.Stopping = $false
$sync.PipeStop = New-Object Threading.ManualResetEvent($false)
$sync.ReloadSynth = $null
# Eventos del hilo de sintesis para el registro (los escribe el pulso) y la
# velocidad del reproductor, que ese hilo anota en cada grupo.
$sync.Events = New-Object 'Collections.Concurrent.ConcurrentQueue[object]'
$sync.Speed = 1.0
# Traduccion rapida (ADR 0016). El reproductor encola las ordenes en
# TranslateJobs y recibe en TranslateDone lo que va saliendo (el comienzo,
# cada parte, el final, los errores y los cambios de voz).
$sync.TranslateJobs = New-Object 'Collections.Concurrent.ConcurrentQueue[object]'
$sync.TranslateDone = New-Object 'Collections.Concurrent.ConcurrentQueue[object]'
$sync.TranslateSignal = New-Object Threading.AutoResetEvent($false)
$sync.TranslateStatus = @{}
# QwenHold: la voz propia le cede la tarjeta al traductor y no se reabre;
# QwenWake: se la devuelve. QwenProcess es el proceso de la voz propia (lo
# pone el hilo de voz). Reading: hay una lectura a medias, y la voz no vuelve
# en mitad de ella.
$sync.QwenHold = $false
# Cambia cuando la persona pide otra voz: la lectura en curso vuelve a elegir.
$sync.RouteVersion = 0
# La muestra corta de Ajustes que espera el hilo de voz (Start-VoiceSample).
$sync.SampleJob = $null
$sync.QwenWake = $false
$sync.QwenProcess = $null
$sync.QwenKey = ''
$sync.Reading = $false
# La traduccion que el reproductor esta leyendo (su Id), o 0. El hilo de
# traduccion corta una que ya no se lee.
$sync.TranslateWanted = 0

$runspaces = New-Object System.Collections.Generic.List[object]

function Start-BackgroundRunspace {
    # Name: para el registro, si al salir el hilo no termina a tiempo
    # (Stop-BackgroundRunspace).
    param(
        [string]$Name,
        [scriptblock]$Script,
        [hashtable]$Variables
    )

    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'MTA'
    $rs.ThreadOptions = 'ReuseThread'
    $rs.Open()

    foreach ($key in $Variables.Keys) {
        $rs.SessionStateProxy.SetVariable($key, $Variables[$key])
    }

    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript($Script)
    $handle = $ps.BeginInvoke()

    $runspaces.Add(@{ Name = $Name; Runspace = $rs; PowerShell = $ps; Handle = $handle })
}

# --------------------------------------------------------------------------
# Hilo 1: servidor de la tuberia con nombre.
# --------------------------------------------------------------------------
$pipeScript = {
    while (-not $sync.Stopping) {
        $server = $null
        try {
            # La tuberia es de una sola direccion: el servidor solo lee. Cuando
            # tambien respondia, habia que desconectar despues de escribir, y
            # eso descartaba la respuesta antes de que el cliente la leyera.
            # El resultado era que las ordenes se perdian de forma intermitente.
            $server = New-Object IO.Pipes.NamedPipeServerStream(
                $pipeName, [IO.Pipes.PipeDirection]::In, 4,
                [IO.Pipes.PipeTransmissionMode]::Byte, [IO.Pipes.PipeOptions]::Asynchronous, 4096, 4096)

            # La salida tiene su propia senal. No necesita conectar otra vez
            # ni que un cliente con una orden incompleta cierre la tuberia.
            $conexion = $server.WaitForConnectionAsync()
            if ([Threading.WaitHandle]::WaitAny([Threading.WaitHandle[]]@(
                $sync.PipeStop, ([IAsyncResult]$conexion).AsyncWaitHandle)) -eq 0) { break }
            $conexion.GetAwaiter().GetResult() | Out-Null

            $reader = New-Object IO.StreamReader($server, (New-Object Text.UTF8Encoding($false)))
            while (-not $sync.Stopping) {
                $lectura = $reader.ReadLineAsync()
                if ([Threading.WaitHandle]::WaitAny([Threading.WaitHandle[]]@(
                    $sync.PipeStop, ([IAsyncResult]$lectura).AsyncWaitHandle)) -eq 0) { break }
                $line = $lectura.GetAwaiter().GetResult()
                if ($null -eq $line) { break }
                if ($line.Trim() -ne '') {
                    $sync.Requests.Enqueue($line)
                    # El pulso de la ventana puede estar en su ritmo de reposo.
                    if ($sync.Dispatcher) {
                        try { [void]$sync.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Normal, $sync.WakeUi) } catch { }
                    }
                }
            }
        } catch {
            Start-Sleep -Milliseconds 50
        } finally {
            if ($server) {
                try { if ($server.IsConnected) { $server.Disconnect() } } catch { }
                $server.Dispose()
            }
        }
    }
}

Start-BackgroundRunspace -Name 'tuberia' -Script $pipeScript -Variables @{
    sync = $sync
    pipeName = $paths.PipeName
}

# --------------------------------------------------------------------------
# Hilo 2: sintesis. Mantiene un proceso Piper vivo por idioma.
# Aqui esta la diferencia de fondo con la version anterior: antes se arrancaba
# piper.exe y se cargaba el modelo de 63 MB en cada fragmento; ahora el modelo
# se carga una vez y queda residente.
#
# Con la voz Qwen hay un solo proceso para los dos idiomas (lib\servidor_qwen.py),
# que habla el mismo protocolo que Piper. En la tarjeta grafica, generar varias
# frases juntas cuesta casi lo mismo que una, asi que se le mandan en grupo
# las que ya esten en cola: las dos primeras juntas, y despues grupos de hasta
# QwenBatch mientras ya hay audio sonando.
# --------------------------------------------------------------------------
$synthScript = {
    # El orden de generacion y el tope de los grupos viven en la biblioteca del
    # reproductor, que se prueba con Pester. El audio guardado y el registro
    # de eventos, en las suyas.
    # Add-LogLine: el registro compartido con los demas hilos.
    . $cfg.CoreLib
    . $cfg.PlayerLib
    . $cfg.TextLib
    . $cfg.CacheLib
    . $cfg.EventsLib
    # Get-PiperArgPath: las rutas que se le pasan a piper.exe.
    . $cfg.VoicesLib

    $processes = @{}
    $cacheWatch = @{ Next = [DateTime]::UtcNow.AddSeconds(60) }
    $basicWatch = @{ Used = [DateTime]::UtcNow }
    # Con menos de 1 GB libre no se guarda audio para releer, y se borra el que hay.
    $script:discoJusto = $false
    # Por que el ultimo fragmento pedido a Qwen se lee con Piper (Get-SynthKey).
    $script:piperReason = ''
    # La voz de la lectura en curso (Set-ReadingRoute): de cual es, por que lee
    # la basica y si ya sono la propia.
    $script:rutaDe = ''
    $script:rutaBasica = ''
    $script:rutaPropia = $false

    function New-QwenProcess {
        $q = $cfg.Qwen
        # El servidor crea este archivo cuando termina de cargar; uno de una
        # vida anterior no debe hacerlo pasar por listo.
        Remove-Item -LiteralPath $q.ReadyFile -Force -ErrorAction SilentlyContinue
        # La voz con que arranca (su modelo base es el que se carga); las
        # demas llegan en cada orden.
        $voz = [string]$q.Start.Dir
        if (-not $voz) { $voz = [string]$q.VoiceDir }
        if (-not $voz -or -not (Test-Path -LiteralPath ([IO.Path]::Combine($voz, 'ajuste.json')))) { $voz = [string](@($q.Dirs.Values) | Select-Object -First 1) }
        # Cada arranque tiene su clave: el aviso de otro servidor no vale.
        $clave = [guid]::NewGuid().ToString('N')
        $qwenArgs = @(
            ('"' + $q.Script + '"')
            '--voz', ('"' + $voz + '"')
            '--hf-home', ('"' + $q.HfHome + '"')
            '--registro', ('"' + $q.Log + '"')
            '--silencio', $cfg.SentenceSilence
            '--inactivo', $q.IdleMinutes
            '--lote', $q.Batch
            '--marca', ('"' + $q.BusyFile + '"')
            '--listo', ('"' + $q.ReadyFile + '"')
            '--clave', $clave
            '--reserva', ('"' + $q.ReserveFile + '"')
            '--cancelar', ('"' + $q.CancelFile + '"')
            '--latido', ('"' + $q.BeatFile + '"')
            $(if ($q.Blocks) { '--anclas'; '"' + $q.AnchorDir + '"' })
        ) -join ' '

        $psi = New-Object Diagnostics.ProcessStartInfo
        $psi.FileName = $q.Python
        $psi.Arguments = $qwenArgs
        $psi.WorkingDirectory = (Split-Path -Parent $q.Script)
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        # Los avisos van al registro del propio servidor; una salida de error
        # redirigida que nadie lee terminaria por bloquearlo.
        $psi.RedirectStandardError = $false
        $psi.CreateNoWindow = $true
        $psi.StandardOutputEncoding = New-Object Text.UTF8Encoding($false)

        $process = [Diagnostics.Process]::Start($psi)
        $writer = New-Object IO.StreamWriter($process.StandardInput.BaseStream, (New-Object Text.UTF8Encoding($false)))
        $writer.AutoFlush = $true
        # El hilo de traduccion mira si la voz propia esta abierta, para
        # saber cuanta tarjeta ocupa y esperar a que la ceda.
        $sync.QwenKey = $clave
        $sync.QwenProcess = $process

        return @{ Process = $process; Writer = $writer; Key = $clave }
    }

    function Close-QwenForTranslation {
        # Con la prioridad Traduccion (ADR 0016), la voz propia le cede la
        # tarjeta al traductor: se le cierra la entrada, termina con el codigo
        # 0 y Restore-QwenProcess no la reabre hasta que se suelte QwenHold.
        if (-not $processes.ContainsKey('qwen')) { return }
        $lista = Test-QwenReady
        try { $processes['qwen'].Writer.Close() } catch { }
        # Mientras carga (unos 25 s) no mira su entrada, y aun no genera nada
        # que se pueda perder: se cierra ya, en vez de esperar a que termine.
        if (-not $lista) { try { $processes['qwen'].Process.Kill() } catch { } }
        $processes.Remove('qwen')
        Write-SynthLog 'La voz propia cede la tarjeta grafica al traductor: se lee con Piper hasta que vuelva.'
    }

    function Get-SynthKey {
        param([string]$Lang)
        $script:piperReason = ''
        if ($cfg.Engines[$Lang] -ne 'qwen') { return (Get-BasicKey $Lang) }
        # La voz propia le cede la tarjeta al traductor. Se cierra al empezar
        # la vuelta siguiente del bucle, nunca a mitad de un grupo.
        if ($sync.QwenHold) {
            $sync.VoiceRamWait = $false
            $script:piperReason = 'cedida_al_traductor'
            return (Get-BasicKey $Lang)
        }
        # Otro paso pesado tiene la tarjeta: se lee con Piper y, si Qwen esta
        # abierto, se le cierra la entrada para que termine y la deje.
        if (Test-GpuBusyFile -BusyFile $cfg.Qwen.BusyFile) {
            if ($processes.ContainsKey('qwen')) {
                try { $processes['qwen'].Writer.Close() } catch { }
                $processes.Remove('qwen')
                Write-SynthLog 'La tarjeta grafica esta ocupada por otro paso: se lee con Piper mientras tanto.'
            }
            $script:piperReason = 'tarjeta_ocupada'
            return (Get-BasicKey $Lang)
        }
        if (Test-QwenReady) { return 'qwen' }
        if (-not (Test-QwenRoom)) {
            $script:piperReason = $(if ($sync.VoiceRamWait) { 'ram_justa' } else { 'tarjeta_llena' })
            return (Get-BasicKey $Lang)
        }

        # La voz Qwen aun carga (de 15 a 50 s segun lo fria que este la
        # cache del disco). Se le da un margen corto desde que arranco; pasado
        # ese margen se lee con Piper en vez de dejar la lectura muda, y en
        # cuanto el servidor avisa que esta listo, los fragmentos siguientes
        # vuelven a ser de Qwen.
        $arranque = [DateTime]::Now
        try { $arranque = (Get-PiperProcess -Lang $Lang -Key 'qwen').Process.StartTime } catch { }
        $limite = $arranque.AddSeconds($cfg.Qwen.WaitSeconds)
        while ([DateTime]::Now -lt $limite -and -not $sync.Stopping) {
            if (Test-QwenReady) { return 'qwen' }
            if (-not $processes.ContainsKey('qwen') -or $processes['qwen'].Process.HasExited) { break }
            Start-Sleep -Milliseconds 100
        }
        if (Test-QwenReady) { return 'qwen' }
        Write-SynthLog 'La voz Qwen aun esta cargando: se lee con Piper hasta que termine.'
        $script:piperReason = 'qwen_cargando'
        return (Get-BasicKey $Lang)
    }

    function Test-QwenRoom {
        # Si vale la pena abrir la voz para esta lectura. Con menos de lo que
        # ocupan sus pesos (4 GB) no cabe: Windows la reparte con la RAM, deja
        # sin memoria a los demas programas y la frase tarda mas. Se lee con la
        # basica y la voz se abre sola cuando hay sitio (Restore-QwenProcess).
        # Una lectura de memoria fallida (0) no la bloquea.
        if ($processes.ContainsKey('qwen') -and -not $processes['qwen'].Process.HasExited) { return $true }
        if ([DateTime]::UtcNow -ge $qwenWatch.RoomUntil) {
            $libre = Get-NvidiaFreeGB
            $antes = $qwenWatch.Room
            $qwenWatch.Room = $libre -le 0 -or $libre -ge [Math]::Min(4.0, $cfg.Qwen.ReopenFreeGB)
            # nvidia-smi tarda unos 100 ms: no se repite en cada frase.
            $qwenWatch.RoomUntil = [DateTime]::UtcNow.AddSeconds(5)
            if ($antes -and -not $qwenWatch.Room) { Write-SynthLog ('La voz Qwen no cabe en la tarjeta grafica (quedan {0:N1} GB): se lee con la basica hasta que haya sitio.' -f $libre) }
        }
        $cabe = $qwenWatch.Room -and (Test-QwenRam)
        # Si se habia cerrado por falta de uso, esta lectura ya la pidio.
        if (-not $cabe) { $qwenWatch.LastExit = $null }
        return $cabe
    }

    function Test-QwenRam {
        # Si hay RAM para cargar la voz. Solo se mira antes de abrirla: una vez
        # cargada no se cierra por esto. Leerla no cuesta nada.
        $libre = Get-RamAvailableMiB
        $cabe = Test-RamForVoice -FreeMiB $libre -NeedMiB $cfg.Qwen.MinRamMB -Blocked ([bool]$sync.VoiceRamWait)
        if ($cabe -eq [bool]$sync.VoiceRamWait) {
            $sync.VoiceRamWait = -not $cabe
            Write-SynthLog $(if ($cabe) { 'Ya hay RAM para la voz Qwen ({0:N0} MB libres).' -f $libre } elseif ($libre -le 0) { 'No se pudo leer la RAM libre: la voz Qwen no se carga hasta saberla.' } else { 'Poca RAM libre ({0:N0} MB) para cargar la voz Qwen: se lee con la basica hasta que haya.' -f $libre })
        }
        return $cabe
    }

    function Set-ReadingRoute {
        # Otra lectura empieza sin voz decidida. Un cambio pedido por la persona
        # (RouteVersion) la vuelve a elegir, pero si ya sono la propia y sigue
        # elegida, se la espera igual.
        param($Job)
        $ruta = '{0}/{1}' -f $Job.Generation, $sync.RouteVersion
        if ($script:rutaDe -eq $ruta) { return }
        if (-not $script:rutaDe.StartsWith('{0}/' -f $Job.Generation)) { $script:rutaPropia = $false }
        # El audio guardado de la voz propia tambien cuenta como que ya sono.
        if ($sync.OwnVoiceGen -eq $Job.Generation) { $script:rutaPropia = $true }
        $script:rutaDe = $ruta
        $script:rutaBasica = ''
    }

    function Get-VoiceWait {
        # Por que espera una lectura que ya sono con la voz propia ('' si no
        # espera). Mientras, la voz se vuelve a abrir en cuanto se puede. No
        # espera si la persona eligio seguir con la basica o cambio de voz.
        param($Job)
        if ($null -eq $Job -or $Job.Index -lt 0 -or $Job.Generation -ne $sync.Generation) { return '' }
        Set-ReadingRoute -Job $Job
        if ($script:rutaBasica -or -not $script:rutaPropia -or $cfg.Engines[$Job.Lang] -ne 'qwen') { return '' }
        if ($sync.VoiceBasic -eq $script:rutaDe) { $script:rutaBasica = 'elegida'; return '' }
        if ($sync.QwenHold) { return 'cedida_al_traductor' }
        if (Test-GpuBusyFile -BusyFile $cfg.Qwen.BusyFile) { return 'tarjeta_ocupada' }
        if ($processes.ContainsKey('qwen')) {
            $p = $processes['qwen'].Process
            if (-not $p.HasExited) { return $(if (Test-QwenReady) { '' } else { 'qwen_cargando' }) }
            $processes.Remove('qwen')
            if ($qwenCleanExits -notcontains $p.ExitCode) { Set-VoiceBackoff }
        }
        if ([DateTime]::UtcNow -lt $qwenWatch.WaitUntil) { return 'qwen_fallo' }
        if (-not (Test-QwenRoom)) { return $(if ($sync.VoiceRamWait) { 'ram_justa' } else { 'tarjeta_llena' }) }
        try { [void](Get-PiperProcess -Lang $Job.Lang -Key 'qwen') } catch { Set-VoiceBackoff; return 'qwen_fallo' }
        return 'qwen_cargando'
    }

    function Set-VoiceBackoff {
        # Cada fallo seguido espera el doble, hasta media hora: cargarla ocupa
        # la tarjeta y la memoria.
        $qwenWatch.Failures = [Math]::Min(6, $qwenWatch.Failures + 1)
        $qwenWatch.WaitUntil = [DateTime]::UtcNow.AddSeconds(30 * [Math]::Pow(2, $qwenWatch.Failures - 1))
        Write-SynthLog ('La voz Qwen fallo; la lectura la espera y se vuelve a abrir en {0:N0} s.' -f ($qwenWatch.WaitUntil - [DateTime]::UtcNow).TotalSeconds)
    }

    function Add-BackToQueue {
        # Devuelve a la cola lo que no se genero, para que siga en su sitio.
        param($Jobs)
        $primero = -1
        foreach ($b in @($Jobs)) {
            if ($b.Generation -ne $sync.Generation) { continue }
            if ($primero -lt 0 -or $b.Index -lt $primero) { $primero = [int]$b.Index }
            $sync.SynthJobs.Enqueue($b)
        }
        # Un salto pendiente ya ordena la cola.
        if ($primero -ge 0 -and ($sync.Priority -lt 0 -or $sync.PriorityGen -ne $sync.Generation)) {
            $sync.PriorityJump = $false
            $sync.PriorityGen = $sync.Generation
            $sync.Priority = $primero
        }
    }

    function Get-ReadingKey {
        # Una lectura que empezo con la voz basica sigue con ella hasta el
        # final, aunque la voz propia termine de cargar o recupere la tarjeta:
        # cambiar de voz a mitad distrae mas. Vuelve a elegir si la persona
        # cambia un ajuste o pide la voz propia. La que ya sono con la propia
        # tampoco cambia: devuelve 'espera' (Get-VoiceWait).
        param($Job)
        if ($Job.Index -lt 0) { return (Get-SynthKey -Lang $Job.Lang) }
        Set-ReadingRoute -Job $Job
        if (-not $script:rutaBasica -and (Get-VoiceWait -Job $Job)) { return 'espera' }
        if ($script:rutaBasica) {
            $script:piperReason = $(if ($cfg.Engines[$Job.Lang] -eq 'qwen') { $script:rutaBasica } else { '' })
            return (Get-BasicKey $Job.Lang)
        }
        $key = Get-SynthKey -Lang $Job.Lang
        if ($key -ne 'qwen' -and $script:rutaPropia -and $cfg.Engines[$Job.Lang] -eq 'qwen') { return 'espera' }
        $script:rutaBasica = $script:piperReason
        return $key
    }

    function Test-QwenReady {
        if (-not $processes.ContainsKey('qwen')) { return $false }
        if ($processes['qwen'].Process.HasExited) { return $false }
        return (Test-ReadyMark -Path $cfg.Qwen.ReadyFile -Key ([string]$processes['qwen'].Key))
    }

    function Get-BatchLimit {
        # Una frase sola tarda algo mas de lo que dura; dos juntas, la mitad.
        # Si la primera fuera sola, la segunda no alcanzaria a estar lista
        # cuando la primera termina de sonar; juntas, la lectura empieza un
        # segundo despues pero sin cortes, y el grupo siguiente se genera
        # mientras suenan esas dos.
        # Si los dos primeros son cortos (menos de 150 caracteres juntos), el
        # tercero entra tambien al primer grupo (el tope es 3 y el corte lo
        # hace Test-BatchFits): con el registro de uso de diez dias, 27 esperas
        # en lugar de 81 a cambio de un segundo mas al empezar.
        param([int]$Index)
        if ($Index -lt 0) { return 1 }
        if ($Index -eq 0) { return [Math]::Min(3, $cfg.Qwen.Batch) }
        return $cfg.Qwen.Batch
    }

    function New-KokoroProcess {
        $psi = New-KokoroStartInfo -PiperDir $cfg.PiperDir -ModelDir $cfg.Kokoro.Dir -Script $cfg.Kokoro.Script -SentenceSilence $cfg.SentenceSilence
        $process = [Diagnostics.Process]::Start($psi)
        # Al salir se cierra con los de Piper si el hilo de voz no alcanzo.
        $sync.PiperProcesses['kokoro'] = $process
        $writer = New-Object IO.StreamWriter($process.StandardInput.BaseStream, (New-Object Text.UTF8Encoding($false)))
        $writer.AutoFlush = $true
        return @{ Process = $process; Writer = $writer }
    }

    function Get-BasicKey {
        # La voz sin tarjeta grafica de un idioma: un solo proceso de Kokoro
        # para todos los suyos, o el de Piper de ese idioma.
        param([string]$Lang)
        if ((Get-SynthAudioEngine -Config $cfg -Engine 'piper' -Lang $Lang) -eq 'kokoro') { return 'kokoro' }
        return $Lang
    }

    function New-PiperProcess {
        param([string]$Lang)

        $model = $cfg.Models[$Lang]
        if (-not $model) { throw "No hay voz configurada para '$Lang'." }

        $piperArgs = @(
            '--model', ('"' + (Get-PiperArgPath -Path $model -From $cfg.PiperDir) + '"')
            '--espeak_data', ('"' + (Get-PiperArgPath -Path $cfg.EspeakData -From $cfg.PiperDir) + '"')
            '--sentence_silence', $cfg.SentenceSilence
            '--length_scale', $cfg.LengthScale
            '--noise_scale', $cfg.NoiseScale
            '--noise_w', $cfg.NoiseW
            '--json-input'
            '--quiet'
        ) -join ' '

        $psi = New-Object Diagnostics.ProcessStartInfo
        $psi.FileName = $cfg.PiperExe
        $psi.Arguments = $piperArgs
        $psi.WorkingDirectory = $cfg.PiperDir
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        $psi.StandardOutputEncoding = New-Object Text.UTF8Encoding($false)

        $process = [Diagnostics.Process]::Start($psi)

        $sync.PiperProcesses[$Lang] = $process
        # Piper lee stdin como UTF-8; sin esto los acentos llegan rotos.
        $writer = New-Object IO.StreamWriter($process.StandardInput.BaseStream, (New-Object Text.UTF8Encoding($false)))
        $writer.AutoFlush = $true

        return @{ Process = $process; Writer = $writer }
    }

    function Write-SynthLog {
        param([string]$Message)
        [void](Add-LogLine -Path $cfg.LogFile -Line ('{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message))
    }

    function Send-SynthDone {
        # Engine ('qwen' o 'piper'), Group (cuantas frases iban en el grupo) y
        # GroupId (su nombre en el registro de eventos) los usan los registros
        # del reproductor.
        param($Job, [bool]$Ok, [string]$ErrorText, [string]$Engine = '', [int]$Group = 0, [string]$GroupId = '',
              [bool]$Cacheable = $true, [bool]$Substituted = $false, [string]$SentVoice = '')

        # El audio se guarda antes de avisar: despues el reproductor le pega
        # la pausa del final del bloque, que depende del lugar de la frase.
        # Va con el motor que de verdad lo genero (Qwen puede ceder a Piper).
        # Los de calentamiento (indices negativos) no se guardan.
        $c = $cfg.AudioCache
        if ($Ok -and $Job.Index -ge 0 -and (Wait-WavDuration -Path $Job.Wav -Cancel { $sync.Stopping -or $Job.Generation -ne $sync.Generation }) -le 0) {
            $Ok = $false
            $ErrorText = 'WAV vacio o incompleto'
        }
        if ($Cacheable -and !$Substituted -and $Ok -and $Job.Index -ge 0 -and [double]$c.Minutes -gt 0 -and -not $script:discoJusto) {
            try {
                $clave = Get-SynthAudioKey -Config $cfg -Engine $Engine -Lang $Job.Lang -Text (Get-EngineText -Engine $Engine -Lang $Job.Lang -Text $Job.Text) -SentVoice $SentVoice
                if ($clave) { [void](Save-AudioToCache -Wav $Job.Wav -CacheDir $c.Dir -Key $clave) }
            } catch { }
        }

        $sync.SynthDone.Enqueue(@{
            Generation = $Job.Generation
            Index      = $Job.Index
            Wav        = $Job.Wav
            Ok         = $Ok
            Error      = $ErrorText
            Engine     = $Engine
            Substituted = $Substituted
            Group      = $Group
            GroupId    = $GroupId
        })
    }

    function Get-JobMilliseconds {
        # Milisegundos desde que empezo la lectura de ese fragmento.
        param($Job)
        if ($null -eq $Job.Start) { return $null }
        return [long](([Diagnostics.Stopwatch]::GetTimestamp() - [long]$Job.Start) * 1000 / [Diagnostics.Stopwatch]::Frequency)
    }

    function Invoke-SynthBatch {
        # Manda el grupo al motor y avisa de cada fragmento que llega. Con
        # Qwen y con Kokoro, lo que falle no se da por perdido: vuelve en Batch, para que
        # se lea con Piper, y Error dice si fue el proceso entero el que fallo.
        # Con -Final, o con Piper, lo que falle se marca como fallido.
        # Info lleva, para el registro de eventos, el motor pedido, por que se
        # usa otro (Reason), el tope del grupo (Limit), si sigue a un salto
        # (Jump) y cuanto se espero a que el motor estuviera listo (WaitMs).
        param([string]$Key, $Batch, [switch]$Final, [hashtable]$Info = @{})

        $keep = ($Key -eq 'qwen' -or $Key -eq 'kokoro') -and -not $Final
        $failed = New-Object System.Collections.Generic.List[object]
        $errorText = ''
        $engineName = $(if ($Key -eq 'qwen' -or $Key -eq 'kokoro') { $Key } else { 'piper' })
        $group = $Batch.Count

        $primero = $Batch[0]
        $grupoId = '{0}-{1}' -f $primero.Generation, $primero.Index
        $fragmentos = @(foreach ($b in $Batch) { [int]$b.Index })
        $caracteres = 0
        foreach ($b in $Batch) { $caracteres += $b.Text.Length }
        $desdeInicio = Get-JobMilliseconds $primero
        $reloj = [Diagnostics.Stopwatch]::StartNew()
        $primeroMs = $null
        $medidas = $null
        $intentos = 0
        $fallidos = 0
        $abandonado = $false
        $colgado = $false
        # Cada grupo, un turno que no se repite, tampoco al reiniciar.
        $turno = $(if ($Key -eq 'qwen') { [string][DateTime]::UtcNow.Ticks } else { '' })

        # El servidor de Qwen puede haberse cerrado para dejarle la tarjeta a
        # otro programa; si paso justo al llegar esta orden, se abre de nuevo
        # y se repite una vez.
        for ($attempt = 0; $attempt -lt 2 -and $Batch.Count -gt 0; $attempt++) {
            $intentos++
            try {
                $engine = Get-PiperProcess -Lang $Batch[0].Lang -Key $Key

                if ($Key -eq 'qwen') {
                    $items = @(foreach ($b in $Batch) { @{ text = $b.Text; output_file = $b.Wav; lang = $b.Lang; grupo = $grupoId; voz = [string]$cfg.Qwen.Dirs[$b.Lang]; bloque = $b.VoiceBlock; turno = $turno } })
                    $payload = ConvertTo-Json -InputObject $items -Compress
                } else {
                    # Piper no mira el idioma; Kokoro, si.
                    $payload = @{ text = (Get-EngineText -Engine $engineName -Lang $Batch[0].Lang -Text $Batch[0].Text); output_file = $Batch[0].Wav; lang = $Batch[0].Lang } | ConvertTo-Json -Compress
                }
                if ($turno -and ($primero.Index -ge 0 -or $primero.Sample)) { $sync.SynthGroup = @{ Turno = $turno; Generation = $primero.Generation; Indexes = $fragmentos } }
                $engine.Writer.WriteLine($payload)
                $attemptMetrics = $null
                $attemptIndex = 0

                # Piper imprime la ruta del WAV cuando termina el fragmento;
                # el servidor de Qwen, una ruta por fragmento del grupo, y en
                # la primera, las medidas del grupo. Los que ya llegaron salen
                # del grupo, para no repetirlos si hay que reintentar.
                while ($Batch.Count -gt 0) {
                    $b = $Batch[0]
                    # La voz propia avisa en un archivo de cada paso que da (su
                    # python.exe es un lanzador y no gasta procesador), y puede
                    # estar cargando: se le da mas al dejar un grupo.
                    $avance = $(if ($Key -eq 'qwen') { { [IO.File]::GetLastWriteTimeUtc($cfg.Qwen.BeatFile).Ticks } }
                        else { { try { $engine.Process.Refresh(); $engine.Process.TotalProcessorTime.TotalMilliseconds } catch { 0 } } })
                    $produced = Read-EngineLine -Reader $engine.Process.StandardOutput -Seconds 120 -Progress $avance -Closing { $sync.Stopping } `
                        -Abandoned { $b.Generation -ne $sync.Generation } -AbandonedSeconds $(if ($Key -eq 'qwen') { 20 } else { 3 })
                    if ($null -eq $produced) { throw 'El motor de voz cerro la salida sin generar audio.' }
                    if ($null -eq $primeroMs) { $primeroMs = $reloj.ElapsedMilliseconds }
                    $salida = ConvertFrom-SynthOutput $produced
                    if ($null -ne $salida.Metrics) { $medidas = $salida.Metrics }
                    if ($attemptIndex -eq 0) { $attemptMetrics = $salida.Metrics }
                    $cacheable = $true
                    $substituted = $false
                    $sentVoice = ''
                    if ($Key -eq 'qwen') {
                        $sentVoice = [string]$items[$attemptIndex].voz
                        $substituted = $attemptMetrics.voz_sustituida -contains $attemptIndex
                        $cacheable = Test-QwenCacheAdmission $attemptMetrics $attemptIndex $items[$attemptIndex].voz ([string]$cfg.Qwen.Dirs[$b.Lang])
                    }
                    $attemptIndex++
                    if ($Key -eq 'qwen' -and $salida.Path -ne $b.Wav) {
                        throw 'Qwen respondio fuera de orden.'
                    }
                    $ok = (-not [string]::IsNullOrWhiteSpace($produced)) -and (Test-Path -LiteralPath $b.Wav)
                    if ($Key -eq 'qwen' -and ($attemptMetrics.cancelado -or $attemptMetrics.error)) { $ok = $false }
                    if ($ok) {
                        Send-SynthDone -Job $b -Ok $true -ErrorText '' -Engine $engineName -Group $group -GroupId $grupoId -Cacheable $cacheable -Substituted $substituted -SentVoice $sentVoice
                    } elseif ($keep) {
                        $failed.Add($b)
                    } else {
                        $fallidos++
                        Send-SynthDone -Job $b -Ok $false -ErrorText 'El motor de voz no genero el audio.' -Engine $engineName -Group $group -GroupId $grupoId
                    }
                    $Batch.RemoveAt(0)
                }
                $errorText = ''
            } catch {
                $errorText = $_.Exception.Message
                if ($processes.ContainsKey($Key)) {
                    try { $processes[$Key].Process.Kill() } catch { }
                    $processes.Remove($Key)
                }
                # Si ya es otra lectura, no se repite; y una voz propia que se
                # colgo no se vuelve a cargar con alguien esperando.
                $abandonado = $primero.Index -ge 0 -and $primero.Generation -ne $sync.Generation
                $colgado = $errorText -like '*no responde.'
                if ($colgado) { Write-SynthLog "El motor de voz ($engineName) dejo de responder y se cerro." }
                if ($abandonado -or $sync.Stopping -or ($colgado -and $Key -eq 'qwen')) { break }
            }
        }

        $sync.SynthGroup = $null
        $cancelado = $abandonado -or ($null -ne $medidas -and [bool]$medidas.cancelado)

        foreach ($b in $Batch.ToArray()) {
            if ($keep) {
                $failed.Add($b)
            } else {
                $fallidos++
                Send-SynthDone -Job $b -Ok $false -ErrorText $errorText -Engine $engineName -Group $group -GroupId $grupoId
            }
        }

        # Los fragmentos de calentamiento (indices negativos) no son de
        # ninguna lectura.
        if ($cfg.EventLog -and $primero.Index -ge 0) {
            $sync.Events.Enqueue(@{ Type = 'grupo'; Now = Get-Date; Data = [ordered]@{
                lectura      = $primero.Generation
                grupo        = $grupoId
                ms           = $desdeInicio
                motor        = $engineName
                pedido       = $Info.Requested
                motivo       = $(if ($Info.Reason) { $Info.Reason } else { $null })
                fragmentos   = $fragmentos
                tamano       = $group
                tope         = $Info.Limit
                salto        = [bool]$Info.Jump
                caracteres   = $caracteres
                velocidad    = $sync.Speed
                espera_motor_ms = $Info.WaitMs
                gen_ms       = $reloj.ElapsedMilliseconds
                primero_ms   = $primeroMs
                intentos     = $intentos
                fallidos     = $fallidos
                a_piper      = $(if ($cancelado) { 0 } else { $failed.Count })
                cancelado    = $cancelado
                error        = $(if ($errorText) { $errorText } else { $null })
                descartado   = ($primero.Generation -ne $sync.Generation)
                servidor     = $medidas
                energia      = Get-PowerState
            } })
        }
        return @{ Batch = $failed; Error = $errorText; Canceled = $cancelado; Hung = $colgado }
    }

    function Invoke-BasicVoice {
        # Un fragmento con la voz basica. Lo que Kokoro no pueda lo lee Piper;
        # si lo que fallo es su proceso, Piper sigue hasta que cambie un
        # ajuste de voz o se reinicie el lector.
        param($Job, [hashtable]$Info = @{})

        $uno = New-Object System.Collections.Generic.List[object]
        $uno.Add($Job)
        $basicWatch.Used = [DateTime]::UtcNow
        if ((Get-BasicKey $Job.Lang) -eq 'kokoro') {
            $r = Invoke-SynthBatch -Key 'kokoro' -Batch $uno -Info $Info
            # Abandonada porque ya es otra lectura: no es un fallo de Kokoro.
            if ($r.Batch.Count -eq 0 -or $r.Canceled) { return }
            if ($r.Error) {
                $cfg.Kokoro.Active = $false
                Write-SynthLog "La voz Kokoro no responde ($($r.Error)); se sigue con Piper."
            }
            $Info.Reason = 'kokoro_fallo'
            $uno.Clear()
            $uno.Add($Job)
        }
        [void](Invoke-SynthBatch -Key $Job.Lang -Batch $uno -Final -Info $Info)
    }

    function Invoke-VoiceSample {
        # La muestra corta de Ajustes, entre dos grupos. Usa lo que ya esta
        # cargado: si la voz propia no lo esta, suena la basica, y lo que se
        # abra para la muestra se cierra despues. No toca la lectura en curso.
        param($Job)
        if (-not (Test-AudioRoom -FreeMiB (Get-FreeMiB $Job.Wav) -NeedMiB 1 -Near $true)) {
            Send-SynthDone -Job $Job -Ok $false -ErrorText 'Sin espacio en el disco.'
            return
        }
        $abiertos = @($processes.Keys)
        $key = Get-BasicKey $Job.Lang
        if ($cfg.Engines[$Job.Lang] -eq 'qwen' -and -not $sync.QwenHold -and (Test-QwenReady) -and -not (Test-GpuBusyFile -BusyFile $cfg.Qwen.BusyFile)) { $key = 'qwen' }
        $uno = New-Object System.Collections.Generic.List[object]
        $uno.Add($Job)
        [void](Invoke-SynthBatch -Key $key -Batch $uno -Final)
        foreach ($k in @($processes.Keys | Where-Object { $abiertos -notcontains $_ })) {
            try { $processes[$k].Writer.Close() } catch { }
            $processes.Remove($k)
        }
    }

    function Close-IdleKokoro {
        # Con Qwen leyendo, Kokoro solo suple: tras diez minutos sin usarse
        # devuelve sus 0,8 GB de memoria.
        if (-not $processes.ContainsKey('kokoro') -or -not ($cfg.Engines.Values -contains 'qwen')) { return }
        if (([DateTime]::UtcNow - $basicWatch.Used).TotalMinutes -lt 10) { return }
        try { $processes['kokoro'].Writer.Close() } catch { }
        $processes.Remove('kokoro')
    }

    function Get-PiperProcess {
        param([string]$Lang, [string]$Key)

        $key = $Key
        if ([string]::IsNullOrEmpty($key)) { $key = Get-SynthKey -Lang $Lang }
        if ($processes.ContainsKey($key)) {
            $existing = $processes[$key]
            if (-not $existing.Process.HasExited) { return $existing }
            $processes.Remove($key)
        }
        # Si se cerro mientras le cedia la tarjeta al traductor, no se reabre:
        # lo que quede del grupo se lee con Piper.
        if ($key -eq 'qwen' -and $sync.QwenHold) { throw 'La voz propia le cedio la tarjeta al traductor.' }

        if ($key -eq 'qwen') { $created = New-QwenProcess } elseif ($key -eq 'kokoro') { $created = New-KokoroProcess } else { $created = New-PiperProcess -Lang $Lang }
        $processes[$key] = $created
        return $created
    }

    # Codigos con los que termina lib\servidor_qwen.py.
    # 0: se le cerro la entrada; 4 y 5: cedio la tarjeta; 3: --inactivo.
    $qwenIdleExit = 3
    $qwenCleanExits = @(0, 3, 4, 5)
    $qwenWatch = @{ Next = [DateTime]::UtcNow; LastExit = $null; Failures = 0; Hung = $false; Room = $true; RoomUntil = [DateTime]::MinValue; WaitUntil = [DateTime]::MinValue }

    function Reset-SynthProcesses {
        # Los ajustes de voz cambiaron: se cierran solo los procesos que lo
        # necesitan (Get-SynthReloadPlan) y se abren de nuevo con los valores
        # nuevos, sin reiniciar el lector (ni los atajos, ni el reproductor).
        # Qwen tarda de 15 a 60 s en cargar: no se toca si no hace falta.
        param($Plan)

        $cerrar = New-Object System.Collections.Generic.List[string]
        foreach ($key in @($processes.Keys)) {
            if ($key -eq 'qwen') {
                if ($Plan.Qwen -eq 'restart' -or $Plan.Qwen -eq 'stop') { $cerrar.Add($key) }
            } elseif ($Plan.Piper) {
                $cerrar.Add($key)
            }
        }
        foreach ($key in $cerrar) {
            try { $processes[$key].Writer.Close() } catch { }
            try { $processes[$key].Process.Kill() } catch { }
            $processes.Remove($key)
        }
        # Con otra voz elegida, el aviso ya no toca; con la misma, se vuelve a mirar.
        $sync.VoiceRamWait = $false
        if ($Plan.Qwen -eq 'restart' -or $Plan.Qwen -eq 'start') {
            $qwenWatch.LastExit = $null
            $qwenWatch.Failures = 0
            $qwenWatch.Next = [DateTime]::UtcNow.AddSeconds(3)
        }
        Write-SynthLog ('Ajustes de voz cambiados: Piper {0}, Qwen {1}.' -f $(if ($Plan.Piper) { 'se recarga' } else { 'sigue' }), $Plan.Qwen)
    }

    function Get-NvidiaFreeGB {
        if (-not $cfg.Qwen.Smi) { return [double]::MaxValue }
        try {
            # Solo la tarjeta en la que va a cargar.
            $gpu = Get-SelectedGpu -Smi $cfg.Qwen.Smi
            if ($null -eq $gpu) { return 0.0 }
            $mib = @(& $cfg.Qwen.Smi '-i' $gpu.Uuid '--query-gpu=memory.free' '--format=csv,noheader,nounits' 2>$null)
            if ($mib.Count -ne 1) { return 0.0 }
            return [double]($mib[0].Trim()) / 1024.0
        } catch {
            return 0.0
        }
    }

    function Restore-QwenProcess {
        # Si el servidor de Qwen cedio la tarjeta (a un paso pesado o a otro
        # programa), se vuelve a abrir en cuanto queda libre, sin esperar a la
        # proxima lectura: asi esa lectura no paga los 20 s de carga. Si
        # termino por --inactivo, se espera a la lectura, que para eso se
        # pidio. Un servidor que se cae al cargar se reintenta cada vez mas
        # espaciado, para no ocupar la tarjeta en vano.
        if (-not $cfg.Qwen.Reopen) { return }
        if (-not ($cfg.Engines.Values -contains 'qwen')) { return }
        if ($processes.ContainsKey('qwen')) {
            $current = $processes['qwen'].Process
            if (-not $current.HasExited) {
                if (([DateTime]::Now - $current.StartTime).TotalMinutes -gt 2) { $qwenWatch.Failures = 0 }
                return
            }
            $processes.Remove('qwen')
            $qwenWatch.LastExit = $current.ExitCode
            if ($qwenCleanExits -contains $current.ExitCode) {
                $qwenWatch.Failures = 0
            } else {
                $qwenWatch.Failures = [Math]::Min(6, $qwenWatch.Failures + 1)
                $qwenWatch.Next = [DateTime]::UtcNow.AddSeconds(30 * [Math]::Pow(2, $qwenWatch.Failures))
                Write-SynthLog "El servidor de Qwen termino con el codigo $($current.ExitCode)."
                return
            }
        }
        # Cedio la tarjeta al traductor a proposito: no es un fallo y no se
        # reabre hasta que el hilo de traduccion la devuelva.
        if ($sync.QwenHold) { return }
        if ($qwenWatch.LastExit -eq $qwenIdleExit) { return }
        if (Test-GpuBusyFile -BusyFile $cfg.Qwen.BusyFile) { return }
        if ((Get-NvidiaFreeGB) -lt $cfg.Qwen.ReopenFreeGB -or -not (Test-QwenRam)) { return }
        # Mirar la memoria tarda: si el traductor pidio la tarjeta mientras, no.
        if ($sync.QwenHold) { return }
        $qwenWatch.LastExit = $null
        $processes['qwen'] = New-QwenProcess
        Write-SynthLog 'La tarjeta grafica quedo libre: se vuelve a cargar la voz Qwen.'
    }

    while (-not $sync.Stopping) {
        $job = $null

        if ($null -ne $sync.ReloadSynth) {
            $plan = $sync.ReloadSynth
            $sync.ReloadSynth = $null
            Reset-SynthProcesses -Plan $plan
        }

        # El hilo de traduccion pide la tarjeta (QwenHold) o la devuelve
        # (QwenWake): la voz propia se cierra entre dos grupos, o se intenta
        # abrir enseguida en vez de esperar a la revision de cada 30 s.
        if ($sync.QwenHold) { Close-QwenForTranslation }
        if ($sync.QwenWake) {
            $sync.QwenWake = $false
            $qwenWatch.LastExit = $null
            $qwenWatch.Next = [DateTime]::UtcNow
        }

        $muestra = $sync.SampleJob
        if ($null -ne $muestra) {
            $sync.SampleJob = $null
            Invoke-VoiceSample -Job $muestra
            continue
        }

        # Generacion anticipada: lo que esta demasiado adelante espera en la
        # cola. Un salto (Priority) siempre pasa.
        $elegido = -1
        $lejos = $false
        if (($sync.Priority -lt 0 -or $sync.PriorityGen -ne $sync.Generation) -and $sync.SynthJobs.TryPeek([ref]$job) -and
            (Test-JobTooFar -Job $job -Generation $sync.Generation -Floor $sync.AheadFloor -Limit $sync.AheadLimit)) {
            $elegido = Get-NextAllowedJob -Jobs $sync.SynthJobs.ToArray() -Generation $sync.Generation -Floor $sync.AheadFloor -Limit $sync.AheadLimit
            $lejos = $elegido -lt 0
        }

        # El disco, antes de cada grupo y no solo al decidir la modalidad: otro
        # programa puede llenarlo entre medias. Lo que no cabe espera en la
        # cola. Un minuto de audio es mas de lo que lleva cualquier grupo.
        $sinSitio = $false
        $libre = Get-FreeMiB $cfg.AudioCache.Dir
        $justo = $libre -ge 0 -and $libre -lt 1024
        if ($justo -and -not $script:discoJusto) { $cacheWatch.Next = [DateTime]::UtcNow }
        $script:discoJusto = $justo
        if (-not $lejos -and $sync.SynthJobs.TryPeek([ref]$job) -and $job.Generation -eq $sync.Generation) {
            $pedido = $sync.Priority -ge 0 -and $sync.PriorityGen -eq $sync.Generation
            $toca = $(if ($pedido) { [int]$sync.Priority } elseif ($elegido -ge 0) { $elegido } else { [int]$job.Index })
            $cerca = ($pedido -and $sync.PriorityJump) -or ($toca -ge $sync.AheadAt -and $toca -le $sync.AheadAt + 2)
            $sinSitio = -not (Test-AudioRoom -FreeMiB $libre -NeedMiB (Get-AudioNeedMiB -Seconds 60) -Near $cerca)
            $detiene = $(if (-not $sinSitio) { '' } elseif ($cerca) { 'next' } else { 'ahead' })
            if ($sync.DiskWait -ne $detiene) {
                $sync.DiskWait = $detiene
                Write-SynthLog $(if ($detiene) { 'Poco espacio en el disco ({0:N0} MB): {1}.' -f $libre, $(if ($cerca) { 'la voz espera a que haya sitio' } else { 'solo se genera lo que toca oir' }) } else { 'Hay sitio en el disco: la voz sigue.' })
            }
        } elseif (-not $lejos) {
            $sync.DiskWait = ''
        }
        # Una lectura que ya sono con la voz propia la espera, en vez de seguir
        # con otra. Lo que toca se queda en la cola.
        $espera = ''
        if (-not $lejos -and -not $sinSitio -and $sync.SynthJobs.TryPeek([ref]$job)) { $espera = Get-VoiceWait -Job $job }
        $avisada = $(if ($null -ne $sync.VoiceWait) { [string]$sync.VoiceWait.Reason } else { '' })
        if ($espera -ne $avisada -or ($espera -and $sync.VoiceWait.Generation -ne $job.Generation)) {
            $sync.VoiceWait = $(if ($espera) { @{ Generation = $job.Generation; Reason = $espera } } else { $null })
            Write-SynthLog $(if ($espera) { "La lectura espera a su voz ($espera)." } else { 'La lectura deja de esperar a su voz.' })
        }
        $job = $null

        # El audio guardado: lo caducado y lo que pasa del tope se borra tambien
        # con la voz trabajando; en una lectura larga crecia sin limite.
        if ([DateTime]::UtcNow -ge $cacheWatch.Next) {
            $cacheWatch.Next = [DateTime]::UtcNow.AddSeconds(60)
            try {
                [void](Clear-AudioCache -CacheDir $cfg.AudioCache.Dir -Minutes $(if ($script:discoJusto) { 0 } else { [double]$cfg.AudioCache.Minutes }) -MaxBytes ([long]$cfg.AudioCache.MaxBytes))
                $cacheWatch.Failed = $false
            } catch {
                # Una vez por racha: sin esto el audio guardado creceria sin que se supiera.
                if (-not $cacheWatch.Failed) { $cacheWatch.Failed = $true; Write-SynthLog "No se pudo recortar el audio guardado: $($_.Exception.Message)" }
            }
        }

        if ($lejos -or $sinSitio -or $espera -or -not $sync.SynthJobs.TryDequeue([ref]$job)) {
            if ([DateTime]::UtcNow -ge $qwenWatch.Next) {
                $qwenWatch.Next = [DateTime]::UtcNow.AddSeconds(30)
                Restore-QwenProcess
                Close-IdleKokoro
            }
            [void]$sync.SynthSignal.WaitOne($(if ($espera) { 500 } elseif ($sinSitio) { 2000 } else { 5000 }))
            continue
        }

        # Fragmento de una lectura que ya fue reemplazada: no vale la pena.
        if ($job.Generation -ne $sync.Generation) { continue }

        # Si el usuario salto a un fragmento que aun no existe, ese se genera
        # primero y sigue hacia delante; lo que quedo atras, despues. Se
        # reordena la cola entera, solo con lo de la lectura actual.
        $esSalto = $false
        $prioridad = $elegido
        if ($sync.Priority -ge 0 -and $sync.PriorityGen -eq $sync.Generation) {
            $prioridad = $sync.Priority
            $sync.Priority = -1
            $esSalto = [bool]$sync.PriorityJump
        }
        if ($prioridad -ge 0) {

            $todos = New-Object System.Collections.Generic.List[object]
            [void]$todos.Add($job)
            $otro = $null
            while ($sync.SynthJobs.TryDequeue([ref]$otro)) { [void]$todos.Add($otro) }

            $actuales = @($todos | Where-Object { $_.Generation -eq $sync.Generation })
            $porIndice = @{}
            foreach ($a in $actuales) { $porIndice[[int]$a.Index] = $a }
            $orden = @(Get-JobOrder -Pending @($actuales | ForEach-Object { [int]$_.Index }) -Priority $prioridad)

            $job = $null
            foreach ($i in $orden) {
                if ($null -eq $job) { $job = $porIndice[[int]$i]; continue }
                $sync.SynthJobs.Enqueue($porIndice[[int]$i])
            }
            # Lo de otra lectura (llego mientras se vaciaba) conserva su sitio.
            foreach ($t in $todos) {
                if ($t.Generation -ne $sync.Generation) { $sync.SynthJobs.Enqueue($t) }
            }
            if ($null -eq $job) { continue }
        }

        # Para el registro: el motor pedido, el que toca y por que, y cuanto
        # se espero a que Qwen terminara de cargar.
        $pedido = [string]$cfg.Engines[$job.Lang]
        $relojMotor = [Diagnostics.Stopwatch]::StartNew()
        $key = Get-ReadingKey -Job $job
        if ($key -eq 'espera') {
            # La voz se fue entre mirarla y pedirla.
            Add-BackToQueue $job
            [void]$sync.SynthSignal.WaitOne(500)
            continue
        }
        $info = @{ Requested = $pedido; Reason = $script:piperReason; Limit = 1; Jump = $esSalto; WaitMs = $relojMotor.ElapsedMilliseconds }
        $batch = New-Object System.Collections.Generic.List[object]
        $batch.Add($job)
        if ($key -eq 'qwen') {
            # Tras un salto, como al empezar una lectura, lo que importa es que
            # el primer audio llegue pronto: un grupo corto.
            $porBloques = $cfg.Qwen.Blocks -and $job.Index -ge 0 -and $job.Lang -in 'es', 'en'
            if ($porBloques) {
                if ($esSalto -or $job.Index -eq 0 -or $script:grupoDe -ne $job.Generation) { $script:grupoDe = $job.Generation; $script:grupoNumero = 0 } else { $script:grupoNumero++ }
                $grupo = @{}
                $job.VoiceBlock = Add-ToVoiceGroup -Group $grupo -Number $script:grupoNumero -Paragraph $job.Paragraph -Chars $job.Text.Length
            }
            $limit = $(if ($porBloques) { 12 } else { Get-BatchLimit -Index $job.Index })
            if ($porBloques) { } elseif ($esSalto) { $limit = [Math]::Min(2, $cfg.Qwen.Batch) }
            $info.Limit = $limit
            # Solo el primer grupo de una lectura es de dos o, si son cortos, de tres.
            $blando = $(if ($job.Index -eq 0 -and -not $esSalto) { 2 } else { 0 })
            $chars = $job.Text.Length
            $next = $null
            while ($porBloques -and $batch.Count -lt $limit -and $sync.SynthJobs.TryPeek([ref]$next) -and $next.Generation -eq $job.Generation -and
                   -not (Test-JobTooFar -Job $next -Generation $sync.Generation -Floor $sync.AheadFloor -Limit $sync.AheadLimit) -and
                   $next.Lang -eq $job.Lang -and (Get-SynthKey -Lang $next.Lang) -eq 'qwen') {
                $next.VoiceBlock = Add-ToVoiceGroup -Group $grupo -Number $script:grupoNumero -Paragraph $next.Paragraph -Chars $next.Text.Length
                if ($next.VoiceBlock -lt 0) { break }
                [void]$sync.SynthJobs.TryDequeue([ref]$next)
                $batch.Add($next)
            }
            while (-not $porBloques -and $sync.SynthJobs.TryPeek([ref]$next) -and $next.Generation -eq $job.Generation -and
                   -not (Test-JobTooFar -Job $next -Generation $sync.Generation -Floor $sync.AheadFloor -Limit $sync.AheadLimit) -and
                   (Get-SynthKey -Lang $next.Lang) -eq 'qwen' -and
                   (Test-BatchFits -Count $batch.Count -Chars $chars -NextChars $next.Text.Length -MaxCount $limit -Budget $cfg.Qwen.BatchChars -SoftCount $blando -SoftChars 150)) {
                [void]$sync.SynthJobs.TryDequeue([ref]$next)
                $batch.Add($next)
                $chars += $next.Text.Length
            }
        }

        # Lo que Qwen no pudo generar se lee con Piper, para no dejar huecos.
        $grupoPedido = $batch.Count
        $leftover = $(if ($key -eq 'qwen') { Invoke-SynthBatch -Key $key -Batch $batch -Info $info } else { Invoke-BasicVoice -Job $job -Info $info })
        if ($key -eq 'qwen' -and $leftover.Canceled) {
            # Cancelado por un salto o por otra lectura: lo que falte vuelve a la
            # cola. El salto, que sigue pendiente, la ordena en la vuelta siguiente.
            foreach ($b in $leftover.Batch.ToArray()) {
                if ($b.Generation -eq $sync.Generation) { $sync.SynthJobs.Enqueue($b) }
            }
            continue
        }
        if ($key -eq 'qwen' -and $leftover.Batch.Count -lt $grupoPedido -and $job.Index -ge 0) { $script:rutaPropia = $true }
        if ($key -eq 'qwen' -and $leftover.Batch.Count -gt 0) {
            if ($leftover.Error -and $script:rutaPropia -and $job.Index -ge 0) {
                # Ya sono la voz propia: lo que falta la espera, no se lee con otra.
                if (-not $sync.QwenHold) { Set-VoiceBackoff }
                Add-BackToQueue $leftover.Batch.ToArray()
                continue
            }
            if ($leftover.Hung -and -not $qwenWatch.Hung) {
                # La primera vez que se cuelga: esta lectura sigue con la basica
                # y la voz propia se vuelve a abrir en segundo plano.
                $qwenWatch.Hung = $true
                $script:rutaBasica = 'qwen_fallo'
                $qwenWatch.Next = [DateTime]::UtcNow.AddSeconds(30)
                Write-SynthLog 'La voz Qwen dejo de responder y se cerro: esta lectura sigue con la basica.'
            } elseif ($leftover.Error -and -not $sync.QwenHold) {
                # El proceso no responde ni al reabrirlo: el resto de la sesion
                # se lee con Piper, en vez de esperar a Qwen en cada frase.
                foreach ($lang in @($cfg.Engines.Keys)) { $cfg.Engines[$lang] = 'piper' }
                Write-SynthLog "La voz Qwen no responde ($($leftover.Error)); se sigue con Piper."
            }
            foreach ($b in $leftover.Batch.ToArray()) {
                $motivo = $(if ($sync.QwenHold) { 'cedida_al_traductor' } else { 'qwen_fallo' })
                Invoke-BasicVoice -Job $b -Info @{ Requested = 'qwen'; Reason = $motivo; Limit = 1 }
            }
        }
    }

    foreach ($key in @($processes.Keys)) {
        try { $processes[$key].Process.Kill() } catch { }
    }
}

# La voz de cada idioma que se lee (Get-ReaderLanguages): el ingles sin voz
# usa la espanola, como en la 1.5. El hilo de voz lee este mismo hashtable
# ($synthConfig.Models): se cambia en su lugar, nunca se reemplaza.
$models = @{}
foreach ($k in @($lectorIdiomas.Models.Keys)) { $models[$k] = $lectorIdiomas.Models[$k] }
# Los idiomas con voz propia de Piper, para la etiqueta del modo (con uno
# solo, la lectura no detecta: dice ese idioma).
$script:idiomasConVoz = @($lectorIdiomas.WithVoice)

$invariant = [Globalization.CultureInfo]::InvariantCulture

$synthConfig = @{
        PiperExe        = $paths.PiperExe
        PiperDir        = $paths.PiperDir
        EspeakData      = $paths.EspeakData
        CoreLib         = (Join-Path $paths.LibDir 'ReadAloud.Core.ps1')
        PlayerLib       = (Join-Path $paths.LibDir 'ReadAloud.Player.ps1')
        TextLib         = (Join-Path $paths.LibDir 'ReadAloud.Text.ps1')
        CacheLib        = (Join-Path $paths.LibDir 'ReadAloud.Cache.ps1')
        VoicesLib       = (Join-Path $paths.LibDir 'ReadAloud.Voices.ps1')
        # La voz natural sin tarjeta (ADR 0020). Active: Update-BasicVoice.
        Kokoro          = @{
            Dir    = $paths.KokoroDir
            Script = (Join-Path $paths.LibDir 'servidor_kokoro.ps1')
            Langs  = @('es', 'en')
            Active = $false
        }
        AudioCache      = @{
            Dir      = $paths.AudioCacheDir
            Minutes  = [double]$settings.AudioCacheMinutes
            MaxBytes = $audioCacheBytes
        }
        EventsLib       = (Join-Path $paths.LibDir 'ReadAloud.Events.ps1')
        EventLog        = $script:eventLog
        Models          = $models
        SentenceSilence = ([double]$settings.SentenceSilence).ToString($invariant)
        LengthScale     = ([double]$settings.LengthScale).ToString($invariant)
        NoiseScale      = ([double]$settings.NoiseScale).ToString($invariant)
        NoiseW          = ([double]$settings.NoiseW).ToString($invariant)
        Engines         = $engines
        LogFile         = $paths.LogFile
        Qwen            = @{
            Python      = $qwenVoice.Python
            Script      = $qwenVoice.Script
            VoiceDir    = $qwenVoice.VoiceDir
            # La carpeta de la voz de cada idioma que se lee con Qwen: va en
            # cada orden al servidor.
            Dirs        = $qwenDirs
            Revisions   = $qwenRevisions
            Start       = $qwenStart
            HfHome      = $qwenVoice.HfHome
            Log         = $qwenVoice.Log
            BusyFile    = $qwenVoice.BusyFile
            ReadyFile   = (Join-Path (Split-Path -Parent $qwenVoice.Log) 'qwen.listo')
            # Lo que ocupa en la tarjeta el traductor de Yomika-Voice: la voz no
            # lo cuenta como otro programa (lib\servidor_qwen.py --reserva).
            ReserveFile = (Join-Path $paths.RuntimeDir 'traductor_tarjeta')
            CancelFile  = (Join-Path $paths.RuntimeDir 'qwen.cancelar')
            BeatFile    = (Join-Path $paths.RuntimeDir 'qwen.latido')
            WaitSeconds = [double]$settings.QwenLoadWaitSeconds
            Batch       = [Math]::Max(1, [int]$settings.QwenBatch)
            BatchChars  = [int]$settings.QwenBatchChars
            Blocks      = [bool]$settings.QwenBlocks
            AnchorDir   = $paths.AnchorDir
            IdleMinutes = $(if ($ahorro) { [double]$settings.SaverIdleMinutes } else { [double]$settings.QwenIdleMinutes }).ToString($invariant)
            Reopen      = (-not $ahorro) -and [bool]$settings.QwenReopen
            ReopenFreeGB= [double]$settings.QwenReopenFreeGB
            MinRamMB    = [double]$settings.QwenMinFreeRamMB
            Smi         = $(if ($vramGB -gt 0) { (Get-Command 'nvidia-smi' -ErrorAction SilentlyContinue).Source } else { '' })
        }
}

function Update-BasicVoice {
    # Si lo que no lee Qwen lo lee Kokoro o Piper: el ajuste y lo medido.
    $synthConfig.Kokoro.Active = Test-KokoroUse -Choice ([string](Get-ProfileValue $script:perfil $settings 'BasicVoice')) -Dir $paths.KokoroDir -Speeds (Read-VoiceSpeeds -Path $paths.VoiceSpeedFile)
    $script:preferredKokoro = $synthConfig.Kokoro.Active -or (Get-ProfileValue $script:perfil $settings 'BasicVoice') -eq 'kokoro'
}
Update-BasicVoice
Write-DaemonLog ('Voz sin tarjeta grafica: {0}.' -f $(if ($synthConfig.Kokoro.Active) { 'Kokoro, con Piper de respaldo' } else { 'Piper' }))

Start-BackgroundRunspace -Name 'voz' -Script $synthScript -Variables @{
    sync = $sync
    cfg = $synthConfig
}

# --------------------------------------------------------------------------
# Hilo 3: traduccion rapida (ADR 0016).
# Bergamot con translateLocally -p y los modelos de lenguaje con llama-server,
# que se abren cuando hacen falta y se cierran tras TranslateIdleMinutes sin
# uso. Cada traduccion elige con Select-TranslationCombo y una foto del equipo
# en ese momento. Con la prioridad Traduccion, la voz propia le cede la
# tarjeta y vuelve sola tras TranslateReturnMinutes sin traducir. El traductor
# en la tarjeta la cede como la voz propia, y vuelve cuando hay sitio.
# --------------------------------------------------------------------------
$translateScript = {
    # Add-LogLine: el registro compartido con los demas hilos.
    . $tcfg.CoreLib
    . $tcfg.TextLib
    . $tcfg.TranslateLib
    . $tcfg.QueueLib
    . $tcfg.CacheLib
    . $tcfg.TranslatorsLib
    . $tcfg.ProfilesLib
    if ($tcfg.DictionaryLib) { . $tcfg.DictionaryLib }
    if ($tcfg.VoicesLib) { . $tcfg.VoicesLib }

    $cores = Get-PhysicalCoreCount
    $hilos = Get-TranslatorThreads -PhysicalCores $cores
    $memoria = New-TranslationMemory
    $t = @{
        Bergamot        = $null
        BergamotLastUse = [DateTime]::Now
        Server          = $null
        Yielded         = $null
        LastTranslation = [DateTime]::Now
        # La voz propia cedio la tarjeta y el traductor que la usaba fallo.
        VoiceUnused     = $false
        # Desde cuando no se pide ninguna traduccion (Test-TranslationAbandoned).
        AbandonedSince  = $null
        Abandoned       = $false
        Vulkan          = $null
        NextCheck       = [DateTime]::UtcNow
        NextRoomCheck   = [DateTime]::UtcNow
        NextCacheClean  = [DateTime]::UtcNow.AddSeconds(60)
        # Lo que los ajustes necesitan saber para mostrar solo lo que el
        # equipo puede usar (ver Update-TranslateCapabilities).
        NextCaps        = [DateTime]::UtcNow
        PriorityNeeded  = $false
        Installed       = [string[]]@()
        # El diccionario del panel, abierto una sola vez (Open-PanelDictionary).
        Dict            = $null
        DictTried       = $false
        HasNvidia       = $false
        Preview         = $null
        # Los idiomas puestos en este hilo (Set-TranslationContext).
        Languages       = ''
    }

    function Update-TranslateCapabilities {
        # Que traductores hay, si hay tarjeta NVIDIA y si la prioridad de la
        # tarjeta tiene sentido: la voz propia y el mejor traductor no caben
        # juntos. Una vez que no cupieron, la opcion queda a la vista en toda
        # la sesion, para que no aparezca y desaparezca con la RAM libre.
        $instalados = @(Get-InstalledTranslators -TranslateDir $tcfg.TranslateDir)
        $equipo = Get-DeviceNow
        if (-not $t.PriorityNeeded -and $instalados.Count -gt 0) {
            $t.PriorityNeeded = Test-PriorityChoiceNeeded -Translators $instalados -Device $equipo -Voice (Get-VoiceSnapshot)
        }
        $t.Installed = [string[]]@($instalados | ForEach-Object { [string]$_.Id })
        $t.HasNvidia = ([double]$equipo.GpuFreeMiB -ge 0)
        # Lo que se usaria ahora mismo y por que, para explicarlo en Ajustes; y
        # lo que ocuparia el perfil Maximo, para avisarlo antes.
        $t.Preview = Get-TranslationPreview -Selection (Select-TranslationCombo -Translators $instalados -Device $equipo -Voice (Get-VoiceSnapshot) -Options (Get-TranslateOptions) -Perfil (Read-DeviceProfile) -Loaded (Get-LoadedComboId))
        $t.Preview.Cost = Get-ProfileCost -Translators $instalados -Voice (Get-VoiceSnapshot) -GpuTotalMiB (Get-NvidiaMemory -Smi $tcfg.Smi).TotalMiB
        $t.Preview.RamAvailableMiB = $equipo.RamAvailableMiB
        $t.Preview.GpuFreeMiB = $equipo.GpuFreeMiB
    }

    function Write-TranslateLog {
        param([string]$Message)
        [void](Add-LogLine -Path $tcfg.LogFile -Line ('{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message))
    }

    function Send-TranslateEvent {
        param([hashtable]$Evento)
        $sync.TranslateDone.Enqueue($Evento)
        if ($sync.Dispatcher) {
            try { [void]$sync.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Normal, $sync.WakeUi) } catch { }
        }
    }

    function Get-ThreadLimit {
        if ([int]$tcfg.MaxThreads -gt 0) { return [Math]::Min($hilos, [int]$tcfg.MaxThreads) }
        return $hilos
    }

    function Set-TranslatorPriority {
        param([Diagnostics.Process]$Process)
        if (-not $tcfg.LowPriority) { return }
        try { $Process.PriorityClass = 'BelowNormal' } catch { }
    }

    function Get-WhereName {
        param([string]$Where)
        if ($Where -eq 'gpu') { return 'en la tarjeta' }
        return 'en el procesador'
    }

    function Test-QwenRunning {
        $p = $sync.QwenProcess
        if ($null -eq $p) { return $false }
        try { return -not $p.HasExited } catch { return $false }
    }

    function Get-VoiceSnapshot {
        # La voz propia cuenta si esta instalada y algun idioma la usa. Solo
        # esta cargada si ya aviso que termino de cargar: mientras carga, la
        # regla de memoria la trata como si aun tuviera que ocupar su sitio.
        $disponible = [bool]$tcfg.QwenReady -and (@($tcfg.Engines.Values) -contains 'qwen')
        $cargada = $disponible -and -not $sync.QwenHold -and (Test-QwenRunning) -and (Test-ReadyMark -Path $tcfg.QwenReadyFile -Key ([string]$sync.QwenKey))
        return New-VoiceState -Available $disponible -Loaded $cargada
    }

    function Get-DeviceNow {
        return Get-TranslateDeviceSnapshot -Smi $tcfg.Smi -BusyFile $tcfg.BusyFile -PhysicalCores $cores
    }

    function Read-DeviceProfile {
        # runtime\perfil_equipo.json, que deja "Medir este equipo". Sin el se
        # usan las cifras del ADR 0016.
        if (-not $tcfg.ProfileFile -or -not [IO.File]::Exists($tcfg.ProfileFile)) { return $null }
        try { return ([IO.File]::ReadAllText($tcfg.ProfileFile) | ConvertFrom-Json) } catch { return $null }
    }

    function Get-LoadedComboId {
        # La combinacion que ya esta cargada: esa cabe sin volver a medirla.
        if ($null -eq $t.Server) { return '' }
        $v = 'piper'
        if ((Get-VoiceSnapshot).QwenAvailable -and -not $sync.QwenHold) { $v = 'qwen' }
        return Get-ComboId -Voice $v -Translator $t.Server.Id -Where $t.Server.Where
    }

    function Test-BergamotAlive {
        return ($null -ne $t.Bergamot) -and -not $t.Bergamot.Process.HasExited
    }

    function Register-TranslatorProcess {
        # El proceso residente los cierra al salir aunque este hilo no llegue
        # a hacerlo.
        param([Diagnostics.Process]$Process, [switch]$Remove)
        try {
            if ($Remove) { $sync.TranslatorProcesses.Remove($Process.Id) } else { $sync.TranslatorProcesses[$Process.Id] = $Process }
        } catch { }
    }

    function Stop-TranslateServer {
        param([string]$Why)
        if ($null -eq $t.Server) { return }
        $s = $t.Server
        $t.Server = $null
        Register-TranslatorProcess -Process $s.Process -Remove
        Stop-TranslatorProcess -Process $s.Process -WaitMs 0
        if ($s.Where -eq 'gpu') { Set-GpuReserveFile -Path $tcfg.ReserveFile }
        Write-TranslateLog ('Traductor {0} ({1}) cerrado: {2}.' -f $s.Id, (Get-WhereName $s.Where), $Why)
    }

    function Test-TranslationAbandoned {
        # Si ya nadie espera una traduccion: se paro o se paso a otra lectura.
        # Si se pide otra, no se cancela: esa va a usar lo que se esta abriendo.
        # Una vez que se da por abandonada, lo sigue estando hasta el trabajo
        # siguiente, para que quien pregunte despues reciba la misma respuesta.
        if ($t.Abandoned) { return $true }
        if ([int]$sync.TranslateWanted -ne 0) { $t.AbandonedSince = $null; return $false }
        if ($null -eq $t.AbandonedSince) { $t.AbandonedSince = [DateTime]::UtcNow }
        $t.Abandoned = ([DateTime]::UtcNow - $t.AbandonedSince).TotalMilliseconds -ge 500
        return $t.Abandoned
    }

    function Open-TranslateServer {
        param([hashtable]$Translator, [string]$Where, [scriptblock]$Cancel = $null)

        $dispositivo = ''
        if ($Where -eq 'gpu') {
            if (-not $t.Vulkan) { $t.Vulkan = Get-VulkanNvidiaDevice -Server $Translator.Server -Gpu (Get-SelectedGpu -Smi $tcfg.Smi) }
            $dispositivo = $t.Vulkan
            if (-not $dispositivo) { throw 'llama-server no ve la tarjeta NVIDIA con Vulkan.' }
        }
        $antes = (Get-NvidiaMemory -Smi $tcfg.Smi).UsedMiB
        $puerto = Get-FreeTcpPort
        $argumentos = Get-LlamaServerArgs -Translator $Translator -Where $Where -Threads (Get-ThreadLimit) -Port $puerto -Device $dispositivo -LogFile $tcfg.LlamaLog
        $proceso = Start-LlamaServer -Exe $Translator.Server -Arguments $argumentos
        Register-TranslatorProcess -Process $proceso
        Set-TranslatorPriority $proceso
        try {
            $segundos = Wait-LlamaServerReady -Process $proceso -Port $puerto -TimeoutSeconds 180 -Sync $sync -Cancel $Cancel
        } catch {
            Register-TranslatorProcess -Process $proceso -Remove
            Stop-TranslatorProcess -Process $proceso -WaitMs 0
            throw
        }

        $s = @{
            Process = $proceso; Port = $puerto; Id = $Translator.Id; Where = $Where; Translator = $Translator
            LastUse = [DateTime]::Now; Baseline = -1.0; QwenSeen = (Test-QwenRunning)
        }
        if ($Where -eq 'gpu') {
            $despues = Get-NvidiaMemory -Smi $tcfg.Smi
            $ocupa = $despues.UsedMiB - $antes
            if ($ocupa -le 0) { $ocupa = [double]$Translator.FileMiB + [double]$Translator.CacheMiB + 400 }
            Set-GpuReserveFile -Path $tcfg.ReserveFile -Process $proceso -MiB $ocupa
            $s.Baseline = $despues.UsedMiB
            Write-TranslateLog ('Traductor {0} listo en la tarjeta ({1}) en {2:N1} s; ocupa {3:N0} MiB y quedan {4:N0} libres.' -f $Translator.Id, $dispositivo, $segundos, $ocupa, $despues.FreeMiB)
        } else {
            Write-TranslateLog ('Traductor {0} listo en el procesador, con {1} hilos, en {2:N1} s.' -f $Translator.Id, (Get-ThreadLimit), $segundos)
        }
        $t.Server = $s
        $t.Yielded = $null
        if ($Where -eq 'gpu') { $t.VoiceUnused = $false }
    }

    function Open-Bergamot {
        param([hashtable]$Translator)
        $t.Bergamot = Start-BergamotProcess -Exe $Translator.Path -Threads (Get-ThreadLimit)
        Set-TranslatorPriority $t.Bergamot.Process
        $t.BergamotLastUse = [DateTime]::Now
        Register-TranslatorProcess -Process $t.Bergamot.Process
        Write-TranslateLog ('Traductor basico (Bergamot) abierto, con {0} hilos.' -f (Get-ThreadLimit))
    }

    function Stop-Bergamot {
        param([string]$Why)
        if ($null -eq $t.Bergamot) { return }
        $b = $t.Bergamot
        $t.Bergamot = $null
        Register-TranslatorProcess -Process $b.Process -Remove
        Stop-TranslatorProcess -Process $b.Process -Stdin $b.In -WaitMs 3000
        Write-TranslateLog "Traductor basico (Bergamot) cerrado: $Why."
    }

    function Reset-BergamotIfNeeded {
        # Solo entre peticiones del mismo hilo, nunca a mitad de una ruta.
        param([hashtable]$Translator)
        if ($sync.Stopping -or $null -eq $t.Bergamot) { return }
        $p = $t.Bergamot.Process
        try {
            $p.Refresh()
            if ($p.HasExited) { return }
            $porque = $(if ($t.Bergamot.Threads -ne (Get-ThreadLimit)) { 'cambio el perfil del equipo' } elseif ($p.PrivateMemorySize64 -ge 2GB) { 'limite de memoria privada' })
        } catch { return }
        if (-not $porque) { return }
        Stop-Bergamot -Why $porque
        if (-not $sync.Stopping) { Open-Bergamot -Translator $Translator }
    }

    function Request-VoiceYield {
        # La voz propia le cede la tarjeta: el hilo de voz la cierra entre dos
        # grupos. Se espera a que el proceso termine (hasta 30 s) para que su
        # memoria quede libre de verdad, o a que Cancel diga que ya no hace
        # falta. Devuelve $true si ya no esta.
        param([scriptblock]$Cancel = $null)
        $sync.QwenHold = $true
        $t.LastTranslation = [DateTime]::Now
        [void]$sync.SynthSignal.Set()
        Send-TranslateEvent @{ Kind = 'voice'; State = 'yielded' }
        if (-not (Test-QwenRunning)) {
            Write-TranslateLog 'La voz propia queda en espera para dejarle la tarjeta al traductor.'
            return $true
        }
        $reloj = [Diagnostics.Stopwatch]::StartNew()
        while ((Test-QwenRunning) -and $reloj.Elapsed.TotalSeconds -lt 30 -and -not $sync.Stopping) {
            if ($null -ne $Cancel -and (& $Cancel)) { return $false }
            Start-Sleep -Milliseconds 200
        }
        if (Test-QwenRunning) {
            Write-TranslateLog 'La voz propia no cedio la tarjeta en 30 s: se traduce sin ella por ahora.'
            return $false
        }
        # Lo que soltaba tarda un instante en verse libre en nvidia-smi.
        Start-Sleep -Milliseconds 500
        Write-TranslateLog ('La voz propia cedio la tarjeta al traductor en {0:N1} s.' -f $reloj.Elapsed.TotalSeconds)
        return $true
    }

    function Restore-Voice {
        # Devuelve la tarjeta a la voz propia: lo que haya en ella se cierra
        # antes, y el hilo de voz la vuelve a abrir en cuanto hay sitio.
        param([string]$Why)
        if (-not $sync.QwenHold) { return }
        if ($null -ne $t.Server -and $t.Server.Where -eq 'gpu') { Stop-TranslateServer -Why 'vuelve la voz propia' }
        $t.Yielded = $null
        $t.VoiceUnused = $false
        $sync.QwenHold = $false
        $sync.QwenWake = $true
        [void]$sync.SynthSignal.Set()
        Write-TranslateLog "Vuelve la voz propia: $Why."
        Send-TranslateEvent @{ Kind = 'voice'; State = 'returned'; Reason = $Why }
    }

    function Get-TranslateOptions {
        # Los ajustes, con lo que pida la orden encima (para probar desde la
        # tuberia: quality, priority, model, where).
        param($Overrides)
        $o = @{ Quality = [string]$tcfg.Quality; Priority = [string]$tcfg.Priority; Model = [string]$tcfg.Model; Where = [string]$tcfg.Where; SingleOwner = [bool]$tcfg.SingleOwner; BestTranslator = [bool]$tcfg.BestTranslator }
        if ($Overrides) {
            foreach ($k in @('Quality', 'Priority', 'Model', 'Where')) {
                if ($Overrides.ContainsKey($k) -and $null -ne $Overrides[$k]) { $o[$k] = [string]$Overrides[$k] }
            }
        }
        return $o
    }

    function Select-Combo {
        param([hashtable]$Options, [object[]]$Translators)
        $dispositivo = Get-DeviceNow
        $voz = Get-VoiceSnapshot
        $sel = Select-TranslationCombo -Translators $Translators -Device $dispositivo -Voice $voz -Options $Options -Perfil (Read-DeviceProfile) -Loaded (Get-LoadedComboId)
        return @{ Selection = $sel; Device = $dispositivo; Voice = $voz }
    }

    function New-BasicCombo {
        # Bergamot como ultimo recurso, con la voz que haya ahora.
        param([object[]]$Translators)
        $b = @($Translators | Where-Object { $_.Engine -eq 'bergamot' })
        if ($b.Count -eq 0) { return $null }
        $v = 'piper'
        if ((Get-VoiceSnapshot).QwenAvailable -and -not $sync.QwenHold) { $v = 'qwen' }
        return @{ Id = (Get-ComboId -Voice $v -Translator 'bergamot' -Where 'cpu'); Voice = $v; Translator = $b[0]; Where = 'cpu'; Score = 0.0; Metrics = @{ Source = 'recurso' } }
    }

    function Use-Combo {
        # Deja abierto lo que pide la combinacion y devuelve con cual se
        # traduce de verdad: si tras ceder la voz el modelo ya no cabe, se
        # elige otra vez. Con Cancel, deja de esperar a la voz o al modelo en
        # cuanto nadie quiere la traduccion, y le devuelve la tarjeta a la voz.
        param([hashtable]$Combo, [hashtable]$Options, [object[]]$Translators, [int]$Number, [scriptblock]$Cancel = $null)

        $voz = Get-VoiceSnapshot
        $paso = Get-TranslatorTransition -Combo $Combo -Server $t.Server -BergamotRunning (Test-BergamotAlive) -VoiceHeld ([bool]$sync.QwenHold) -QwenAvailable $voz.QwenAvailable -Priority $Options.Priority

        if ($sync.Stopping) { throw 'Cierre solicitado.' }
        $cedidaAqui = $false
        if ($paso.HoldVoice) {
            if (!(Request-VoiceYield -Cancel $Cancel)) {
                if ($null -ne $Cancel -and (& $Cancel)) {
                    Restore-Voice -Why 'ya no se pide la traduccion'
                    throw 'Ya no se pide ninguna traduccion.'
                }
                if (!$sync.Stopping) { Restore-Voice -Why 'no se confirmo la cesion de la tarjeta' }
                throw 'La voz sigue ocupando la tarjeta. No se carga otro modelo.'
            }
            $cedidaAqui = $true
            if ($Combo.Where -eq 'gpu') {
                $cabe = Test-TranslatorFits -Translator $Combo.Translator -Where 'gpu' -Device (Get-DeviceNow) -Voice (Get-VoiceSnapshot) -VoiceName 'piper'
                if (-not $cabe.Fits) {
                    Write-TranslateLog ('Traduccion {0}: tras ceder la voz, {1} no cabe ({2}); se elige otra vez.' -f $Number, $Combo.Id, $cabe.Reason)
                    $otra = (Select-Combo -Options $Options -Translators $Translators).Selection
                    foreach ($nota in $otra.Notes) { Write-TranslateLog ('Traduccion {0}: {1}' -f $Number, $nota) }
                    if ($null -eq $otra.Combo) {
                        Restore-Voice -Why 'no hay traductor disponible'
                        throw 'Ningun traductor cabe en la memoria.'
                    }
                    $Combo = $otra.Combo
                    $voz = Get-VoiceSnapshot
                    $paso = Get-TranslatorTransition -Combo $Combo -Server $t.Server -BergamotRunning (Test-BergamotAlive) -VoiceHeld ([bool]$sync.QwenHold) -QwenAvailable $voz.QwenAvailable -Priority $Options.Priority
                    $paso.HoldVoice = $false
                }
            }
        }
        if ($paso.ReleaseVoice) { Restore-Voice -Why ('se traduce con {0}' -f $Combo.Id) }
        if ($paso.StopServer -and $null -ne $t.Server) { Stop-TranslateServer -Why ('se cambia a {0}' -f $Combo.Id) }
        if ($sync.Stopping) { throw 'Cierre solicitado.' }
        if ($paso.StartServer) {
            try {
                # La memoria libre puede cambiar entre la eleccion y el arranque.
                if ($Combo.Where -eq 'gpu') {
                    if ($Combo.Voice -eq 'piper' -and (Test-QwenRunning)) {
                        throw 'La voz no ha liberado la tarjeta.'
                    }
                    $actual = Get-DeviceNow
                    $reserva = Get-VoiceSnapshot
                    $permiso = Test-TranslatorFits -Translator $Combo.Translator -Where 'gpu' -Device $actual -Voice $reserva -VoiceName $Combo.Voice
                    if (!$permiso.Fits) { throw ('La tarjeta ya no esta disponible: ' + $permiso.Reason) }
                }
                if ($sync.Stopping) { throw 'Cierre solicitado.' }
                Open-TranslateServer -Translator $Combo.Translator -Where $Combo.Where -Cancel $Cancel
            } catch {
                if (!$sync.Stopping) {
                    if ($null -ne $Cancel -and (& $Cancel)) { Restore-Voice -Why 'ya no se pide la traduccion' }
                    elseif ($cedidaAqui) { Restore-Voice -Why 'no se pudo iniciar el traductor' }
                    elseif ($sync.QwenHold -and $null -eq $t.Server) { $t.VoiceUnused = $true }
                }
                throw
            }
        }
        if ($paso.StartBergamot) { Open-Bergamot -Translator $Combo.Translator }
        return $Combo
    }

    function Invoke-PartTranslation {
        # Un traductor que falla a mitad se cierra: la siguiente traduccion
        # lo abre de nuevo en vez de usar un proceso roto.
        param([hashtable]$Combo, [string]$Text, [string]$Source, [string]$Target, [int]$TimeoutSeconds = 300, [object[]]$Terms = @(), [int]$Attempt = 0)
        $propios = @(Select-TranslationTerms -Terms $Terms -Text $Text)
        if ($Combo.Translator.Engine -eq 'bergamot') {
            $ruta = Get-BergamotRoute -Source $Source -Target $Target -Pairs ([string[]]@($Combo.Translator.Pairs))
            if ($ruta.Count -eq 0) { throw ('Bergamot no tiene el modelo para traducir de {0} a {1}' -f $Source, $Target) }
            try {
                Reset-BergamotIfNeeded -Translator $Combo.Translator
                $texto = Invoke-BergamotTerms -Client $t.Bergamot -Text $Text -Route $ruta -TimeoutMs ([Math]::Min(30000, $TimeoutSeconds * 1000)) -Terms $propios
            } catch {
                Stop-Bergamot -Why ('fallo: {0}' -f $_.Exception.Message)
                throw
            }
            $t.BergamotLastUse = [DateTime]::Now
            return $texto
        }
        # Una traduccion larga no debe seguir en la tarjeta si un paso pesado la
        # marco como ocupada: la revision de cada 5 s no corre mientras tanto.
        if ($t.Server.Where -eq 'gpu' -and (Test-GpuBusyFile -BusyFile $tcfg.BusyFile)) {
            $t.Yielded = @{ Translator = $t.Server.Translator }
            Stop-TranslateServer -Why 'cede la tarjeta: un paso pesado la marco como ocupada'
            Send-TranslateEvent @{ Kind = 'translator'; State = 'yielded'; Reason = 'un paso pesado marco la tarjeta como ocupada' }
            throw 'Un paso pesado marco la tarjeta como ocupada.'
        }
        try {
            $r = Invoke-LlamaTranslate -Port $t.Server.Port -Family $Combo.Translator.Family -Text $Text -Source $Source -Target $Target -TimeoutSeconds $TimeoutSeconds -Terms $propios -Attempt $Attempt
        } catch {
            if ($t.Server.Where -eq 'gpu' -and $sync.QwenHold) { $t.VoiceUnused = $true }
            Stop-TranslateServer -Why ('fallo: {0}' -f $_.Exception.Message)
            throw
        }
        $t.Server.LastUse = [DateTime]::Now
        return $r.Text
    }

    function Set-TranslationContext {
        # Los idiomas entre los que se traduce (ADR 0018), antes de cada
        # trabajo: pueden cambiar en Ajustes. La deteccion y los nombres para
        # el modelo de lenguaje, solo cuando cambian.
        $idiomas = [string[]]@($tcfg.Languages)
        $clave = $idiomas -join ','
        if ($t.Languages -eq $clave) { return }
        $t.Languages = $clave
        Set-DetectionLanguages -Languages $idiomas
        Set-TranslationLanguageNames -Names $tcfg.LanguageNames
    }

    function Get-CachedParts {
        # La traduccion guardada de cada parte, o $null donde no hay.
        param($Parts, [string]$Model, [hashtable]$Direction, [string[]]$Glossary = @(), [string[]]$Names = @(), [object[]]$Terms = @())
        $minutos = [double]$tcfg.CacheMinutes
        $lista = New-Object System.Collections.Generic.List[object]
        foreach ($p in $Parts) {
            $guardada = $null
            if ($minutos -gt 0) {
                $clave = Get-TranslationCacheKey -Text $p.Text -Source $Direction.Source -Target $Direction.Target -Model $Model -Glossary $Glossary
                $guardada = Get-CachedTranslation -Memory $memoria -Key $clave -Minutes $minutos
            }
            if ($null -ne $guardada -and (Get-TranslationPartCheck $p.Text $guardada $Direction.Target $Names $Direction.Source $Terms)) {
                $memoria.Remove($clave)
                $guardada = $null
            }
            [void]$lista.Add($guardada)
        }
        # Con la coma la lista llega entera, aunque tenga una sola parte.
        return ,$lista
    }

    function Send-PartAlignment {
        # Que trozo de cada frase de la parte corresponde a cual de su
        # traduccion, para marcar con exactitud el que suena (1.6.0). Con el
        # traductor basico, despues de enviar la parte, para no atrasar la
        # lectura. Sin el, o si falla, la ventana marca por proporcion.
        param([int]$Number, $Part, $Block, [string]$Translation, [hashtable]$Direction, [object[]]$Translators)

        $b = @($Translators | Where-Object { $_.Engine -eq 'bergamot' })
        if ($b.Count -eq 0) { return }
        $ruta = Get-BergamotRoute -Source $Direction.Source -Target $Direction.Target -Pairs ([string[]]@($b[0].Pairs))
        if ($ruta.Count -eq 0) { return }
        $frases = [string[]]@($Block.Sentences)
        if ($frases.Count -eq 0) { $frases = [string[]]@([string]$Block.Source) }
        $desde = [int]$Part.SentenceFrom
        $hasta = [int]$Part.SentenceTo
        if ($desde -lt 0 -or $hasta -lt $desde -or $hasta -ge $frases.Count) { return }
        $originales = [string[]]@($frases[$desde..$hasta])
        # Como en la ventana: si no salen las mismas frases, la parte va entera.
        $traducidas = Get-PartSentences -Translation $Translation -Count $originales.Count
        if ($null -eq $traducidas) {
            $originales = [string[]]@($originales -join ' ')
            $traducidas = [string[]]@($Translation)
        }
        try {
            if (-not (Test-BergamotAlive)) { Open-Bergamot -Translator $b[0] }
            $traductorMarca = $b[0]
            $traducir = {
                param($etiquetado)
                Reset-BergamotIfNeeded -Translator $traductorMarca
                Invoke-BergamotRoute -Client $t.Bergamot -Text $etiquetado -Route $ruta -Html
            }
            $pares = New-Object object[] $originales.Count
            $hay = $false
            for ($k = 0; $k -lt $originales.Count; $k++) {
                $pares[$k] = Get-SentenceAlignment -Original $originales[$k] -Translation ([string]$traducidas[$k]) -Translate $traducir
                if ($null -ne $pares[$k]) { $hay = $true }
            }
            $t.BergamotLastUse = [DateTime]::Now
        } catch {
            Write-TranslateLog ('Traduccion {0}: sin la marca exacta en una parte ({1}).' -f $Number, $_.Exception.Message)
            return
        }
        if ($hay) {
            Send-TranslateEvent @{ Kind = 'align'; Id = $Number; Block = [int]$Part.Block; SentenceFrom = $desde; SentenceTo = $hasta; Pairs = $pares }
        }
        # Cuantas frases quedaron marcadas, para el registro.
        return @($pares | Where-Object { $null -ne $_ }).Count
    }

    # Un ticket por parte. Mantener el modo de decision en la interfaz:
    # el productor solo devuelve opciones validadas y nunca espera a WPF.
    function Invoke-PartRetry {
        # El segundo intento no repite el primero: otra semilla y, si la parte
        # tiene varias frases, una por una, que es donde menos se equivoca.
        param([hashtable]$Combo, [string]$Text, [string]$Source, [string]$Target, $Clock, [int]$LimitMs, [object[]]$Terms = @())
        $frases = [string[]](Split-IntoSentences -Text $Text)
        if ($frases.Count -lt 2 -or $frases.Count -gt 8) { $frases = [string[]]@($Text) }
        $partes = foreach ($frase in $frases) {
            $segundos = [int][Math]::Floor(($LimitMs - $Clock.ElapsedMilliseconds) / 1000.0)
            if ($segundos -lt 1) { throw 'Tiempo de traduccion agotado' }
            Format-PartTranslation -Text (Invoke-PartTranslation -Combo $Combo -Text $frase -Source $Source -Target $Target -TimeoutSeconds $segundos -Terms $Terms -Attempt 1)
        }
        return @($partes) -join ' '
    }

    function Complete-WorkerPart {
        param($Queue, $Ticket, $Part, $Combo, $Direction, $Job, $Clock, [string]$Result, [bool]$Cached, [object[]]$Terms = @())
        $target = $Direction.Target
        $entry = $Queue.Pending[$Ticket.Index]
        $reason = Get-TranslationPartCheck $Part.Text $Result $target $entry.Glossary $Direction.Source $Terms
        $remaining = $entry.Timeout - $Clock.ElapsedMilliseconds
        if ($reason -and !$Cached -and $Combo.Translator.Engine -eq 'llama' -and
            !$Job.LogText -and [int]$sync.TranslateWanted -eq $Job.Id -and $remaining -ge 1000) {
            try {
                $retry = Invoke-PartRetry -Combo $Combo -Text $Part.Text -Source $Direction.Source -Target $target -Clock $Clock -LimitMs $entry.Timeout -Terms $Terms
                $nextReason = Get-TranslationPartCheck $Part.Text $retry $target $entry.Glossary $Direction.Source $Terms
                if (!$nextReason -or $reason -eq 'unverified') {
                    $Result = $retry
                    $reason = $nextReason
                }
            } catch {
                Write-TranslateLog ('Traduccion {0}: fallo el reintento de la parte {1}.' -f $Job.Id, $Ticket.Index)
            }
        }
        if (!$Job.LogText -and [int]$sync.TranslateWanted -ne $Job.Id) {
            Reset-TranslationQueue $Queue -Forget
            return
        }
        if ($reason) {
            $candidate = @{Original=$Part.Text;Text=$Result;Reason=$reason;Complete=($reason -ne 'unverified')}
            $status = Submit-TranslationReview $Queue $Ticket @($candidate) $Clock.ElapsedMilliseconds
        } else {
            $status = Update-TranslationAttempt $Queue $Ticket $Clock.ElapsedMilliseconds $Result
        }
        if ($status.Status -notin 'ready','review') { throw 'Estado de traduccion no entregable' }
        $row = Receive-TranslationUnit $Queue
        if (!$row -or $row.Index -ne $Ticket.Index) { throw 'Parte fuera de orden' }
        # La cache persistente de la sesion pertenece al productor.
        $Queue.Cache.Clear()
        if ($status.Status -eq 'ready') {
            return @{Text=$row.Text;Warning='';Action='translation';Cacheable=$true}
        }
        if ($Job.Subtitles) { return @{Text=$null;Warning=$row.Warning;Action='hide-subtitle';Cacheable=$false} }
        return $row
    }

    function Invoke-TranslateJob {
        param([hashtable]$Job)

        $reloj = [Diagnostics.Stopwatch]::StartNew()
        $n = [int]$Job.Id
        $t.AbandonedSince = $null
        $t.Abandoned = $false
        if (-not [bool]$tcfg.Enabled) { throw 'la traduccion esta desactivada en los ajustes' }
        $texto = [string]$Job.Text
        if ([string]::IsNullOrWhiteSpace($texto)) { throw 'no hay texto que traducir' }

        $dir = Get-TranslationDirection -Text $texto -Fallback ([string]$tcfg.Fallback) -Main ([string]$tcfg.Main) -Second ([string]$tcfg.Second)
        $terms = [string[]]@(Get-TranslationGlossary $Job.Glossary)
        $propios = @(Get-TranslationTerms -Glossary $terms -Source $dir.Source -Target $dir.Target -Main ([string]$tcfg.Main))
        $nombres = [string[]]@($propios | Where-Object { $_.Source -ceq $_.Target } | ForEach-Object { $_.Source })
        $dudosas = @{}
        $opciones = Get-TranslateOptions -Overrides $Job.Options
        $instalados = @(Get-InstalledTranslators -TranslateDir $tcfg.TranslateDir)
        # Sin el modelo de Bergamot de esa direccion (un idioma sin su
        # traduccion), solo valen los modelos de lenguaje, que traducen entre
        # cualquier par.
        foreach ($b in @($instalados | Where-Object { $_.Id -eq 'bergamot' })) {
            if ((Get-BergamotRoute -Source $dir.Source -Target $dir.Target -Pairs ([string[]]@($b.Pairs))).Count -eq 0) {
                Write-TranslateLog ('Traduccion {0}: Bergamot no tiene el modelo de {1} a {2} (setup.ps1 -AddLanguage lo instala).' -f $n, $dir.Source, $dir.Target)
                $instalados = @($instalados | Where-Object { $_.Id -ne 'bergamot' })
            }
        }
        $eleccion = Select-Combo -Options $opciones -Translators $instalados
        $sel = $eleccion.Selection
        $d = $eleccion.Device
        $estadoVoz = 'no instalada'
        if ($eleccion.Voice.QwenAvailable) {
            $estadoVoz = $(if ($sync.QwenHold) { 'en espera' } elseif ($eleccion.Voice.QwenLoaded) { 'cargada' } else { 'sin cargar' })
        }
        $tarjeta = $(if ($d.GpuFreeMiB -lt 0) { 'sin NVIDIA' } else { '{0:N0} MiB libres en la tarjeta' -f $d.GpuFreeMiB })
        Write-TranslateLog ('Traduccion {0}: {1} -> {2}, {3} caracteres. Equipo: {4}{5}, {6:N0} MiB de RAM disponibles, {7} nucleos; voz propia {8}. Calidad {9}, prioridad {10}{11}{12}.' -f
            $n, $dir.Source, $dir.Target, $texto.Length, $tarjeta, $(if ($d.GpuBusy) { ' (ocupada)' } else { '' }),
            $d.RamAvailableMiB, $d.PhysicalCores, $estadoVoz, $opciones.Quality, $opciones.Priority,
            $(if ($opciones.Model) { ', modelo ' + $opciones.Model } else { '' }),
            $(if ($opciones.Where -ne 'auto') { ', lugar ' + $opciones.Where } else { '' }))
        foreach ($nota in $sel.Notes) { Write-TranslateLog ('Traduccion {0}: {1}' -f $n, $nota) }
        if ($null -eq $sel.Combo) { throw 'no hay ningun traductor que se pueda usar' }

        $combo = $sel.Combo
        Write-TranslateLog ('Traduccion {0}: se elige {1} (nota {2:N2}, medidas {3}).' -f $n, $combo.Id, $combo.Score, $combo.Metrics.Source)

        # En el modo subtitulos se lee el original: el comienzo se avisa ya,
        # sin esperar a que el traductor se abra (Test-EarlyTranslationStart).
        $temprano = Test-EarlyTranslationStart -Source $dir.Source -Target $dir.Target -Subtitles ([bool]$Job.Subtitles)
        # Las partes (1.5.1): con Bergamot, una por frase (traduce frase por
        # frase de todos modos); con un modelo de lenguaje, por parrafos, para
        # que tenga el contexto, y la primera frase sola. El panel no depende
        # de las partes: cada una dice que frases de su bloque trae.
        $porFrases = ($combo.Translator.Engine -ne 'llama')
        $partes = Split-TranslationParts -Text $texto -Sentences:$porFrases -FirstSentence:(-not $porFrases)
        $guardadas = Get-CachedParts -Parts $partes.Parts -Model $combo.Translator.Id -Direction $dir -Glossary $terms -Names $nombres -Terms $propios
        $faltan = 0
        foreach ($g in $guardadas) { if ($null -eq $g) { $faltan++ } }
        if ($temprano) {
            Send-TranslateEvent @{ Kind = 'start'; Id = $n; Source = $dir.Source; Target = $dir.Target; Combo = $combo.Id; Blocks = $partes.Blocks.ToArray() }
            Write-TranslateLog ('Traduccion {0}: modo subtitulos, el original se lee sin esperar al traductor.' -f $n)
        }
        # Si todo estaba guardado no hace falta abrir ningun traductor.
        if ($faltan -gt 0) {
            $antes = $combo.Translator.Id
            # Las de prueba de la tuberia (LogText) se terminan siempre.
            $abandono = $(if ($Job.LogText) { $null } else { { Test-TranslationAbandoned } })
            try {
                $combo = Use-Combo -Combo $combo -Options $opciones -Translators $instalados -Number $n -Cancel $abandono
            } catch {
                if ($null -ne $abandono -and (& $abandono)) {
                    Write-TranslateLog ('Traduccion {0}: se deja antes de empezar, porque ya no se pide.' -f $n)
                    return
                }
                $basico = New-BasicCombo -Translators $instalados
                if ($null -eq $basico -or $combo.Translator.Engine -eq 'bergamot') { throw }
                Write-TranslateLog ('Traduccion {0}: no se pudo usar {1} ({2}); se usa el basico.' -f $n, $combo.Id, $_.Exception.Message)
                $combo = Use-Combo -Combo $basico -Options $opciones -Translators $instalados -Number $n
            }
            if ($combo.Translator.Id -ne $antes) {
                # Otro traductor: sus partes y lo guardado de ese modelo.
                $porFrases = ($combo.Translator.Engine -ne 'llama')
                $partes = Split-TranslationParts -Text $texto -Sentences:$porFrases -FirstSentence:(-not $porFrases)
                $guardadas = Get-CachedParts -Parts $partes.Parts -Model $combo.Translator.Id -Direction $dir -Glossary $terms -Names $nombres -Terms $propios
            }
        }

        # Blocks va como arreglo: @() sobre una List creada en otro hilo falla
        # en el hilo de la interfaz ("Argument types do not match").
        if (-not $temprano) {
            Send-TranslateEvent @{ Kind = 'start'; Id = $n; Source = $dir.Source; Target = $dir.Target; Combo = $combo.Id; Blocks = $partes.Blocks.ToArray() }
        }

        $reviewPolicy = if ($Job.ReviewMode -eq 'A1') { 'A1' } else { 'A2' }
        $delivery = New-TranslationQueue -ReviewMode $reviewPolicy -Capacity 1
        $porBloque = @{}
        $primera = -1.0
        $deGuardado = 0
        $marcadas = 0
        $dejada = {
            Write-TranslateLog ('Traduccion {0}: se deja en la parte {1} de {2}, porque ya no se lee.' -f $n, ($i + 1), $partes.Parts.Count)
            $t.LastTranslation = [DateTime]::Now
        }
        for ($i = 0; $i -lt $partes.Parts.Count; $i++) {
            # El reproductor paso a otra lectura: el resto ya no hace falta.
            # Las de prueba de la tuberia (LogText) se terminan siempre.
            if (-not $Job.LogText -and [int]$sync.TranslateWanted -ne $n) {
                & $dejada
                return
            }
            $p = $partes.Parts[$i]
            $partClock = [Diagnostics.Stopwatch]::StartNew()
            $modelProfile = @{From=$dir.Source;To=$dir.Target;Engine=$combo.Translator.Engine
                              Model=$combo.Translator.Id;Revision='serial';Normalizer='T2'}
            $ticket = $null
            if ($p.Text.Length -le 4096) {
                $ticket = Start-TranslationUnit $delivery $i $p.Text $modelProfile -Glossary $nombres -Stable -TimeoutMs 300000
            }
            $traducida = $guardadas[$i]
            $esGuardada = $null -ne $traducida
            if ($null -eq $ticket) {
                $traducida = ''
                $esGuardada = $false
            } elseif ($esGuardada) {
                $deGuardado++
            } else {
                try {
                    $traducida = Invoke-PartTranslation -Combo $combo -Text $p.Text -Source $dir.Source -Target $dir.Target -Terms $propios
                } catch {
                    # El modelo de lenguaje fallo a mitad: lo que falta, con el basico.
                    if (!$Job.LogText -and [int]$sync.TranslateWanted -ne $n) { & $dejada; return }
                    $basico = New-BasicCombo -Translators $instalados
                    if ($null -eq $basico -or $combo.Translator.Engine -eq 'bergamot') { throw }
                    Write-TranslateLog ('Traduccion {0}: {1} fallo en la parte {2}; el resto con el basico.' -f $n, $combo.Translator.Id, ($i + 1))
                    $combo = Use-Combo -Combo $basico -Options $opciones -Translators $instalados -Number $n
                    if (!$Job.LogText -and [int]$sync.TranslateWanted -ne $n) { return }
                    # Mantener los limites del panel y el reloj. No mezclar
                    # aciertos del modelo anterior ni renovar el plazo original.
                    $guardadas = Get-CachedParts -Parts $partes.Parts -Model $combo.Translator.Id -Direction $dir -Glossary $terms -Names $nombres -Terms $propios
                    Reset-TranslationQueue $delivery -Index $i -Forget
                    $modelProfile.Engine = $combo.Translator.Engine
                    $modelProfile.Model = $combo.Translator.Id
                    $ticket = Start-TranslationUnit $delivery $i $p.Text $modelProfile -Glossary $nombres -Stable -TimeoutMs 300000
                    $seconds = [int][Math]::Floor((300000 - $partClock.ElapsedMilliseconds) / 1000.0)
                    if ($null -ne $guardadas[$i]) {
                        $traducida = $guardadas[$i]
                        $esGuardada = $true
                        $deGuardado++
                    } elseif ($seconds -gt 0) {
                        $traducida = Invoke-PartTranslation -Combo $combo -Text $p.Text -Source $dir.Source -Target $dir.Target -TimeoutSeconds $seconds -Terms $propios
                    } else {
                        $traducida = ''
                    }
                }
                $traducida = Format-PartTranslation -Text $traducida
            }
            if ($null -eq $ticket) {
                # Fuera de la ventana de validacion, no aceptar una respuesta parcial.
                $decision = Resolve-TranslationReview -Original $p.Text -Mode A1 -Subtitles:([bool]$Job.Subtitles)
                Reset-TranslationQueue $delivery -Index ($i + 1)
            } else {
                $decision = Complete-WorkerPart $delivery $ticket $p $combo $dir $Job $partClock $traducida $esGuardada $propios
            }
            if (!$decision -or (!$Job.LogText -and [int]$sync.TranslateWanted -ne $n)) { & $dejada; return }
            if ($decision.Warning) { $dudosas[$decision.Warning] = 1 + [int]$dudosas[$decision.Warning] }
            $traducida = if ($decision.Action -eq 'hide-subtitle') { $p.Text } else { $decision.Text }
            if (!$esGuardada -and $decision.Cacheable) {
                if ([double]$tcfg.CacheMinutes -gt 0) {
                    $clave = Get-TranslationCacheKey -Text $p.Text -Source $dir.Source -Target $dir.Target -Model $combo.Translator.Id -Glossary $terms
                    Set-CachedTranslation -Memory $memoria -Key $clave -Text $traducida
                }
            }
            if ($primera -lt 0) { $primera = $reloj.Elapsed.TotalSeconds }
            $b = [int]$p.Block
            if ($porBloque.ContainsKey($b)) { $porBloque[$b] = ($porBloque[$b] + ' ' + $traducida).Trim() } else { $porBloque[$b] = $traducida }
            Send-TranslateEvent @{ Kind = 'part'; Id = $n; Index = $i; Block = $b; Text = $traducida
                                   Review = $decision.Warning; Action = $decision.Action; Original = $p.Text; First = [bool]$p.First; Cached = $esGuardada
                                   SentenceFrom = [int]$p.SentenceFrom; SentenceTo = [int]$p.SentenceTo; Closes = [bool]$p.Closes }
            if (!$decision.Warning -and $Job.Mark -and [string]$Job.Mark -ne 'never') {
                $marcadas += [int](Send-PartAlignment -Number $n -Part $p -Block $partes.Blocks[$b] -Translation $traducida -Direction $dir -Translators $instalados)
            }
        }

        $final = Join-TranslatedBlocks -Blocks $partes.Blocks -Translations $porBloque
        $t.LastTranslation = [DateTime]::Now
        $total = $reloj.Elapsed.TotalSeconds
        Write-TranslateLog ('Traduccion {0} lista con {1}: {2} parte(s), {3} guardada(s); la primera en {4:N2} s y todo en {5:N2} s.' -f
            $n, $combo.Id, $partes.Parts.Count, $deGuardado, $primera, $total)
        # Cuantas partes salieron con aviso y por que, sin su texto.
        if ($dudosas.Count) {
            Write-TranslateLog ('Traduccion {0}: con aviso, {1}.' -f $n, (@($dudosas.Keys | Sort-Object | ForEach-Object { '{0} {1}' -f $dudosas[$_], $_ }) -join ', '))
        }
        if ($marcadas -gt 0) { Write-TranslateLog ('Traduccion {0}: marca exacta en {1} frase(s).' -f $n, $marcadas) }
        Send-TranslateEvent @{
            Kind = 'done'; Id = $n; Text = $final; Source = $dir.Source; Target = $dir.Target; Combo = $combo.Id
            Parts = $partes.Parts.Count; Cached = $deGuardado; FirstSeconds = $primera; Seconds = $total; LogText = [bool]$Job.LogText
        }
    }

    function Open-PanelDictionary {
        # Abre el diccionario del panel una sola vez, en este hilo: la
        # primera busqueda no espera y la ventana no se congela.
        if ($t.DictTried) { return $t.Dict }
        $t.DictTried = $true
        if (-not $tcfg.DictCatalog) { return $null }
        try {
            $t.Dict = Open-DictionarySources -Catalog $tcfg.DictCatalog -DictionaryDir $tcfg.DictionaryDir -FormsDir $tcfg.DictFormsDir
        } catch {
            Write-TranslateLog ('Diccionario del panel: no se pudo abrir ({0}).' -f $_.Exception.Message)
            $t.Dict = $null
        }
        if ($null -ne $t.Dict) {
            $piezas = @($t.Dict.Installed.Definitions.Keys) + @($t.Dict.Installed.Bilingual.Keys)
            Write-TranslateLog ('Diccionario del panel abierto en {0:N2} s: {1}.' -f $t.Dict.Seconds, ($piezas -join ', '))
        } else {
            Write-TranslateLog 'Diccionario del panel: no esta instalado.'
        }
        Send-TranslateEvent @{ Kind = 'dictionary-ready'; Id = 0; Available = ($null -ne $t.Dict); Own = ($null -ne $t.Dict -and $t.Dict.Sources.Own.Count -gt 0) }
        return $t.Dict
    }

    function Get-SentenceForDictionary {
        # La frase traducida con el traductor basico (Bergamot): es rapido y
        # no cambia lo que este abierto en la tarjeta. Usa la memoria de
        # traducciones de la lectura.
        param([string]$Text, [string]$Source, [string]$Target)
        if (-not [bool]$tcfg.Enabled -or -not $Text.Trim()) { return '' }
        $b = @(Get-InstalledTranslators -TranslateDir $tcfg.TranslateDir | Where-Object { $_.Engine -eq 'bergamot' })
        if ($b.Count -eq 0) { return '' }
        $ruta = Get-BergamotRoute -Source $Source -Target $Target -Pairs ([string[]]@($b[0].Pairs))
        if ($ruta.Count -eq 0) { return '' }
        $minutos = [Math]::Max(1, [double]$tcfg.CacheMinutes)
        $clave = Get-TranslationCacheKey -Text $Text -Source $Source -Target $Target -Model $b[0].Id
        $guardada = Get-CachedTranslation -Memory $memoria -Key $clave -Minutes $minutos
        if ($null -ne $guardada) { return [string]$guardada }
        if (-not (Test-BergamotAlive)) { Open-Bergamot -Translator $b[0] }
        try {
            Reset-BergamotIfNeeded -Translator $b[0]
            $texto = Format-PartTranslation -Text (Invoke-BergamotRoute -Client $t.Bergamot -Text $Text -Route $ruta)
        } catch {
            Stop-Bergamot -Why ('fallo: {0}' -f $_.Exception.Message)
            throw
        }
        $t.BergamotLastUse = [DateTime]::Now
        Set-CachedTranslation -Memory $memoria -Key $clave -Text $texto
        return $texto
    }

    function Invoke-DictionaryJob {
        # Una busqueda del panel: la frase traducida, la entrada del
        # diccionario y lo que muestra la ventana. En el registro, sin la
        # palabra ni la frase (como el texto de las traducciones).
        param([hashtable]$Job)

        $reloj = [Diagnostics.Stopwatch]::StartNew()
        $de = [string]$Job.Lang
        $evento = @{ Kind = 'dictionary'; Id = [int]$Job.Id; From = $de; To = ''; TranslatedSentence = ''; SentenceSource = ''
                     View = $null; AltView = $null; AltKind = ''; Model = ''; Error = ''; Ms = 0 }
        $d = Open-PanelDictionary
        if ($null -eq $d) {
            if (-not $Job.Peek) { $evento.Error = 'no instalado'; Send-TranslateEvent $evento }
            return
        }
        $a = Get-DictionaryTargetLang -From $de -Installed $d.Installed -Preferred @([string]$tcfg.Main, [string]$tcfg.Second)
        $evento.To = $a
        $traducirMs = 0
        if ($a) {
            # Una sola fuente para la ventana entera (1.5.10): la traduccion de
            # esa frase que ya esta en el panel, sea de quien sea; sin ella
            # (la palabra no esta en una traduccion), la de Bergamot.
            $r2 = [Diagnostics.Stopwatch]::StartNew()
            $otra = ([string]$Job.Other).Trim()
            if ($otra -and [string]$Job.OtherLang -eq $a) {
                $evento.TranslatedSentence = $otra
                $evento.SentenceSource = 'panel:' + [string]$Job.OtherSource
            } else {
                try {
                    $evento.TranslatedSentence = Get-SentenceForDictionary -Text ([string]$Job.Sentence) -Source $de -Target $a
                    if ($evento.TranslatedSentence) { $evento.SentenceSource = 'bergamot' }
                } catch {
                    Write-TranslateLog ('Diccionario {0}: no se pudo traducir la frase ({1}).' -f $Job.Id, $_.Exception.Message)
                }
            }
            $traducirMs = [int]$r2.Elapsed.TotalMilliseconds
        }
        # Las definiciones en el idioma del texto se pueden apagar en los ajustes.
        $fuentes = $d.Sources
        if (-not [bool]$tcfg.DictOwn) { $fuentes = $fuentes.Clone(); $fuentes.Own = @{} }
        $hallado = Find-PanelDictionary -Word ([string]$Job.Word) -Sentence ([string]$Job.Sentence) -Offset ([int]$Job.Offset) -From $de -To $a `
            -Sources $fuentes -TranslatedSentence $evento.TranslatedSentence -Phrase ([string]$Job.Phrase) -MaxSenses 6
        if ($null -ne $hallado) {
            $evento.View = $hallado.View
            $evento.AltView = $hallado.AltView
            $evento.AltKind = [string]$hallado.AltKind
        }

        # Peek: solo para el menu del clic derecho. Si la ventana pondria arriba
        # una frase hecha, se avisa su nombre; sin modelo, registro ni ejemplos.
        if ($Job.Peek) {
            if ($null -ne $evento.View -and $evento.View.Kind -eq 'phrase') {
                Send-TranslateEvent @{ Kind = 'dictionary-peek'; Id = [int]$Job.Id; Headword = [string]$evento.View.Headword }
            }
            return
        }

        # Si Hy-MT2 7B ya esta abierto (porque se esta traduciendo con el),
        # se le hace solo la pregunta corta de la traduccion de esta palabra
        # en esta frase (0,8 a 1,7 s en pantalla) y su respuesta va arriba. Aqui no se abre
        # ni se le quita la tarjeta a la voz: sin el 7B abierto, esto no
        # cambia nada.
        $preguntaMs = -1
        if ($null -ne $evento.View -and $a -and $null -ne $t.Server -and [string]$t.Server.Id -eq 'hymt2-7b') {
            $vivo = $false
            try { $vivo = -not $t.Server.Process.HasExited } catch { }
            if ($vivo) {
                $r4 = [Diagnostics.Stopwatch]::StartNew()
                try {
                    $quien = $(if ($evento.View.Kind -eq 'phrase' -and $evento.View.Speak) { [string]$evento.View.Speak } else { [string]$Job.Word })
                    $pregunta = @(Get-WordExplainRequests -Word $quien -Sentence ([string]$Job.Sentence) -Target $a | Where-Object { $_.Kind -eq 'Translation' })[0]
                    $resp = Invoke-LlamaChat -Port $t.Server.Port -Content $pregunta.Content -MaxTokens $pregunta.MaxTokens -TimeoutSeconds 20
                    $respuesta = Format-ModelWordAnswer -Text ([string]$resp.Text)
                    if ($respuesta) {
                        $frase = [string]$evento.TranslatedSentence
                        $palabras = Get-ModelSentenceWords -Answer $respuesta -Word $quien -Sentence ([string]$Job.Sentence) -Translated $frase -Source $de -Target $a -TimeoutSeconds 20
                        $evento.View = Merge-ModelAnswerIntoView -View $evento.View -Translation $respuesta -Model 'Hy-MT2 7B' -TranslatedSentence $frase -SentenceWords $palabras
                        $evento.Model = 'Hy-MT2 7B'
                    }
                } catch {
                    Write-TranslateLog ('Diccionario {0}: Hy-MT2 7B no respondio ({1}).' -f $Job.Id, $_.Exception.Message)
                }
                $preguntaMs = [int]$r4.Elapsed.TotalMilliseconds
            }
        }
        $evento.Ms = [int]$reloj.Elapsed.TotalMilliseconds
        $que = 'sin entrada'
        if ($null -ne $evento.View) { $que = $(if ($evento.View.Kind -eq 'phrase') { 'frase hecha' } else { 'palabra' }) }
        Write-TranslateLog ('Diccionario {0}: {1} -> {2}, {3}{4} en {5} ms (la frase: {6}, {7} ms{8}).' -f $Job.Id, $de, $(if ($a) { $a } else { '-' }),
            $que, $(if ($null -ne $evento.AltView) { ' y la otra opcion' } else { '' }), $evento.Ms,
            $(if ($evento.SentenceSource) { $evento.SentenceSource } else { 'sin traducir' }), $traducirMs,
            $(if ($preguntaMs -ge 0) { ', pregunta al 7B ' + $preguntaMs + ' ms' } else { '' }))
        Send-TranslateEvent $evento

        # Despues, las definiciones (la de arriba y las de "Mas significados")
        # y los ejemplos traducidos con Bergamot (y la memoria de
        # traducciones), en avisos aparte: la ventana no los espera. Al idioma
        # de la palabra si las definiciones son de otro (una palabra en espanol
        # muestra las de su traduccion inglesa); si no, al de la traduccion.
        # Luego, los de la otra opcion (frase hecha o palabra suelta), que no
        # esten ya.
        $hechos = @{}
        foreach ($v in @($evento.View, $evento.AltView)) {
            if ($null -eq $v -or -not @($v.Definitions).Count) { continue }
            $origenEj = [string]$v.DefinitionsLang
            # Las que ya estan en el idioma principal no se traducen.
            if ($origenEj -eq [string]$tcfg.Main) { continue }
            $destinoEj = Get-ExampleTargetLang -WordLang $de -DefinitionsLang $origenEj -TranslationLang $a
            if (-not $destinoEj) { continue }
            $r3 = [Diagnostics.Stopwatch]::StartNew()
            $definiciones = @{}
            foreach ($d in @(Get-DictionaryDefinitionTexts -View $v)) {
                if ($hechos.ContainsKey($d.Id)) { continue }
                try {
                    $texto = Get-SentenceForDictionary -Text $d.Text -Source $origenEj -Target $destinoEj
                    if ($texto) { $definiciones[$d.Id] = Format-DefinitionTranslation -Text $texto -Definition $d.Definition -Pos $d.Pos -Target $destinoEj }
                    $hechos[$d.Id] = $true
                } catch { break }
            }
            if ($definiciones.Count) {
                Send-TranslateEvent @{ Kind = 'dictionary-examples'; Id = [int]$Job.Id; Definitions = $definiciones }
                Write-TranslateLog ('Diccionario {0}: {1} definiciones traducidas en {2} ms.' -f $Job.Id, $definiciones.Count, [int]$r3.Elapsed.TotalMilliseconds)
                $r3.Restart()
            }
            $traducidos = @{}
            foreach ($ej in @(Get-DictionaryExamples -View $v -Max 8)) {
                if ($hechos.ContainsKey($ej)) { continue }
                try { $traducidos[$ej] = Get-SentenceForDictionary -Text $ej -Source $origenEj -Target $destinoEj; $hechos[$ej] = $true } catch { break }
            }
            if ($traducidos.Count) {
                Send-TranslateEvent @{ Kind = 'dictionary-examples'; Id = [int]$Job.Id; Examples = $traducidos }
                Write-TranslateLog ('Diccionario {0}: {1} ejemplos traducidos en {2} ms.' -f $Job.Id, $traducidos.Count, [int]$r3.Elapsed.TotalMilliseconds)
            }
        }
    }

    function Get-ModelSentenceWords {
        # Si la respuesta del modelo ya abierto no aparece en la frase
        # traducida, se le pregunta que palabras de ella corresponden. Sin
        # frase, si ya aparece o si falla: vacio.
        param([string]$Answer, [string]$Word, [string]$Sentence, [string]$Translated, [string]$Source, [string]$Target, [int]$TimeoutSeconds = 20)

        if (-not $Translated -or (Test-AnswerInSentence -Answer $Answer -TranslatedSentence $Translated)) { return '' }
        try {
            $q = Get-SentenceWordsQuestion -Word $Word -Sentence $Sentence -Translated $Translated -Source $Source -Target $Target
            return (Format-ModelWordAnswer -Text ([string](Invoke-LlamaChat -Port $t.Server.Port -Content $q -MaxTokens 24 -TimeoutSeconds $TimeoutSeconds).Text))
        } catch {
            Write-TranslateLog ('Diccionario: la segunda pregunta no respondio ({0}).' -f $_.Exception.Message)
            return ''
        }
    }

    function Invoke-ExplainJob {
        # "Explicar en esta frase": abre Hy-MT2 como una traduccion del nivel
        # alto (con la misma regla de memoria, y la voz propia cede la tarjeta
        # si la prioridad lo pide) y le hace las dos preguntas.
        param([hashtable]$Job)

        $reloj = [Diagnostics.Stopwatch]::StartNew()
        $instalados = @(Get-InstalledTranslators -TranslateDir $tcfg.TranslateDir)
        # Solo el 7B (decision del 30 nov): el 1.8B se equivocaba a menudo.
        $opciones = Get-TranslateOptions -Overrides @{ Quality = 'high'; Model = 'hymt2-7b' }
        $combo = (Select-Combo -Options $opciones -Translators $instalados).Selection.Combo
        if ($null -eq $combo -or [string]$combo.Translator.Id -ne 'hymt2-7b') { throw 'Hy-MT2 7B no cabe ahora' }
        $combo = Use-Combo -Combo $combo -Options $opciones -Translators $instalados -Number ([int]$Job.Id)
        if ($combo.Translator.Engine -ne 'llama' -or $null -eq $t.Server) { throw 'no se pudo abrir el modelo' }

        $resp = @{}
        foreach ($q in (Get-WordExplainRequests -Word ([string]$Job.Word) -Sentence ([string]$Job.Sentence) -Target ([string]$Job.To))) {
            $r = Invoke-LlamaChat -Port $t.Server.Port -Content $q.Content -MaxTokens $q.MaxTokens
            $resp[$q.Kind] = [string]$r.Text
        }
        $corta = Format-ModelWordAnswer -Text $resp.Translation
        $palabras = Get-ModelSentenceWords -Answer $corta -Word ([string]$Job.Word) -Sentence ([string]$Job.Sentence) -Translated ([string]$Job.Translated) -Source ([string]$Job.From) -Target ([string]$Job.To) -TimeoutSeconds 60
        $t.Server.LastUse = [DateTime]::Now
        $t.LastTranslation = [DateTime]::Now
        $nombre = $(if ($combo.Translator.Id -eq 'hymt2-7b') { 'Hy-MT2 7B' } else { 'Hy-MT2 1.8B' })
        Write-TranslateLog ('Explicar {0}: {1} en {2:N2} s.' -f $Job.Id, $combo.Id, $reloj.Elapsed.TotalSeconds)
        Send-TranslateEvent @{
            Kind = 'explain'; Id = [int]$Job.Id; Model = $nombre; ModelId = [string]$combo.Translator.Id
            Translation = $corta; SentenceWords = $palabras; Explanation = [string]$resp.Explanation; Error = ''
        }
    }

    function Invoke-DeviceMeasure {
        # "Medir este equipo": primero las voces de Piper de cada idioma
        # (Job.Voices: idioma -> modelo), cuanto tardan frente a lo que dura
        # su audio, en runtime\voces_equipo.json (el aviso de Ajustes); lo
        # que tarda la frase corta es el primer sonido de Piper. Despues,
        # cuanto tarda cada traductor que cabe ahora en traducir la primera
        # frase (la mediana de tres, ya cargado), con la voz que haya, sin
        # hacerla ceder. El resultado va a runtime\perfil_equipo.json, que
        # Automatica usa en vez de las cifras del ADR 0016.
        param([hashtable]$Job = @{})

        $reloj = [Diagnostics.Stopwatch]::StartNew()
        Write-TranslateLog 'Medir este equipo: empieza.'
        Send-TranslateEvent @{ Kind = 'measure'; State = 'start' }

        $primerPiper = $null
        $vocesMedidas = New-Object System.Collections.Generic.List[object]
        foreach ($lang in @('es', 'en')) {
            if ($null -eq $Job.Voices -or -not $Job.Voices.ContainsKey($lang) -or -not $tcfg.VoicesLib) { continue }
            $sintesis = $(if ($null -ne $Job.Synth) { $Job.Synth } else { @{} })
            $r = Measure-PiperVoice -PiperExe $tcfg.PiperExe -EspeakData $tcfg.EspeakData -Model ([string]$Job.Voices[$lang]) -Lang $lang -WorkDir $tcfg.TmpDir -Synth $sintesis
            if (-not $r.Ok) {
                Write-TranslateLog ('Medir este equipo: la voz {0} fallo ({1}).' -f $r.Voice, $r.Error)
                continue
            }
            try { Save-VoiceSpeed -Path $tcfg.VoiceSpeedFile -Result $r -Source 'medir' } catch { Write-TranslateLog ('Medir este equipo: no pude guardar la voz ({0}).' -f $_.Exception.Message) }
            Write-TranslateLog ('Medir este equipo: la voz {0} genera {1:N1} s de audio en {2:N1} s (factor {3:N2}); la primera frase, {4:N2} s.' -f $r.Voice, $r.Audio, $r.Generate, $r.Factor, $r.First)
            [void]$vocesMedidas.Add(@{ Lang = $lang; Voice = $r.Voice; Factor = $r.Factor })
            if ($null -eq $primerPiper -or $r.First -gt $primerPiper) { $primerPiper = [double]$r.First }
        }
        if ($tcfg.VoicesLib -and (Test-KokoroInstalled -Dir $tcfg.Kokoro.Dir)) {
            foreach ($lang in $tcfg.Kokoro.Langs) {
                $r = Measure-KokoroVoice -PiperExe $tcfg.PiperExe -ModelDir $tcfg.Kokoro.Dir -Script $tcfg.Kokoro.Script -Lang $lang -WorkDir $tcfg.TmpDir
                if ($r.Ok) { try { Save-VoiceSpeed -Path $tcfg.VoiceSpeedFile -Result $r -Source 'medir' } catch { } }
                Write-TranslateLog ('Medir este equipo: la voz {0}, {1}.' -f $r.Voice, $(if ($r.Ok) { 'factor {0:N2}; la primera frase, {1:N2} s' -f $r.Factor, $r.First } else { 'fallo: ' + $r.Error }))
            }
        }

        $instalados = @(Get-InstalledTranslators -TranslateDir $tcfg.TranslateDir)
        if ($instalados.Count -eq 0) { throw 'no hay ningun traductor instalado' }
        $opciones = Get-TranslateOptions -Overrides @{}
        $frases = [string[]](Get-MeasureSentences)
        $medidos = New-Object System.Collections.Generic.List[object]

        foreach ($tr in $instalados) {
            $lugares = @('cpu')
            if ($tr.Engine -eq 'llama') { $lugares = @('cpu', 'gpu') }
            foreach ($w in $lugares) {
                $estado = Get-VoiceSnapshot
                $voz = $(if ($estado.QwenAvailable -and -not $sync.QwenHold) { 'qwen' } else { 'piper' })
                $id = Get-ComboId -Voice $voz -Translator $tr.Id -Where $w
                if ($id -ne (Get-LoadedComboId)) {
                    $cabe = Test-TranslatorFits -Translator $tr -Where $w -Device (Get-DeviceNow) -Voice $estado -VoiceName $voz
                    if (-not $cabe.Fits) {
                        Write-TranslateLog ('Medir este equipo: {0} no cabe ahora ({1}).' -f $id, $cabe.Reason)
                        continue
                    }
                }
                try {
                    $combo = Use-Combo -Combo @{ Id = $id; Voice = $voz; Translator = $tr; Where = $w } -Options $opciones -Translators $instalados -Number 0
                    # La primera vez calienta el modelo; no se cuenta.
                    [void](Invoke-PartTranslation -Combo $combo -Text 'Hello.' -Source 'en' -Target 'es')
                    $tiempos = [double[]]@(foreach ($frase in $frases) {
                        $r = [Diagnostics.Stopwatch]::StartNew()
                        [void](Invoke-PartTranslation -Combo $combo -Text $frase -Source 'en' -Target 'es')
                        $r.Elapsed.TotalSeconds
                    })
                    $segundos = Get-Median -Values $tiempos
                    [void]$medidos.Add(@{ Translator = $tr; Where = $w; Seconds = $segundos })
                    Write-TranslateLog ('Medir este equipo: {0} traduce la primera frase en {1:N2} s.' -f $id, $segundos)
                } catch {
                    Write-TranslateLog ('Medir este equipo: {0} fallo ({1}).' -f $id, $_.Exception.Message)
                }
            }
        }
        $t.LastTranslation = [DateTime]::Now

        $lineas = [string[]]@()
        try { $lineas = [IO.File]::ReadAllLines($tcfg.LogFile) } catch { }
        # La voz propia cuenta con su cifra de referencia; lo que tarda en el
        # uso diario queda en el perfil como dato (ver
        # Get-ReferenceVoiceFirstSound). Piper, con lo que se acaba de medir
        # en las mismas condiciones que la referencia (el proceso ya
        # cargado): la voz mas lenta de las dos, la que mas espera.
        $diario = Get-VoiceFirstSoundFromLog -Lines $lineas
        $primerSonido = Get-ReferenceVoiceFirstSound
        if ($null -ne $primerPiper) { $primerSonido.piper = @{ Seconds = $primerPiper; Samples = $vocesMedidas.Count; Source = 'medido' } }
        $perfil = New-DeviceProfile -Measured $medidos.ToArray() -VoiceFirstSound $primerSonido -ObservedVoice $diario -QwenAvailable ([bool](Get-VoiceSnapshot).QwenAvailable)
        [IO.File]::WriteAllText($tcfg.ProfileFile, (ConvertTo-Json -InputObject $perfil -Depth 6), (New-Object Text.UTF8Encoding($false)))
        Write-TranslateLog ('Medir este equipo: {0} combinaciones en {1:N0} s. En el uso diario el primer sonido tarda {2:N2} s con la voz propia ({3} lecturas) y {4:N2} s con Piper ({5}). Guardado en perfil_equipo.json.' -f
            $perfil.combinaciones.Count, $reloj.Elapsed.TotalSeconds, $diario.qwen.Seconds, $diario.qwen.Samples, $diario.piper.Seconds, $diario.piper.Samples)
        Send-TranslateEvent @{ Kind = 'measure'; State = 'done'; Count = $perfil.combinaciones.Count; Seconds = $reloj.Elapsed.TotalSeconds; Voices = $vocesMedidas.ToArray() }
    }

    function Invoke-TranslateMaintenance {
        $ahora = [DateTime]::Now

        # Un perfil que ya no permite la tarjeta: se suelta al acabar la lectura.
        if ($tcfg.GpuAllowed -eq $false -and -not $sync.Reading) {
            if ($null -ne $t.Server -and $t.Server.Where -eq 'gpu') { Stop-TranslateServer -Why 'el perfil del equipo no usa la tarjeta' }
            $t.Yielded = $null
            if ($sync.QwenHold) { Restore-Voice -Why 'el perfil del equipo no usa la tarjeta' }
        }

        # La vuelta a la voz propia, nunca a mitad de una lectura.
        $vuelta = Get-VoiceReturnState -VoiceYielded ([bool]$sync.QwenHold) -Priority ([string]$tcfg.Priority) -AutoReturn ([bool]$tcfg.AutoReturn) `
            -Minutes ([double]$tcfg.ReturnMinutes) -LastTranslation $t.LastTranslation -Now $ahora -Reading ([bool]$sync.Reading -and $null -eq $sync.VoiceWait) -Unused ([bool]$t.VoiceUnused -or $null -ne $sync.VoiceWait)
        if ($vuelta.Due) {
            $porque = $(if ($null -ne $sync.VoiceWait) { 'una lectura a medias la espera' } elseif ($t.VoiceUnused) { 'el traductor que usaba la tarjeta fallo' } elseif ([string]$tcfg.Priority -eq 'voice') { 'la prioridad es Voz propia' } else { '{0:N0} min sin traducir' -f [double]$tcfg.ReturnMinutes })
            Restore-Voice -Why $porque
        }

        # Lo que no se usa se cierra. El que tiene la tarjeta de la voz propia
        # se queda hasta que la voz vuelva.
        if ($null -ne $t.Server) {
            if ($t.Server.Process.HasExited) {
                $codigo = $t.Server.Process.ExitCode
                if ($t.Server.Where -eq 'gpu' -and $sync.QwenHold) { $t.VoiceUnused = $true }
                Stop-TranslateServer -Why ('termino solo, con el codigo {0}' -f $codigo)
            } else {
                $queda = [bool]$sync.QwenHold -and $t.Server.Where -eq 'gpu'
                if (Test-TranslatorIdle -LastUse $t.Server.LastUse -Now $ahora -Minutes ([double]$tcfg.IdleMinutes) -Keep $queda) {
                    Stop-TranslateServer -Why ('{0:N0} min sin traducir' -f [double]$tcfg.IdleMinutes)
                }
            }
        }
        if ($null -ne $t.Bergamot) {
            if ($t.Bergamot.Process.HasExited) {
                Stop-Bergamot -Why 'termino solo'
            } elseif (Test-TranslatorIdle -LastUse $t.BergamotLastUse -Now $ahora -Minutes ([double]$tcfg.IdleMinutes)) {
                Stop-Bergamot -Why ('{0:N0} min sin traducir' -f [double]$tcfg.IdleMinutes)
            }
        }

        if ($null -ne $t.Server -and $t.Server.Where -eq 'gpu') {
            # Ceder la tarjeta: por la marca gpu_ocupada o a otro programa.
            # Cuando la voz propia se abre o se cierra, la base se mide otra vez.
            $s = $t.Server
            $qwen = Test-QwenRunning
            if ($qwen -ne $s.QwenSeen) { $s.Baseline = -1.0; $s.QwenSeen = $qwen }
            $tolera = $(if ($qwen) { 1434.0 } else { 0.0 })
            $gpu = Get-NvidiaMemory -Smi $tcfg.Smi
            $usada = $(if ($gpu.FreeMiB -lt 0) { -1.0 } else { [double]$gpu.UsedMiB })
            $c = Test-GpuServerYield -UsedMiB $usada -BaselineMiB $s.Baseline -Busy (Test-GpuBusyFile -BusyFile $tcfg.BusyFile) `
                -QuietSeconds ($ahora - $s.LastUse).TotalSeconds -AllowanceMiB $tolera
            $s.Baseline = $c.Baseline
            if ($c.Yield) {
                $t.Yielded = @{ Translator = $s.Translator }
                Stop-TranslateServer -Why ('cede la tarjeta: {0}' -f $c.Reason)
                Send-TranslateEvent @{ Kind = 'translator'; State = 'yielded'; Reason = $c.Reason }
            }
        } elseif ($null -ne $t.Yielded -and $null -eq $t.Server -and [DateTime]::UtcNow -ge $t.NextRoomCheck) {
            # Vuelve solo cuando hay sitio, mientras se siga usando.
            $t.NextRoomCheck = [DateTime]::UtcNow.AddSeconds(15)
            $enUso = [bool]$sync.QwenHold -or -not (Test-TranslatorIdle -LastUse $t.LastTranslation -Now $ahora -Minutes ([double]$tcfg.IdleMinutes))
            if (-not $enUso) {
                $t.Yielded = $null
            } else {
                $d = Get-DeviceNow
                $nombre = $(if ($sync.QwenHold) { 'piper' } else { 'qwen' })
                $cabe = Test-TranslatorFits -Translator $t.Yielded.Translator -Where 'gpu' -Device $d -Voice (Get-VoiceSnapshot) -VoiceName $nombre
                if (-not $d.GpuBusy -and $cabe.Fits) {
                    Write-TranslateLog 'La tarjeta grafica quedo libre: se vuelve a cargar el traductor.'
                    $volver = $t.Yielded.Translator
                    try { Open-TranslateServer -Translator $volver -Where 'gpu' } catch {
                        Write-TranslateLog ('No se pudo volver a cargar el traductor: {0}' -f $_.Exception.Message)
                        $t.Yielded = $null
                    }
                }
            }
        }

        if ([DateTime]::UtcNow -ge $t.NextCacheClean) {
            $t.NextCacheClean = [DateTime]::UtcNow.AddSeconds(60)
            [void](Clear-ExpiredTranslations -Memory $memoria -Minutes ([double]$tcfg.CacheMinutes))
        }

        if ([DateTime]::UtcNow -ge $t.NextCaps -or $tcfg.Refresh) {
            $tcfg.Refresh = $false
            $t.NextCaps = [DateTime]::UtcNow.AddSeconds(60)
            try { Update-TranslateCapabilities } catch { Write-TranslateLog ('No se pudo revisar que traductores hay: {0}' -f $_.Exception.Message) }
        }

        # Para el reproductor: el aviso de la vuelta a la voz propia y el
        # cambio a mano. Para los ajustes: que se puede usar.
        $sync.TranslateStatus = @{
            VoiceHeld         = [bool]$sync.QwenHold
            Server            = $(if ($t.Server) { '{0}@{1}' -f $t.Server.Id, $t.Server.Where } else { '' })
            Bergamot          = (Test-BergamotAlive)
            ReturnActive      = [bool]$vuelta.Active
            ReturnSecondsLeft = [double]$vuelta.SecondsLeft
            Installed         = $t.Installed
            PriorityNeeded    = [bool]$t.PriorityNeeded
            HasNvidia         = [bool]$t.HasNvidia
            Preview           = $t.Preview
        }
    }

    # Un llama-server o translateLocally de esta carpeta que quedo de un
    # proceso residente cerrado a la fuerza ocuparia memoria sin servir.
    Stop-OrphanTranslators -TranslateDir $tcfg.TranslateDir | ForEach-Object { Write-TranslateLog "Cerrado un traductor que habia quedado abierto: $_." }
    Write-TranslateLog ('Traduccion lista: {0} nucleos fisicos, {1} hilos para el traductor.' -f $cores, $hilos)

    while (-not $sync.Stopping) {
        $job = $null
        if ($sync.TranslateJobs.TryDequeue([ref]$job)) {
            try {
                Set-TranslationContext
                switch ([string]$job.Kind) {
                    'translate' { Invoke-TranslateJob -Job $job }
                    'explain' {
                        try { Invoke-ExplainJob -Job $job } catch {
                            Write-TranslateLog ('Explicar {0}: no se pudo ({1}).' -f $job.Id, $_.Exception.Message)
                            Send-TranslateEvent @{ Kind = 'explain'; Id = [int]$job.Id; Error = $_.Exception.Message }
                        }
                    }
                    'dictionary' {
                        try { Invoke-DictionaryJob -Job $job } catch {
                            Write-TranslateLog ('Diccionario {0}: no se pudo ({1}).' -f $job.Id, $_.Exception.Message)
                            Send-TranslateEvent @{ Kind = 'dictionary'; Id = [int]$job.Id; View = $null; Error = $_.Exception.Message }
                        }
                    }
                    'dictionary-peek' {
                        try { Invoke-DictionaryJob -Job $job } catch {
                            Write-TranslateLog ('Diccionario: menu ({0}).' -f $_.Exception.Message)
                        }
                    }
                    'measure' {
                        try { Invoke-DeviceMeasure -Job $job } catch {
                            Write-TranslateLog ('Medir este equipo: no se pudo ({0}).' -f $_.Exception.Message)
                            Send-TranslateEvent @{ Kind = 'measure'; State = 'error'; Error = $_.Exception.Message }
                        }
                    }
                    'voice' { Restore-Voice -Why 'se pidio a mano' }
                    'reload' {
                        # Se bajo o se quito una pieza en Ajustes: lo que hay
                        # se mira otra vez, sin reiniciar el lector.
                        $t.NextCaps = [DateTime]::UtcNow
                        if ($job.Dictionary) { $t.Dict = $null; $t.DictTried = $false; [void](Open-PanelDictionary) }
                    }
                    'unload' {
                        Stop-TranslateServer -Why 'se pidio a mano'
                        Stop-Bergamot -Why 'se pidio a mano'
                        $t.Yielded = $null
                        Restore-Voice -Why 'se cerraron los traductores'
                    }
                }
            } catch {
                $mensaje = $_.Exception.Message
                Write-TranslateLog ('Traduccion {0}: no se pudo ({1}).' -f $job.Id, $mensaje)
                Send-TranslateEvent @{ Kind = 'error'; Id = $job.Id; Error = $mensaje }
            }
            $t.NextCheck = [DateTime]::UtcNow
            continue
        }

        # El diccionario del panel se abre en el primer rato libre.
        if (-not $t.DictTried -and $tcfg.DictCatalog -and [bool]$tcfg.DictEnabled) { [void](Open-PanelDictionary) }

        if ([DateTime]::UtcNow -ge $t.NextCheck) {
            $t.NextCheck = [DateTime]::UtcNow.AddSeconds(5)
            try { Invoke-TranslateMaintenance } catch { Write-TranslateLog ('Error al revisar los traductores: {0}' -f $_.Exception.Message) }
        }
        [void]$sync.TranslateSignal.WaitOne(5000)
    }

    Stop-TranslateServer -Why 'el lector se cierra'
    Stop-Bergamot -Why 'el lector se cierra'
}

$sync.PiperProcesses = [hashtable]::Synchronized(@{})
$sync.TranslatorProcesses = [hashtable]::Synchronized(@{})
[void](Invoke-LogRotation -Path $paths.LlamaLog -MaxBytes 2097152)

# El catalogo del diccionario del panel (config\idiomas.psd1): que hay
# para cada idioma y par. Sin el, no hay diccionario.
$dictCatalog = $null
try { $dictCatalog = Read-PowerShellDataFile -Path (Join-Path $paths.Root 'config\idiomas.psd1') } catch {
    Write-DaemonLog ('Diccionario del panel: no pude leer config\idiomas.psd1 ({0}).' -f $_.Exception.Message)
}

$translateConfig = [hashtable]::Synchronized(@{
    CoreLib        = (Join-Path $paths.LibDir 'ReadAloud.Core.ps1')
    TextLib        = (Join-Path $paths.LibDir 'ReadAloud.Text.ps1')
    TranslateLib   = (Join-Path $paths.LibDir 'ReadAloud.Translate.ps1')
    QueueLib       = (Join-Path $paths.LibDir 'ReadAloud.TranslationQueue.ps1')
    CacheLib       = (Join-Path $paths.LibDir 'ReadAloud.Cache.ps1')
    ProfilesLib    = (Join-Path $paths.LibDir 'ReadAloud.Profiles.ps1')
    TranslatorsLib = (Join-Path $paths.LibDir 'ReadAloud.Translators.ps1')
    DictionaryLib  = (Join-Path $paths.LibDir 'ReadAloud.Dictionary.ps1')
    # "Medir este equipo" mide tambien las voces de Piper.
    VoicesLib      = (Join-Path $paths.LibDir 'ReadAloud.Voices.ps1')
    PiperExe       = $paths.PiperExe
    EspeakData     = $paths.EspeakData
    TmpDir         = $paths.TmpDir
    VoiceSpeedFile = $paths.VoiceSpeedFile
    Kokoro         = $synthConfig.Kokoro
    DictionaryDir  = $paths.DictionaryDir
    DictCatalog    = $dictCatalog
    DictFormsDir   = (Join-Path $paths.ConfigDir 'idiomas')
    DictEnabled    = [bool]$settings.DictionaryPanel
    DictOwn        = [bool]$settings.DictionaryOwnLanguage
    TranslateDir   = $paths.TranslateDir
    LlamaLog       = $paths.LlamaLog
    LogFile        = $paths.LogFile
    ProfileFile    = (Join-Path $paths.RuntimeDir 'perfil_equipo.json')
    ReserveFile    = $synthConfig.Qwen.ReserveFile
    QwenReadyFile  = $synthConfig.Qwen.ReadyFile
    QwenReady      = [bool](Test-QwenRuntime -QwenVoice $qwenVoice)
    BusyFile       = $qwenVoice.BusyFile
    Engines        = $engines
    # nvidia-smi, si esta: sin el no hay tarjeta NVIDIA para la regla de memoria.
    Smi            = [string](Get-Command 'nvidia-smi' -ErrorAction SilentlyContinue).Source
    Fallback       = [string]$settings.FallbackLanguage
    Enabled        = [bool]$settings.Translate
    # Update-ProfileOptions: Quality, Priority, Where y los limites del perfil.
    Model          = [string]$settings.TranslateModel
    AutoReturn     = [bool]$settings.TranslateAutoReturn
    ReturnMinutes  = [double]$settings.TranslateReturnMinutes
    IdleMinutes    = [double]$settings.TranslateIdleMinutes
    CacheMinutes   = [double]$settings.AudioCacheMinutes
    # Los idiomas entre los que se traduce (ADR 0018): Update-TranslationLanguages.
    Languages      = [string[]]@('es', 'en')
    Main           = ''
    Second         = ''
    LanguageNames  = (Get-TranslationLanguageNames -Catalog $languageCatalog)
})

Update-ProfileOptions

function Update-TranslationLanguages {
    # A que idiomas se traduce segun los ajustes y las voces que hay
    # (Get-TranslationChoice); lo lee el hilo de traduccion.
    param([string[]]$Detect)
    $eleccion = Get-TranslationChoice -Settings $settings -Detect $Detect -UiLanguage $script:idiomaInterfaz
    $translateConfig.Languages = [string[]]$eleccion.Languages
    $translateConfig.Main = [string]$eleccion.Main
    $translateConfig.Second = [string]$eleccion.Second
    Write-DaemonLog ('Traduccion: entre {0}; a {1} y, desde ese, a {2}.' -f (@($eleccion.Languages) -join ', '), $eleccion.Main, $eleccion.Second)
}
Update-TranslationLanguages -Detect $lectorIdiomas.Detect

Start-BackgroundRunspace -Name 'traduccion' -Script $translateScript -Variables @{
    sync = $sync
    tcfg = $translateConfig
}
$script:translateCount = 0

function Update-SynthSettings {
    # Aplica en caliente la voz, el motor, las pausas y el rendimiento que se
    # acaban de cambiar en los ajustes ($settings ya tiene los valores nuevos).
    $antes = Get-SynthSnapshot
    Update-ProfilePolicy
    Update-ProfileOptions
    # Las voces y los idiomas que se leen (ADR 0018). Una voz que falta no
    # quita la que ya habia: el espanol y el ingles, como en la 1.5.
    $lectura = Get-ReaderLanguages -Paths $paths -Settings $settings -Catalog $languageCatalog
    foreach ($k in @($models.Keys)) {
        if ($k -ne 'es' -and $k -ne 'en' -and -not $lectura.Models.ContainsKey($k)) { $models.Remove($k) }
    }
    foreach ($k in @($lectura.Models.Keys)) { $models[$k] = $lectura.Models[$k] }
    $script:idiomasConVoz = @($lectura.WithVoice)

    Set-LanguageEngines -Languages $lectura.Detect
    Set-ReaderLanguages -Languages $lectura.Detect
    Update-TranslationLanguages -Detect $lectura.Detect

    $script:ahorro = ([string](Get-ProfileValue $script:perfil $settings 'Performance')).ToLowerInvariant() -eq 'ahorro'
    $synthConfig.SentenceSilence = ([double]$settings.SentenceSilence).ToString($invariant)
    $synthConfig.Qwen.IdleMinutes = $(if ($script:ahorro) { [double]$settings.SaverIdleMinutes } else { [double]$settings.QwenIdleMinutes }).ToString($invariant)
    $synthConfig.Qwen.Reopen = (-not $script:ahorro) -and [bool]$settings.QwenReopen

    Update-BasicVoice

    $plan = Get-SynthReloadPlan -Before $antes -After (Get-SynthSnapshot)
    Write-DaemonLog ('Ajustes de voz aplicados: {0}, rendimiento {1}; Piper {2}, Qwen {3}' -f (@((Get-EnginesForLog).GetEnumerator() | ForEach-Object { '{0}={1}' -f $_.Key, $_.Value }) -join ', '), $(if ($script:ahorro) { 'ahorro' } else { 'rapido' }), $(if ($plan.Piper) { 'se recarga' } else { 'sigue' }), $plan.Qwen)
    # Un cambio pedido por la persona vale tambien para la lectura en curso.
    $sync.RouteVersion++
    if (-not $plan.Piper -and $plan.Qwen -eq 'none') { return }
    $sync.ReloadSynth = $plan
    [void]$sync.SynthSignal.Set()
    if ($plan.Piper) { Start-Warmup }
}

function Get-SynthSnapshot {
    # Lo que leen los procesos de voz al arrancar, para saber cuales recargar.
    $modelos = @{ es = [string]$models['es']; en = [string]$models['en'] }
    foreach ($k in @($models.Keys)) { $modelos[$k] = [string]$models[$k] }
    $motores = @{ es = [string]$engines['es']; en = [string]$engines['en'] }
    foreach ($k in @($engines.Keys)) { $motores[$k] = [string]$engines[$k] }
    return @{
        Models   = $modelos
        Silence  = [string]$synthConfig.SentenceSilence
        QwenIdle = [string]$synthConfig.Qwen.IdleMinutes
        Engines  = $motores
        QwenBase = [string]$qwenStart.Base
        Kokoro   = [bool]$synthConfig.Kokoro.Active
    }
}

# --------------------------------------------------------------------------
# Reproductor flotante.
# --------------------------------------------------------------------------
$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Yomika-Voice"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" ShowActivated="False"
        SizeToContent="WidthAndHeight" ResizeMode="NoResize">
  <Window.Resources>
    <!--
      Estilo propio para todos los botones. El de Windows pinta un fondo claro
      al pasar el cursor, y el texto, que tambien es claro, se perdia encima.
      Aqui el resaltado es un velo blanco translucido sobre el fondo oscuro:
      se nota el cambio y el texto conserva el contraste.
    -->
    <Style TargetType="Button">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Fondo" Background="{TemplateBinding Background}" CornerRadius="6"
                    BorderBrush="Transparent" BorderThickness="1">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="Fondo" Property="BorderBrush" Value="#9AE6B4"/>
              </Trigger>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Fondo" Property="Background" Value="#2EFFFFFF"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Fondo" Property="Background" Value="#4DFFFFFF"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Opcion del menu "..." de la barra: como un boton, con el contenido a la
         izquierda para que los iconos queden en columna. -->
    <Style x:Key="OpcionMenu" TargetType="Button">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Fondo" Background="{TemplateBinding Background}" CornerRadius="6"
                    BorderBrush="Transparent" BorderThickness="1" Padding="6,4,14,4">
              <ContentPresenter HorizontalAlignment="Left" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="Fondo" Property="BorderBrush" Value="#9AE6B4"/>
              </Trigger>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Fondo" Property="Background" Value="#2EFFFFFF"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Fondo" Property="Background" Value="#4DFFFFFF"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Barra de desplazamiento fina y oscura para el panel de texto. La de
         Windows es clara y ancha, y desentona sobre el fondo oscuro. -->
    <!-- Clic en la barra, por encima o por debajo del pulgar: una pagina. -->
    <Style x:Key="TramoBarra" TargetType="RepeatButton">
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RepeatButton">
            <Border Background="Transparent"/>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="6"/>
      <Setter Property="MinWidth" Value="6"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Track x:Name="PART_Track" IsDirectionReversed="True">
              <Track.DecreaseRepeatButton>
                <RepeatButton Style="{StaticResource TramoBarra}" Command="ScrollBar.PageUpCommand"/>
              </Track.DecreaseRepeatButton>
              <Track.IncreaseRepeatButton>
                <RepeatButton Style="{StaticResource TramoBarra}" Command="ScrollBar.PageDownCommand"/>
              </Track.IncreaseRepeatButton>
              <Track.Thumb>
                <Thumb>
                  <Thumb.Template>
                    <ControlTemplate TargetType="Thumb">
                      <Border Background="#55FFFFFF" CornerRadius="3"/>
                    </ControlTemplate>
                  </Thumb.Template>
                </Thumb>
              </Track.Thumb>
            </Track>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Fader del volumen: pista fina, tramo de abajo relleno con el color de
         acento y una perilla redonda. Los dos RepeatButton son el trazo de la
         pista a cada lado de la perilla; el de abajo es el relleno. -->
    <Style x:Key="TrazoFader" TargetType="RepeatButton">
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RepeatButton">
            <Border Background="Transparent"/>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="RellenoFader" TargetType="RepeatButton">
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RepeatButton">
            <Border Background="Transparent">
              <Border Width="4" CornerRadius="2" Background="#9AE6B4" HorizontalAlignment="Center"/>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- Donde esta el foco del teclado, en lo que no es un boton. La marca de
         Windows es negra y punteada: sobre el fondo oscuro no se ve. -->
    <Style x:Key="MarcaFoco">
      <Setter Property="Control.Template">
        <Setter.Value>
          <ControlTemplate>
            <Rectangle Stroke="#9AE6B4" StrokeThickness="1" RadiusX="4" RadiusY="4" Margin="-2"/>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Fader" TargetType="Slider">
      <Setter Property="FocusVisualStyle" Value="{StaticResource MarcaFoco}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Slider">
            <Grid Background="Transparent">
              <Border Width="4" CornerRadius="2" Background="#3AFFFFFF" HorizontalAlignment="Center"/>
              <Track x:Name="PART_Track">
                <Track.DecreaseRepeatButton>
                  <RepeatButton Command="Slider.DecreaseLarge" Style="{StaticResource RellenoFader}"/>
                </Track.DecreaseRepeatButton>
                <Track.IncreaseRepeatButton>
                  <RepeatButton Command="Slider.IncreaseLarge" Style="{StaticResource TrazoFader}"/>
                </Track.IncreaseRepeatButton>
                <Track.Thumb>
                  <Thumb Width="16" Height="16" Cursor="Hand">
                    <Thumb.Template>
                      <ControlTemplate TargetType="Thumb">
                        <Ellipse Fill="White" Stroke="#66000000" StrokeThickness="1"/>
                      </ControlTemplate>
                    </Thumb.Template>
                  </Thumb>
                </Track.Thumb>
              </Track>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Bordes para cambiar el tamano. Invisibles, como en cualquier ventana:
         solo el cursor cambia al pasar por encima. El fondo transparente, y no
         vacio, es lo que hace que reciban el raton. Con clave propia y no como
         estilo implicito: uno implicito tambien cambiaria el control de la
         barra de posicion, que por dentro es otro Thumb. -->
    <Style x:Key="Borde" TargetType="Thumb">
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Thumb">
            <Border Background="Transparent"/>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <!-- La escala agranda o achica todo el reproductor (ajuste "Tamano"). -->
  <Grid x:Name="Escala">
  <Grid.LayoutTransform>
    <ScaleTransform x:Name="Zoom" ScaleX="1" ScaleY="1"/>
  </Grid.LayoutTransform>
  <Grid.RowDefinitions>
    <RowDefinition Height="Auto"/>
    <RowDefinition Height="Auto"/>
  </Grid.RowDefinitions>
  <!-- Pestana para agarrar la ventana y moverla. La barra tambien se arrastra
       desde sus huecos, pero entre tantos botones cuesta atinarle. Monta un
       pixel sobre el borde de Root y va por encima, para tapar esa linea y
       verse como parte de la ventana. -->
  <Border x:Name="Asa" Grid.Row="0" Panel.ZIndex="1" HorizontalAlignment="Center"
          Width="72" Height="14" Margin="0,0,0,-1" CornerRadius="7,7,0,0"
          Background="#F21B1B1F" BorderBrush="#33FFFFFF" BorderThickness="1,1,1,0"
          Cursor="SizeAll" ToolTip="Arrastra para mover. Doble clic: volver a la esquina">
    <Border Width="26" Height="3" CornerRadius="1.5" Background="#80FFFFFF"
            VerticalAlignment="Center" Margin="0,2,0,0"/>
  </Border>
  <Border x:Name="Root" Grid.Row="1" CornerRadius="10" Background="#F21B1B1F" BorderBrush="#33FFFFFF"
          BorderThickness="1" Padding="10,7">
    <Border.Effect>
      <DropShadowEffect BlurRadius="14" ShadowDepth="2" Opacity="0.45" Color="#000000"/>
    </Border.Effect>
    <StackPanel Orientation="Vertical">
    <!-- Panel con el texto que se esta leyendo. El ancho es siempre el de la
         barra de controles, que es el del reproductor (Update-BarLayout): sin
         limite, el texto no partiria las lineas y la ventana creceria a lo
         ancho sin fin. -->
    <Grid x:Name="TextPanel" Visibility="Collapsed" Height="147" Margin="0,2,0,8"
          HorizontalAlignment="Right"
          Width="{Binding ActualWidth, ElementName=Bar}">
    <Border CornerRadius="6" Background="#FF26262B" Padding="8,6,2,6">
      <!-- IsUndoEnabled apagado: cada cambio de color del resaltado quedaria
           guardado en el historial de deshacer y la memoria creceria sin fin. -->
      <RichTextBox x:Name="TextView" AutomationProperties.Name="Texto de la lectura" IsReadOnly="True" IsUndoEnabled="False"
                   Background="Transparent" BorderThickness="0" Padding="0"
                   Foreground="#D0D0D6" FontFamily="Segoe UI" FontSize="13"
                   SelectionBrush="#569CF6" SelectionOpacity="0.45"
                   VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
        <RichTextBox.ContextMenu>
          <ContextMenu>
            <MenuItem Header="Copiar" Command="ApplicationCommands.Copy" InputGestureText="Ctrl+C"
                      CommandTarget="{Binding PlacementTarget, RelativeSource={RelativeSource AncestorType=ContextMenu}}"/>
            <MenuItem Header="Seleccionar todo" Command="ApplicationCommands.SelectAll" InputGestureText="Ctrl+A"
                      CommandTarget="{Binding PlacementTarget, RelativeSource={RelativeSource AncestorType=ContextMenu}}"/>
          </ContextMenu>
        </RichTextBox.ContextMenu>
        <FlowDocument PagePadding="0"/>
      </RichTextBox>
    </Border>
    </Grid>
    <Grid x:Name="AlternateVoice" Visibility="Collapsed" Margin="0,0,0,6" HorizontalAlignment="Right"
          Width="{Binding ActualWidth, ElementName=Bar}">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="Auto"/>
      </Grid.ColumnDefinitions>
      <TextBlock Grid.Column="0" Text="Se est&#225; usando otra voz"
                 Foreground="#E6E6EA" FontFamily="Segoe UI" FontSize="12" VerticalAlignment="Center"
                 TextWrapping="Wrap" Margin="2,0,6,0"/>
      <Button x:Name="BtnRetryVoice" Grid.Column="1" Content="Regenerar" FontSize="12"
              Foreground="#9AE6B4" Background="Transparent" BorderThickness="0" Cursor="Hand" Padding="6,2"
              ToolTip="Volver a generar solo este fragmento con la voz disponible"/>
    </Grid>
    <!-- Aviso de la traduccion: la voz propia le cedio la tarjeta grafica al
         traductor, cuando vuelve y un boton para volver ya (ADR 0016). -->
    <Grid x:Name="VoiceNotice" Visibility="Collapsed" Margin="0,0,0,6" HorizontalAlignment="Right"
          Width="{Binding ActualWidth, ElementName=Bar}">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="Auto"/>
      </Grid.ColumnDefinitions>
      <TextBlock x:Name="VoiceNoticeText" Grid.Column="0" Text="Voz propia en pausa mientras traduces"
                 Foreground="#8A8A94" FontFamily="Segoe UI" FontSize="11" VerticalAlignment="Center"
                 TextWrapping="Wrap" Margin="2,0,6,0"/>
      <Button x:Name="BtnVoiceBack" Grid.Column="1" Content="Volver ahora" FontFamily="Segoe UI" FontSize="11"
              Foreground="#9AE6B4" Background="Transparent" BorderThickness="0" Cursor="Hand" Padding="6,1"
              ToolTip="Volver a la voz propia"/>
      <Button x:Name="BtnVoiceBasic" Grid.Column="1" Content="Seguir con la b&#225;sica" FontFamily="Segoe UI" FontSize="11" Visibility="Collapsed"
              Foreground="#9AE6B4" Background="Transparent" BorderThickness="0" Cursor="Hand" Padding="6,1"
              ToolTip="No esperar a tu voz: el resto de esta lectura sigue con la voz b&#225;sica"/>
    </Grid>
    <!-- La barra de controles (1.5.6). Es una rejilla para poder repartirla:
         en una fila o, si el reproductor es angosto, la etiqueta y la posicion
         arriba y los botones abajo, y en lo mas angosto con los menos usados en
         el menu "...". Lo decide Update-BarLayout (Get-PlayerBarLayout), que
         tambien le pone el ancho: es el ancho de todo el reproductor. -->
    <Grid x:Name="Bar" HorizontalAlignment="Right" VerticalAlignment="Center">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="Auto"/>
        <ColumnDefinition Width="Auto"/>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="Auto"/>
      </Grid.ColumnDefinitions>
      <TextBlock x:Name="LangBadge" Grid.Column="0" Text="ES" Foreground="#9AE6B4" FontFamily="Segoe UI"
                 FontSize="10" FontWeight="Bold" VerticalAlignment="Center" Margin="2,0,8,0"/>
      <StackPanel x:Name="BarLeft" Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
        <Button x:Name="BtnBack" Content="-10" FontFamily="Segoe UI" FontSize="10" FontWeight="SemiBold"
                Width="28" Height="26" Foreground="White" Background="Transparent"
                BorderThickness="0" Cursor="Hand" ToolTip="Retroceder 10 segundos"/>
        <Button x:Name="BtnPlay" Content="&#xE769;" FontFamily="Segoe MDL2 Assets" FontSize="14"
                Width="30" Height="30" Foreground="#9AE6B4" Background="#14FFFFFF"
                BorderThickness="0" Cursor="Hand" ToolTip="Pausar o continuar"/>
        <Button x:Name="BtnFwd" Content="+10" FontFamily="Segoe UI" FontSize="10" FontWeight="SemiBold"
                Width="28" Height="26" Foreground="White" Background="Transparent"
                BorderThickness="0" Cursor="Hand" ToolTip="Avanzar 10 segundos"/>
        <Button x:Name="BtnSpeed" Content="1x" FontFamily="Segoe UI" FontSize="10" FontWeight="SemiBold"
                Width="40" Height="26" Foreground="#9AE6B4" Background="Transparent"
                BorderThickness="0" Cursor="Hand" Margin="4,0,0,0"
                ToolTip="Velocidad. Clic: elegir. Rueda: mas rapido o mas lento."/>
        <Button x:Name="BtnVolume" Content="&#xE767;" FontFamily="Segoe MDL2 Assets" FontSize="13"
                Width="30" Height="26" Foreground="#C8C8CC" Background="Transparent"
                BorderThickness="0" Cursor="Hand" Margin="2,0,0,0"
                ToolTip="Volumen. Clic: ajustar. Rueda: subir o bajar."/>
      </StackPanel>
      <!-- La posicion: la barra se estira o se achica con el reproductor; el
           reloj queda a su derecha. -->
      <Grid x:Name="BarPosition" Grid.Column="2" Margin="8,0,0,0" VerticalAlignment="Center">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <Grid x:Name="SeekArea" Grid.Column="0" Height="26" Margin="0,0,8,0">
          <Border x:Name="SeekTrack" Height="4" CornerRadius="2" Background="#3AFFFFFF" VerticalAlignment="Center"/>
          <Border x:Name="BufferBar" Height="4" CornerRadius="2" Background="#55FFFFFF"
                  HorizontalAlignment="Left" VerticalAlignment="Center" Width="0"/>
          <Slider x:Name="Seek" FocusVisualStyle="{StaticResource MarcaFoco}" AutomationProperties.Name="Posicion de la lectura" Minimum="0" Maximum="100" Value="0" VerticalAlignment="Center"
                  Background="Transparent" IsMoveToPointEnabled="True"/>
          <!-- En lugar de la barra, mientras la primera frase tarda mas de 1 s
               (Update-PrepNotice): que se vea que la orden llego. -->
          <TextBlock x:Name="PrepNotice" Text="Preparando el audio..." Visibility="Collapsed" Foreground="#9AE6B4"
                     FontFamily="Segoe UI" FontSize="11" HorizontalAlignment="Center" VerticalAlignment="Center"
                     TextTrimming="CharacterEllipsis" IsHitTestVisible="False"/>
        </Grid>
        <TextBlock x:Name="TimeLabel" Grid.Column="1" Text="0:00 / 0:00" Foreground="#D8D8DC" FontFamily="Segoe UI"
                   FontSize="11" VerticalAlignment="Center" Width="86" TextAlignment="Right"/>
      </Grid>
      <StackPanel x:Name="BarRight" Grid.Column="3" Orientation="Horizontal" HorizontalAlignment="Right"
                  VerticalAlignment="Center">
        <Button x:Name="BtnTranslate" Content="&#xE8C1;" FontFamily="Segoe MDL2 Assets" FontSize="13"
                Width="26" Height="26" Foreground="#C8C8CC" Background="Transparent" Visibility="Collapsed"
                BorderThickness="0" Cursor="Hand" Margin="6,0,0,0"
                ToolTip="Traducir lo que se esta leyendo"/>
        <StackPanel x:Name="ExtrasTranslation" Orientation="Horizontal">
          <Button x:Name="BtnCopyTranslation" Content="&#xE8C8;" FontFamily="Segoe MDL2 Assets" FontSize="13"
                  Width="26" Height="26" Foreground="#C8C8CC" Background="Transparent" Visibility="Collapsed"
                  BorderThickness="0" Cursor="Hand" Margin="6,0,0,0"
                  ToolTip="Copiar la traduccion"/>
          <!-- Modo subtitulos, solo en una traduccion (1.5.1): el mismo ajuste
               de Ajustes, Traduccion. -->
          <Button x:Name="BtnSubtitles" Content="&#xE7F0;" FontFamily="Segoe MDL2 Assets" FontSize="13"
                  Width="26" Height="26" Foreground="#C8C8CC" Background="Transparent" Visibility="Collapsed"
                  BorderThickness="0" Cursor="Hand" Margin="6,0,0,0"
                  ToolTip="Modo subtitulos"/>
        </StackPanel>
        <Button x:Name="BtnText" Content="&#x2261;" FontFamily="Segoe UI" FontSize="15"
                Width="26" Height="26" Foreground="#C8C8CC" Background="Transparent"
                BorderThickness="0" Cursor="Hand" Margin="6,0,0,0"
                ToolTip="Mostrar el texto que se esta leyendo"/>
        <StackPanel x:Name="ExtrasWindow" Orientation="Horizontal">
          <Button x:Name="BtnSettings" Content="&#xE713;" FontFamily="Segoe MDL2 Assets" FontSize="13"
                  Width="26" Height="26" Foreground="#C8C8CC" Background="Transparent"
                  BorderThickness="0" Cursor="Hand" Margin="2,0,0,0" ToolTip="Ajustes"/>
          <!-- El alfiler: no cerrar al terminar, para el modo que se esta viendo
               (lectura o traduccion; la descripcion dice cual). Los dos ajustes
               siguen en Ajustes. -->
          <Button x:Name="BtnPin" Content="&#xE718;" FontFamily="Segoe MDL2 Assets" FontSize="12"
                  Width="26" Height="26" Foreground="#C8C8CC" Background="Transparent"
                  BorderThickness="0" Cursor="Hand" Margin="2,0,0,0" ToolTip="No cerrar al terminar"/>
        </StackPanel>
        <!-- En lo mas angosto, en lugar de los de ExtrasTranslation y
             ExtrasWindow, que pasan al menu MorePopup. -->
        <Button x:Name="BtnMore" ClickMode="Press" Content="&#xE712;" FontFamily="Segoe MDL2 Assets" FontSize="13"
                Width="26" Height="26" Foreground="#C8C8CC" Background="Transparent" Visibility="Collapsed"
                BorderThickness="0" Cursor="Hand" Margin="2,0,0,0" ToolTip="Mas opciones"/>
        <Button x:Name="BtnClose" Content="&#xE711;" FontFamily="Segoe MDL2 Assets" FontSize="12"
                Width="26" Height="26" Foreground="#C8C8CC" Background="Transparent"
                BorderThickness="0" Cursor="Hand" Margin="2,0,0,0" ToolTip="Cerrar"/>
      </StackPanel>
    </Grid>
    </StackPanel>
  </Border>
  <!-- Bordes para cambiar el tamano, en el contorno de la ventana como en
       cualquier aplicacion: cada uno mueve su lado y el opuesto queda quieto.
       Caen sobre el relleno de Root, asi que no tapan ningun control. Los de
       los lados cambian el ancho siempre; los de arriba, abajo y las esquinas
       solo se muestran con el panel de texto abierto, que es lo que crece de
       alto. -->
  <Grid x:Name="Bordes" Grid.Row="1">
    <Thumb x:Name="BordeIzquierda" Style="{StaticResource Borde}" Width="6"
           HorizontalAlignment="Left" Margin="0,10" Cursor="SizeWE"/>
    <Thumb x:Name="BordeDerecha" Style="{StaticResource Borde}" Width="6"
           HorizontalAlignment="Right" Margin="0,10" Cursor="SizeWE"/>
    <Grid x:Name="BordesAlto" Visibility="Collapsed">
    <Thumb x:Name="BordeArriba" Style="{StaticResource Borde}" Height="6"
           VerticalAlignment="Top" Margin="12,0" Cursor="SizeNS"/>
    <Thumb x:Name="BordeAbajo" Style="{StaticResource Borde}" Height="6"
           VerticalAlignment="Bottom" Margin="12,0" Cursor="SizeNS"/>
    <Thumb x:Name="EsquinaArribaIzquierda" Style="{StaticResource Borde}" Width="12" Height="12"
           HorizontalAlignment="Left" VerticalAlignment="Top" Cursor="SizeNWSE"/>
    <Thumb x:Name="EsquinaArribaDerecha" Style="{StaticResource Borde}" Width="12" Height="12"
           HorizontalAlignment="Right" VerticalAlignment="Top" Cursor="SizeNESW"/>
    <Thumb x:Name="EsquinaAbajoIzquierda" Style="{StaticResource Borde}" Width="12" Height="12"
           HorizontalAlignment="Left" VerticalAlignment="Bottom" Cursor="SizeNESW"/>
    <Thumb x:Name="EsquinaAbajoDerecha" Style="{StaticResource Borde}" Width="12" Height="12"
           HorizontalAlignment="Right" VerticalAlignment="Bottom" Cursor="SizeNWSE"/>
    </Grid>
  </Grid>
  <!-- El menu "..." de la barra angosta: los botones que no caben. Cada
       opcion pulsa el suyo, y Update-MoreMenu le copia el icono y el color. -->
  <Popup x:Name="MorePopup" PlacementTarget="{Binding ElementName=BtnMore}" Placement="Top"
         VerticalOffset="-6" StaysOpen="False" AllowsTransparency="True" PopupAnimation="Fade">
    <Border Background="#F81B1B1F" BorderBrush="#33FFFFFF" BorderThickness="1" CornerRadius="8" Padding="4">
      <StackPanel>
        <Button x:Name="MoreCopy" Style="{StaticResource OpcionMenu}">
          <StackPanel Orientation="Horizontal">
            <TextBlock x:Name="MoreCopyIcon" Text="&#xE8C8;" Width="24" Foreground="#C8C8CC"
                       FontFamily="Segoe MDL2 Assets" FontSize="13" VerticalAlignment="Center"/>
            <TextBlock x:Name="MoreCopyText" Foreground="#D8D8DC" FontFamily="Segoe UI" FontSize="12"
                       VerticalAlignment="Center"/>
          </StackPanel>
        </Button>
        <Button x:Name="MoreSubtitles" Style="{StaticResource OpcionMenu}">
          <StackPanel Orientation="Horizontal">
            <TextBlock x:Name="MoreSubtitlesIcon" Text="&#xE7F0;" Width="24" Foreground="#C8C8CC"
                       FontFamily="Segoe MDL2 Assets" FontSize="13" VerticalAlignment="Center"/>
            <TextBlock x:Name="MoreSubtitlesText" Foreground="#D8D8DC" FontFamily="Segoe UI" FontSize="12"
                       VerticalAlignment="Center"/>
          </StackPanel>
        </Button>
        <Button x:Name="MoreSettings" Style="{StaticResource OpcionMenu}" AutomationProperties.Name="Ajustes">
          <StackPanel Orientation="Horizontal">
            <TextBlock x:Name="MoreSettingsIcon" Text="&#xE713;" Width="24" Foreground="#C8C8CC"
                       FontFamily="Segoe MDL2 Assets" FontSize="13" VerticalAlignment="Center"/>
            <TextBlock Text="Ajustes" Foreground="#D8D8DC" FontFamily="Segoe UI" FontSize="12"
                       VerticalAlignment="Center"/>
          </StackPanel>
        </Button>
        <Button x:Name="MorePin" Style="{StaticResource OpcionMenu}" AutomationProperties.Name="No cerrar al terminar">
          <StackPanel Orientation="Horizontal">
            <TextBlock x:Name="MorePinIcon" Text="&#xE718;" Width="24" Foreground="#C8C8CC"
                       FontFamily="Segoe MDL2 Assets" FontSize="12" VerticalAlignment="Center"/>
            <TextBlock Text="No cerrar al terminar" Foreground="#D8D8DC" FontFamily="Segoe UI" FontSize="12"
                       VerticalAlignment="Center"/>
          </StackPanel>
        </Button>
      </StackPanel>
    </Border>
  </Popup>
  <!-- Las velocidades, en fila sobre el boton. Se cierra sola al elegir o al
       hacer clic en otra parte. -->
  <Popup x:Name="SpeedPopup" PlacementTarget="{Binding ElementName=BtnSpeed}" Placement="Top"
         VerticalOffset="-6" StaysOpen="False" AllowsTransparency="True" PopupAnimation="Fade">
    <Border Background="#F81B1B1F" BorderBrush="#33FFFFFF" BorderThickness="1" CornerRadius="8" Padding="4">
      <StackPanel x:Name="SpeedList" Orientation="Horizontal"/>
    </Border>
  </Popup>
  <!-- El volumen: un fader vertical sobre el boton, con el porcentaje arriba.
       Se cierra solo al hacer clic en otra parte. -->
  <Popup x:Name="VolumePopup" PlacementTarget="{Binding ElementName=BtnVolume}" Placement="Top"
         VerticalOffset="-6" StaysOpen="False" AllowsTransparency="True" PopupAnimation="Fade">
    <Border Background="#F81B1B1F" BorderBrush="#33FFFFFF" BorderThickness="1" CornerRadius="8"
            Padding="6,8,6,8">
      <StackPanel Orientation="Vertical" HorizontalAlignment="Center">
        <TextBlock x:Name="VolumeLabel" Text="100 %" Foreground="#D8D8DC" FontFamily="Segoe UI"
                   FontSize="11" FontWeight="SemiBold" TextAlignment="Center" Width="42"/>
        <Slider x:Name="VolumeFader" AutomationProperties.Name="Volumen" Style="{StaticResource Fader}" Orientation="Vertical"
                Minimum="0" Maximum="100" Value="100" SmallChange="5" LargeChange="10"
                IsMoveToPointEnabled="True" Height="112" Width="28" Margin="0,8,0,0"/>
      </StackPanel>
    </Border>
  </Popup>
  <!-- El diccionario del panel (ADR 0017), junto a la palabra buscada. Se
       cierra solo al hacer clic en otra parte. Los textos se ponen por
       codigo; los TextBlock ocultos dejan los colores del tema a mano. -->
  <Popup x:Name="DictPopup" Placement="Bottom" StaysOpen="False" AllowsTransparency="True" PopupAnimation="Fade">
    <Border Background="#F81B1B1F" BorderBrush="#33FFFFFF" BorderThickness="1" CornerRadius="8"
            Padding="12,10,12,10" Width="340">
      <ScrollViewer x:Name="DictScroll" MaxHeight="380" VerticalScrollBarVisibility="Auto">
        <StackPanel>
          <TextBlock Visibility="Collapsed" Foreground="#E6E6EA" Background="#26FFFFFF"/>
          <TextBlock Visibility="Collapsed" Foreground="#D8D8DC"/>
          <TextBlock Visibility="Collapsed" Foreground="#8A8A94"/>
          <TextBlock Visibility="Collapsed" Foreground="#7C7C84"/>
          <TextBlock Visibility="Collapsed" Foreground="#9AE6B4"/>
          <StackPanel x:Name="DictBody"/>
        </StackPanel>
      </ScrollViewer>
    </Border>
  </Popup>
  </Grid>
</Window>
'@

# Tema de color (ajustes Theme y Accent): el XAML esta escrito en oscuro y se
# adapta antes de cargarlo.
$script:paleta = Get-ThemePalette -Mode (Resolve-ThemeMode -Mode ([string]$settings.Theme) -SystemLight (Test-SystemLightTheme)) -Accent ([string]$settings.Accent)
Set-UiLanguage (Resolve-UiLanguage -Setting ([string]$settings.Language))
$xaml = ConvertTo-DynamicXaml -Xaml (Add-AutomationNames (Convert-XamlLanguage $xaml))

$reader = New-Object IO.StringReader($xaml)
$xmlReader = [Xml.XmlReader]::Create($reader)
$window = [Windows.Markup.XamlReader]::Load($xmlReader)
Set-ThemeResources -Resources $window.Resources -Palette $script:paleta

$ui = @{}
foreach ($name in @('Root','LangBadge','BtnBack','BtnPlay','BtnFwd','BtnSpeed','BufferBar','Seek','TimeLabel','BtnText','BtnClose','TextPanel','TextView','Bar','Bordes',
                    'Asa','Zoom','BtnSettings','SpeedPopup','SpeedList','Escala',
                    'BtnVolume','VolumePopup','VolumeLabel','VolumeFader',
                    'BtnTranslate','BtnCopyTranslation','BtnSubtitles','VoiceNotice','VoiceNoticeText','BtnVoiceBack','BtnVoiceBasic','AlternateVoice','BtnRetryVoice',
                    'BtnPin','DictPopup','DictScroll','DictBody','PrepNotice','SeekTrack',
                    'BarLeft','BarPosition','BarRight','SeekArea','ExtrasTranslation','ExtrasWindow',
                    'BordesAlto','BtnMore','MorePopup','MoreCopy','MoreCopyIcon','MoreSubtitles',
                    'MoreSubtitlesIcon','MoreSettings','MoreSettingsIcon','MorePin','MorePinIcon',
                    'MoreCopyText','MoreSubtitlesText')) {
    $ui[$name] = $window.FindName($name)
}
Enable-LiveRegion $ui.PrepNotice, $ui.VoiceNoticeText, $ui.AlternateVoice.Children[0]

# Opacidad: translucida en reposo, para no tapar del todo lo que hay detras, y
# opaca mientras la usas. Un clic sobre ella la activa y un clic en cualquier
# otra parte la desactiva; Windows avisa de ambos. Al ocultarse tambien se
# desactiva, asi que cada lectura vuelve a aparecer translucida.
$script:opacidadReposo = [Math]::Max(0.3, [Math]::Min(1.0, [double]$settings.PlayerOpacity))
$window.Opacity = $script:opacidadReposo
$window.Add_Activated({ $window.Opacity = 1.0 })
$window.Add_Deactivated({ $window.Opacity = $script:opacidadReposo })

# Tamano de todo el reproductor y de la letra del panel de texto. Los dos se
# cambian desde los ajustes (lib\ReadAloud.Settings.ps1).
function Set-PlayerScale {
    param([double]$Value)
    $escala = [Math]::Max(0.8, [Math]::Min(1.6, $Value))
    $ui.Zoom.ScaleX = $escala
    $ui.Zoom.ScaleY = $escala
}

$script:fuente = [Math]::Max(10, [Math]::Min(22, [double]$settings.TextFontSize))
$ui.TextView.FontSize = $script:fuente
Set-PlayerScale ([double]$settings.PlayerScale)

# El ancho del reproductor (1.5.6): 0 es el natural. Se cambia arrastrando los
# bordes de los lados, o en los ajustes, y se guarda como PanelWidth: es el
# mismo que el del panel de texto, abierto o cerrado.
$script:panelAncho = 0.0
$script:barLayout = $null

function Get-BarControlsWidth {
    # Lo que ocupan unos botones de la barra con sus margenes; los escondidos
    # no cuentan, salvo con -All.
    param([object[]]$Controls, [switch]$All)
    $suma = 0.0
    foreach ($c in $Controls) {
        if (-not $All -and $c.Visibility -eq 'Collapsed') { continue }
        $suma += $c.Width + $c.Margin.Left + $c.Margin.Right
    }
    return $suma
}

function Update-BarLayout {
    # Reparte la barra en el ancho del reproductor (Get-PlayerBarLayout): una
    # fila, dos, o dos con el menu "...". Hay que llamarla cuando cambia lo que
    # va en ella: la etiqueta del modo, que botones se ven, el ancho pedido o
    # la escala.
    $infinito = New-Object Windows.Size([double]::PositiveInfinity, [double]::PositiveInfinity)
    $ui.LangBadge.Measure($infinito)
    $insignia = $ui.LangBadge.DesiredSize.Width
    $ui.LangBadge.InvalidateMeasure()

    $izquierda = Get-BarControlsWidth @($ui.BtnBack, $ui.BtnPlay, $ui.BtnFwd, $ui.BtnSpeed, $ui.BtnVolume)
    $derecha = Get-BarControlsWidth @($ui.BtnTranslate, $ui.BtnCopyTranslation, $ui.BtnSubtitles, $ui.BtnText,
                                      $ui.BtnSettings, $ui.BtnPin, $ui.BtnClose)
    # La derecha con el menu: BtnMore cuenta aunque ahora este escondido.
    $corta = (Get-BarControlsWidth @($ui.BtnTranslate, $ui.BtnText, $ui.BtnClose)) +
             (Get-BarControlsWidth @($ui.BtnMore) -All)

    # Como mucho el 90 % del area de trabajo, sin contar el borde y el relleno.
    $maximo = [Windows.SystemParameters]::WorkArea.Width * 0.9 / $ui.Zoom.ScaleX - 22

    $l = Get-PlayerBarLayout -Width $script:panelAncho -Badge $insignia -Left $izquierda -Right $derecha `
                             -RightCompact $corta -MaxWidth $maximo
    $antes = $script:barLayout
    $script:barLayout = $l

    $ui.Bar.Width = $l.Width
    $dos = $l.Rows -eq 2
    $filaBotones = $(if ($dos) { 1 } else { 0 })
    [Windows.Controls.Grid]::SetRow($ui.BarLeft, $filaBotones)
    [Windows.Controls.Grid]::SetColumn($ui.BarLeft, $(if ($dos) { 0 } else { 1 }))
    [Windows.Controls.Grid]::SetColumnSpan($ui.BarLeft, $(if ($dos) { 3 } else { 1 }))
    [Windows.Controls.Grid]::SetRow($ui.BarRight, $filaBotones)
    [Windows.Controls.Grid]::SetColumn($ui.BarPosition, $(if ($dos) { 1 } else { 2 }))
    [Windows.Controls.Grid]::SetColumnSpan($ui.BarPosition, $(if ($dos) { 3 } else { 1 }))
    $ui.BarPosition.Margin = New-Object Windows.Thickness($(if ($dos) { 0 } else { 8 }), 0, 0, $(if ($dos) { 2 } else { 0 }))
    $ui.LangBadge.Margin = New-Object Windows.Thickness(2, 0, 8, $(if ($dos) { 2 } else { 0 }))

    $extras = $(if ($l.Overflow) { 'Collapsed' } else { 'Visible' })
    $ui.ExtrasTranslation.Visibility = $extras
    $ui.ExtrasWindow.Visibility = $extras
    $ui.BtnMore.Visibility = $(if ($l.Overflow) { 'Visible' } else { 'Collapsed' })
    if (-not $l.Overflow) { $ui.MorePopup.IsOpen = $false }
    elseif ($ui.MorePopup.IsOpen) { Update-MoreMenu }

    # La ventana cambio de tamano: vuelve a su esquina inferior derecha.
    $cambio = ($null -eq $antes) -or ($antes.Width -ne $l.Width) -or ($antes.Rows -ne $l.Rows)
    if ($cambio -and $window.IsVisible) {
        $window.UpdateLayout()
        Set-PlayerPosition
    }
}

function Update-MoreMenu {
    # Cada opcion del menu "..." es un boton que no cupo en la barra: se ofrece
    # si el suyo se veria, con su mismo icono y color (el alfiler clavado o los
    # subtitulos activos se ven encendidos).
    foreach ($nombre in @('Copy', 'Subtitles', 'Settings', 'Pin')) {
        $boton = $ui[$(if ($nombre -eq 'Copy') { 'BtnCopyTranslation' } else { 'Btn' + $nombre })]
        $ui['More' + $nombre].Visibility = $boton.Visibility
        $ui['More' + $nombre + 'Icon'].Text = [string]$boton.Content
        $ui['More' + $nombre + 'Icon'].Foreground = $boton.Foreground
    }
}

# Posicion: la ventana se ancla por su esquina inferior derecha. Asi aparece
# abajo a la derecha, y al abrir el panel de texto crece hacia arriba sin que
# la barra de controles se mueva.
#
# Las versiones anteriores guardaban la esquina superior izquierda, y esa
# posicion se descarta a proposito: con el panel la ventana cambia de alto, y
# anclada por arriba la barra se desplazaba hacia abajo o se salia de la vista.
$script:ancla = $null

if (Test-Path -LiteralPath $paths.StateFile) {
    try {
        $savedState = Get-Content -LiteralPath $paths.StateFile -Raw -Encoding UTF8 | ConvertFrom-Json
        $propiedades = $savedState.PSObject.Properties.Name
        if (($propiedades -contains 'Right') -and ($propiedades -contains 'Bottom')) {
            $script:ancla = @{ Right = [double]$savedState.Right; Bottom = [double]$savedState.Bottom }
        }
    } catch { }
}

function Set-PlayerPosition {
    # Coloca la ventana segun su esquina inferior derecha: la de la pantalla si
    # nunca la moviste, o la que dejaste al arrastrarla.
    $ancho = $window.ActualWidth
    $alto = $window.ActualHeight
    if ($ancho -le 0) { $ancho = 480 }
    if ($alto -le 0) { $alto = 50 }

    $area = [Windows.SystemParameters]::WorkArea
    $derecha = $area.Right - 12
    $abajo = $area.Bottom - 12

    if ($null -ne $script:ancla) {
        $derecha = $script:ancla.Right
        $abajo = $script:ancla.Bottom
    }

    $izquierda = $derecha - $ancho
    $arriba = $abajo - $alto

    # La esquina guardada puede ser de un monitor que ya no esta conectado. Si
    # la ventana no cabe entera en el escritorio actual, vuelve a la esquina.
    $pantallaIzq = [Windows.SystemParameters]::VirtualScreenLeft
    $pantallaArr = [Windows.SystemParameters]::VirtualScreenTop
    $pantallaDer = $pantallaIzq + [Windows.SystemParameters]::VirtualScreenWidth
    $pantallaAba = $pantallaArr + [Windows.SystemParameters]::VirtualScreenHeight

    $cabe = ($izquierda -ge $pantallaIzq) -and ($arriba -ge $pantallaArr) -and
            ($derecha -le $pantallaDer) -and ($abajo -le $pantallaAba)

    if (-not $cabe) {
        $script:ancla = $null
        $izquierda = $area.Right - 12 - $ancho
        $arriba = $area.Bottom - 12 - $alto
    }

    $window.Left = $izquierda
    $window.Top = $arriba
}

Set-PlayerPosition

# Dos reproductores en vez de uno. Abrir un archivo cuesta cerca de medio
# segundo, y hacerlo al terminar el fragmento anterior dejaba ese hueco de
# silencio en cada cambio, con lo que todas las transiciones sonaban igual de
# largas. Mientras uno suena, el otro ya tiene cargado el fragmento siguiente
# y el relevo es inmediato. Asi las unicas pausas que se oyen son las que el
# texto pide.
$players = @(
    (New-Object Windows.Media.MediaPlayer),
    (New-Object Windows.Media.MediaPlayer)
)

# Audio continuo (ContinuousAudio, lib\ReadAloud.Audio.cs): un flujo por
# lectura al que se anaden las frases mientras suena la anterior. Los dos
# MediaPlayer de arriba son el respaldo. Compilarlo tarda unas decimas: se hace
# en otro hilo, y hasta que esta listo se lee con ellos.
$script:pcmOutput = $false
$script:pcmFailures = 0
$script:wpfPlayers = $players
$script:pcmPlayers = $null
$sync.PcmEngine = ''

function Set-AudioOutput {
    # Elige con que se lee lo que sigue. Los reproductores que se dejan quedan
    # cerrados; los otros toman la velocidad y el volumen actuales.
    param([bool]$Continuous)
    if ($Continuous -eq $script:pcmOutput) { return }
    foreach ($p in $players) { $p.Close() }
    Stop-Settle
    $script:settled = @($null, $null)
    $script:pcmOutput = $Continuous
    $script:players = $(if ($Continuous) { $script:pcmPlayers } else { $script:wpfPlayers })
    $state.Active = 0
    $state.PreloadIndex = -1
    $state.ActivePcm = $null
    foreach ($p in $players) {
        $p.SpeedRatio = $script:speed
        $p.Volume = $script:volume
    }
}

function Update-AudioOutput {
    # Entre lecturas, con todo parado. Tras tres fallos del dispositivo en la
    # misma sesion no se insiste mas.
    if ($null -eq $script:pcmPlayers -and $settings.ContinuousAudio -and $sync.PcmEngine -eq 'listo') {
        try {
            $context = New-Object Windows.Threading.DispatcherSynchronizationContext($window.Dispatcher)
            $script:pcmPlayers = @((New-Object ReadAloud.PcmStream($context)), (New-Object ReadAloud.PcmStream($context)))
            foreach ($p in $script:pcmPlayers) { Connect-PlayerEvents $p }
        } catch {
            $script:pcmPlayers = $null
            $sync.PcmEngine = 'error'
            Write-DaemonLog ('Audio continuo no disponible: {0}' -f $_.Exception.Message)
        }
    }
    Set-AudioOutput ([bool]$settings.ContinuousAudio -and $null -ne $script:pcmPlayers -and $script:pcmFailures -lt 3)
}

function Add-LiveChunks {
    # Anade al flujo las frases ya listas, hasta tres por delante. Si no admite
    # la siguiente (otra frecuencia, o ya acabo), sigue por MediaEnded.
    $pack = $state.ActivePcm
    if (!$pack -or !$pack.Live -or $pack.Full -or $state.Finished) { return }
    for ($i = $pack.Last + 1; $i -lt $state.Chunks.Count -and $i -le $state.PlayIndex + 3; $i++) {
        if (!$state.Chunks[$i].Ready) { return }
        $start = (Get-ActivePlayer).Append($state.Chunks[$i].Wav)
        if ($start -lt 0) { $pack.Full = $true; return }
        $pack.Starts.Add($start)
        $pack.Wavs.Add($state.Chunks[$i].Wav)
        $pack.Last = $i
    }
}

function Get-ActivePlayer { return $players[$state.Active] }
function Get-IdlePlayer   { return $players[1 - $state.Active] }

# Arranque a otra velocidad: ver Test-SettleNeeded en
# ReadAloud.Player.ps1. $script:settled[i] es la velocidad a la que ya sono el
# reproductor i desde que se abrio su archivo ($null si aun no sono);
# $script:settling, los arranques callados en curso: @{ Slot; Target (segundos
# del archivo); Mode ('sonar' o 'precarga'); Speed; Watch }.
$script:settled = @($null, $null)
$script:settling = New-Object System.Collections.Generic.List[object]
$relojAsentar = New-Object Windows.Threading.DispatcherTimer
$relojAsentar.Interval = [TimeSpan]::FromMilliseconds(30)

function Get-PlayerSlot {
    param($Player)
    if ([object]::ReferenceEquals($Player, $players[0])) { return 0 }
    return 1
}

function Find-Settle {
    param([int]$Slot)
    foreach ($r in $script:settling) { if ($r.Slot -eq $Slot) { return $r } }
    return $null
}

function Stop-Settle {
    # Olvida el arranque callado de un reproductor (Slot) o de los dos (-1),
    # sin tocar el reproductor.
    param([int]$Slot = -1)
    foreach ($r in $script:settling.ToArray()) {
        if ($Slot -lt 0 -or $r.Slot -eq $Slot) { [void]$script:settling.Remove($r) }
    }
    if ($script:settling.Count -eq 0) { $relojAsentar.Stop() }
}

function Start-Settle {
    # Arranca callado el reproductor Slot en Target (segundos de su archivo), a
    # la velocidad actual. Cuando empieza a sonar, el reloj lo pausa y lo
    # vuelve a Target: 'sonar' sigue con su volumen (si la lectura no esta en
    # pausa); 'precarga' queda pausado ahi, listo para el relevo.
    param([int]$Slot, [double]$Target, [string]$Mode)
    Stop-Settle -Slot $Slot
    $p = $players[$Slot]
    $p.Volume = 0
    try { $p.Position = [timespan]::FromSeconds($Target) } catch { }
    $p.Play()
    $p.SpeedRatio = $script:speed
    $script:settled[$Slot] = $null
    [void]$script:settling.Add(@{
        Slot = $Slot; Target = $Target; Mode = $Mode; Speed = $script:speed
        Watch = [Diagnostics.Stopwatch]::StartNew()
    })
    $relojAsentar.Start()
}

function Suspend-Settle {
    # Corta el arranque callado de Slot y lo deja pausado en su punto, con el
    # volumen de siempre. Su archivo sigue sin haber sonado a esta velocidad:
    # el proximo Play vuelve a arrancar callado.
    param([int]$Slot)
    $r = Find-Settle -Slot $Slot
    if ($null -eq $r) { return }
    Stop-Settle -Slot $Slot
    $p = $players[$Slot]
    $p.Pause()
    try { $p.Position = [timespan]::FromSeconds($r.Target) } catch { }
    $p.Volume = $script:volume
}

$relojAsentar.Add_Tick({
    foreach ($r in $script:settling.ToArray()) {
        $p = $players[$r.Slot]
        $pos = 0.0
        try { $pos = $p.Position.TotalSeconds } catch { }
        if (-not (Test-SettleDone -ElapsedMs $r.Watch.Elapsed.TotalMilliseconds -Position $pos -Target $r.Target)) { continue }

        [void]$script:settling.Remove($r)
        # Pausado vuelve al punto: asi no se cuela nada de lo que sono callado.
        $p.Pause()
        try { $p.Position = [timespan]::FromSeconds($r.Target) } catch { }
        $script:settled[$r.Slot] = $r.Speed
        if ($r.Mode -eq 'sonar' -and $r.Slot -eq $state.Active) {
            $p.Volume = $script:volume
            if ($state.IsPlaying) { $p.Play() }
        }
    }
    if ($script:settling.Count -eq 0) { $relojAsentar.Stop() }
})

function Get-ActivePosition {
    # Segundos del archivo que suena. Mientras arranca callado, el punto
    # pedido: la barra y la palabra resaltada no se adelantan con el salto. Lo
    # mismo mientras se abre el archivo: dos saltos seguidos se suman.
    if ($null -ne $state.PendingSeek) { return [Math]::Max(0.0, [double]$state.PendingSeek) }
    $r = Find-Settle -Slot $state.Active
    $position = if ($null -ne $r) { [double]$r.Target } else { (Get-ActivePlayer).Position.TotalSeconds }
    if ($state.ActivePcm) {
        $position -= $state.ActivePcm.Starts[$state.PlayIndex - $state.ActivePcm.First]
    }
    return [Math]::Max(0.0,[double]$position)
}

function Step-PcmPosition {
    $pack = $state.ActivePcm
    if (!$pack -or $state.Finished -or $state.WaitingForNext -or $null -ne $state.PendingSeek) { return }
    if ($null -ne (Find-Settle -Slot $state.Active)) { return }
    $player = Get-ActivePlayer
    if (!$player.Source -or $player.Source.LocalPath -ne $pack.Path) { return }
    $i = $pack.First + (Get-WordIndexAt -Starts $pack.Starts -Position $player.Position.TotalSeconds)
    if ($state.PlayIndex -ne $i) {
        $state.PlayIndex = $i
        Update-ModeBadge
    }
}

function Resume-ActivePlayer {
    # Sigue con el reproductor que suena tras una pausa. Si su archivo aun no
    # sono a esta velocidad (se abrio en pausa, o la velocidad cambio durante
    # la pausa), arranca callado donde esta.
    $slot = $state.Active
    $r = Find-Settle -Slot $slot
    if ($null -ne $r) { $r.Mode = 'sonar'; return }
    $p = $players[$slot]
    if (!$script:pcmOutput -and (Test-SettleNeeded -Speed $script:speed -SettledSpeed $script:settled[$slot])) {
        Start-Settle -Slot $slot -Target $p.Position.TotalSeconds -Mode 'sonar'
    } else {
        $p.Play()
    }
}

function Update-SettleForSpeed {
    # La velocidad cambio. El que suena sigue sin mas: cambiarla con el audio
    # en marcha no se salta nada. Lo que estaba arrancando callado y el
    # fragmento siguiente ya precargado se vuelven a preparar a la nueva.
    for ($slot = 0; $slot -lt 2; $slot++) {
        $r = Find-Settle -Slot $slot
        if ($null -ne $r) {
            $modo = $r.Mode
            $punto = $r.Target
            if (!$script:pcmOutput -and (Test-SettleNeeded -Speed $script:speed -SettledSpeed $null)) {
                Start-Settle -Slot $slot -Target $punto -Mode $modo
            } else {
                # A 1x ya no hace falta: queda en su punto y, si debia sonar, suena.
                Suspend-Settle -Slot $slot
                if ($modo -eq 'sonar' -and $slot -eq $state.Active -and $state.IsPlaying) { $players[$slot].Play() }
            }
            continue
        }
        if ($slot -eq $state.Active) {
            # Sonando, ya va a la nueva velocidad; en pausa, el Play que siga
            # arranca callado.
            $script:settled[$slot] = $(if ($state.IsPlaying) { $script:speed } else { $null })
        } elseif ($state.PreloadIndex -ge 0 -and !$script:pcmOutput -and (Test-SettleNeeded -Speed $script:speed -SettledSpeed $null)) {
            Start-Settle -Slot $slot -Target 0 -Mode 'precarga'
        } else {
            $script:settled[$slot] = $null
        }
    }
}

# Velocidades de la lista del boton. Se cambia la velocidad de reproduccion, no
# la de sintesis: asi el cambio es inmediato y no hay que regenerar el audio.
$speedSteps = @(0.5, 0.75, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0)
$script:speed = 1.0

if ($savedState -and $savedState.PSObject.Properties.Name -contains 'Speed') {
    $saved = [double]$savedState.Speed
    if ($speedSteps -contains $saved) { $script:speed = $saved }
}

# Volumen del reproductor (0 a 1). Es el de esta aplicacion: no toca el volumen
# de Windows. El fader del boton da cualquier valor de 0 a 100 %; la rueda y
# las ordenes 'louder' y 'quieter' suben y bajan de a 5 %.
$volumeSteps = @(0..20 | ForEach-Object { $_ / 20.0 })
$script:volumeSincronizando = $false
$script:volumePendiente = $false
$script:volume = 1.0

if ($savedState -and $savedState.PSObject.Properties.Name -contains 'Volume') {
    $saved = [double]$savedState.Volume
    if ($saved -ge 0.0 -and $saved -le 1.0) { $script:volume = $saved }
}

# "Mas significados" del diccionario queda como se dejo la ultima vez, tambien
# en las palabras siguientes. $null: aun sin elegir (abierto, salvo que este
# "Explicar en esta frase").
$script:dictMoreOpen = $null
if ($savedState -and $savedState.PSObject.Properties.Name -contains 'DictMore') { $script:dictMoreOpen = [bool]$savedState.DictMore }

function Save-PlayerState {
    # Se guarda en cada cambio y no solo al cerrar: si el proceso se corta a
    # la fuerza, la velocidad elegida no se pierde.
    try {
        $estado = @{ Speed = $script:speed; Volume = $script:volume; TextPanel = $script:panelVisible }

        if ($script:panelAlto -gt 0) { $estado.PanelHeight = $script:panelAlto }
        if ($script:panelAncho -gt 0) { $estado.PanelWidth = $script:panelAncho }
        if ($null -ne $script:dictMoreOpen) { $estado.DictMore = [bool]$script:dictMoreOpen }

        # Solo se guarda la esquina si la moviste a mano; si no, se usa la de
        # la pantalla, que sigue siendo valida aunque cambie la resolucion.
        if ($null -ne $script:ancla) {
            $estado.Right = $script:ancla.Right
            $estado.Bottom = $script:ancla.Bottom
        }

        $estado |
            ConvertTo-Json |
            Set-Content -LiteralPath $paths.StateFile -Encoding UTF8
    } catch { }
}

function Set-PlaybackSpeedValue {
    param([double]$Value)

    $antes = $script:speed
    $script:speed = $Value
    $sync.Speed = $Value
    if ($antes -ne $Value) { Write-ActionEvent 'velocidad' ([ordered]@{ desde = $antes; valor = $Value }) }
    foreach ($p in $players) { $p.SpeedRatio = $script:speed }
    if ($antes -ne $Value) { Update-SettleForSpeed }
    $ui.BtnSpeed.Content = Format-Speed $script:speed
    foreach ($b in $ui.SpeedList.Children) {
        if ([double]$b.Tag -eq $script:speed) {
            $b.Foreground = $colores.Encendido
            $b.Background = $colores.Elegido
        } else {
            $b.Foreground = $colores.Texto
            $b.Background = $colores.Ninguno
        }
    }
    Save-PlayerState
}

function Set-PlaybackSpeed {
    # Un paso mas rapido (1) o mas lento (-1): la rueda sobre el boton y las
    # ordenes 'faster' y 'slower' de read_aloud.ps1.
    param([int]$Direction)

    Set-PlaybackSpeedValue (Get-NextStep -Steps $speedSteps -Current $script:speed -Direction $Direction)
}

foreach ($paso in $speedSteps) {
    $boton = New-Object Windows.Controls.Button
    $boton.Content = Format-Speed $paso
    $boton.Tag = $paso
    $boton.Width = 40
    $boton.Height = 26
    $boton.FontFamily = New-Object Windows.Media.FontFamily('Segoe UI')
    $boton.FontSize = 11
    $boton.FontWeight = [Windows.FontWeights]::SemiBold
    $boton.Add_Click({
        param($sender, $e)
        Set-PlaybackSpeedValue ([double]$sender.Tag)
        $ui.SpeedPopup.IsOpen = $false
    })
    [void]$ui.SpeedList.Children.Add($boton)
}

function Set-PlaybackVolumeValue {
    # -NoSave: mientras se arrastra el fader el valor cambia decenas de veces
    # por segundo; se guarda una sola vez al soltarlo o al cerrar la lista.
    param([double]$Value, [switch]$NoSave)

    $script:volume = [Math]::Max(0.0, [Math]::Min(1.0, $Value))
    for ($slot = 0; $slot -lt 2; $slot++) {
        # El que arranca callado sigue callado: toma el volumen al terminar.
        if ($null -eq (Find-Settle -Slot $slot)) { $players[$slot].Volume = $script:volume }
    }

    # El icono dice de un vistazo si esta en silencio; el detalle, en el aviso.
    if ($script:volume -le 0.0) { $ui.BtnVolume.Content = [string][char]0xE74F } else { $ui.BtnVolume.Content = [string][char]0xE767 }
    Set-ButtonHint $ui.BtnVolume ((T 'Volumen {0}. Clic: ajustar. Rueda: subir o bajar.') -f (Format-VolumePercent $script:volume))
    $ui.VolumeLabel.Text = Format-VolumePercent $script:volume

    # El fader sigue al volumen cuando este cambia por la rueda o por una
    # orden; la guarda evita que ese cambio vuelva a entrar como si lo hubiera
    # movido la persona.
    $script:volumeSincronizando = $true
    try { $ui.VolumeFader.Value = [Math]::Round($script:volume * 100) }
    finally { $script:volumeSincronizando = $false }

    if ($NoSave) { $script:volumePendiente = $true } else { Save-PlayerState; $script:volumePendiente = $false }
}

function Save-PendingVolume {
    if ($script:volumePendiente) { Save-PlayerState; $script:volumePendiente = $false }
}

function Set-PlaybackVolume {
    # Un paso mas alto (1) o mas bajo (-1): la rueda sobre el boton y las
    # ordenes 'louder' y 'quieter'.
    param([int]$Direction)

    Set-PlaybackVolumeValue (Get-NextStep -Steps $volumeSteps -Current $script:volume -Direction $Direction)
}

# El fader: arrastrar la perilla o hacer clic en la pista cambia el volumen al
# instante, sin cerrar la lista. La rueda sobre el fader sube y baja de a 5 %.
$ui.VolumeFader.Add_ValueChanged({
    param($sender, $e)
    if ($script:volumeSincronizando) { return }
    Set-PlaybackVolumeValue ([Math]::Round($e.NewValue) / 100.0) -NoSave
})

function Enable-SliderTrackDrag {
    # Un clic en la pista lleva la perilla ahi (IsMoveToPointEnabled, que el
    # deslizador debe tener), pero WPF no empieza a arrastrarla: si se sigue
    # moviendo con el boton pulsado, no pasaba nada. Este manejador, que recibe
    # el clic aunque el deslizador ya lo diera por atendido, le entrega el clic
    # a la perilla para que siga al raton. Lo usan el volumen y los
    # deslizadores del panel de ajustes.
    param([Windows.Controls.Slider]$Slider)

    $Slider.AddHandler([Windows.UIElement]::PreviewMouseLeftButtonDownEvent, [Windows.Input.MouseButtonEventHandler]{
        param($sender, $e)
        $pista = $sender.Template.FindName('PART_Track', $sender)
        if ($null -eq $pista -or $pista.Thumb.IsMouseOver -or $pista.Thumb.IsDragging) { return }
        $pista.UpdateLayout()
        $clic = New-Object Windows.Input.MouseButtonEventArgs($e.MouseDevice, $e.Timestamp, [Windows.Input.MouseButton]::Left)
        $clic.RoutedEvent = [Windows.UIElement]::MouseLeftButtonDownEvent
        $clic.Source = $pista.Thumb
        $pista.Thumb.RaiseEvent($clic)
    }, $true)
}
Enable-SliderTrackDrag $ui.VolumeFader
$ui.VolumeFader.Add_PreviewMouseLeftButtonUp({ Save-PendingVolume })
$ui.VolumeFader.Add_LostMouseCapture({ Save-PendingVolume })
$ui.VolumeFader.Add_MouseWheel({
    param($sender, $e)
    if ($e.Delta -gt 0) { Set-PlaybackVolume -Direction 1 } else { Set-PlaybackVolume -Direction -1 }
    $e.Handled = $true
})

function Enable-PopupKeys {
    # Un menu del reproductor con el teclado: si se abrio con el, el foco entra
    # en Primero (un bloque que da el control); Tab y las flechas dan la vuelta
    # dentro; Escape lo cierra, y al cerrarse el foco vuelve a su boton. Abierto
    # con el raton no se mueve nada.
    param($Popup, $Button, [scriptblock]$Primero)

    [Windows.Input.KeyboardNavigation]::SetTabNavigation($Popup.Child, 'Cycle')
    [Windows.Input.KeyboardNavigation]::SetDirectionalNavigation($Popup.Child, 'Cycle')
    $Popup.Tag = @{ Button = $Button; First = $Primero; Keys = $false }
    $Popup.Add_Opened({
        param($origen)
        $origen.Tag.Keys = [Windows.Input.InputManager]::Current.MostRecentInputDevice -is [Windows.Input.KeyboardDevice]
        if (-not $origen.Tag.Keys) { return }
        $a = & $origen.Tag.First
        if ($null -ne $a) { [void][Windows.Input.Keyboard]::Focus($a) }
    })
    $Popup.Child.Tag = $Popup
    $Popup.Child.Add_PreviewKeyDown({
        param($origen, $e)
        if ($e.Key -ne 'Escape') { return }
        $e.Handled = $true
        $origen.Tag.Tag.Keys = $true
        $origen.Tag.IsOpen = $false
    })
    $Popup.Add_Closed({
        param($origen)
        if ($origen.Tag.Keys) { [void][Windows.Input.Keyboard]::Focus($origen.Tag.Button) }
        $origen.Tag.Keys = $false
    })
}

# Misma colocacion que la fila de la velocidad: centrada sobre el boton, sin
# pasarse del borde izquierdo del reproductor.
$ui.VolumePopup.Add_Opened({
    $ui.VolumePopup.Child.UpdateLayout()
    $centrada = ($ui.BtnVolume.ActualWidth - $ui.VolumePopup.Child.ActualWidth) / 2
    $hastaElBorde = -$ui.BtnVolume.TranslatePoint((New-Object Windows.Point(0, 0)), $ui.Root).X
    $ui.VolumePopup.HorizontalOffset = [Math]::Max($centrada, $hastaElBorde)
})

$script:volumePopupCerrada = [datetime]::MinValue
$ui.VolumePopup.Add_Closed({
    $script:volumePopupCerrada = [datetime]::Now
    Save-PendingVolume
})

# Centrada sobre el boton, que es mas angosto que la fila, pero sin pasarse
# del borde izquierdo del reproductor: el boton esta cerca de ese borde.
$ui.SpeedPopup.Add_Opened({
    $ui.SpeedPopup.Child.UpdateLayout()
    $centrada = ($ui.BtnSpeed.ActualWidth - $ui.SpeedPopup.Child.ActualWidth) / 2
    $hastaElBorde = -$ui.BtnSpeed.TranslatePoint((New-Object Windows.Point(0, 0)), $ui.Root).X
    $ui.SpeedPopup.HorizontalOffset = [Math]::Max($centrada, $hastaElBorde)
})

# Un clic en el boton con la fila abierta primero la cierra (cuenta como clic
# fuera de ella) y despues llegaria al boton, que la volveria a abrir.
$script:speedPopupCerrada = [datetime]::MinValue
$ui.SpeedPopup.Add_Closed({ $script:speedPopupCerrada = [datetime]::Now })
Enable-PopupKeys $ui.SpeedPopup $ui.BtnSpeed { @($ui.SpeedList.Children | Where-Object { [double]$_.Tag -eq $script:speed }) + @($ui.SpeedList.Children) | Select-Object -First 1 }
Enable-PopupKeys $ui.VolumePopup $ui.BtnVolume { $ui.VolumeFader }

# --------------------------------------------------------------------------
# Estado de la lectura en curso.
# --------------------------------------------------------------------------
$state = [pscustomobject]@{
    Generation    = 0
    Chunks        = New-Object System.Collections.Generic.List[object]
    PlayIndex     = -1
    IsPlaying     = $false
    Active        = 0
    PreloadIndex  = -1
    ActivePcm     = $null
    HighlightIndex = -1
    IsSeeking     = $false
    SyncingSlider = $false
    PendingSlider = $null
    PendingSeek   = $null
    Total         = 0.0
    ReadyDuration = 0.0
    LastText      = ''
    LastTextAt    = [datetime]::MinValue
    # El idioma pedido para la lectura ('Auto', o el forzado), para la
    # etiqueta del modo.
    Requested     = 'Auto'
    Finished      = $true
    WaitingForNext = $false
    # Fragmento al que se salto y que aun no tiene audio (-1: ninguno). Mientras
    # se espera, la posicion es el comienzo de ese fragmento.
    WaitTarget    = -1
    # Cuanto mas alla de ese comienzo se pidio (Invoke-Skip).
    WaitExtra     = 0.0
    # Espera en curso de un audio que aun no esta listo, y las cuentas de la
    # lectura para el resumen (ver Start-AudioWait).
    AudioWait     = $null
    AudioWaits    = $null
    # La traduccion que se esta leyendo (ver Start-TranslationRequest), o $null.
    Translation   = $null
    # Lo que falta por partir en fragmentos de un texto largo, o $null
    # (ReadAloud.Reading.ps1), y el ritmo medido de la voz.
    Plan          = $null
    Estimates     = New-ReadingEstimates
    # Cuanto audio se prepara por delante (ReadAhead).
    Ahead         = New-ReadAhead
    # Marca de Stopwatch de cuando llego la orden de esta lectura: los eventos
    # cuentan sus milisegundos desde ahi.
    ReadingStart  = $null
}

function Get-ReadingMs {
    if ($null -eq $state.ReadingStart) { return $null }
    return [long](([Diagnostics.Stopwatch]::GetTimestamp() - [long]$state.ReadingStart) * 1000 / [Diagnostics.Stopwatch]::Frequency)
}

function Write-ActionEvent {
    # Algo que hizo el usuario: pausa, sigue, salto, velocidad o panel. Con
    # la lectura en curso y la posicion en ese momento, y por donde llego
    # ($script:origenAccion).
    param([string]$Action, [System.Collections.IDictionary]$Data = $null)

    if (-not $script:eventLog) { return }
    $enCurso = $state.Chunks.Count -gt 0
    $datos = [ordered]@{
        accion     = $Action
        via        = $script:origenAccion
        lectura    = $(if ($enCurso) { $state.Generation } else { $null })
        ms         = $(if ($enCurso) { Get-ReadingMs } else { $null })
        posicion_s = $(if ($enCurso) { ConvertTo-EventNumber (Get-GlobalPosition) 2 } else { $null })
    }
    if ($null -ne $Data) {
        foreach ($clave in @($Data.Keys)) { $datos[[string]$clave] = $Data[$clave] }
    }
    Write-Event 'accion' $datos
}

# --------------------------------------------------------------------------
# Registro de esperas. Cada vez que el reproductor tiene que esperar un audio
# que aun no esta listo, se anota en daemon.log: el fragmento, los segundos,
# el motor que lo genero y cuantas frases iban en su grupo. Al terminar o
# detener la lectura, una linea de resumen. Con unos dias de datos
# (tools\resumen_esperas.ps1) se decide si hacen falta grupos mas chicos o
# pasar a Piper tras cierta espera.
#
# Tres clases: 'arranque' (el primer audio de la lectura), 'frase' (termino
# una frase y la siguiente no estaba) y 'salto' (el usuario salto a un punto
# sin audio). Las lineas se escriben al final del pulso, despues de arrancar
# el audio que llego, para no retrasarlo.
# --------------------------------------------------------------------------
$script:waitLog = New-Object System.Collections.Generic.List[string]

function Start-AudioWait {
    param([int]$Index, [string]$Kind, $Clock = $null)

    if ($null -ne $state.AudioWait) { Complete-AudioWait -Cut }
    if ($null -eq $Clock) { $Clock = [Diagnostics.Stopwatch]::StartNew() }
    # El arranque empieza antes de Reset-ReadingBar. Para un salto o una
    # reparacion solicitada en pausa, medir solo el tiempo que el lector espera.
    if ($Kind -ne 'arranque' -and !$state.IsPlaying) { $Clock.Stop() }
    $state.AudioWait = @{ Index = $Index; Kind = $Kind; Clock = $Clock }
    # Se espera la frase siguiente: que sea lo primero que se genere.
    if ($Kind -eq 'frase') { Request-NextAudio -Urgent }
}

function Complete-AudioWait {
    # Con -Cut, la espera termino sin que llegara ese audio: el usuario salto
    # a otro punto o detuvo la lectura.
    param([switch]$Cut)

    $w = $state.AudioWait
    if ($null -eq $w) { return }
    $state.AudioWait = $null
    $w.Clock.Stop()
    $seconds = $w.Clock.Elapsed.TotalSeconds

    $engine = '-'
    $group = '-'
    if (-not $Cut -and $w.Index -lt $state.Chunks.Count) {
        $chunk = $state.Chunks[$w.Index]
        if ($chunk.Engine) { $engine = $chunk.Engine }
        if ($chunk.Group -gt 0) { $group = [string]$chunk.Group }
    }

    $kind = $w.Kind
    if ($Cut) { $kind = "$kind, sin terminar" }
    $script:waitLog.Add([string]::Format($invariant,
        'Espera de audio: lectura {0}, fragmento {1} de {2}, {3:0.00} s ({4}), motor {5}, grupo de {6}',
        $state.Generation, ($w.Index + 1), $state.Chunks.Count, $seconds, $kind, $engine, $group))

    $grupoId = $null
    if (-not $Cut -and $w.Index -lt $state.Chunks.Count -and $state.Chunks[$w.Index].GroupId) { $grupoId = $state.Chunks[$w.Index].GroupId }
    Write-Event 'espera' ([ordered]@{
        lectura   = $state.Generation
        i         = $w.Index
        ms        = Get-ReadingMs
        clase     = $w.Kind
        s         = ConvertTo-EventNumber $seconds 3
        cortada   = [bool]$Cut
        motor     = $(if ($engine -ne '-') { $engine } else { $null })
        grupo     = $grupoId
        tamano    = $(if ($group -ne '-') { [int]$group } else { $null })
        velocidad = $script:speed
    })

    $cuentas = $state.AudioWaits
    if ($null -eq $cuentas) { return }
    if ($w.Kind -eq 'arranque') {
        $cuentas.Start = $seconds
    } elseif ($w.Kind -eq 'salto') {
        $cuentas.Jumps++
        $cuentas.JumpSeconds += $seconds
    } else {
        $cuentas.Waits++
        $cuentas.Seconds += $seconds
        if ($seconds -gt $cuentas.Longest) { $cuentas.Longest = $seconds }
    }
}

$script:prepVisible = $false

function Update-PrepNotice {
    # Mientras la primera frase de una lectura tarda mas de un segundo en
    # llegar, la barra de avance (vacia todavia) dice "Preparando el
    # audio...": que se vea que la orden llego, para no volver a pulsar el
    # atajo. En la beta.1, en un equipo lento, se leyo tres veces seguidas el
    # mismo texto. Una traduccion que aun no empezo dice "Traduciendo...".
    $w = $state.AudioWait
    $failed = $state.WaitTarget -ge 0 -and $state.WaitTarget -lt $state.Chunks.Count -and $state.Chunks[$state.WaitTarget].AudioFailed
    $ver = $failed -or (($null -ne $w) -and ($w.Kind -eq 'arranque') -and (Test-PrepNoticeDue -Elapsed $w.Clock.Elapsed))
    if ($failed) {
        $ui.PrepNotice.Text = T 'Fallo el audio: pulsa reproducir'
    } elseif ($ver) {
        $t = $state.Translation
        $texto = $(if ($null -ne $t -and -not $t.Started) { T 'Traduciendo...' } else { T 'Preparando el audio...' })
        if ($ui.PrepNotice.Text -ne $texto) { $ui.PrepNotice.Text = $texto }
    }
    if ($ver -eq $script:prepVisible) { return }
    $script:prepVisible = $ver
    $ui.PrepNotice.Visibility = $(if ($ver) { 'Visible' } else { 'Collapsed' })
    # Hidden y no Collapsed: la barra conserva su sitio y nada se mueve.
    $barra = $(if ($ver) { 'Hidden' } else { 'Visible' })
    $ui.Seek.Visibility = $barra
    $ui.BufferBar.Visibility = $barra
    $ui.SeekTrack.Visibility = $barra
}

function New-AudioWaitCounts {
    param([int]$Generation)
    return [pscustomobject]@{
        Generation  = $Generation
        Start       = $null
        FirstProgressMs = $null
        SkipProgress = $false
        Waits       = 0
        Seconds     = 0.0
        Longest     = 0.0
        Jumps       = 0
        JumpSeconds = 0.0
    }
}

function Measure-FirstProgress {
    # Primer avance observado en el reloj activo, no salida acustica.
    $c = $state.AudioWaits
    if ($null -eq $c -or $c.SkipProgress -or $null -ne $c.FirstProgressMs -or
        $state.Generation -ne $c.Generation -or !$state.IsPlaying -or $state.Finished -or
        $state.PlayIndex -ne 0 -or $state.WaitingForNext -or $state.IsSeeking -or
        $null -ne $state.PendingSeek -or $state.Chunks.Count -eq 0) { return }
    if ($null -ne (Find-Settle -Slot $state.Active)) { return }
    $player = Get-ActivePlayer
    if (!$player.Source -or $player.Source.LocalPath -ne $state.Chunks[0].Wav) { return }
    if ($player.Position.Ticks -gt 0) { $c.FirstProgressMs = Get-ReadingMs }
}

function Write-AudioWaitSummary {
    # Una linea por lectura en daemon.log y un evento 'fin', al terminar
    # ('terminada'), al detenerla ('detenida'), al reemplazarla por otra
    # ('reemplazada') o al cerrar Yomika-Voice ('salida').
    param([string]$Reason)

    Complete-AudioWait -Cut
    $c = $state.AudioWaits
    $state.AudioWaits = $null
    if ($null -ne $c) {
        $arranque = '-'
        if ($null -ne $c.Start) { $arranque = [string]::Format($invariant, '{0:0.00} s', $c.Start) }
        $script:waitLog.Add([string]::Format($invariant,
            'Esperas de la lectura {0} ({1}): {2} en medio, {3:0.00} s en total, maxima {4:0.00} s; arranque {5}; {6} tras un salto, {7:0.00} s',
            $c.Generation, $Reason, $c.Waits, $c.Seconds, $c.Longest, $arranque, $c.Jumps, $c.JumpSeconds))

        $actual = $state.PlayIndex
        if ($state.WaitTarget -ge 0) { $actual = $state.WaitTarget }
        $listos = 0
        foreach ($chunk in $state.Chunks) { if ($chunk.Ready) { $listos++ } }
        $posicion = $(if ($Reason -eq 'terminada') { $state.Total } else { Get-GlobalPosition })
        Write-Event 'fin' ([ordered]@{
            lectura      = $c.Generation
            ms           = Get-ReadingMs
            motivo       = $Reason
            posicion_s   = ConvertTo-EventNumber $posicion 2
            total_s      = ConvertTo-EventNumber $state.Total 2
            i            = $actual
            fragmentos   = $state.Chunks.Count
            listos       = $listos
            en_pausa     = (-not $state.IsPlaying) -and ($Reason -ne 'terminada')
            esperas      = $c.Waits
            esperas_s    = ConvertTo-EventNumber $c.Seconds 3
            espera_max_s = ConvertTo-EventNumber $c.Longest 3
            arranque_s   = ConvertTo-EventNumber $c.Start 3
            primer_avance_ms = $c.FirstProgressMs
            saltos       = $c.Jumps
            saltos_s     = ConvertTo-EventNumber $c.JumpSeconds 3
            velocidad    = $script:speed
            salida       = $(if ($script:pcmOutput) { 'continua' } else { 'wpf' })
            reaperturas  = $(if ($script:pcmOutput) { [int](Get-ActivePlayer).Reopens } else { $null })
        })
    }
    Write-PendingWaitLog
}

function Write-PendingWaitLog {
    if ($script:waitLog.Count -eq 0) { return }
    foreach ($linea in $script:waitLog) { Write-DaemonLog $linea }
    $script:waitLog.Clear()
}

function Update-Offsets {
    $ready = 0.0
    $state.Total = Update-ChunkOffsets -Chunks $state.Chunks -ReadyDuration ([ref]$ready)
    if ($null -ne $state.Plan) { $state.Total += Get-PlanTail }
    $state.ReadyDuration = $ready
}

function Get-GlobalPosition {
    if ($null -ne $state.Plan -and $null -ne $state.Plan.SeekTo) { return [double]$state.Plan.SeekTo }
    if ($state.WaitTarget -ge 0 -and $state.WaitTarget -lt $state.Chunks.Count) {
        return $state.Chunks[$state.WaitTarget].Offset
    }
    if ($state.PlayIndex -lt 0 -or $state.PlayIndex -ge $state.Chunks.Count) { return 0.0 }
    return $state.Chunks[$state.PlayIndex].Offset + (Get-ActivePosition)
}

function Invoke-Skip {
    # Atras (-1) o adelante (+1), SkipSeconds. Mientras se espera el audio de un
    # salto, el siguiente parte del punto pedido y no del comienzo de esa frase:
    # con frases mas largas que el salto, pulsar otra vez no avanzaba.
    param([int]$Direction)
    $desde = Get-GlobalPosition
    if ($state.WaitTarget -ge 0) { $desde += $state.WaitExtra }
    Invoke-Seek -TargetSeconds ($desde + $Direction * $settings.SkipSeconds) -Origen $(if ($Direction -lt 0) { 'atras' } else { 'adelante' })
}

function Open-NextChunk {
    # Deja listo el fragmento siguiente en el reproductor que no esta sonando.
    if ($script:pcmOutput) { Add-LiveChunks; return }
    if ($state.PlayIndex -lt 0 -or $state.WaitingForNext) { return }

    $siguiente = $state.PlayIndex + 1
    if ($siguiente -ge $state.Chunks.Count) { return }
    if ($state.PreloadIndex -eq $siguiente) { return }
    if (-not $state.Chunks[$siguiente].Ready) { return }

    try {
        # Al abrirlo vuelve a 1x; a otra velocidad, MediaOpened lo prepara.
        Stop-Settle -Slot (1 - $state.Active)
        $script:settled[1 - $state.Active] = $null
        $state.PreloadIndex = $siguiente
        (Get-IdlePlayer).Open([uri]$state.Chunks[$siguiente].Wav)
    } catch {
        $state.PreloadIndex = -1
    }
}

function Set-PlayIcon {
    param([bool]$Playing)
    # E769 = pausa, E768 = reproducir.
    if ($Playing) {
        $ui.BtnPlay.Content = [char]0xE769
    } else {
        $ui.BtnPlay.Content = [char]0xE768
    }
}

# La ventana es translucida (AllowsTransparency) y Windows guarda la ultima
# imagen que dibujo: al volver a mostrarla, ensenaba un cuadro de la lectura
# anterior (su texto, su idioma y su tiempo) antes de dibujar la nueva. Por eso
# primero se vacia y se esconde cuando WPF ya dibujo la ventana vacia; si
# llega otra lectura en ese rato, sigue a la vista.
$script:ocultando = $false
$relojOcultar = New-Object Windows.Threading.DispatcherTimer
$relojOcultar.Interval = [TimeSpan]::FromMilliseconds(120)
$relojOcultar.Add_Tick({
    $relojOcultar.Stop()
    if ($script:ocultando) {
        $script:ocultando = $false
        $window.Hide()
    }
})

function Hide-PlayerWindow {
    # El menu "..." es una ventana aparte: no se esconde solo con el
    # reproductor.
    $ui.MorePopup.IsOpen = $false
    $ui.Escala.Visibility = 'Hidden'
    $script:ocultando = $true
    $relojOcultar.Stop()
    $relojOcultar.Start()
}

function Show-PlayerWindow {
    $relojOcultar.Stop()
    $script:ocultando = $false
    $ui.Escala.Visibility = 'Visible'
    $window.Show()
}

function Stop-UselessGroup {
    # La voz propia tarda varios segundos en cada grupo. Si el que esta haciendo
    # ya no hace falta, lo suelta y empieza por lo que se espera.
    param([int]$Target = -1)

    $grupo = $sync.SynthGroup
    if (-not (Test-GroupUseless -Group $grupo -Generation $sync.Generation -Target $Target)) { return }
    try { [IO.File]::WriteAllText($synthConfig.Qwen.CancelFile, [string]$grupo.Turno) } catch { }
}

# --------------------------------------------------------------------------
# La muestra corta de Ajustes: una frase fija con la voz que leeria ahora, en
# otro reproductor. Si habia una lectura, se pausa y sigue donde estaba. No
# guarda nada ni cambia ajustes.
# --------------------------------------------------------------------------
$script:muestra = $null
$script:muestraPlayer = New-Object Windows.Media.MediaPlayer
$script:muestraPlayer.Add_MediaEnded({ Stop-VoiceSample -Motivo 'fin' })
$script:muestraPlayer.Add_MediaFailed({ Stop-VoiceSample -Motivo 'fallo' })

function Start-VoiceSample {
    if ($null -ne $script:muestra) { Stop-VoiceSample; return }
    $lang = Get-UiLanguage
    if (-not $models[$lang]) { $lang = 'es' }
    $frase = $(if ($lang -eq 'en') { 'This is a short sample of the voice that reads your texts.' } else { 'Esta es una muestra corta de la voz que lee tus textos.' })
    $wav = Join-Path $paths.TmpDir ('muestra_{0}.wav' -f [guid]::NewGuid().ToString('N').Substring(0, 8))
    $script:muestra = @{ Wav = $wav; Lang = $lang; Playing = $false; Resume = $false }
    $sync.SampleJob = @{ Sample = $true; Generation = -1; Index = -1; Lang = $lang; Text = $frase; Wav = $wav }
    [void]$sync.SynthSignal.Set()
    Update-MuestraNota 'generando'
}

function Receive-VoiceSample {
    # Lo que llega del hilo de voz. Una cancelada mientras se generaba se borra.
    param($Done)
    $m = $script:muestra
    if ($null -eq $m -or $m.Wav -ne $Done.Wav) { Remove-Item -LiteralPath $Done.Wav -Force -ErrorAction SilentlyContinue; return }
    if (-not $Done.Ok) { Stop-VoiceSample -Motivo 'fallo'; return }
    if ($state.IsPlaying) { Toggle-Playback; $m.Resume = $true }
    $m.Playing = $true
    $script:muestraPlayer.Volume = $script:volume
    $script:muestraPlayer.Open([Uri]$m.Wav)
    $script:muestraPlayer.Play()
    Update-MuestraNota 'suena' ([string]$Done.Engine) ($engines[$m.Lang] -eq 'qwen' -and $Done.Engine -ne 'qwen')
}

function Stop-VoiceSample {
    # NoResume: la persona ya hizo otra cosa con la lectura.
    param([switch]$NoResume, [string]$Motivo = 'cancelada')
    $m = $script:muestra
    if ($null -eq $m) { return }
    $script:muestra = $null
    $sync.SampleJob = $null
    if ($m.Playing) { $script:muestraPlayer.Close() } else { Stop-UselessGroup }
    Remove-Item -LiteralPath $m.Wav -Force -ErrorAction SilentlyContinue
    if ($m.Resume -and -not $NoResume -and -not $state.IsPlaying) { Toggle-Playback }
    Update-MuestraNota $Motivo
}

function Stop-Playback {
    # Reason, para los registros: 'detenida', 'reemplazada' (llego otra
    # lectura) o 'salida' (se cierra Yomika-Voice). NextTranslation, la
    # traduccion que la reemplaza: asi el hilo de traduccion no cree, ni por un
    # momento, que ya no se pide ninguna y le devuelve la tarjeta a la voz.
    param([switch]$KeepWindow, [string]$Reason = 'detenida', [int]$NextTranslation = 0)

    $lectura = $state.Generation
    Stop-VoiceSample -NoResume
    if ($null -ne $state.Plan) { Complete-ReadingPlan -Cut }
    Write-AudioWaitSummary -Reason $Reason

    Stop-Settle
    $script:settled = @($null, $null)
    foreach ($p in $players) {
        $p.Stop()
        try { $p.Close() } catch { }
        $p.Volume = $script:volume
    }

    # Lo que faltaba por generar ya no se va a oir: sin esto, la voz seguia
    # hasta el final del texto. Una lectura que reemplaza a otra ya la cambia.
    if ($Reason -ne 'reemplazada') {
        $sync.Generation++
        $state.Generation = $sync.Generation
        Stop-UselessGroup
    }

    $state.PreloadIndex = -1

    $state.IsPlaying = $false
    $state.Finished = $true
    $state.WaitingForNext = $false
    $state.WaitTarget = -1
    $sync.Priority = -1
    $state.PlayIndex = -1
    Set-PlayIcon -Playing $false

    # Solo los que existen: en un documento largo casi ninguna frase tiene aun
    # su archivo. El que siga abierto lo borra el proximo arranque.
    if ($state.Chunks.Count -gt 0) {
        try {
            foreach ($wav in [IO.Directory]::GetFiles($paths.TmpDir, ('ra_{0}_{1}_*' -f $PID, $lectura))) {
                try { [IO.File]::Delete($wav) } catch { }
            }
        } catch { }
    }

    $state.Chunks.Clear()
    $state.ActivePcm = $null

    $ui.TextView.Document.Blocks.Clear()
    $script:runs.Clear(); $script:wordMark = @{ Chunk = -1; Word = -1 }
    Update-AudioOutput
    $state.HighlightIndex = -1
    $state.Estimates.Dirty = $false
    $state.Estimates.Rate = 14.0
    Reset-ReadAhead
    $state.Total = 0.0
    $state.ReadyDuration = 0.0

    # Una traduccion a medias deja de interesar: el hilo de traduccion la
    # corta en la parte siguiente.
    $state.Translation = $null
    $sync.TranslateWanted = $NextTranslation
    Update-TranslateButtons

    if (-not $KeepWindow) { Hide-PlayerWindow }
}

function Update-ModeBadge {
    # La etiqueta del modo, en el lugar de la del idioma (diseno de la
    # beta.2): "Lectura ? auto", o el idioma forzado ("Lectura ? EN"), porque
    # una lectura detecta el idioma de cada frase; y "Traduccion ? EN > ES"
    # ("Traduccion ? ..." mientras no se sabe la direccion). El alfiler va
    # con el modo.
    $t = $state.Translation
    if ($null -ne $t) {
        $origen = $(if ($t.Started) { [string]$t.Source } else { '' })
        $destino = $(if ($t.Started) { [string]$t.Target } else { '' })
        # El origen se detecta entre los idiomas que se traducen.
        $detalle = Get-ModeBadgeDetail -Translation $true -Source $origen -Target $destino -Languages ([string[]]@($translateConfig.Languages))
        $ui.LangBadge.Text = (T ('Traducci' + [char]0xF3 + 'n ' + [char]0xB7 + ' {0}')) -f $detalle
    } else {
        # Con voz de un solo idioma (setup.ps1 -SkipEnglish), la lectura no
        # detecta nada: la etiqueta dice ese idioma.
        $ui.LangBadge.Text = (T ('Lectura ' + [char]0xB7 + ' {0}')) -f (Get-ModeBadgeDetail -Translation $false -Requested ([string]$state.Requested) -Languages $script:idiomasConVoz)
    }
    $ui.LangBadge.MinWidth = 0
    Update-PinButton
    Update-BarLayout
}

function Start-Chunk {
    param(
        [int]$Index,
        [double]$Offset = 0.0,
        [bool]$AutoPlay = $true,
        # Lo que falta de la frase, en otro archivo (Start-RestOfChunk).
        $Rest = $null
    )

    if ($Index -lt 0 -or $Index -ge $state.Chunks.Count) { return }

    $chunk = $state.Chunks[$Index]
    if (-not $chunk.Ready) { return }

    $state.WaitExtra = 0.0
    # Se esperaba otro fragmento y el usuario salto a este, que ya estaba.
    if ($null -ne $state.AudioWait) { Complete-AudioWait -Cut }

    $state.ActivePcm = $null
    $state.PlayIndex = $Index
    $state.WaitingForNext = $false
    $state.WaitTarget = -1
    $state.PendingSeek = $Offset
    $state.IsPlaying = $AutoPlay

    # Lo que hubiera precargado deja de servir: se va a otro punto. Los dos
    # vuelven a 1x al abrir otro archivo.
    $state.PreloadIndex = -1
    Stop-Settle
    (Get-IdlePlayer).Stop()
    $script:settled = @($null, $null)

    if ($script:pcmOutput) {
        $state.ActivePcm = @{ Path = $chunk.Wav; First = $Index; Last = $Index; Live = $true; Full = $false
                              Starts = [Collections.Generic.List[double]][double[]]@(0.0); Wavs = [Collections.Generic.List[string]][string[]]@($chunk.Wav) }
    }
    $archivo = $chunk.Wav
    if ($null -ne $Rest) {
        # Live en falso: no se le anade nada ni se salta dentro de el.
        $archivo = $Rest.Path
        $state.PendingSeek = $null
        $state.ActivePcm = @{ Path = $archivo; First = $Index; Last = $Index; Live = $false; Full = $true
                              Starts = [Collections.Generic.List[double]][double[]]@(-[double]$Rest.Start); Wavs = [Collections.Generic.List[string]][string[]]@($archivo) }
    }
    Update-ModeBadge
    (Get-ActivePlayer).Open([uri]$archivo)
}

function Start-RestOfChunk {
    # Sigue una frase desde la mitad con el reproductor de archivos: lo que
    # falta va en un WAV aparte que se abre desde el principio, porque buscar el
    # punto dentro del entero repetia o se saltaba hasta un segundo.
    param([int]$Index, [double]$Offset, [bool]$AutoPlay)

    $wav = $state.Chunks[$Index].Wav
    $resto = [IO.Path]::ChangeExtension($wav, $null).TrimEnd('.') + '_resto.wav'
    $desde = -1.0
    if ($Offset -gt 0.02) {
        try { $desde = [ReadAloud.PcmTape]::Cut($wav, $Offset, $resto) } catch { Write-DaemonLog ('Audio: no se pudo cortar la frase ({0}).' -f $_.Exception.Message) }
    }
    Start-Chunk -Index $Index -Offset $(if ($desde -lt 0) { $Offset } else { 0.0 }) -AutoPlay $AutoPlay -Rest $(if ($desde -ge 0) { @{ Path = $resto; Start = $desde } })
}

function Invoke-SentenceStep {
    # Frase anterior (-1) o siguiente (+1). La anterior, con mas de 2 s de la
    # actual, vuelve primero a su comienzo, como en un reproductor de musica.
    param([int]$Direction)

    $actual = $state.PlayIndex
    if ($state.WaitTarget -ge 0) { $actual = $state.WaitTarget }

    $i = Get-SentenceTarget -Chunks $state.Chunks -PlayIndex $actual -Position (Get-GlobalPosition) -Direction $Direction
    if ($i -lt 0) { return }

    Update-ReadingEstimates -Force
    $state.IsPlaying = $true
    Set-PlayIcon -Playing $true
    # El margen minimo asegura que el salto caiga dentro de esa frase.
    Invoke-Seek -TargetSeconds ($state.Chunks[$i].Offset + 0.01) -Origen $(if ($Direction -lt 0) { 'frase_anterior' } else { 'frase_siguiente' })
}

function Switch-ToPreloaded {
    # El fragmento siguiente ya esta abierto en el otro reproductor: pasa a
    # sonar ese, sin volver a abrir ningun archivo. Lo usan el final de cada
    # frase y los saltos a la frase de al lado.
    param([double]$Offset = 0.0)

    $next = $state.PlayIndex + 1
    Stop-Settle -Slot $state.Active
    (Get-ActivePlayer).Stop()
    if ($null -ne $state.AudioWait) { Complete-AudioWait -Cut }

    $state.Active = 1 - $state.Active
    $state.ActivePcm = $null
    $state.PlayIndex = $next
    $state.PreloadIndex = -1
    $state.WaitingForNext = $false
    $state.WaitTarget = -1

    $nuevo = Get-ActivePlayer
    Update-ModeBadge

    $preparando = Find-Settle -Slot $state.Active
    if ($null -ne $preparando) {
        # Aun se estaba preparando a esta velocidad: suena en cuanto termine.
        $preparando.Mode = 'sonar'
        $preparando.Target = $Offset
    } elseif (!$script:pcmOutput -and (Test-SettleNeeded -Speed $script:speed -SettledSpeed $script:settled[$state.Active])) {
        Start-Settle -Slot $state.Active -Target $Offset -Mode 'sonar'
    } else {
        try { $nuevo.Position = [timespan]::FromSeconds($Offset) } catch { }
        $nuevo.Volume = $script:volume
        $nuevo.Play()
        $nuevo.SpeedRatio = $script:speed
    }

    Open-NextChunk
}

function Invoke-Seek {
    # Salta a cualquier punto de la lectura, tenga o no el audio ya generado.
    # Con audio: salto inmediato (sin reabrir el archivo si es la misma frase
    # que suena o la siguiente, que ya esta precargada). Sin audio: el sonido
    # actual se detiene, ese fragmento pasa a generarse primero y suena en
    # cuanto llega.
    # Origen, para el registro de eventos: 'atras', 'adelante', 'barra',
    # 'texto' (un clic en el panel), 'frase_anterior', 'frase_siguiente' o
    # 'inicio' (volver a leer desde el principio).
    param([double]$TargetSeconds, [string]$Origen = '')

    if ($state.Chunks.Count -eq 0) { return }
    Update-ReadingEstimates -Force
    if ($null -ne $state.Plan) {
        $state.Plan.SeekTo = $null
        $ultimo = $state.Chunks[$state.Chunks.Count - 1]
        if ($TargetSeconds -ge ($ultimo.Offset + $ultimo.Duration)) {
            if ($state.AudioWaits) { $state.AudioWaits.SkipProgress = $true }
            Set-PlanSeek -Seconds ([Math]::Min($TargetSeconds, $state.Total)) -Origen $Origen
            return
        }
    }

    $destino = Get-SeekTarget -Chunks $state.Chunks -Seconds $TargetSeconds
    if ($null -eq $destino) { return }

    if ($state.AudioWaits) { $state.AudioWaits.SkipProgress = $true }
    Write-DaemonLog ('Salto a {0:N1} s de {1:N1} s, fragmento {2} de {3} (comienza en {4:N1} s){5}' -f `
        $destino.Seconds, $state.Total, ($destino.Index + 1), $state.Chunks.Count, $state.Chunks[$destino.Index].Offset,
        $(if ($destino.Ready) { '' } else { ', sin audio todavia' }))
    Write-ActionEvent 'salto' ([ordered]@{
        origen  = $Origen
        hasta_s = ConvertTo-EventNumber $destino.Seconds 2
        i       = $destino.Index
        listo   = [bool]$destino.Ready
    })

    $i = $destino.Index
    # Saltar desde el final vuelve a poner en marcha la lectura.
    $state.Finished = $false

    if ($destino.Ready) {
        $state.WaitTarget = $i
        Request-NextAudio
        $state.WaitTarget = -1
        $activo = Get-ActivePlayer

        $pack = $state.ActivePcm
        if ($pack -and $pack.Live -and !$state.WaitingForNext -and $null -eq $state.PendingSeek -and
            $i -ge $pack.First -and $i -le $pack.Last -and $pack.Wavs[$i - $pack.First] -eq $state.Chunks[$i].Wav) {
            # Ya esta en el flujo: se mueve el punto, sin abrir nada.
            $state.PlayIndex = $i
            $activo.Position = [timespan]::FromSeconds($pack.Starts[$i - $pack.First] + $destino.Offset)
            if ($state.IsPlaying) { $activo.Play() }
            Update-ModeBadge
            return
        }

        if (!$state.ActivePcm -and !$state.WaitingForNext -and $i -eq $state.PlayIndex -and $null -eq $state.PendingSeek) {
            # Misma frase: se mueve el punto sin reabrir nada. Si aun arranca
            # callado, sonara desde el punto nuevo.
            $preparando = Find-Settle -Slot $state.Active
            if ($null -ne $preparando) { $preparando.Target = $destino.Offset; return }
            if ($state.IsPlaying -and !$script:pcmOutput -and (Test-SettleNeeded -Speed $script:speed -SettledSpeed $script:settled[$state.Active])) {
                Start-Settle -Slot $state.Active -Target $destino.Offset -Mode 'sonar'
                return
            }
            try {
                $activo.Position = [timespan]::FromSeconds($destino.Offset)
                if ($state.IsPlaying) { $activo.Play() }
                return
            } catch { }
        }

        if ($i -eq ($state.PlayIndex + 1) -and $state.PreloadIndex -eq $i -and $state.IsPlaying) {
            Switch-ToPreloaded -Offset $destino.Offset
            return
        }

        Start-Chunk -Index $i -Offset $destino.Offset -AutoPlay $state.IsPlaying
        return
    }

    # Sin audio: se espera a ese fragmento y se genera primero. El pulso lo
    # arranca en cuanto llega (WaitingForNext con PlayIndex justo antes).
    Suspend-Settle -Slot $state.Active
    (Get-ActivePlayer).Pause()
    Stop-Settle -Slot (1 - $state.Active)
    (Get-IdlePlayer).Stop()
    $state.PreloadIndex = -1
    $state.PendingSeek = $null
    $state.ActivePcm = $null
    $state.PlayIndex = $i - 1
    $state.WaitTarget = $i
    $state.WaitExtra = [Math]::Max(0.0, $destino.Seconds - $state.Chunks[$i].Offset)
    $state.WaitingForNext = $true
    Update-ReadAhead
    # La insignia de idioma marca que se esta esperando; Start-Chunk la repone.
    # Conserva su ancho, para que la barra no se mueva por esto.
    $ui.LangBadge.MinWidth = $ui.LangBadge.ActualWidth
    $ui.LangBadge.Text = '...'

    $sync.PriorityJump = $true
    $sync.PriorityGen = $sync.Generation
    $sync.Priority = $i
    Stop-UselessGroup -Target $i
    [void]$sync.SynthSignal.Set()
    Start-AudioWait -Index $i -Kind 'salto'
}

# --------------------------------------------------------------------------
# Panel de texto: muestra lo que se esta leyendo y resalta la frase que suena.
#
# Es un RichTextBox de solo lectura y no un TextBlock: un TextBlock no deja
# seleccionar, y el texto tiene que poder copiarse. Un clic sin arrastrar
# salta a esa frase; arrastrar selecciona, y el clic derecho ofrece copiar.
# --------------------------------------------------------------------------
$conversorColor = New-Object Windows.Media.BrushConverter

function New-Brush {
    param([string]$Hex)
    $pincel = $conversorColor.ConvertFromString($Hex)
    $pincel.Freeze()
    return $pincel
}

$colorTema = Get-RuntimeColors $script:paleta
$colores = @{
    Pendiente = New-Brush $colorTema.Pendiente
    Leido     = New-Brush $colorTema.Leido
    Actual    = New-Brush $colorTema.Actual
    Fondo     = New-Brush $colorTema.Fondo
    Palabra   = New-Brush $colorTema.Palabra
    Ninguno   = [Windows.Media.Brushes]::Transparent
    Encendido = New-Brush $colorTema.Encendido
    Apagado   = New-Brush $colorTema.Apagado
    Texto     = New-Brush $colorTema.Texto
    Elegido   = New-Brush $colorTema.Elegido
}

$script:runs = New-Object System.Collections.Generic.List[object]
$script:panelVisible = $false

if ($savedState -and $savedState.PSObject.Properties.Name -contains 'TextPanel') {
    $script:panelVisible = [bool]$savedState.TextPanel
}

function New-PanelParagraph {
    # Un parrafo del panel con el aspecto de su tipo de bloque. First dice si
    # es el primero del texto (un titulo arriba del todo no lleva aire).
    param([string]$Kind, [bool]$First)

    $parrafo = New-Object Windows.Documents.Paragraph
    $parrafo.LineHeight = [Math]::Round($script:fuente * 1.46)

    switch ($Kind) {
        'titulo' {
            $parrafo.FontWeight = [Windows.FontWeights]::SemiBold
            $parrafo.FontSize = $script:fuente + 1
            $arriba = 10
            if ($First) { $arriba = 0 }
            $parrafo.Margin = New-Object Windows.Thickness(0, $arriba, 0, 4)
        }
        'fila'   { $parrafo.Margin = New-Object Windows.Thickness(0, 0, 0, 2) }
        'arbol'  {
            # Letra de ancho fijo: las ramas del arbol quedan alineadas.
            $parrafo.Margin = New-Object Windows.Thickness(0, 0, 0, 1)
            $parrafo.FontFamily = New-Object Windows.Media.FontFamily('Consolas')
        }
        'vineta' { $parrafo.Margin = New-Object Windows.Thickness(6, 0, 0, 2) }
        default  { $parrafo.Margin = New-Object Windows.Thickness(0, 0, 0, 8) }
    }
    return $parrafo
}

function Add-ChunkRun {
    # Anade al parrafo el trozo de la frase Index, que sabe a que fragmento de
    # audio corresponde (para resaltarlo y para el clic). El trozo es un Span
    # con el texto en una sola pieza; Split-ChunkRun la parte en palabras
    # cuando esa frase va a sonar. Con una pieza por palabra desde el
    # principio, un documento largo tardaba segundos en mostrarse y ocupaba el
    # doble de memoria. El color de la frase lo pone el Span.
    param($Paragraph, [int]$Index)

    if ($Paragraph.Inlines.Count -gt 0) { $Paragraph.Inlines.Add([Windows.Documents.Run]::new(' ')) }
    $trozo = New-Object Windows.Documents.Span
    $trozo.Tag = $Index
    $trozo.Foreground = $colores.Pendiente
    $r = [Windows.Documents.Run]::new([string]$state.Chunks[$Index].Display)
    $r.Tag = $Index
    $trozo.Inlines.Add($r)
    $Paragraph.Inlines.Add($trozo)
    [void]$script:runs.Add(@{ Run = $trozo; Words = $null; Starts = $null; StartsFor = -1.0 })
}

function Split-ChunkRun {
    # Parte una frase del panel en una pieza por palabra y por espacio, todas
    # con el fragmento en Tag, para resaltar la palabra que suena. Devuelve las
    # palabras. Cambiar las piezas deshace la seleccion que las toque: mientras
    # haya texto seleccionado en la frase, espera (devuelve una lista vacia).
    param([int]$Index)

    $entrada = $script:runs[$Index]
    if ($null -ne $entrada.Words) { return $entrada.Words }
    $trozo = $entrada.Run
    $sel = $ui.TextView.Selection
    if (-not $sel.IsEmpty -and $sel.Start.CompareTo($trozo.ContentEnd) -lt 0 -and $sel.End.CompareTo($trozo.ContentStart) -gt 0) { return @() }

    $palabras = New-Object System.Collections.Generic.List[object]
    $trozo.Inlines.Clear()
    foreach ($pieza in @(Get-DisplayTokens -Text ([string]$state.Chunks[$Index].Display))) {
        $r = [Windows.Documents.Run]::new([string]$pieza.Text)
        $r.Tag = $Index
        $trozo.Inlines.Add($r)
        if ($pieza.Word) { [void]$palabras.Add($r) }
    }
    $entrada.Words = $palabras.ToArray()
    return $entrada.Words
}

function Get-RunTextOffset {
    # Donde empieza una pieza dentro del texto de su fragmento (las piezas de
    # un Span de Add-ChunkRun, en orden). 0 si la pieza no esta en un Span.
    param($Run)
    $padre = $Run.Parent
    if (-not ($padre -is [Windows.Documents.Span])) { return 0 }
    $n = 0
    foreach ($hermano in $padre.Inlines) {
        if ([object]::ReferenceEquals($hermano, $Run)) { break }
        if ($hermano -is [Windows.Documents.Run]) { $n += ([string]$hermano.Text).Length }
    }
    return $n
}

# La palabra resaltada: el fragmento y la palabra (en Words de $script:runs).
$script:wordMark = @{ Chunk = -1; Word = -1 }

function Clear-WordHighlight {
    $m = $script:wordMark
    if ($m.Chunk -ge 0 -and $m.Chunk -lt $script:runs.Count -and $m.Word -ge 0) {
        $w = @($script:runs[$m.Chunk].Words)
        if ($m.Word -lt $w.Count) { $w[$m.Word].ClearValue([Windows.Documents.TextElement]::BackgroundProperty) }
    }
    $script:wordMark = @{ Chunk = -1; Word = -1 }
}

function Update-WordHighlight {
    # Resalta, dentro de la frase que suena, la palabra que se esta diciendo
    # (ajuste HighlightWord). El momento de cada palabra se estima con lo que
    # dura el audio del fragmento (Get-WordTimeline): puede ir una palabra
    # por delante o por detras. Como la posicion solo avanza mientras suena,
    # la palabra no da saltos hacia atras salvo en un retroceso.
    $i = $state.PlayIndex
    $apagado = -not [bool]$settings.HighlightWord
    if ($apagado -or $i -lt 0 -or $i -ge $script:runs.Count -or $state.WaitTarget -ge 0 -or $state.Finished) {
        if ($script:wordMark.Chunk -ge 0) { Clear-WordHighlight }
        return
    }
    $c = $state.Chunks[$i]
    $entrada = $script:runs[$i]
    if (-not $c.Ready) { return }
    $palabras = @(Split-ChunkRun -Index $i)
    if ($palabras.Count -eq 0) { return }

    # La linea de tiempo se calcula una vez por fragmento, con su audio real.
    if ($null -eq $entrada.Starts -or [double]$entrada.StartsFor -ne [double]$c.Duration) {
        $silencio = 0.0
        try { $silencio = [double]::Parse([string]$synthConfig.SentenceSilence, $invariant) } catch { }
        $entrada.Starts = Get-WordTimeline -Words ([string[]]@($palabras | ForEach-Object { [string]$_.Text })) -Duration ([double]$c.Duration) `
            -EndSilence ($silencio + [double]$c.PauseAfter) -SentenceSilence $silencio
        $entrada.StartsFor = [double]$c.Duration
    }
    $posicion = 0.0
    try { $posicion = Get-ActivePosition } catch { }
    $w = Get-WordIndexAt -Starts $entrada.Starts -Position $posicion

    $m = $script:wordMark
    if ($m.Chunk -eq $i -and $m.Word -eq $w) { return }
    if ($m.Chunk -ge 0) { Clear-WordHighlight }
    if ($w -ge 0) { $palabras[$w].Background = $colores.Palabra }
    $script:wordMark = @{ Chunk = $i; Word = $w }
    # En una traduccion, la marca del texto pequeno avanza con la palabra.
    if ($null -ne $state.Translation) { Update-PairHighlight -Current $i }
}

function Add-PanelChunk {
    # Pone una frase al final del panel, en el parrafo de su bloque.
    param([int]$Index)

    $c = $state.Chunks[$Index]
    if ($null -eq $script:panelParrafo -or $c.Block -ne $script:panelBloque) {
        $script:panelParrafo = New-PanelParagraph -Kind $c.Kind -First ($Index -eq 0)
        $script:panelBloque = $c.Block
        $ui.TextView.Document.Blocks.Add($script:panelParrafo)
    }
    Add-ChunkRun -Paragraph $script:panelParrafo -Index $Index
}

function Build-TextPanel {
    # Un parrafo por bloque y, dentro, un trozo por frase. Las que lleguen
    # despues (Step-ReadingPlan) siguen con Add-PanelChunk.
    $ui.TextView.Document.Blocks.Clear()
    $script:runs.Clear(); $script:wordMark = @{ Chunk = -1; Word = -1 }
    $state.HighlightIndex = -1
    $script:panelParrafo = $null
    for ($i = 0; $i -lt $state.Chunks.Count; $i++) { Add-PanelChunk -Index $i }
    $ui.TextView.ScrollToHome()
}

function Set-TextFont {
    # Cambia la letra del panel sin rearmar el texto, para no perder por donde
    # va la lectura.
    param([double]$Size)

    $script:fuente = [Math]::Max(10, [Math]::Min(22, $Size))
    $ui.TextView.FontSize = $script:fuente
    foreach ($bloque in $ui.TextView.Document.Blocks) {
        if ($bloque.Tag -eq 'secundario') {
            # El otro texto de una traduccion, en pequeno debajo de cada parrafo.
            $bloque.FontSize = Get-SecondaryFontSize
            $bloque.LineHeight = [Math]::Round($bloque.FontSize * 1.4)
            continue
        }
        $bloque.LineHeight = [Math]::Round($script:fuente * 1.46)
        if ($bloque.FontWeight -eq [Windows.FontWeights]::SemiBold) { $bloque.FontSize = $script:fuente + 1 }
    }
}

function Get-SecondaryFontSize {
    return [Math]::Max(9, $script:fuente - 2)
}

function Start-FromChunk {
    # Clic en una frase del panel: se lee desde ahi, aunque estuviera en pausa.
    param([int]$Index)

    if ($Index -lt 0 -or $Index -ge $state.Chunks.Count) { return }

    Update-ReadingEstimates -Force
    $state.Finished = $false
    $state.IsPlaying = $true
    Set-PlayIcon -Playing $true

    # El margen minimo asegura que el salto caiga dentro de esa frase y no al
    # final de la anterior.
    Invoke-Seek -TargetSeconds ($state.Chunks[$Index].Offset + 0.01) -Origen 'texto'
}

function Show-ChunkInPanel {
    # Desplaza el panel para que la frase actual quede a la vista. Solo se
    # mueve cuando la frase se sale de la franja comoda, asi el texto no da
    # un salto en cada frase y respeta si estas desplazandote a mano.
    param([int]$Index)

    # Mientras hay texto seleccionado no se mueve nada: estas copiando.
    if (-not $ui.TextView.Selection.IsEmpty) { return }

    try {
        $ui.TextView.UpdateLayout()

        $rect = $script:runs[$Index].Run.ContentStart.GetCharacterRect([Windows.Documents.LogicalDirection]::Forward)
        if ($rect.IsEmpty) { return }

        $vista = $ui.TextView.ViewportHeight
        $desplazado = $ui.TextView.VerticalOffset

        # El rectangulo llega relativo a lo que se ve, no al documento entero.
        if (($rect.Y -lt 4) -or ($rect.Y -gt ($vista * 0.65))) {
            $ui.TextView.ScrollToVerticalOffset([Math]::Max(0, $desplazado + $rect.Y - $vista * 0.25))
        }
    } catch { }
}

function Update-Highlight {
    # Lo ya leido se apaga, la frase actual se resalta y lo pendiente queda
    # en el color normal. Asi se ve de un vistazo por donde va la lectura.
    param([switch]$Force)

    if ($script:runs.Count -eq 0) { return }

    # Mientras se espera un fragmento al que se salto, el destacado es el destino.
    $actual = $state.PlayIndex
    if ($state.WaitTarget -ge 0) { $actual = $state.WaitTarget }
    if ((-not $Force) -and ($actual -eq $state.HighlightIndex)) { return }

    # Solo cambian las frases entre la anterior y la nueva; las que se anaden
    # despues ya nacen con el color de lo pendiente.
    $desde = 0
    $hasta = $script:runs.Count - 1
    if (-not $Force -and $actual -ge 0) {
        $antes = $state.HighlightIndex
        $desde = [Math]::Max(0, [Math]::Min($antes, $actual))
        $hasta = [Math]::Min($hasta, [Math]::Max($antes, $actual))
    }
    for ($i = $desde; $i -le $hasta; $i++) {
        $trozo = $script:runs[$i].Run

        if ($i -eq $actual) {
            $trozo.Foreground = $colores.Actual
            $trozo.Background = $colores.Fondo
        } elseif (($actual -ge 0) -and ($i -lt $actual)) {
            $trozo.Foreground = $colores.Leido
            $trozo.Background = $colores.Ninguno
        } else {
            $trozo.Foreground = $colores.Pendiente
            $trozo.Background = $colores.Ninguno
        }
    }

    $state.HighlightIndex = $actual
    Update-PairHighlight -Current $actual

    if ($script:panelVisible -and ($actual -ge 0) -and ($actual -lt $script:runs.Count)) {
        Show-ChunkInPanel -Index $actual
    }
}

# --------------------------------------------------------------------------
# El diccionario del panel (ADR 0017): Ctrl+clic en una palabra, o "Buscar"
# en el menu del clic derecho, abre una ventana pequena junto a la palabra.
# La busqueda la hace el hilo de traduccion, que tiene el diccionario abierto
# y el traductor basico para la frase.
# --------------------------------------------------------------------------
$script:dictAvailable = $false
$script:dictHayPropias = $false
$script:dictCount = 0
$script:dictPeekId = 0
$script:dictRequest = $null
$script:dictMenuInfo = $null
$script:dictCredits = @()
if ($dictCatalog) { try { $script:dictCredits = @(Get-DictionaryCredits -Catalog $dictCatalog) } catch { } }
$script:dictBuscar = 'Buscar ' + [char]0xAB + '{0}' + [char]0xBB
$script:dictSpeak = $null
$script:dictResume = $false
$script:dictPlayer = New-Object Windows.Media.MediaPlayer

function Test-DictionaryOn {
    return ($script:dictAvailable -and [bool]$settings.DictionaryPanel)
}

function Get-PanelRunLang {
    # El idioma del texto de un trozo del panel: el de su fragmento; en una
    # traduccion, el texto pequeno es el original (o la traduccion, en el
    # modo subtitulos); si no, se detecta.
    param($Run)

    if ($null -ne $Run.Tag) {
        $k = [int]$Run.Tag
        if ($k -ge 0 -and $k -lt $state.Chunks.Count -and $state.Chunks[$k].Lang) { return [string]$state.Chunks[$k].Lang }
    }
    $t = $state.Translation
    if ($null -ne $t -and $t.Source -and $null -ne $Run.Parent -and $Run.Parent.Tag -eq 'secundario') {
        if ($t.ReadOriginal) { return [string]$t.Target }
        return [string]$t.Source
    }
    return (Get-DocumentLanguage -Text ([string]$Run.Text) -Fallback ([string]$settings.FallbackLanguage))
}

function Get-PanelPairedText {
    # La otra version de la frase de una pieza del panel, para el diccionario
    # (1.5.10): si la pieza esta en la traduccion, el original (el texto
    # pequeno de debajo); si esta en el texto pequeno, lo que se lee arriba.
    # Es la traduccion que ya se ve, del traductor que sea: la ventana la usa
    # en vez de traducir la frase otra vez. Vacio si no es una traduccion o
    # esa frase aun no llego.
    param($Run)

    $nada = @{ Text = ''; Lang = ''; Source = '' }
    $t = $state.Translation
    if ($null -eq $t -or -not $t.Started -or $null -eq $t.Pairs -or -not $t.Source -or -not $t.Target) { return $nada }
    $par = $null
    $enSegundo = ($null -ne $Run.Parent -and $Run.Parent.Tag -eq 'secundario')
    if ($enSegundo) {
        foreach ($p in $t.Pairs) {
            if ($null -ne $p -and [object]::ReferenceEquals($p.Second, $Run.Parent)) { $par = $p; break }
        }
    } elseif ($null -ne $Run.Tag) {
        $k = [int]$Run.Tag
        foreach ($p in $t.Pairs) {
            if ($null -ne $p -and [int]$p.ChunkFrom -ge 0 -and $k -ge [int]$p.ChunkFrom -and $k -le [int]$p.ChunkTo) { $par = $p; break }
        }
    }
    if ($null -eq $par) { return $nada }

    $arriba = $(if ($t.ReadOriginal) { [string]$t.Source } else { [string]$t.Target })
    $abajo = $(if ($t.ReadOriginal) { [string]$t.Target } else { [string]$t.Source })
    $texto = ''
    $lang = ''
    if ($enSegundo) {
        if ([int]$par.ChunkFrom -ge 0) {
            $partes = New-Object System.Collections.Generic.List[string]
            for ($k = [int]$par.ChunkFrom; $k -le [int]$par.ChunkTo -and $k -lt $state.Chunks.Count; $k++) { [void]$partes.Add([string]$state.Chunks[$k].Display) }
            $texto = ($partes -join ' ').Trim()
            $lang = $arriba
        }
    } else {
        $texto = ([string]$par.SecondText).Trim()
        $lang = $abajo
    }
    # El "..." de una frase que aun no se tradujo no es texto.
    if ($texto -eq '...') { $texto = '' }
    if (-not $texto) { return $nada }
    # Quien hizo ese texto: el traductor si es la traduccion; si es el
    # original (la palabra esta en la traduccion), "original".
    $quien = $(if ($lang -eq [string]$t.Target) { Get-TranslatorFromComboId -ComboId ([string]$t.Combo) } else { 'original' })
    return @{ Text = $texto; Lang = $lang; Source = $quien }
}

function Get-PanelWordAt {
    # La palabra del panel bajo un punto (relativo al panel): su texto, su
    # frase, su idioma y el rectangulo donde esta, para poner la ventana al
    # lado. $null si ahi no hay una palabra. Ademas, donde cae la palabra
    # dentro de su frase (Offset) y la otra version de la frase en el panel
    # (Other, OtherLang, OtherSource), para el diccionario.
    param([Windows.Point]$Point)

    $pos = $ui.TextView.GetPositionFromPoint($Point, $true)
    if ($null -eq $pos) { return $null }
    $run = $pos.Parent
    if (-not ($run -is [Windows.Documents.Run])) { return $null }
    $texto = [string]$run.Text
    $i = $run.ContentStart.GetOffsetToPosition($pos)
    $p = Get-WordAtIndex -Text $texto -Index $i
    if ($null -eq $p) { return $null }
    # Una pieza de una frase de la lectura (Add-ChunkRun) es una palabra: la
    # frase sale del texto entero de su fragmento.
    $frase = $texto
    $enFrase = $i
    if ($run.Parent -is [Windows.Documents.Span] -and $null -ne $run.Tag) {
        $k = [int]$run.Tag
        if ($k -ge 0 -and $k -lt $state.Chunks.Count) {
            $frase = [string]$state.Chunks[$k].Display
            $enFrase = (Get-RunTextOffset -Run $run) + $i
        }
    }
    $rect = [Windows.Rect]::Empty
    try {
        $a = $run.ContentStart.GetPositionAtOffset($p.Start).GetCharacterRect([Windows.Documents.LogicalDirection]::Forward)
        $b = $run.ContentStart.GetPositionAtOffset($p.Start + $p.Length).GetCharacterRect([Windows.Documents.LogicalDirection]::Backward)
        $rect = New-Object Windows.Rect($a.Left, $a.Top, [Math]::Max(1, $b.Right - $a.Left), $a.Height)
    } catch { }
    $oracion = Get-SentenceAtIndex -Text $frase -Index $enFrase
    $desfase = [int]$enFrase
    $ini = ([string]$frase).IndexOf([string]$oracion, [StringComparison]::Ordinal)
    if ($ini -ge 0) { $desfase = [Math]::Max(0, [int]$enFrase - $ini) }
    $otra = $(try { Get-PanelPairedText -Run $run } catch { @{ Text = ''; Lang = ''; Source = '' } })
    return @{ Word = $p.Word; Sentence = $oracion; Offset = $desfase; Lang = (Get-PanelRunLang -Run $run); Rect = $rect
             Other = [string]$otra.Text; OtherLang = [string]$otra.Lang; OtherSource = [string]$otra.Source }
}

function New-DictText {
    # Un texto de la ventana, con un color del tema (T_...).
    param([string]$Text, [string]$Color = 'D8D8DC', [double]$Size = 12, [switch]$Bold, [switch]$Italic, [double]$Top = 0)

    $tb = New-Object Windows.Controls.TextBlock
    $tb.Text = $Text
    $tb.TextWrapping = 'Wrap'
    $tb.FontFamily = New-Object Windows.Media.FontFamily('Segoe UI')
    $tb.FontSize = $Size
    if ($Bold) { $tb.FontWeight = [Windows.FontWeights]::SemiBold }
    if ($Italic) { $tb.FontStyle = [Windows.FontStyles]::Italic }
    $tb.Margin = New-Object Windows.Thickness(0, $Top, 0, 0)
    $tb.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, ('T_' + $Color))
    return $tb
}

function New-DictRun {
    param([string]$Text, [string]$Color = 'D8D8DC')
    $r = [Windows.Documents.Run]::new($Text)
    $r.SetResourceReference([Windows.Documents.TextElement]::ForegroundProperty, ('T_' + $Color))
    return $r
}

function New-DictButton {
    # Un boton de la ventana. Tag lleva lo que necesita el clic.
    param([string]$Text, [scriptblock]$OnClick, $Tag = $null, [string]$Tip = '', [switch]$Icon)

    $b = New-Object Windows.Controls.Button
    $b.Content = $Text
    $b.Tag = $Tag
    if ($Icon) {
        $b.FontFamily = New-Object Windows.Media.FontFamily('Segoe MDL2 Assets')
        $b.FontSize = 11
        $b.Width = 22
        $b.Height = 20
    } else {
        $b.FontFamily = New-Object Windows.Media.FontFamily('Segoe UI')
        $b.FontSize = 11
        $b.Padding = New-Object Windows.Thickness(8, 2, 8, 2)
        $b.Height = 22
    }
    $b.Margin = New-Object Windows.Thickness(0, 0, 6, 0)
    $b.BorderThickness = New-Object Windows.Thickness(0)
    $b.Cursor = [Windows.Input.Cursors]::Hand
    $b.SetResourceReference([Windows.Controls.Control]::BackgroundProperty, 'T_26FFFFFF')
    $b.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, 'T_E6E6EA')
    if ($Tip) { $b.ToolTip = $Tip }
    $b.Add_Click($OnClick)
    return $b
}

function Open-DictionaryPopup {
    # La ventana va encima del reproductor entero (o debajo, si arriba no
    # cabe), alineada con la palabra. Sobre el panel tapaba el texto y su
    # borde de abajo quedaba sobre el reproductor, que se llevaba los clics.
    param([Windows.Rect]$Rect)
    $x = 0.0
    if (-not $Rect.IsEmpty) {
        try { $x = $ui.TextView.TranslatePoint((New-Object Windows.Point($Rect.Left, 0)), $ui.Escala).X } catch { }
    }
    $ui.DictPopup.PlacementTarget = $ui.Escala
    $ui.DictPopup.Placement = [Windows.Controls.Primitives.PlacementMode]::Top
    $ui.DictPopup.PlacementRectangle = New-Object Windows.Rect([Math]::Max(0, $x - 12), 0, 1, $ui.Escala.ActualHeight)
    $ui.DictScroll.ScrollToTop()
    # Con el reproductor sin activar, el primer clic en la ventana solo la
    # activaba y no llegaba al boton.
    try { [void]$window.Activate() } catch { }
    $ui.DictPopup.IsOpen = $true
}

function Request-PanelDictionary {
    # Pide la busqueda al hilo de traduccion y abre la ventana con
    # "Buscando...". Sin el texto de la palabra en el registro.
    param([hashtable]$Info)

    if ($null -eq $Info -or -not $Info.Word) { return }
    $script:dictCount++
    # Phrase: una seleccion de varias palabras (Buscar "give up"); si no, una
    # sola palabra. Titulo: lo que se busca.
    $frase = ([string]$Info.Phrase -replace '\s+', ' ').Trim()
    $titulo = $(if ($frase) { $frase } else { [string]$Info.Word })
    $script:dictRequest = @{ Id = $script:dictCount; Word = [string]$Info.Word; Phrase = $frase; Sentence = [string]$Info.Sentence; Lang = [string]$Info.Lang
                             View = $null; AltView = $null; AltKind = ''; Model = ''; Explain = $null; AskedAlt = $false; ShowAlt = $false
                             Examples = $null; Definitions = $null; Error = ''; To = ''; TranslatedSentence = ''; SentenceSource = '' }
    $ui.DictBody.Children.Clear()
    [void]$ui.DictBody.Children.Add((New-DictText -Text $titulo -Color 'E6E6EA' -Size 15 -Bold))
    [void]$ui.DictBody.Children.Add((New-DictText -Text (T 'Buscando...') -Color '8A8A94' -Size 11 -Top 4))
    Open-DictionaryPopup -Rect $Info.Rect
    $sync.TranslateJobs.Enqueue(@{ Kind = 'dictionary'; Id = $script:dictCount; Word = [string]$Info.Word; Phrase = $frase; Sentence = [string]$Info.Sentence; Lang = [string]$Info.Lang
                                   Offset = [int]$Info.Offset; Other = [string]$Info.Other; OtherLang = [string]$Info.OtherLang; OtherSource = [string]$Info.OtherSource })
    [void]$sync.TranslateSignal.Set()
    Write-ActionEvent 'diccionario' ([ordered]@{ idioma = [string]$Info.Lang })
}

function Get-AnkiFilePath {
    # El archivo para Anki: el de los ajustes o Documentos\Yomika-Voice. Quien
    # ya guardaba palabras con el nombre anterior sigue con su archivo.
    if ([string]$settings.DictionaryAnkiFile) { return [string]$settings.DictionaryAnkiFile }
    $documentos = [Environment]::GetFolderPath('MyDocuments')
    $anterior = Join-Path $documentos 'Read Aloud\palabras_anki.csv'
    if (Test-Path -LiteralPath $anterior) { return $anterior }
    return (Join-Path $documentos 'Yomika-Voice\palabras_anki.csv')
}

$script:dictElegido = @{}
function Add-DictionaryChoice {
    # Un significado que se elige con un clic, para "Guardar": Kind es
    # 'definition' o 'translation'. El elegido queda marcado; otro clic lo
    # suelta.
    param([Windows.Controls.TextBlock]$Block, [string]$Kind, [string]$Text)

    $Block.Tag = @{ Kind = $Kind; Text = $Text }
    $Block.Cursor = [Windows.Input.Cursors]::Hand
    $Block.ToolTip = T 'Elegir este significado para guardarlo'
    $Block.Add_MouseLeftButtonUp({
        param($x, $e)
        try {
            $clase = [string]$x.Tag.Kind
            $antes = $script:dictElegido[$clase]
            if ($antes) { $antes.Block.ClearValue([Windows.Controls.TextBlock]::BackgroundProperty) }
            if ($antes -and [object]::ReferenceEquals($antes.Block, $x)) {
                $script:dictElegido.Remove($clase)
                $script:dictStatus.Text = ''
            } else {
                $script:dictElegido[$clase] = @{ Block = $x; Text = [string]$x.Tag.Text }
                $x.SetResourceReference([Windows.Controls.TextBlock]::BackgroundProperty, 'T_26FFFFFF')
                $script:dictStatus.Text = T ('Elegido. Pulsa ' + [char]0xAB + 'Guardar' + [char]0xBB + '.')
            }
        } catch { Write-DaemonLog ('Diccionario: elegir un significado ({0}).' -f $_.Exception.Message) }
    })
}

function Save-DictionaryWord {
    # "Guardar": una fila para Anki con la palabra, su frase, la traduccion
    # elegida, la definicion y la fecha.
    $r = $script:dictRequest
    if ($null -eq $r -or $null -eq $r.View) { return }
    $v = Get-DictionaryShownView
    $palabra = $(if ($v.Lookup) { [string]$v.Lookup } else { [string]$r.Word })
    $ruta = Get-AnkiFilePath
    # Lo que se eligio con un clic; si no, lo de arriba.
    $traduccion = $(if ($script:dictElegido['translation']) { [string]$script:dictElegido['translation'].Text } else { [string]$v.InSentence })
    $definicion = $(if ($script:dictElegido['definition']) { [string]$script:dictElegido['definition'].Text } else { [string]$v.Definition })
    try {
        $res = Add-AnkiCard -Path $ruta -Word $palabra -Sentence $r.Sentence -Translation $traduccion -Definition $definicion
        if ($res -eq 'added') { $script:dictStatus.Text = (T 'Guardada en {0}') -f (Split-Path -Leaf $ruta) } else { $script:dictStatus.Text = T 'Ya estaba guardada.' }
        $script:dictStatus.ToolTip = $ruta
        Write-ActionEvent 'diccionario_guardar' ([ordered]@{ resultado = $res })
    } catch {
        $script:dictStatus.Text = (T 'No se pudo guardar: {0}') -f $_.Exception.Message
        Write-DaemonLog ('Diccionario: no se pudo guardar en {0}: {1}' -f $ruta, $_.Exception.Message)
    }
}

function Invoke-DictionarySpeak {
    # "Escuchar": la palabra (o una traduccion) con la voz de Piper de su
    # idioma, en un archivo aparte, sin tocar la lectura en curso. Si se
    # estaba leyendo, la lectura se pausa y sigue al terminar.
    param([string]$Text, [string]$Lang)

    if (-not $Text -or -not $Text.Trim()) { return }
    $modelo = [string]$models[$Lang]
    if (-not $modelo) { $modelo = [string]$models['es'] }
    if (-not $modelo -or -not (Test-Path -LiteralPath $paths.PiperExe)) { return }
    if ($null -ne $script:dictSpeak) { try { if (-not $script:dictSpeak.Process.HasExited) { $script:dictSpeak.Process.Kill() } } catch { } }

    $wav = Join-Path $paths.TmpDir ('diccionario_{0}.wav' -f [guid]::NewGuid().ToString('n').Substring(0, 8))
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $paths.PiperExe
    $psi.Arguments = (@('--model', ('"' + (Get-PiperArgPath -Path $modelo -From $paths.PiperDir) + '"'),
        '--espeak_data', ('"' + (Get-PiperArgPath -Path $paths.EspeakData -From $paths.PiperDir) + '"'),
        '--length_scale', $synthConfig.LengthScale, '--output_file', ('"' + (Get-PiperArgPath -Path $wav -From $paths.PiperDir) + '"'), '--quiet') -join ' ')
    $psi.WorkingDirectory = $paths.PiperDir
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    try {
        $p = [Diagnostics.Process]::Start($psi)
        $w = New-Object IO.StreamWriter($p.StandardInput.BaseStream, (New-Object Text.UTF8Encoding($false)))
        $w.WriteLine($Text.Trim())
        $w.Close()
        $null = $p.StandardOutput.ReadToEndAsync()
        $null = $p.StandardError.ReadToEndAsync()
        $script:dictSpeak = @{ Process = $p; Wav = $wav; Started = [DateTime]::UtcNow }
        $script:dictSpeakTimer.Start()
    } catch {
        Write-DaemonLog ('Diccionario: no se pudo generar el audio ({0}).' -f $_.Exception.Message)
    }
}

$script:dictSpeakTimer = New-Object Windows.Threading.DispatcherTimer
$script:dictSpeakTimer.Interval = [timespan]::FromMilliseconds(80)
$script:dictSpeakTimer.Add_Tick({
    $s = $script:dictSpeak
    if ($null -eq $s) { $script:dictSpeakTimer.Stop(); return }
    if (-not $s.Process.HasExited) {
        if (([DateTime]::UtcNow - $s.Started).TotalSeconds -gt 15) { try { $s.Process.Kill() } catch { }; $script:dictSpeakTimer.Stop(); $script:dictSpeak = $null }
        return
    }
    $script:dictSpeakTimer.Stop()
    $script:dictSpeak = $null
    if ($s.Process.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $s.Wav)) { return }
    if ($state.IsPlaying) { Toggle-Playback; $script:dictResume = $true }
    $script:dictPlayer.Volume = $script:volume
    $script:dictPlayer.Open([Uri]$s.Wav)
    $script:dictPlayer.Play()
})
$script:dictPlayer.Add_MediaEnded({
    $script:dictPlayer.Close()
    if ($script:dictResume) {
        $script:dictResume = $false
        if (-not $state.IsPlaying) { Toggle-Playback }
    }
})

function Test-ExplainAvailable {
    # "Explicar en esta frase" solo con Hy-MT2 7B y una tarjeta NVIDIA, y la
    # traduccion activa (Test-WordExplainAvailable).
    $st = $sync.TranslateStatus
    if ($null -eq $st -or $null -eq $st.Installed) { return $false }
    return Test-WordExplainAvailable -Installed ([string[]]@($st.Installed)) -HasNvidia ([bool]$st.HasNvidia) -TranslateOn ([bool]$settings.Translate)
}

function Get-DictionaryShownView {
    # La vista que se ve ahora: la de arriba o, si se pulso el enlace, la otra
    # opcion (la palabra suelta o la frase hecha); con la respuesta de "Explicar
    # en esta frase" si fue sobre esa misma vista y fue el 7B (Merge-ModelAnswerIntoView
    # cambia a la vez la traduccion, la categoria, la definicion y el sentido
    # resaltado, y deja lo que proponia el diccionario).
    $r = $script:dictRequest
    if ($null -eq $r) { return $null }
    $v = $r.View
    if ($r.ShowAlt -and $null -ne $r.AltView) { $v = $r.AltView }
    $e = $r.Explain
    if ($null -ne $v -and $null -ne $e -and $e.Translation -and $e.ModelId -eq 'hymt2-7b' -and [bool]$e.ForAlt -eq [bool]($r.ShowAlt -and $null -ne $r.AltView)) {
        $v = Merge-ModelAnswerIntoView -View $v -Translation ([string]$e.Translation) -Model ([string]$e.Model) -TranslatedSentence ([string]$r.TranslatedSentence) -SentenceWords ([string]$e.SentenceWords)
    }
    return $v
}

function Request-DictionaryExplain {
    $r = $script:dictRequest
    if ($null -eq $r -or -not $r.To) { return }
    $v = Get-DictionaryShownView
    # Sobre la frase hecha si es la que se ve; si no, sobre la palabra tocada.
    $quien = $(if ($null -ne $v -and $v.Kind -eq 'phrase' -and $v.Speak) { [string]$v.Speak } else { [string]$r.Word })
    $r.AskedAlt = [bool]($r.ShowAlt -and $null -ne $r.AltView)
    $script:dictExplain.Children.Clear()
    [void]$script:dictExplain.Children.Add((New-DictText -Text (T 'Preguntando al modelo...') -Color '8A8A94' -Size 11 -Top 6))
    $sync.TranslateJobs.Enqueue(@{ Kind = 'explain'; Id = [int]$r.Id; Word = $quien; Sentence = [string]$r.Sentence; From = [string]$r.Lang; To = [string]$r.To; Translated = [string]$r.TranslatedSentence })
    [void]$sync.TranslateSignal.Set()
    Write-ActionEvent 'diccionario_explicar' ([ordered]@{ idioma = [string]$r.Lang })
}

function Show-DictionaryExplain {
    # La respuesta del modelo a "Explicar en esta frase". Con el 7B (acerto 32
    # de 32 en la medida) pasa a ser la traduccion de arriba y todo lo que
    # depende de ella cambia a la vez (Get-DictionaryShownView): la categoria,
    # la definicion y el sentido resaltado; lo que proponia el diccionario
    # queda dicho. Con otro modelo, la respuesta solo va debajo.
    param([hashtable]$Evento)

    $r = $script:dictRequest
    if ($null -eq $r -or [int]$Evento.Id -ne [int]$r.Id -or $null -eq $script:dictExplain) { return }
    if ($Evento.Error) {
        $script:dictExplain.Children.Clear()
        [void]$script:dictExplain.Children.Add((New-DictText -Text ((T 'No se pudo explicar: {0}') -f $Evento.Error) -Color '8A8A94' -Size 11 -Top 6))
        return
    }
    $r.Explain = @{ Translation = [string]$Evento.Translation; Explanation = [string]$Evento.Explanation; Model = [string]$Evento.Model
                    ModelId = [string]$Evento.ModelId; ForAlt = [bool]$r.AskedAlt; SentenceWords = [string]$Evento.SentenceWords }
    if ($ui.DictPopup.IsOpen) { Show-DictionaryView }
}

$script:dictEjemplos = @{}
$script:dictDefiniciones = @{}
$script:dictArriba = @{}

function Add-DictionaryTranslations {
    # Cada definicion o ejemplo (los de WordNet estan en ingles) traducido,
    # debajo. Blocks: texto en ingles (o su id) -> su TextBlock. Indent: la
    # sangria de la linea (la definicion de arriba no lleva).
    param([hashtable]$Blocks, [hashtable]$Translations, [string]$Color, [string]$Indent = '   ')

    if ($null -eq $Translations) { return }
    foreach ($k in @($Translations.Keys)) {
        $tb = $Blocks[[string]$k]
        $traduccion = [string]$Translations[$k]
        if ($null -eq $tb -or -not $traduccion) { continue }
        [void]$tb.Inlines.Add((New-DictRun -Text ("`n" + $Indent + $traduccion) -Color $Color))
    }
}

function Show-DictionaryExamples {
    # Las definiciones y los ejemplos traducidos, cuando llegan del hilo de
    # traduccion (un aviso cada uno). Se guardan: si la ventana se vuelve a
    # dibujar (la respuesta del modelo, la otra opcion) se ponen otra vez.
    param([hashtable]$Evento)

    $r = $script:dictRequest
    if ($null -eq $r -or [int]$Evento.Id -ne [int]$r.Id) { return }
    # Los de la otra opcion llegan en avisos despues: se suman a los que hay.
    if ($null -ne $Evento.Definitions) {
        if ($null -eq $r.Definitions) { $r.Definitions = @{} }
        foreach ($k in @($Evento.Definitions.Keys)) { $r.Definitions[$k] = $Evento.Definitions[$k] }
        Add-DictionaryTranslations -Blocks $script:dictArriba -Translations $Evento.Definitions -Color '8A8A94' -Indent ''
        Add-DictionaryTranslations -Blocks $script:dictDefiniciones -Translations $Evento.Definitions -Color '8A8A94'
    }
    if ($null -ne $Evento.Examples) {
        if ($null -eq $r.Examples) { $r.Examples = @{} }
        foreach ($k in @($Evento.Examples.Keys)) { $r.Examples[$k] = $Evento.Examples[$k] }
        Add-DictionaryTranslations -Blocks $script:dictEjemplos -Translations $Evento.Examples -Color '7C7C84'
    }
}

function Get-DictionarySourceText {
    # De donde sale la traduccion de la frase que se ve en la ventana: una sola
    # fuente para todo lo que muestra.
    param([string]$Source)

    if ($Source -eq 'bergamot') { return ((T 'Frase traducida por {0}') -f 'Bergamot') }
    if ($Source -eq 'panel:original') { return (T 'Texto original de la frase') }
    if ($Source -like 'panel:?*') { return ((T 'Frase traducida por {0}') -f (Get-TranslatorDisplayName -Id $Source.Substring(6))) }
    if ($Source -eq 'panel:') { return (T 'Frase traducida en el panel') }
    return ''
}

function Switch-DictionaryAlt {
    # El enlace de la ventana: de la frase hecha a la palabra suelta, o al reves.
    $r = $script:dictRequest
    if ($null -eq $r -or $null -eq $r.AltView) { return }
    $r.ShowAlt = -not [bool]$r.ShowAlt
    Show-DictionaryView
}

function Show-DictionaryResult {
    # Llega la busqueda: se guarda y se dibuja.
    param([hashtable]$Evento)

    $r = $script:dictRequest
    if ($null -eq $r -or [int]$Evento.Id -ne [int]$r.Id) { return }
    $r.View = $Evento.View
    $r.AltView = $Evento.AltView
    $r.AltKind = [string]$Evento.AltKind
    $r.Model = [string]$Evento.Model
    $r.Explain = $null
    $r.Examples = $null
    $r.Definitions = $null
    $r.ShowAlt = $false
    $r.To = [string]$Evento.To
    $r.TranslatedSentence = [string]$Evento.TranslatedSentence
    $r.SentenceSource = [string]$Evento.SentenceSource
    $r.Error = [string]$Evento.Error
    if (-not $ui.DictPopup.IsOpen) { return }
    Show-DictionaryView
}

function Show-DictionaryView {
    # Dibuja la ventana con la vista que se ve ahora (Get-DictionaryShownView):
    # arriba lo de esta frase y de donde sale, abajo "Mas significados", cerrado,
    # y al pie las fuentes. Se vuelve a dibujar entera cuando llega la
    # respuesta del modelo o se cambia a la otra opcion (frase hecha o palabra
    # suelta).
    $r = $script:dictRequest
    if ($null -eq $r) { return }
    $v = Get-DictionaryShownView
    $script:dictEjemplos = @{}
    $script:dictDefiniciones = @{}
    $script:dictArriba = @{}
    $script:dictElegido = @{}

    $cuerpo = $ui.DictBody
    $cuerpo.Children.Clear()

    $fila = New-Object Windows.Controls.WrapPanel
    $queBusca = $(if ($null -ne $v -and $v.Headword) { [string]$v.Headword } elseif ($r.Phrase) { [string]$r.Phrase } else { [string]$r.Word })
    $titulo = New-DictText -Text $queBusca -Color 'E6E6EA' -Size 15 -Bold
    $titulo.Margin = New-Object Windows.Thickness(0, 0, 8, 0)
    [void]$fila.Children.Add($titulo)
    if ($null -ne $v) {
        if ($v.Lookup -and $v.Lookup -ne $queBusca.ToLowerInvariant()) {
            $base = New-DictText -Text ([string]$v.Lookup) -Color 'D8D8DC' -Size 13
            $base.Margin = New-Object Windows.Thickness(0, 2, 8, 0)
            [void]$fila.Children.Add($base)
        }
        if ($v.Ipa) {
            $ipa = New-DictText -Text ([string]$v.Ipa) -Color '8A8A94' -Size 12
            $ipa.Margin = New-Object Windows.Thickness(0, 3, 8, 0)
            [void]$fila.Children.Add($ipa)
        }
        $dicho = $(if ($v.Speak) { [string]$v.Speak } else { [string]$r.Word })
        $oir = New-DictButton -Text ([string][char]0xE767) -Icon -Tag @{ Text = $dicho; Lang = [string]$r.Lang } -Tip (T 'Escuchar') -OnClick { param($s, $e) Invoke-DictionarySpeak -Text $s.Tag.Text -Lang $s.Tag.Lang }
        [void]$fila.Children.Add($oir)
    }
    [void]$cuerpo.Children.Add($fila)

    if ($r.Error -or $null -eq $v) {
        $falta = $r.Error -eq 'no instalado'
        $nota = $(if ($falta) { Get-AvisoSinDiccionario } elseif ($r.Error) { (T 'No se pudo buscar: {0}') -f $r.Error } else { T 'No esta en el diccionario.' })
        [void]$cuerpo.Children.Add((New-DictText -Text $nota -Color '8A8A94' -Size 11 -Top 6))
        if ($falta) {
            $ir = New-DictButton -Text (T 'Ir a las descargas') -OnClick { $ui.DictPopup.IsOpen = $false; Show-SettingsWindow -Mostrar -Pagina 'descargas' }
            $ir.Margin = New-Object Windows.Thickness(0, 8, 0, 0)
            $ir.HorizontalAlignment = 'Left'
            $ir.MinWidth = 130
            [void]$cuerpo.Children.Add($ir)
        }
        return
    }

    # La otra opcion, a un clic: con una frase hecha arriba, la palabra suelta
    # y al reves, con su traduccion.
    $otra = $(if ($r.ShowAlt) { $r.View } else { $r.AltView })
    if ($null -ne $r.AltView -and $null -ne $otra) {
        $queEs = $(if ($otra.Kind -eq 'phrase') { T 'Frase hecha' } else { T 'Palabra suelta' })
        $textoOtra = $queEs + ': ' + [string]$otra.Headword
        # Su traduccion solo si sale de la frase: la primera del diccionario
        # ("look" -> "mirada") aqui parecia la de la frase.
        if ($otra.InSentence -and $otra.FromSentence) { $textoOtra += ' ' + [char]0x2192 + ' ' + [string]$otra.InSentence }
        $enlace = New-DictButton -Text $textoOtra -Tip (T 'Ver esta opcion') -OnClick { Switch-DictionaryAlt }
        $enlace.Margin = New-Object Windows.Thickness(0, 4, 0, 0)
        $enlace.HorizontalAlignment = 'Left'
        [void]$cuerpo.Children.Add($enlace)
    }

    if ($v.Irregular) { [void]$cuerpo.Children.Add((New-DictText -Text ('(' + $v.Irregular + ')') -Color '8A8A94' -Size 11)) }

    # Al leer, primero la definicion en el idioma del texto; con una traduccion
    # en el panel, primero la traduccion.
    $leyendo = -not ([string]$r.SentenceSource).StartsWith('panel:')
    foreach ($bloque in @(Get-DictionaryLayout -View $v -Reading $leyendo -Show ([string]$settings.DictionaryShow))) {
        if ($bloque -eq 'translation') {
            # "En esta frase" solo si la traduccion sale de la frase (de la que se
            # ve en el panel, de la de Bergamot o de la respuesta del modelo); si
            # es la primera del diccionario, o una respuesta del modelo que no esta
            # en la frase traducida, el titulo lo dice.
            $modelo = $(if ($v.Model) { [string]$v.Model } else { 'Hy-MT2 7B' })
            [void]$cuerpo.Children.Add((New-DictText -Text ((T (Get-DictionaryHeadingKey -View $v)) -f $modelo) -Color '8A8A94' -Size 10 -Top 8))
            $tb = New-DictText -Text '' -Size 13
            [void]$tb.Inlines.Add((New-DictRun -Text ([string]$v.InSentence) -Color '9AE6B4'))
            $tb.Inlines.LastInline.FontWeight = [Windows.FontWeights]::SemiBold
            if ($v.InSentencePos) { [void]$tb.Inlines.Add((New-DictRun -Text ('  ' + (T ([string]$v.InSentencePos))) -Color '8A8A94')) }
            [void]$cuerpo.Children.Add($tb)
            if ($v.ModelOrigin) {
                if (-not $v.ModelUnconfirmed) { [void]$cuerpo.Children.Add((New-DictText -Text ((T 'Respuesta de {0}') -f $modelo) -Color '8A8A94' -Size 10)) }
                if ($v.ModelAlso) { [void]$cuerpo.Children.Add((New-DictText -Text ((T ('Tambi' + [char]0xE9 + 'n respondi' + [char]0xF3 + ': {0}')) -f $v.ModelAlso) -Color '8A8A94' -Size 10)) }
                if ($v.Proposed) { [void]$cuerpo.Children.Add((New-DictText -Text ((T ('El diccionario propon' + [char]0xED + 'a: {0}')) -f $v.Proposed) -Color '8A8A94' -Size 10)) }
            }
            # La frase traducida se ve tambien cuando alguna respuesta del modelo
            # no esta en ella, para compararlas.
            if ((-not $v.ModelOrigin -or $v.ModelUnconfirmed -or $v.ModelAlso) -and $r.TranslatedSentence) {
                $origen = Get-DictionarySourceText -Source ([string]$r.SentenceSource)
                if ($origen) { [void]$cuerpo.Children.Add((New-DictText -Text $origen -Color '8A8A94' -Size 10)) }
                [void]$cuerpo.Children.Add((New-DictText -Text ([string][char]0xAB + $r.TranslatedSentence + [char]0xBB) -Color '8A8A94' -Size 11 -Italic))
            }
        }
        if ($bloque -eq 'definition') {
            $altas = @(Select-TopDefinitions -View $v)
            $etiqueta = $(if ($altas.Count -gt 1) { T 'Definiciones' } else { T (Get-DictionaryDefinitionKey -View $v) })
            if ($v.DefinitionsLang -and $v.DefinitionsLang -ne $r.Lang -and $v.InSentence) { $etiqueta = '{0} ({1})' -f $etiqueta, $v.InSentence }
            [void]$cuerpo.Children.Add((New-DictText -Text $etiqueta -Color '8A8A94' -Size 10 -Top 8))
            $posAnterior = $null
            $numero = 0
            foreach ($d in $altas) {
                $numero++
                if ($altas.Count -gt 1 -and $d.Pos -ne $posAnterior) { [void]$cuerpo.Children.Add((New-DictText -Text (T $d.Pos) -Color '8A8A94' -Size 10 -Top 2)) }
                $posAnterior = $d.Pos
                $arriba = New-DictText -Text ($(if ($altas.Count -gt 1) { '{0}. ' -f $numero } else { '' }) + $(if ($d.Marks) { '({0}) ' -f (T $d.Marks) } else { '' }) + $d.Definition) -Color 'D8D8DC' -Size 12 -Top 1
                $script:dictArriba[(Get-DefinitionId -Pos $d.Pos -Definition $d.Definition)] = $arriba
                Add-DictionaryChoice -Block $arriba -Kind 'definition' -Text $d.Definition
                [void]$cuerpo.Children.Add($arriba)
                if ($d.Synonyms) { [void]$cuerpo.Children.Add((New-DictText -Text ('   ' + ((T ('Sin' + [char]0xF3 + 'nimos: {0}')) -f $d.Synonyms)) -Color '8A8A94' -Size 11)) }
            }
        }
    }

    $botones = New-Object Windows.Controls.WrapPanel
    $botones.Margin = New-Object Windows.Thickness(0, 10, 0, 0)
    [void]$botones.Children.Add((New-DictButton -Text (T 'Escuchar') -Tag @{ Text = $dicho; Lang = [string]$r.Lang } -OnClick { param($s, $e) Invoke-DictionarySpeak -Text $s.Tag.Text -Lang $s.Tag.Lang }))
    [void]$botones.Children.Add((New-DictButton -Text (T 'Guardar') -Tip (T 'Agregar una fila al archivo para Anki') -OnClick { Save-DictionaryWord }))
    $explicar = (Test-ExplainAvailable) -and [bool]$r.To
    if ($explicar) {
        [void]$botones.Children.Add((New-DictButton -Text (T 'Explicar en esta frase') -Tip (T 'Lo pregunta a Hy-MT2, que se abre solo para esto') -OnClick { Request-DictionaryExplain }))
    }
    [void]$cuerpo.Children.Add($botones)
    $script:dictStatus = New-DictText -Text '' -Color '8A8A94' -Size 10 -Top 4
    [void]$cuerpo.Children.Add($script:dictStatus)
    # Lo que responde Hy-MT2 al pulsar "Explicar en esta frase" (sobre la
    # vista en que se pregunto).
    $script:dictExplain = New-Object Windows.Controls.StackPanel
    [void]$cuerpo.Children.Add($script:dictExplain)
    $e = $r.Explain
    if ($null -ne $e -and [bool]$e.ForAlt -eq [bool]($r.ShowAlt -and $null -ne $r.AltView)) {
        [void]$script:dictExplain.Children.Add((New-DictText -Text ([string]$e.Model) -Color '8A8A94' -Size 10 -Top 8))
        if ($e.Translation -and -not $v.ModelOrigin) {
            $tbe = New-DictText -Text '' -Size 13
            [void]$tbe.Inlines.Add((New-DictRun -Text ([string]$e.Translation) -Color '9AE6B4'))
            [void]$script:dictExplain.Children.Add($tbe)
        }
        if ($e.Explanation) { [void]$script:dictExplain.Children.Add((New-DictText -Text ([string]$e.Explanation) -Color 'D8D8DC' -Size 12)) }
        [void]$script:dictExplain.Children.Add((New-DictText -Text (T 'Respuesta de un modelo de lenguaje: puede equivocarse.') -Color '7C7C84' -Size 9 -Top 2))
    }

    # Mas significados. Con "Explicar en esta frase" (el 7B), cerrado al
    # abrir, como en DeepL. Sin el 7B, abierto desde el comienzo (decision
    # del 30 nov): quien no conoce la palabra ve todos los sentidos y
    # encuentra el que da sentido a la frase. La traduccion de arriba va
    # resaltada en su sentido si salio de la frase; si no, nada.
    $marcado = $null
    $filaMarcada = $null
    if ($v.FromSentence -and $v.InSentence) { $marcado = Find-InSentenceSense -More @($v.More) -Translation ([string]$v.InSentence) -Pos ([string]$v.InSentencePos) }
    $mas = New-Object Windows.Controls.StackPanel
    $mas.Visibility = $(if ($explicar) { 'Collapsed' } else { 'Visible' })
    # Se deja como el usuario lo tenia la ultima vez.
    if ($null -ne $script:dictMoreOpen) { $mas.Visibility = $(if ($script:dictMoreOpen) { 'Visible' } else { 'Collapsed' }) }
    $gi = -1
    foreach ($g in @($v.More)) {
        $gi++
        [void]$mas.Children.Add((New-DictText -Text (T ([string]$g.Pos)) -Color '8A8A94' -Size 10 -Bold -Top 6))
        $si = -1
        foreach ($s in @($g.Senses)) {
            $si++
            $esta = ($null -ne $marcado -and $marcado.Group -eq $gi -and $marcado.Sense -eq $si)
            $linea = New-Object Windows.Controls.DockPanel
            $linea.Margin = New-Object Windows.Thickness(0, 2, 0, 0)
            if ($esta) { $linea.SetResourceReference([Windows.Controls.Panel]::BackgroundProperty, 'T_26FFFFFF'); $filaMarcada = $linea }
            if ($s.Translations -and $r.To) {
                $primera = ([string]$s.Translations -split ',')[0].Trim()
                $b = New-DictButton -Text ([string][char]0xE767) -Icon -Tag @{ Text = $primera; Lang = $r.To } -Tip (T 'Escuchar') -OnClick { param($x, $e) Invoke-DictionarySpeak -Text $x.Tag.Text -Lang $x.Tag.Lang }
                $b.VerticalAlignment = 'Top'
                [Windows.Controls.DockPanel]::SetDock($b, 'Left')
                [void]$linea.Children.Add($b)
            }
            $tb = New-DictText -Text '' -Size 12
            if ($s.Translations -and $esta) {
                # La de la frase en el color de acento, las demas como siempre.
                $partes = @(([string]$s.Translations) -split ',')
                for ($pi = 0; $pi -lt $partes.Count; $pi++) {
                    $texto = $(if ($pi -gt 0) { ',' } else { '' }) + $partes[$pi]
                    $run = New-DictRun -Text $texto -Color $(if ($pi -eq $marcado.Part) { '9AE6B4' } else { 'E6E6EA' })
                    if ($pi -eq $marcado.Part) { $run.FontWeight = [Windows.FontWeights]::SemiBold }
                    [void]$tb.Inlines.Add($run)
                }
            } elseif ($s.Translations) { [void]$tb.Inlines.Add((New-DictRun -Text ([string]$s.Translations) -Color 'E6E6EA')) }
            if ($s.Gloss) { [void]$tb.Inlines.Add((New-DictRun -Text ($(if ($s.Translations) { ' ' + [char]0x2014 + ' ' } else { '' }) + [string]$s.Gloss) -Color '8A8A94')) }
            if ($s.Translations) { Add-DictionaryChoice -Block $tb -Kind 'translation' -Text ([string]$s.Translations) }
            [void]$linea.Children.Add($tb)
            [void]$mas.Children.Add($linea)
        }
    }
    if (@($v.Definitions).Count) {
        [void]$mas.Children.Add((New-DictText -Text (T $(if ($v.OwnDefinitions) { 'Definiciones (Wikcionario)' } else { 'Definiciones (WordNet)' })) -Color '8A8A94' -Size 10 -Bold -Top 10))
        foreach ($d in @($v.Definitions)) {
            [void]$mas.Children.Add((New-DictText -Text (T ([string]$d.Pos)) -Color '8A8A94' -Size 10 -Top 4))
            foreach ($it in @($d.Items)) {
                $def = New-DictText -Text ([string][char]0x2022 + ' ' + $(if ($it.Marks) { '({0}) ' -f (T $it.Marks) } else { '' }) + $it.Definition) -Color 'D8D8DC' -Size 12
                $script:dictDefiniciones[(Get-DefinitionId -Pos ([string]$d.Pos) -Definition ([string]$it.Definition))] = $def
                Add-DictionaryChoice -Block $def -Kind 'definition' -Text ([string]$it.Definition)
                [void]$mas.Children.Add($def)
                if ($it.Synonyms) { [void]$mas.Children.Add((New-DictText -Text ('   ' + ((T ('Sin' + [char]0xF3 + 'nimos: {0}')) -f $it.Synonyms)) -Color '8A8A94' -Size 11)) }
                if ($it.Example) {
                    $ej = New-DictText -Text ('   ' + $it.Example) -Color '8A8A94' -Size 11 -Italic
                    # Las traducciones llegan despues (Show-DictionaryExamples).
                    $script:dictEjemplos[[string]$it.Example] = $ej
                    [void]$mas.Children.Add($ej)
                }
            }
        }
    }
    if ($script:dictCredits.Count) {
        [void]$mas.Children.Add((New-DictText -Text (($script:dictCredits) -join "`n") -Color '7C7C84' -Size 9 -Top 10))
    }
    if ($mas.Children.Count) {
        $flecha = $(if ($mas.Visibility -eq [Windows.Visibility]::Visible) { [char]0x25B4 } else { [char]0x25BE })
        $abrir = New-DictButton -Text ((T ('M' + [char]0xE1 + 's significados')) + ' ' + $flecha) -Tag $mas -OnClick {
            param($boton, $e)
            try {
                $abierto = ($boton.Tag.Visibility -eq [Windows.Visibility]::Visible)
                $boton.Tag.Visibility = $(if ($abierto) { [Windows.Visibility]::Collapsed } else { [Windows.Visibility]::Visible })
                $script:dictMoreOpen = -not $abierto
                Save-PlayerState
                $boton.Content = (T ('M' + [char]0xE1 + 's significados')) + ' ' + $(if ($abierto) { [char]0x25BE } else { [char]0x25B4 })
            } catch { Write-DaemonLog ('Diccionario: Mas significados ({0}).' -f $_.Exception.Message) }
        }
        $abrir.Margin = New-Object Windows.Thickness(0, 8, 0, 0)
        $abrir.HorizontalAlignment = 'Left'
        [void]$cuerpo.Children.Add($abrir)
        [void]$cuerpo.Children.Add($mas)
    }
    # Abierto desde el comienzo, la fila resaltada puede quedar debajo del
    # borde (30 nov: la 8 de "bank"): se baja lo justo para verla, cuando la
    # ventana ya tiene su tamano.
    if ($null -ne $filaMarcada -and $mas.Visibility -eq [Windows.Visibility]::Visible) {
        $script:dictFilaMarcada = $filaMarcada
        [void]$ui.DictScroll.Dispatcher.BeginInvoke([Action]{ try { $script:dictFilaMarcada.BringIntoView() } catch { } }, [Windows.Threading.DispatcherPriority]::Loaded)
    }
    # Si las traducciones ya habian llegado, se ponen otra vez.
    Add-DictionaryTranslations -Blocks $script:dictArriba -Translations $r.Definitions -Color '8A8A94' -Indent ''
    Add-DictionaryTranslations -Blocks $script:dictDefiniciones -Translations $r.Definitions -Color '8A8A94'
    Add-DictionaryTranslations -Blocks $script:dictEjemplos -Translations $r.Examples -Color '7C7C84'
}

function Get-PanelSelectionInfo {
    # Una seleccion de 2 a 6 palabras de una sola linea, con el clic derecho
    # dentro de ella: se busca entera ("give up", "look forward to"). Lleva lo
    # mismo que Get-PanelWordAt, de su primera palabra, mas Phrase. $null si no
    # hay una seleccion asi.
    param([Windows.Point]$Point)

    $sel = $ui.TextView.Selection
    if ($null -eq $sel -or $sel.IsEmpty) { return $null }
    $pos = $ui.TextView.GetPositionFromPoint($Point, $true)
    if ($null -eq $pos -or -not $sel.Contains($pos)) { return $null }
    $texto = ([string]$sel.Text).Trim()
    if (-not $texto -or $texto -match '[\r\n]') { return $null }
    $bordes = [char[]]@('.', ',', ';', ':', '!', '?', '"', "'", '(', ')', [char]0x201C, [char]0x201D, [char]0x2018, [char]0x2019, [char]0xAB, [char]0xBB)
    $texto = $texto.Trim($bordes).Trim()
    $palabras = @($texto -split '\s+' | Where-Object { $_ })
    if ($palabras.Count -lt 2 -or $palabras.Count -gt 6) { return $null }
    $a = $sel.Start.GetCharacterRect([Windows.Documents.LogicalDirection]::Forward)
    if ($a.IsEmpty) { return $null }
    $info = Get-PanelWordAt -Point (New-Object Windows.Point(($a.Left + 2), ($a.Top + ($a.Height / 2))))
    if ($null -eq $info) { return $null }
    $info.Phrase = ($palabras -join ' ')
    return $info
}

function Request-DictionaryMenuPeek {
    # El menu sale con la palabra tocada; el hilo de traduccion mira si es parte
    # de una frase hecha (solo en ingles) y, si la ventana la pondria arriba,
    # "Buscar" pasa a nombrarla ("give up").
    param([hashtable]$Info)

    if ($null -eq $Info -or -not $Info.Word -or $Info.Phrase -or [string]$Info.Lang -ne 'en') { return }
    $sync.TranslateJobs.Enqueue(@{ Kind = 'dictionary-peek'; Peek = $true; Id = $script:dictPeekId; Word = [string]$Info.Word; Phrase = ''; Sentence = [string]$Info.Sentence; Lang = [string]$Info.Lang
                                   Offset = [int]$Info.Offset; Other = [string]$Info.Other; OtherLang = [string]$Info.OtherLang; OtherSource = [string]$Info.OtherSource })
    [void]$sync.TranslateSignal.Set()
}

function Show-DictionaryMenuPeek {
    # Solo si es la respuesta al menu que se abrio por ultima vez.
    param($Evento)

    if ([int]$Evento.Id -ne $script:dictPeekId -or $null -eq $script:dictMenuInfo -or -not $Evento.Headword) { return }
    $script:dictMenuItem.Header = (T $script:dictBuscar) -f (([string]$Evento.Headword).Replace('_', '__'))
}

# El clic derecho agrega "Buscar <palabra>" arriba de Copiar y Seleccionar
# todo, solo si hay una palabra bajo el cursor y el diccionario esta activo;
# con una seleccion de varias palabras y el clic dentro de ella, "Buscar" esa
# frase (1.5.10).
$script:dictMenuItem = New-Object Windows.Controls.MenuItem
$script:dictMenuItem.Visibility = 'Collapsed'
$script:dictMenuItem.Add_Click({ Request-PanelDictionary -Info $script:dictMenuInfo })
$script:dictMenuSep = New-Object Windows.Controls.Separator
$script:dictMenuSep.Visibility = 'Collapsed'
[void]$ui.TextView.ContextMenu.Items.Insert(0, $script:dictMenuSep)
[void]$ui.TextView.ContextMenu.Items.Insert(0, $script:dictMenuItem)
# El destino se captura al abrir el menu. Un cambio de lectura lo invalida.
$script:redoVoiceItem = New-Object Windows.Controls.MenuItem
$script:redoVoiceItem.Header = Get-RedoVoiceLabel
$script:redoVoiceItem.Visibility = 'Collapsed'
$script:redoVoiceItem.Add_Click({
    $target = $script:redoVoiceItem.Tag
    $script:redoVoiceItem.Tag = $null
    if (!$target -or $target.Generation -ne $state.Generation -or $state.Translation -or
        $target.Index -ge $state.Chunks.Count) { return }
    $chunk = $state.Chunks[$target.Index]
    if (!$chunk.Ready -or !$state.LastText) { return }
    Start-Speaking -Text $state.LastText -Requested $state.Requested -RedoChunk $chunk
})
[void]$ui.TextView.ContextMenu.Items.Insert(0, $script:redoVoiceItem)
$ui.TextView.Add_ContextMenuOpening({
    $script:redoVoiceItem.Visibility = 'Collapsed'
    $script:redoVoiceItem.Tag = $null
    if (!$state.Translation -and $state.LastText -and $state.Chunks.Count -gt 0) {
        $point = [Windows.Input.Mouse]::GetPosition($ui.TextView)
        $pos = $ui.TextView.GetPositionFromPoint($point, $false)
        if ($pos -and $pos.Parent -is [Windows.Documents.Run] -and
            $pos.Parent.Parent -is [Windows.Documents.Span] -and $pos.Parent.Tag -is [int]) {
            $index = $pos.Parent.Tag
            if ($index -ge 0 -and $index -lt $state.Chunks.Count -and $state.Chunks[$index].Ready) {
                $script:redoVoiceItem.Tag = @{Generation=$state.Generation;Index=$index}
                $script:redoVoiceItem.Visibility = 'Visible'
            }
        }
    }
    $script:dictMenuInfo = $null
    $script:dictPeekId++
    $ver = 'Collapsed'
    if (Test-DictionaryOn) {
        $punto = [Windows.Input.Mouse]::GetPosition($ui.TextView)
        $info = $null
        try { $info = Get-PanelSelectionInfo -Point $punto } catch { Write-DaemonLog ('Diccionario: seleccion ({0}).' -f $_.Exception.Message) }
        if ($null -eq $info) { $info = Get-PanelWordAt -Point $punto }
        if ($null -ne $info) {
            $script:dictMenuInfo = $info
            $buscado = $(if ($info.Phrase) { [string]$info.Phrase } else { [string]$info.Word })
            # Sin "_": en un menu marca la tecla de acceso.
            $script:dictMenuItem.Header = (T $script:dictBuscar) -f ($buscado.Replace('_', '__'))
            $ver = 'Visible'
            Request-DictionaryMenuPeek -Info $info
        }
    }
    $script:dictMenuItem.Visibility = $ver
    $script:dictMenuSep.Visibility = $ver
})

# Clic sin arrastrar: salto a la frase. Si al soltar hay seleccion, fue un
# arrastre para copiar y no se salta.
#
# Se busca la letra mas cercana al clic y se acepta si esta a la altura de esa
# linea. Exigir caer justo encima de una letra hacia que un clic en el
# interlineado, o entre dos palabras de una fila de tabla, no hiciera nada.
$ui.TextView.Add_PreviewMouseLeftButtonUp({
    param($sender, $e)

    # Ctrl+clic: el diccionario, sin saltar de frase.
    # No se marca como atendido: el panel tiene que recibir el soltar para
    # liberar el raton; si no, el primer clic en la ventana solo lo liberaba.
    # La ventana se abre justo despues, cuando el panel ya lo solto. Sin el
    # diccionario instalado tambien: dice que falta y lleva a las descargas.
    if (([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Control) -and [bool]$settings.DictionaryPanel) {
        $script:dictClickInfo = Get-PanelWordAt -Point ($e.GetPosition($sender))
        if ($null -ne $script:dictClickInfo) {
            [void]$sender.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Input, [Action]{ Request-PanelDictionary -Info $script:dictClickInfo })
        }
        return
    }

    if (-not $sender.Selection.IsEmpty) { return }

    $punto = $e.GetPosition($sender)
    $posicion = $sender.GetPositionFromPoint($punto, $true)
    if ($null -eq $posicion) { return }

    $rect = $posicion.GetCharacterRect([Windows.Documents.LogicalDirection]::Forward)
    if ($rect.IsEmpty -or $rect.Height -le 0) { return }

    $centro = $rect.Top + ($rect.Height / 2)
    if ([Math]::Abs($punto.Y - $centro) -gt $rect.Height) { return }

    # El punto puede caer en el espacio que separa dos frases, que no tiene
    # fragmento propio: se toma la frase de al lado.
    $trozo = $posicion.Parent
    foreach ($direccion in @('Forward', 'Backward')) {
        if (($trozo -is [Windows.Documents.Run]) -and ($null -ne $trozo.Tag)) { break }

        $vecina = $posicion.GetNextInsertionPosition([Windows.Documents.LogicalDirection]$direccion)
        if ($null -ne $vecina) { $trozo = $vecina.Parent }
    }

    if (($trozo -is [Windows.Documents.Run]) -and ($null -ne $trozo.Tag)) {
        Start-FromChunk -Index ([int]$trozo.Tag)
    }
})

function Set-TextPanel {
    # -Auto: lo abre o cierra el ajuste "Panel de texto al aparecer", no el
    # usuario; no va al registro de eventos.
    param([bool]$Visible, [switch]$Auto)

    if (-not $Auto -and $Visible -ne $script:panelVisible) { Write-ActionEvent 'panel' ([ordered]@{ abierto = $Visible }) }

    if ($Visible) {
        $ui.TextPanel.Visibility = 'Visible'
        $ui.BordesAlto.Visibility = 'Visible'
        $ui.BtnText.Foreground = $colores.Encendido
        Set-ButtonHint $ui.BtnText (T 'Ocultar el texto')
    } else {
        $ui.TextPanel.Visibility = 'Collapsed'
        $ui.BordesAlto.Visibility = 'Collapsed'
        $ui.BtnText.Foreground = $colores.Apagado
        Set-ButtonHint $ui.BtnText (T 'Mostrar el texto que se esta leyendo')
    }

    $script:panelVisible = $Visible

    if ($window.IsVisible) {
        # La esquina inferior derecha queda fija: el panel crece hacia arriba
        # y la barra de controles no se mueve de donde estaba.
        $window.UpdateLayout()
        Set-PlayerPosition
    }

    Save-PlayerState

    if ($Visible) { Update-Highlight -Force }
}

if ($script:panelVisible) {
    $ui.TextPanel.Visibility = 'Visible'
    $ui.BordesAlto.Visibility = 'Visible'
    $ui.BtnText.Foreground = $colores.Encendido
    Set-ButtonHint $ui.BtnText (T 'Ocultar el texto')
}

# --------------------------------------------------------------------------
# Tamano: se cambia arrastrando los bordes de la ventana, como en cualquier
# aplicacion. El ancho es el de todo el reproductor: la barra se reparte en el
# (Update-BarLayout) y el panel de texto lo sigue, abierto o cerrado. El alto
# es el del panel de texto.
# --------------------------------------------------------------------------
$script:panelAlto = 0.0

if ($savedState) {
    $propiedades = $savedState.PSObject.Properties.Name
    if ($propiedades -contains 'PanelHeight') { $script:panelAlto = [double]$savedState.PanelHeight }
    if ($propiedades -contains 'PanelWidth') { $script:panelAncho = [double]$savedState.PanelWidth }
}

if ($script:panelAlto -gt 0) { $ui.TextPanel.Height = $script:panelAlto }
Update-BarLayout

function Resize-TextPanel {
    # Cada valor es cuanto se movio ese lado: positivo hacia la derecha o
    # hacia abajo. Un borde mueve un solo lado; una esquina, dos. Solo se
    # cambia (y se guarda) la medida del lado que se movio.
    param(
        [double]$Izquierda = 0,
        [double]$Derecha = 0,
        [double]$Arriba = 0,
        [double]$Abajo = 0
    )

    $area = [Windows.SystemParameters]::WorkArea
    $anchoAntes = $ui.Bar.ActualWidth
    $altoAntes = $ui.TextPanel.ActualHeight
    $cambiaAncho = ($Izquierda -ne 0) -or ($Derecha -ne 0)
    # Con el panel cerrado no hay alto que cambiar.
    $cambiaAlto = $script:panelVisible -and (($Arriba -ne 0) -or ($Abajo -ne 0))

    # Las medidas del reproductor van sin su escala; las de la pantalla, con
    # ella.
    $escala = $ui.Zoom.ScaleX
    $alto = $altoAntes
    if ($cambiaAlto) {
        $alto = $altoAntes - $Arriba + $Abajo
        $alto = [Math]::Max(80, [Math]::Min($alto, $area.Height * 0.8 / $escala))
    }

    # Nunca mas estrecho de lo que cabe la barra con el menu "...".
    $ancho = $anchoAntes
    if ($cambiaAncho) {
        $ancho = $anchoAntes - $Izquierda + $Derecha
        $ancho = [Math]::Max($script:barLayout.MinWidth, [Math]::Min($ancho, $area.Width * 0.9 / $escala - 22))
    }

    # La ventana se coloca por su esquina inferior derecha. Al mover el lado
    # izquierdo o el de arriba, esa esquina queda donde estaba; al mover el
    # derecho o el de abajo, se desplaza con el, sin salirse del escritorio:
    # fuera de el, Set-PlayerPosition la devolveria a la esquina de la pantalla.
    if (($Derecha -ne 0) -or ($cambiaAlto -and $Abajo -ne 0)) {
        if ($null -eq $script:ancla) {
            $script:ancla = @{
                Right  = $window.Left + $window.ActualWidth
                Bottom = $window.Top + $window.ActualHeight
            }
        }

        if ($Derecha -ne 0) {
            $limite = [Windows.SystemParameters]::VirtualScreenLeft + [Windows.SystemParameters]::VirtualScreenWidth
            $crece = [Math]::Min($ancho - $anchoAntes, ($limite - $script:ancla.Right) / $escala)
            $ancho = $anchoAntes + $crece
            $script:ancla.Right += $crece * $escala
        }

        if ($cambiaAlto -and $Abajo -ne 0) {
            $limite = [Windows.SystemParameters]::VirtualScreenTop + [Windows.SystemParameters]::VirtualScreenHeight
            $crece = [Math]::Min($alto - $altoAntes, ($limite - $script:ancla.Bottom) / $escala)
            $alto = $altoAntes + $crece
            $script:ancla.Bottom += $crece * $escala
        }
    }

    if ($cambiaAlto) {
        $ui.TextPanel.Height = $alto
        $script:panelAlto = $alto
    }
    if ($cambiaAncho) {
        $script:panelAncho = $ancho
        Update-BarLayout
    }

    $window.UpdateLayout()
    Set-PlayerPosition
}

# El cambio que informa un borde se mide desde donde empezo a arrastrarse,
# pero como el borde se mueve con la ventana, cada aviso llega ya como el
# tramo recorrido desde el anterior.
$lados = @{
    BordeArriba            = @('Arriba')
    BordeAbajo             = @('Abajo')
    BordeIzquierda         = @('Izquierda')
    BordeDerecha           = @('Derecha')
    EsquinaArribaIzquierda = @('Arriba', 'Izquierda')
    EsquinaArribaDerecha   = @('Arriba', 'Derecha')
    EsquinaAbajoIzquierda  = @('Abajo', 'Izquierda')
    EsquinaAbajoDerecha    = @('Abajo', 'Derecha')
}

foreach ($nombre in $lados.Keys) {
    $borde = $window.FindName($nombre)
    $borde.Tag = $lados[$nombre]

    $borde.Add_DragDelta({
        param($sender, $e)
        $cambio = @{}
        foreach ($lado in $sender.Tag) {
            if (($lado -eq 'Arriba') -or ($lado -eq 'Abajo')) {
                $cambio[$lado] = $e.VerticalChange
            } else {
                $cambio[$lado] = $e.HorizontalChange
            }
        }
        Resize-TextPanel @cambio
    })

    $borde.Add_DragCompleted({
        Save-PlayerState
        Update-Highlight -Force
    })
}

function Start-Speaking {
    param(
        [string]$Text,
        [string]$Requested = 'Auto',
        $RedoChunk = $null
    )

    if ([string]::IsNullOrWhiteSpace($Text)) { return }

    # Doble pulsacion del atajo sobre el mismo texto: se ignora en vez de
    # reiniciar, para que no parezca que "sono dos veces".
    $sinceLast = (Get-Date) - $state.LastTextAt
    if (!$RedoChunk -and ($Text -eq $state.LastText) -and ($sinceLast.TotalMilliseconds -lt 1500)) {
        return
    }
    # Tampoco mientras su primera frase se prepara: el reproductor ya dice
    # "Preparando el audio..." y empezar de nuevo solo haria esperar mas.
    $espera = $(if ($null -ne $state.AudioWait) { [string]$state.AudioWait.Kind } else { '' })
    if (!$RedoChunk -and (Test-RepeatWhilePreparing -Text $Text -CurrentText $state.LastText -WaitKind $espera -SameKind ($null -eq $state.Translation))) {
        Write-DaemonLog 'Lectura: el mismo texto otra vez mientras se prepara su audio; sigue la que estaba.'
        return
    }

    $state.LastText = $Text
    $state.LastTextAt = Get-Date
    Register-SupportUse
    # La espera del primer audio cuenta desde que llega la orden.
    $relojArranque = [Diagnostics.Stopwatch]::StartNew()
    $inicio = [Diagnostics.Stopwatch]::GetTimestamp()

    Stop-Playback -KeepWindow -Reason 'reemplazada'

    $sync.Generation = $sync.Generation + 1
    Stop-UselessGroup
    $generation = $sync.Generation
    $state.Generation = $generation
    $state.Finished = $false
    $state.AudioWaits = New-AudioWaitCounts -Generation $generation
    $state.ReadingStart = $inicio

    try {
        # El trabajador puede cambiar de motor durante una lectura. Conservar
        # la misma receta de pronunciacion para todo el documento.
        $planEngines = $engines.Clone()
        $cursor = New-SpeechPlan -Text $Text -Requested $Requested `
            -MinChunkChars $settings.MinChunkChars `
            -FirstChunkChars $settings.FirstChunkChars -MaxChunkChars $settings.MaxChunkChars `
            -Fallback $settings.FallbackLanguage -Pauses (Get-ConfiguredPauses) `
            -Engine $planEngines['es'] -EngineEn $planEngines['en'] -Engines $planEngines
        $state.Plan = @{ Cursor = $cursor; Next = 0; Redo = $RedoChunk; Reused = 0; Pauses = 0.0; FirstMs = $null; WindowMs = $null
                         Text = $Text; Requested = $Requested; Via = $script:origenAccion; SeekTo = $null; SeekFrom = '' }
        # Los primeros fragmentos salen ya hacia la voz, y mientras los genera
        # se abre la ventana. El resto lo prepara cada pulso (Step-ReadingPlan):
        # antes un documento de 200 000 caracteres tardaba 20 s en empezar.
        Step-SpeechPlan -Plan $cursor -MinChunks 12
        [void](Add-PlannedChunks)
    } catch {
        # Un prefijo sin documento completo no debe sobrevivir al error.
        $state.Plan = $null
        Stop-Playback
        throw
    }
    if ($state.Chunks.Count -gt 0) { Start-AudioWait -Index 0 -Kind 'arranque' -Clock $relojArranque }

    Update-Offsets
    Update-ReadAhead
    Build-TextPanel
    $state.Requested = $Requested
    Update-ModeBadge
    Reset-ReadingBar
    Update-TranslateButtons
    Show-ReadingWindow
    $state.Plan.WindowMs = Get-ReadingMs
    if ($cursor.Done) { Complete-ReadingPlan }
}

function Request-ChunkRepair {
    param($Chunk)
    $Chunk.AudioFailed = $false
    # La regeneracion manual puede invalidar una pieza que ya estaba lista.
    if ($Chunk.Ready) { $state.ReadyDuration = [Math]::Min([double]$state.ReadyDuration, [double]$Chunk.Offset) }
    $Chunk.Ready = $false
    $Chunk.RepairCount++
    $Chunk.Retired.Add($Chunk.Wav)
    $Chunk.Wav = Join-Path $paths.TmpDir ('ra_{0}_{1}_{2:d4}_r{3}.wav' -f $PID, $state.Generation, $Chunk.Index, $Chunk.RepairCount)
    $sync.SynthJobs.Enqueue(@{
        Generation = $state.Generation
        Index = $Chunk.Index
        Lang = $Chunk.Lang
        Text = $Chunk.Text
        Paragraph = $Chunk.Block
        Wav = $Chunk.Wav
        Start = $state.ReadingStart
    })
    # Entro al final de la cola: que se genere en su lugar, no despues de todo.
    Request-NextAudio -Urgent:($null -ne $state.AudioWait -and $state.AudioWait.Index -eq $Chunk.Index)
    [void]$sync.SynthSignal.Set()
}

function Set-ChunkFailure {
    param($Chunk)
    if ($Chunk.Ready) { $state.ReadyDuration = [Math]::Min([double]$state.ReadyDuration, [double]$Chunk.Offset) }
    $Chunk.Ready = $false
    if ($Chunk.RepairCount -eq 0) {
        Request-ChunkRepair $Chunk
    } else {
        # Una precarga fallida no interrumpe el audio que sigue sonando.
        $Chunk.AudioFailed = $true
    }
}

function Step-ChunkFailure {
    if ($state.Finished -or !$state.IsPlaying -or $state.Chunks.Count -eq 0) { return }
    if ($state.PlayIndex -ge 0 -and !$state.WaitingForNext) { return }
    $index = $state.PlayIndex + 1
    if ($index -lt 0 -or $index -ge $state.Chunks.Count -or !$state.Chunks[$index].AudioFailed) { return }
    if ($null -ne $state.AudioWait) { Complete-AudioWait -Cut }
    $state.IsPlaying = $false
    $state.WaitTarget = $index
    $state.WaitingForNext = $true
    Set-PlayIcon -Playing $false
}

function Add-ReadingChunk {
    # Anade un fragmento al final de la lectura en curso y lo manda a la cola
    # de la voz. Una frase que ya sono hace poco con la misma voz y los mismos
    # ajustes tiene su audio guardado: se copia y no se vuelve a generar, y
    # llega al reproductor por el mismo camino que lo recien generado, que le
    # pega la pausa y lo marca listo. Devuelve $true si tenia audio guardado.
    param($Item, [switch]$Fresh)

    $generation = $state.Generation
    $index = $state.Chunks.Count
    $wav = Join-Path $paths.TmpDir ('ra_{0}_{1}_{2:d4}.wav' -f $PID, $generation, $index)
    $pausa = [double]$Item.PauseAfter
    $estimado = Get-EstimatedDuration -Text $Item.Text

    $plannedEngine = Get-SynthAudioEngine -Config $synthConfig -Engine ([string]$engines[$Item.Lang]) -Lang $Item.Lang
    $expected = if ($preferredQwen -and $preferredQwen[$Item.Lang]) { 'qwen' }
        elseif ($script:preferredKokoro -and $Item.Lang -in $synthConfig.Kokoro.Langs) { 'kokoro' }
        else { $plannedEngine }
    $state.Chunks.Add([pscustomobject]@{
        Index      = $index
        Lang       = $Item.Lang
        Text       = $Item.Text
        Wav        = $wav
        Duration   = $estimado + $pausa
        PauseAfter = $pausa
        Display    = $Item.Display
        Block      = $Item.Block
        Kind       = $Item.Kind
        Offset     = 0.0
        Ready      = $false
        AudioFailed = $false
        ExpectedEngine = $expected
        AlternateVoice = $false
        AppliedPause = 0.0
        RepairCount = 0
        Retired = [Collections.Generic.List[string]]::new()
        # Quien lo genero, en un grupo de cuantas frases y con que nombre
        # en el registro de eventos; y la duracion que se estimo antes.
        Engine     = ''
        Group      = 0
        GroupId    = ''
        Estimate   = $estimado
    })

    $guardado = $false
    $minutosGuardado = [double]$synthConfig.AudioCache.Minutes
    if (!$Fresh -and $minutosGuardado -gt 0) {
        $clave = Get-SynthAudioKey -Config $synthConfig -Engine $plannedEngine -Lang $Item.Lang -Text (Get-EngineText -Engine $plannedEngine -Lang $Item.Lang -Text $Item.Text)
        # Con poco disco no se copia de golpe todo lo guardado de un texto largo.
        if ($index % 32 -eq 0) { $script:copiarGuardado = Test-AudioRoom -FreeMiB (Get-FreeMiB $paths.TmpDir) -NeedMiB (Get-AudioNeedMiB -Seconds 600) }
        if ($clave -and $script:copiarGuardado) {
            $guardado = Copy-AudioFromCache -CacheDir $paths.AudioCacheDir -Key $clave -Destination $wav -Minutes $minutosGuardado
        }
    }

    if ($guardado) {
        # Lo primero que se va a oir es la voz propia (Set-ReadingRoute).
        if ($index -eq 0 -and $plannedEngine -eq 'qwen') { $sync.OwnVoiceGen = $generation }
        $sync.SynthDone.Enqueue(@{
            Generation = $generation
            Index      = $index
            Wav        = $wav
            Ok         = $true
            Error      = ''
            Engine     = 'guardado'
            CachedEngine = $plannedEngine
            Group      = 0
        })
    } else {
        $sync.SynthJobs.Enqueue(@{
            Generation = $generation
            Index      = $index
            Lang       = $Item.Lang
            Text       = $Item.Text
            Paragraph  = $Item.Block
            Wav        = $wav
            Start      = $state.ReadingStart
        })
    }
    return $guardado
}

function Reset-ReadingBar {
    # Barra a 0 y reproductor en marcha para una lectura nueva. Poner la barra
    # a 0 no es un salto del usuario: la bandera evita que ValueChanged lo
    # tome por uno.
    $state.SyncingSlider = $true
    $ui.Seek.Value = 0
    $state.SyncingSlider = $false
    $ui.TimeLabel.Text = '0:00 / ' + (Format-Time $state.Total)
    Set-PlayIcon -Playing $true
    $state.IsPlaying = $true
}

function Show-ReadingWindow {
    # Muestra el reproductor para una lectura nueva. Con -OpenPanel (una
    # traduccion) el panel de texto se abre siempre; si no, sigue el ajuste
    # "Panel de texto al aparecer" (como lo dejaste, abierto o cerrado), que
    # solo cuenta al aparecer, no si ya estaba a la vista.
    param([switch]$OpenPanel)

    if (-not $settings.ShowPlayer -and -not $OpenPanel) { return }

    # -Auto: no lo abre ni cierra el usuario, no va al registro de eventos.
    if ($OpenPanel) {
        if (-not $script:panelVisible) { Set-TextPanel -Visible $true -Auto }
    } elseif (-not $window.IsVisible -or $script:ocultando) {
        switch ([string]$settings.PanelOnShow) {
            'abierto' { if (-not $script:panelVisible) { Set-TextPanel -Visible $true -Auto } }
            'cerrado' { if ($script:panelVisible) { Set-TextPanel -Visible $false -Auto } }
        }
    }
    Show-PlayerWindow
    # Se coloca al mostrar, no solo al arrancar: el alto depende de si el
    # panel esta abierto, y el monitor puede cambiar mientras el proceso
    # residente sigue vivo.
    $window.UpdateLayout()
    Set-PlayerPosition
}

# --------------------------------------------------------------------------
# Lectura de una traduccion (ADR 0016). El atajo de traducir, el boton
# Traducir del reproductor o la orden "translate-read" de la tuberia piden la
# traduccion y abren el panel. El hilo de traduccion manda el comienzo (los
# bloques), cada parte y el final: el panel se llena a medida que llegan, y
# cada parte se anade a la lectura en curso con la voz del idioma de destino,
# asi la primera frase suena mientras se traduce el resto. En el panel va lo
# que se lee en grande y, debajo de cada parrafo, el otro texto en pequeno.
# --------------------------------------------------------------------------
$script:translatorsCheck = @{ At = [DateTime]::MinValue; Installed = $false }

function Test-TranslatorsInstalled {
    # Si hay algun traductor instalado. Se mira como mucho una vez por minuto.
    $ahora = [DateTime]::UtcNow
    if (($ahora - $script:translatorsCheck.At).TotalSeconds -gt 60) {
        $script:translatorsCheck.At = $ahora
        try {
            $script:translatorsCheck.Installed = @(Get-InstalledTranslators -TranslateDir $paths.TranslateDir).Count -gt 0
        } catch {
            $script:translatorsCheck.Installed = $false
        }
    }
    return $script:translatorsCheck.Installed
}

function Restore-PlayerCorner {
    # La ventana se ajusta a su contenido y crece hacia la derecha y hacia
    # abajo. Cuando una lectura cambia la barra (la etiqueta "EN > ES", un
    # boton, el aviso de la voz), se vuelve a colocar por su esquina inferior
    # derecha para que no se salga de la pantalla.
    if (-not $window.IsVisible) { return }
    $window.UpdateLayout()
    Set-PlayerPosition
}

function Update-TranslateButtons {
    # "Traducir" con una lectura normal; "Copiar la traduccion" mientras se
    # lee una traduccion. Sin traductor instalado o con la traduccion
    # desactivada, ninguno.
    $t = $state.Translation
    if ($null -ne $t) {
        $ui.BtnTranslate.Visibility = 'Collapsed'
        Set-ButtonHint $ui.BtnCopyTranslation (T 'Copiar la traduccion')
        $ui.BtnCopyTranslation.Visibility = $(if ($t.Started -and -not $t.Failed) { 'Visible' } else { 'Collapsed' })
        # El modo subtitulos se cambia desde aqui (1.5.1): encendido si esta
        # activo. Sirve mientras la traduccion se prepara.
        $sub = Test-SubtitlesMode -Settings $settings
        $ui.BtnSubtitles.Visibility = $(if (-not $t.Failed) { 'Visible' } else { 'Collapsed' })
        $ui.BtnSubtitles.Foreground = $(if ($sub) { $colores.Encendido } else { $colores.Apagado })
        Set-ButtonHint $ui.BtnSubtitles ((T 'Modo subtitulos: {0}. Clic para cambiarlo; la lectura sigue desde la frase en que iba.') -f $(if ($sub) { T 'activado' } else { T 'desactivado' }))
        Update-BarLayout
        return
    }
    $ui.BtnCopyTranslation.Visibility = 'Collapsed'
    $ui.BtnSubtitles.Visibility = 'Collapsed'
    $puede = [bool]$settings.Translate -and ($state.Chunks.Count -gt 0) -and (Test-TranslatorsInstalled)
    $ui.BtnTranslate.Visibility = $(if ($puede) { 'Visible' } else { 'Collapsed' })
    Update-BarLayout
}

function New-SecondaryParagraph {
    # El texto pequeno que va debajo de cada frase de una traduccion. Last:
    # si es la ultima frase de su bloque, que lleva el aire de fin de
    # parrafo; entre las frases de un mismo parrafo, menos.
    param([string]$Kind, [bool]$Last = $true)

    $p = New-Object Windows.Documents.Paragraph
    $p.Tag = 'secundario'
    $p.FontSize = Get-SecondaryFontSize
    $p.LineHeight = [Math]::Round($p.FontSize * 1.4)
    $izquierda = 0
    if ($Kind -eq 'vineta') { $izquierda = 6 }
    $abajo = $(if ($Last) { 10 } else { 5 })
    $p.Margin = New-Object Windows.Thickness($izquierda, 0, 0, $abajo)
    return $p
}

function Set-PairSecondary {
    # El texto pequeno de una frase de una traduccion, en partes
    # (Get-MarkSegments): asi se puede marcar la parte que va sonando
    # (1.5.3). Guarda el texto entero en SecondText y vuelve a calcular la
    # marca. Con Parts (@{ Text; Id }, la marca exacta) las partes son esas y
    # cada una guarda a que trozo corresponde.
    param([hashtable]$Par, [string]$Text, [object[]]$Parts = $null)

    $Par.Second.Inlines.Clear()
    $Par.SecondText = $Text
    $Par.PrimaryParts = $null
    $runs = New-Object System.Collections.Generic.List[object]
    if ($null -ne $Parts) {
        $partes = @($Parts)
    } else {
        # Sin @() alrededor: la funcion devuelve la lista con una coma, y @()
        # la metia dentro de otra (un solo trozo con todo el texto).
        $segmentos = Get-MarkSegments -Text $Text
        $partes = @(foreach ($s in $segmentos) { @{ Text = $s; Id = -1 } })
    }
    foreach ($p in $partes) {
        if ($runs.Count -gt 0) { $Par.Second.Inlines.Add([Windows.Documents.Run]::new(' ')) }
        $r = [Windows.Documents.Run]::new([string]$p.Text)
        $r.Foreground = $colores.Leido
        $Par.Second.Inlines.Add($r)
        [void]$runs.Add(@{ Run = $r; Len = ([string]$p.Text).Length; Id = [int]$p.Id })
    }
    $Par.SecondRuns = $runs.ToArray()
    $Par.Mark = $null
}

function Add-TranslationAlignment {
    # Llega que trozo de cada frase corresponde a cual de su traduccion
    # (1.6.0): el texto pequeno se vuelve a armar con esos trozos, y la frase
    # que se lee guarda los suyos para saber en cual va.
    param([hashtable]$Evento)

    $t = $state.Translation
    $range = Get-TranslationPanelRange -Panel $t -EventData $Evento -Alignment
    if ($null -eq $range) { return }
    $k = $range.First
    foreach ($a in $Evento.Pairs) {
        $indice = $k
        $k++
        if ($null -eq $a -or $indice -ge $t.Pairs.Count) { continue }
        $par = $t.Pairs[$indice]
        if ($null -eq $par -or $null -eq $par.SecondRuns) { continue }
        if ($t.ReadOriginal) {
            Set-PairSecondary -Par $par -Text $par.SecondText -Parts $a.Target
            $par.PrimaryParts = $a.Source
        } else {
            Set-PairSecondary -Par $par -Text $par.SecondText -Parts $a.Source
            $par.PrimaryParts = $a.Target
        }
    }
    Update-PairHighlight -Current $state.HighlightIndex
}

function Update-PairHighlight {
    # Marca en el texto pequeno (el original o, en el modo subtitulos, la
    # traduccion) lo que va con la frase que suena, con el color de acento y
    # sin fondo: asi se distingue de la frase de arriba, resaltada en azul
    # (1.5.3). Que se marca lo dice el ajuste TranslateMarkOther
    # (Get-PairMarkMode): por defecto (1.5.4), las frases cortas enteras y, en
    # las largas y en los trozos que no se pudieron separar, la parte que va
    # sonando (Get-MarkIndex, por proporcion y por la palabra resaltada). Solo
    # cambia lo que cambia de estado.
    param([int]$Current)

    $t = $state.Translation
    if ($null -eq $t -or $null -eq $t.Pairs) { return }
    $ajuste = [string]$settings.TranslateMarkOther
    foreach ($par in $t.Pairs) {
        if ($null -eq $par -or $null -eq $par.SecondRuns) { continue }
        $marca = ''
        $desde = [int]$par.ChunkFrom
        $hasta = [int]$par.ChunkTo
        if ($desde -ge 0 -and $Current -ge $desde -and $Current -le $hasta) {
            $partes = @($par.SecondRuns).Count
            $modo = Get-PairMarkMode -Setting $ajuste -ChunkCount ($hasta - $desde + 1) -SegmentCount $partes
            if ($modo -eq 'all') {
                $marca = 'all'
            } elseif ($modo -eq 'part') {
                $largos = [int[]]@(for ($k = $desde; $k -le $hasta; $k++) { ([string]$state.Chunks[$k].Display).Length })
                $dentro = 0.5
                $w = $script:wordMark
                if ($w.Chunk -eq $Current -and $w.Word -ge 0 -and $Current -lt $script:runs.Count) {
                    $n = @($script:runs[$Current].Words).Count
                    if ($n -gt 0) { $dentro = ($w.Word + 0.5) / $n }
                }
                if ($null -ne $par.PrimaryParts) {
                    # La marca exacta: el trozo que corresponde al que suena.
                    $marca = 'id{0}' -f (Get-AlignedMark -Lengths $largos -Current ($Current - $desde) -Within $dentro -Parts $par.PrimaryParts)
                } else {
                    $marca = [string](Get-MarkIndex -Lengths $largos -Current ($Current - $desde) -Within $dentro -Segments ([int[]]@($par.SecondRuns | ForEach-Object { [int]$_.Len })))
                }
            }
        }
        if ($marca -eq [string]$par.Mark) { continue }
        $par.Mark = $marca
        for ($k = 0; $k -lt @($par.SecondRuns).Count; $k++) {
            $encendida = ($marca -eq 'all') -or ($marca -eq [string]$k) -or ($marca -eq ('id{0}' -f $par.SecondRuns[$k].Id))
            $par.SecondRuns[$k].Run.Foreground = $(if ($encendida) { $colores.Encendido } else { $colores.Leido })
        }
    }
}
function Get-TranslationSpeechPlan {
    # El plan de lectura de un trozo de una traduccion, con la voz del idioma
    # que se lee. El primer fragmento de la lectura entera es corto para que
    # suene pronto; los demas trozos no empiezan la lectura.
    param([string]$Text, [string]$Requested)

    $primero = Get-PartFirstChunkChars -StartsReading ($state.Chunks.Count -eq 0) `
        -FirstChunkChars ([int]$settings.FirstChunkChars) -MaxChunkChars ([int]$settings.MaxChunkChars)
    return Build-SpeechPlan -Text $Text -Requested $Requested `
        -MinChunkChars $settings.MinChunkChars -FirstChunkChars $primero -MaxChunkChars $settings.MaxChunkChars `
        -Fallback $settings.FallbackLanguage -Pauses (Get-ConfiguredPauses) -Engine $engines['es'] -EngineEn $engines['en'] -Engines $engines
}

function Add-TranslationChunks {
    # Lee un trozo de texto al final de la lectura en curso y pone sus frases
    # en el parrafo del panel.
    param([string]$Text, [hashtable]$Block, $Paragraph, [bool]$ClosesBlock)

    $t = $state.Translation
    $plan = Get-TranslationSpeechPlan -Text $Text -Requested $t.Requested
    # Sin @() alrededor de $plan.Chunks: con una List hecha con New-Object,
    # @() falla en este Windows ("Argument types do not match"). El parametro
    # [object[]] la convierte bien.
    $items = @(ConvertTo-ReadingChunks -PlanChunks $plan.Chunks -Block ([int]$Block.Index) -Kind ([string]$Block.Kind) `
        -ClosesBlock $ClosesBlock -PauseAfter ([double]$Block.PauseAfter))
    foreach ($item in $items) {
        if (Add-ReadingChunk -Item $item) { $t.Reused++ }
        Add-ChunkRun -Paragraph $Paragraph -Index ($state.Chunks.Count - 1)
    }
    if ($items.Count -gt 0) {
        [void]$sync.SynthSignal.Set()
        Update-Offsets
    }
}

function Start-TranslationRequest {
    # Empieza la lectura de una traduccion: una lectura vacia, el panel con
    # "Traduciendo..." y la orden al hilo de traduccion. StartAt: la frase
    # (su numero entre las de la traduccion) en que empieza la lectura; las
    # de antes se muestran ya leidas. -Restart: el boton de subtitulos vuelve
    # a armar la misma traduccion en el otro modo (sin el aviso de "el mismo
    # texto otra vez" y sin contar un uso nuevo).
    param([string]$Text, [int]$StartAt = 0, [switch]$Restart)

    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    if (-not [bool]$settings.Translate) {
        Write-DaemonLog 'Traducir: la traduccion esta desactivada en los ajustes.'
        try { $script:tray.ShowBalloonTip(5000, 'Yomika-Voice', (T 'La traduccion esta desactivada en los ajustes.'), [Windows.Forms.ToolTipIcon]::Info) } catch { }
        return
    }
    # El mismo texto mientras la traduccion se prepara: sigue la que estaba.
    $espera = $(if ($null -ne $state.AudioWait) { [string]$state.AudioWait.Kind } else { '' })
    $actual = $(if ($null -ne $state.Translation) { [string]$state.Translation.Original } else { '' })
    if (-not $Restart -and (Test-RepeatWhilePreparing -Text $Text -CurrentText $actual -WaitKind $espera -SameKind ($null -ne $state.Translation))) {
        Write-DaemonLog 'Traducir: el mismo texto otra vez mientras se prepara; sigue la que estaba.'
        return
    }
    if (-not $Restart) { Register-SupportUse }

    $reloj = [Diagnostics.Stopwatch]::StartNew()
    $inicio = [Diagnostics.Stopwatch]::GetTimestamp()
    $script:translateCount++
    $id = $script:translateCount
    Stop-Playback -KeepWindow -Reason 'reemplazada' -NextTranslation $id

    $sync.Generation = $sync.Generation + 1
    Stop-UselessGroup
    $state.Generation = $sync.Generation
    $state.Finished = $false
    $state.AudioWaits = New-AudioWaitCounts -Generation $state.Generation
    $state.ReadingStart = $inicio

    $state.Translation = @{
        Id           = $id
        Original     = $Text
        Started      = $false
        Done         = $false
        Failed       = $false
        Source       = ''
        Target       = ''
        Combo        = ''
        ReadOriginal = $false
        Requested    = ''
        Blocks       = @()
        # Cada frase con su otra version debajo (Start-TranslationPanel).
        Pairs        = $null
        StartAt      = [Math]::Max(0, $StartAt)
        ByBlock      = @{}
        Text         = ''
        Reused       = 0
        Clock        = $reloj
        ReviewMode   = [string]$settings.TranslateReview
        ReviewSound  = [bool]$settings.TranslateReviewSound
        ReviewAlerts = @{}
        Deferred = [Collections.Generic.Queue[object]]::new()
    }
    $sync.TranslateWanted = $id
    $sync.TranslateJobs.Enqueue(@{ Kind = 'translate'; Id = $id; Text = $Text; Options = @{}; LogText = $false; Subtitles = (Test-SubtitlesMode -Settings $settings); Mark = [string]$settings.TranslateMarkOther; ReviewMode = $state.Translation.ReviewMode; Glossary = $settings.TranslateGlossary })
    [void]$sync.TranslateSignal.Set()
    Start-AudioWait -Index 0 -Kind 'arranque' -Clock $reloj

    $documento = $ui.TextView.Document
    $documento.Blocks.Clear()
    $script:runs.Clear(); $script:wordMark = @{ Chunk = -1; Word = -1 }
    $state.HighlightIndex = -1
    $espera = New-PanelParagraph -Kind 'parrafo' -First $true
    $r = [Windows.Documents.Run]::new((T 'Traduciendo...'))
    $r.Foreground = $colores.Leido
    $espera.Inlines.Add($r)
    $documento.Blocks.Add($espera)

    Update-ModeBadge
    Update-Offsets
    Reset-ReadingBar
    Update-TranslateButtons
    Show-ReadingWindow -OpenPanel
    Write-DaemonLog ('Traduccion {0}: pedida, {1} caracteres.' -f $id, $Text.Length)
    Write-ReadingEvent -Text $Text -Requested 'Auto' -Translation
}

function Add-ReadText {
    # Texto que se muestra ya leido y no se lee: las frases de antes de la
    # frase en que sigue la lectura al cambiar de modo (StartAt).
    param($Paragraph, [string]$Text)
    if ($Paragraph.Inlines.Count -gt 0) { $Paragraph.Inlines.Add([Windows.Documents.Run]::new(' ')) }
    $r = [Windows.Documents.Run]::new($Text)
    $r.Foreground = $colores.Leido
    $Paragraph.Inlines.Add($r)
}

function Start-TranslationPanel {
    # Llega el comienzo de la traduccion: la direccion y los bloques, con sus
    # frases. El panel pone cada frase con la otra version justo debajo, en
    # pequeno: arriba lo que se lee (la traduccion, o el original en el modo
    # subtitulos) y debajo el otro texto, que se resalta al mismo tiempo. Asi
    # se siguen los dos textos frase por frase (1.5.1; antes iba el parrafo
    # entero arriba y el otro entero abajo). En el modo subtitulos el
    # original se lee ya, sin esperar a la traduccion. Con StartAt (cambiar
    # de modo desde el reproductor) las frases de antes se muestran ya
    # leidas y la lectura empieza en esa.
    param([hashtable]$Evento)

    $t = $state.Translation
    $t.Started = $true
    $t.Source = [string]$Evento.Source
    $t.Target = [string]$Evento.Target
    # Con que traductor se hace (el diccionario lo dice al mostrar la frase).
    $t.Combo = [string]$Evento.Combo
    $bloques = $Evento.Blocks
    if ($bloques -is [Collections.Generic.List[object]]) { $bloques = $bloques.ToArray() }
    $t.Blocks = [object[]]$bloques
    $modo = Get-TranslationReadingMode -Source $t.Source -Target $t.Target -Subtitles (Test-SubtitlesMode -Settings $settings)
    $t.ReadOriginal = [bool]$modo.ReadOriginal
    $t.Requested = [string]$modo.Requested
    $t.Pairs = New-Object System.Collections.Generic.List[object]
    # La posicion en Pairs de la primera frase de cada bloque.
    $t.FirstPair = @{}
    Update-ModeBadge

    $documento = $ui.TextView.Document
    $documento.Blocks.Clear()
    $script:runs.Clear(); $script:wordMark = @{ Chunk = -1; Word = -1 }
    $state.HighlightIndex = -1
    $vineta = [string][char]0x2022 + '  '

    for ($i = 0; $i -lt $t.Blocks.Count; $i++) {
        $b = $t.Blocks[$i]

        # Las vinetas llevan su marca: el punto, o el numero de una lista
        # numerada.
        $marca = ''
        if ($b.Kind -eq 'vineta') {
            $marca = $vineta
            if ([string]$b.Prefix -match '^[0-9]') { $marca = [string]$b.Prefix + ' ' }
        }

        if (-not $b.Translate) {
            # Lo que no se traduce (un arbol de carpetas) se muestra tal cual y
            # no se lee.
            $principal = New-PanelParagraph -Kind ([string]$b.Kind) -First ($i -eq 0)
            if ($marca) { $principal.Inlines.Add([Windows.Documents.Run]::new($marca)) }
            $r = [Windows.Documents.Run]::new([string]$b.Source)
            $r.Foreground = $colores.Leido
            $principal.Inlines.Add($r)
            $documento.Blocks.Add($principal)
            continue
        }

        $frases = [string[]]@($b.Sentences)
        if ($frases.Count -eq 0) { $frases = [string[]]@([string]$b.Source) }
        $t.FirstPair[$i] = $t.Pairs.Count
        for ($k = 0; $k -lt $frases.Count; $k++) {
            $ultima = ($k -eq $frases.Count - 1)
            # Solo la primera frase de un bloque lleva el aire de arriba (un
            # titulo) y la marca de la vineta.
            $principal = New-PanelParagraph -Kind ([string]$b.Kind) -First (($i -eq 0) -or ($k -gt 0))
            $m = $principal.Margin
            $principal.Margin = New-Object Windows.Thickness($m.Left, $m.Top, $m.Right, 1)
            if ($k -eq 0 -and $marca) { $principal.Inlines.Add([Windows.Documents.Run]::new($marca)) }
            $documento.Blocks.Add($principal)
            $segundo = New-SecondaryParagraph -Kind ([string]$b.Kind) -Last $ultima
            $documento.Blocks.Add($segundo)

            $par = @{ Main = $principal; Second = $segundo; SecondRuns = $null; SecondText = ''; PrimaryParts = $null; Mark = $null; Placeholder = $null; ChunkFrom = -1; ChunkTo = -1; Block = $i }
            $frase = [string]$frases[$k]
            if ($t.ReadOriginal) {
                Set-PairSecondary -Par $par -Text '...'
                if ($t.Pairs.Count -ge [int]$t.StartAt) {
                    $par.ChunkFrom = $state.Chunks.Count
                    Add-TranslationChunks -Text $frase -Block $b -Paragraph $principal -ClosesBlock $ultima
                    $par.ChunkTo = $state.Chunks.Count - 1
                    if ($par.ChunkTo -lt $par.ChunkFrom) { $par.ChunkFrom = -1; $par.ChunkTo = -1 }
                } else {
                    Add-ReadText -Paragraph $principal -Text $frase
                }
            } else {
                $ph = [Windows.Documents.Run]::new('...')
                $ph.Foreground = $colores.Leido
                $principal.Inlines.Add($ph)
                $par.Placeholder = $ph
                Set-PairSecondary -Par $par -Text $frase
            }
            [void]$t.Pairs.Add($par)
        }
    }

    $ui.TextView.ScrollToHome()
    Update-TranslateButtons
    Restore-PlayerCorner
}

$script:translationPromptOpen = $false
function Confirm-PanelTranslation {
    param([hashtable]$Panel, [hashtable]$EventData)
    # El dialogo WPF permite reentrada. No consumir mas partes hasta resolverlo.
    # Solo se entra al principio o al terminar el audio anterior. No volver
    # a dar Play al archivo ya terminado ni cobrar al motor la decision humana.
    $wait = $state.AudioWait
    $resumeClock = $null -ne $wait -and $wait.Clock.IsRunning
    $script:translationPromptOpen = $true
    if ($state.AudioWaits) { $state.AudioWaits.SkipProgress = $true }
    try {
        if ($resumeClock) { $wait.Clock.Stop() }
        # Limitar el tamano del dialogo. El texto completo sigue en el panel.
        $body = [string]$EventData.Original
        if ($body.Length -gt 360) { $body = $body.Substring(0, 360) + '...' }
        if ($EventData.Action -eq 'translation') {
            $preview = [string]$EventData.Text
            if ($preview.Length -gt 360) { $preview = $preview.Substring(0, 360) + '...' }
            $body += "`n`n" + $preview + "`n`n" + (Get-TranslationNotice 'AskTranslation')
            $answer = [Windows.MessageBox]::Show($window, $body, 'Yomika-Voice', 'YesNoCancel', 'Warning', 'No')
            $stop = $answer -eq 'Cancel'
            $original = $answer -eq 'No'
        } else {
            $body += "`n`n" + (Get-TranslationNotice 'AskOriginal')
            $answer = [Windows.MessageBox]::Show($window, $body, 'Yomika-Voice', 'YesNo', 'Warning', 'Yes')
            $stop = $answer -ne 'Yes'
            $original = $true
        }
        if (![object]::ReferenceEquals($Panel, $state.Translation)) { return $false }
        if ($stop) { Stop-Playback; return $false }
        if ($original) {
            $EventData.Action = 'original'
            $EventData.Text = $EventData.Original
        }
        return $true
    } finally {
        $script:translationPromptOpen = $false
        if ($wait -and $state.IsPlaying -and [object]::ReferenceEquals($wait, $state.AudioWait)) { $wait.Clock.Start() }
    }
}

function Add-TranslationPart {
    # Llega una parte traducida: una frase (Bergamot) o varias de un mismo
    # bloque (un modelo de lenguaje, que traduce por parrafos para tener el
    # contexto). Cada frase traducida va con su original; si el modelo junto
    # o partio frases y no salen las mismas, esa parte va entera con sus
    # frases originales debajo. Si lo que se lee es la traduccion, se anade a
    # la lectura en curso.
    param([hashtable]$Evento)

    $t = $state.Translation
    $range = Get-TranslationPanelRange -Panel $t -EventData $Evento
    if ($null -eq $range -or [string]::IsNullOrWhiteSpace($Evento.Text)) { return }
    $primero = $range.First
    $ultimo = $range.Last
    $b = $Evento.Block
    $review = [string]$Evento['Review']
    $originalRequest = $t['Requested']
    $firstNewChunk = if ($review) { $state.Chunks.Count } else { -1 }
    if ($review) {
        if (!$t.ReadOriginal -and $t.ReviewMode -eq 'B' -and $ultimo -ge $t.StartAt) {
            if (!(Confirm-PanelTranslation $t $Evento)) { return }
        }
        $t.HasReview = $true
        $notice = if ($Evento.Action -eq 'translation') {
            Get-TranslationNotice $(if ($review -eq 'ambiguity') { 'Doubt' } else { 'Style' })
        } else { Get-TranslationNotice 'Original' }
        $warning = [Windows.Documents.Run]::new(([string][char]0x26A0 + ' '))
        $warning.Foreground = [Windows.Media.Brushes]::DarkOrange
        $warning.ToolTip = $notice
        [Windows.Automation.AutomationProperties]::SetName($warning, $notice)
        [void]$t.Pairs[$primero].Main.Inlines.Add($warning)
        if ($t.ReadOriginal) {
            if ($t.ReviewSound -and $ultimo -ge $t.StartAt) {
                $alertIndex = $t.Pairs[[Math]::Max([int]$primero,[int]$t.StartAt)].ChunkFrom
                if ($alertIndex -ge 0 -and $alertIndex -ge $state.PlayIndex) { $t.ReviewAlerts[$alertIndex] = $true }
            }
            for ($k = $primero; $k -le $ultimo; $k++) {
                $par = $t.Pairs[$k]
                Set-PairSecondary -Par $par -Text $(if ($k -eq $primero) { $notice } else { '' })
                $par.PartFirst = $primero
                $par.PartLast = $ultimo
            }
            $t.ByBlock[$b] = ([string]$t.ByBlock[$b] + ' ' + $Evento.Original).Trim()
            return
        }
    }
    $texto = [string]$Evento.Text
    $cierra = [bool]$Evento.Closes
    try {
        if ($review -and $Evento.Action -eq 'original') {
            $t.Requested = ConvertTo-ReadingRequest -Lang $t.Source
        }
        $frases = Get-PartSentences -Translation $texto -Count ($ultimo - $primero + 1)
        if ($null -ne $frases) {
            $frases = [string[]]@($frases)
            for ($j = 0; $j -le ($ultimo - $primero); $j++) {
                Set-PairTranslation -Index ($primero + $j) -Text ([string]$frases[$j]) -Closes ($cierra -and ($primero + $j) -eq $ultimo)
            }
        } else {
            Join-PairTranslation -First $primero -Last $ultimo -Text $texto -Closes $cierra
        }
    } finally {
        if ($review) { $t.Requested = $originalRequest }
    }
    if ($review -and $t.ReviewSound -and $state.Chunks.Count -gt $firstNewChunk) {
        $t.ReviewAlerts[$firstNewChunk] = $true
    }
    # Aceptar marcas solo para la misma agrupacion que se acaba de mostrar.
    for ($k = $primero; $k -le $ultimo; $k++) {
        $t.Pairs[$k].PartFirst = $primero
        $t.Pairs[$k].PartLast = $ultimo
    }
    $t.Pairs[$primero].AlignmentCount = $(if ($null -eq $frases) { 1 } else { $frases.Count })
    if ($t.ByBlock.ContainsKey($b)) { $t.ByBlock[$b] = ($t.ByBlock[$b] + ' ' + $texto).Trim() } else { $t.ByBlock[$b] = $texto }
    Update-Highlight -Force
}

function Set-PairTranslation {
    # La traduccion de una frase: debajo de su original (modo subtitulos) o
    # en su lugar, con su original debajo, y a la lectura (Closes: la ultima
    # del bloque, que lleva la pausa de fin de parrafo).
    param([int]$Index, [string]$Text, [bool]$Closes)

    $t = $state.Translation
    $par = $t.Pairs[$Index]
    if ($t.ReadOriginal) {
        Set-PairSecondary -Par $par -Text $Text
        $par.Mark = $null
        return
    }
    if ($null -ne $par.Placeholder) {
        [void]$par.Main.Inlines.Remove($par.Placeholder)
        $par.Placeholder = $null
    }
    if ($Index -lt [int]$t.StartAt) {
        Add-ReadText -Paragraph $par.Main -Text $Text
        return
    }
    $par.ChunkFrom = $state.Chunks.Count
    Add-TranslationChunks -Text $Text -Block $t.Blocks[[int]$par.Block] -Paragraph $par.Main -ClosesBlock $Closes
    $par.ChunkTo = $state.Chunks.Count - 1
    if ($par.ChunkTo -lt $par.ChunkFrom) { $par.ChunkFrom = -1; $par.ChunkTo = -1 }
    $par.Mark = $null
}

function Join-PairTranslation {
    # Una parte cuya traduccion no tiene las mismas frases que su original:
    # va entera en el lugar de la primera frase, con todas sus frases
    # originales debajo (en el modo subtitulos, debajo de la primera frase
    # original, y se resalta mientras suena cualquiera de ellas). Las demas
    # frases quedan sin texto pequeno propio.
    param([int]$First, [int]$Last, [string]$Text, [bool]$Closes)

    $t = $state.Translation
    $documento = $ui.TextView.Document
    $par = $t.Pairs[$First]
    $abajo = $(if ($Closes) { 10 } else { 5 })

    if ($t.ReadOriginal) {
        Set-PairSecondary -Par $par -Text $Text
        $par.Mark = $null
        for ($k = $First + 1; $k -le $Last; $k++) {
            $o = $t.Pairs[$k]
            if ($o.ChunkFrom -ge 0 -and $par.ChunkFrom -lt 0) { $par.ChunkFrom = $o.ChunkFrom }
            if ($o.ChunkTo -ge 0) { $par.ChunkTo = $o.ChunkTo }
            if ($null -ne $o.Second) { [void]$documento.Blocks.Remove($o.Second) }
            $o.Second = $null
            $o.SecondRuns = $null
        }
        # La ultima frase original del grupo lleva el aire que llevaba su
        # texto pequeno.
        $m = $t.Pairs[$Last].Main.Margin
        if ($Last -gt $First) { $t.Pairs[$Last].Main.Margin = New-Object Windows.Thickness($m.Left, $m.Top, $m.Right, $abajo) }
        return
    }

    $originales = New-Object System.Collections.Generic.List[string]
    for ($k = $First; $k -le $Last; $k++) {
        $o = $t.Pairs[$k]
        if ($null -ne $o.Placeholder) { [void]$o.Main.Inlines.Remove($o.Placeholder); $o.Placeholder = $null }
        $frase = ''
        if ($null -ne $o.SecondRuns) { $frase = [string]$o.SecondText }
        if ($frase) { [void]$originales.Add($frase) }
        if ($k -gt $First) {
            [void]$documento.Blocks.Remove($o.Main)
            if ($null -ne $o.Second) { [void]$documento.Blocks.Remove($o.Second) }
            $o.Second = $null
            $o.SecondRuns = $null
            $o.ChunkFrom = -1
            $o.ChunkTo = -1
        }
    }
    Set-PairSecondary -Par $par -Text ($originales -join ' ')
    $m = $par.Second.Margin
    $par.Second.Margin = New-Object Windows.Thickness($m.Left, $m.Top, $m.Right, $abajo)
    if ($Last -lt [int]$t.StartAt) {
        Add-ReadText -Paragraph $par.Main -Text $Text
        return
    }
    $par.ChunkFrom = $state.Chunks.Count
    Add-TranslationChunks -Text $Text -Block $t.Blocks[[int]$par.Block] -Paragraph $par.Main -ClosesBlock $Closes
    $par.ChunkTo = $state.Chunks.Count - 1
    if ($par.ChunkTo -lt $par.ChunkFrom) { $par.ChunkFrom = -1; $par.ChunkTo = -1 }
    $par.Mark = $null
}
function Switch-SubtitlesMode {
    # El boton de subtitulos del reproductor (solo en una traduccion): cambia
    # el ajuste (el mismo de Ajustes, Traduccion) y vuelve a armar la
    # traduccion que se esta leyendo en el otro modo, desde la frase en que
    # iba. Lo ya traducido esta guardado (CacheMinutes): no se traduce otra
    # vez.
    $nuevo = -not (Test-SubtitlesMode -Settings $settings)
    Save-Ajuste 'TranslateSubtitles' $nuevo
    Save-Ajuste 'TranslatePractice' $nuevo
    try { Sync-OpcionesAjuste -Grupo 'TradPractica' } catch { }
    Update-TranslateButtons
    Write-ActionEvent 'subtitulos' ([ordered]@{ activo = $nuevo })

    $t = $state.Translation
    if ($null -eq $t -or $t.Failed) { return }
    $desde = 0
    if ($t.Started -and -not $state.Finished -and $null -ne $t.Pairs) {
        $actual = $state.PlayIndex
        if ($state.WaitTarget -ge 0) { $actual = $state.WaitTarget }
        $rangos = @(foreach ($p in $t.Pairs) { @{ From = [int]$p.ChunkFrom; To = [int]$p.ChunkTo } })
        $desde = Get-TranslationPairAt -Pairs $rangos -Current $actual -Default ([int]$t.StartAt)
    }
    Write-DaemonLog ('Modo subtitulos {0} desde el reproductor; la traduccion {1} sigue desde la frase {2}.' -f $(if ($nuevo) { 'activado' } else { 'desactivado' }), $t.Id, ($desde + 1))
    Start-TranslationRequest -Text ([string]$t.Original) -StartAt $desde -Restart
}
function Complete-TranslationReading {
    # Llega el final de la traduccion. Si la lectura ya habia llegado al final
    # y esperaba otra parte, termina aqui. El reproductor no se cierra solo:
    # el panel con la traduccion y el original queda a la vista.
    param([hashtable]$Evento)

    $t = $state.Translation
    $t.Done = $true
    $t.Text = if ($t['HasReview']) {
        Join-TranslatedBlocks -Blocks $t.Blocks -Translations $t.ByBlock
    } else { [string]$Evento.Text }
    Update-TranslateButtons
    Restore-PlayerCorner

    $alFinal = $state.WaitingForNext -and (($state.PlayIndex + 1) -ge $state.Chunks.Count)
    $cerrar = $false
    if ($state.Chunks.Count -eq 0 -or $alFinal) {
        $autoCloseAllowed = $state.IsPlaying
        $state.WaitingForNext = $false
        $state.Finished = $true
        $state.IsPlaying = $false
        Set-PlayIcon -Playing $false
        Write-AudioWaitSummary -Reason 'terminada'
        # Si ya se habia oido todo, se cierra al final de esta funcion (con el
        # ajuste de las traducciones), despues de anotar la traduccion.
        $cerrar = $autoCloseAllowed -and ($state.Chunks.Count -gt 0) -and (Test-PlayerAutoClose -Settings $settings -Translation $true)
    }
    Write-DaemonLog ('Traduccion {0}: {1} -> {2} con {3}; se lee {4}, {5} fragmentos, {6} con audio guardado.' -f
        $t.Id, $t.Source, $t.Target, $Evento.Combo, $(if ($t.ReadOriginal) { 'el original (modo subtitulos)' } else { 'la traduccion' }),
        $state.Chunks.Count, $t.Reused)
    Write-Event 'traduccion' ([ordered]@{
        lectura    = $state.Generation
        ms         = Get-ReadingMs
        origen     = $t.Source
        destino    = $t.Target
        traductor  = [string]$Evento.Combo
        practica   = [bool]$t.ReadOriginal
        bloques    = @($t.Blocks).Count
        fragmentos = $state.Chunks.Count
        guardados  = $t.Reused
        caracteres = ([string]$t.Text).Length
        ok         = $true
    })
    if ($cerrar) { Stop-Playback }
}

function Show-TranslationError {
    param([hashtable]$Evento)

    $t = $state.Translation
    $t.Done = $true
    $t.Failed = $true
    Write-Event 'traduccion' ([ordered]@{
        lectura    = $state.Generation
        ms         = Get-ReadingMs
        origen     = $(if ($t.Source) { $t.Source } else { $null })
        destino    = $(if ($t.Target) { $t.Target } else { $null })
        fragmentos = $state.Chunks.Count
        ok         = $false
        error      = [string]$Evento.Error
    })
    if (-not $t.Started) { $ui.TextView.Document.Blocks.Clear() }
    $p = New-PanelParagraph -Kind 'parrafo' -First $false
    $r = [Windows.Documents.Run]::new(((T 'No se pudo traducir: {0}') -f [string]$Evento.Error))
    $r.Foreground = $colores.Leido
    $p.Inlines.Add($r)
    $ui.TextView.Document.Blocks.Add($p)
    if ($state.Chunks.Count -eq 0 -or ($state.WaitingForNext -and ($state.PlayIndex + 1) -ge $state.Chunks.Count)) {
        $state.WaitingForNext = $false
        $state.Finished = $true
        $state.IsPlaying = $false
        Set-PlayIcon -Playing $false
        Write-AudioWaitSummary -Reason 'detenida'
    }
    Update-TranslateButtons
    Restore-PlayerCorner
}

function Write-ChunkEvent {
    # Un fragmento cuyo audio acaba de llegar (o fallo). margen_s: segundos de
    # audio entre la posicion de ese momento y el comienzo del fragmento; 0 o
    # cerca de 0 si el reproductor lo estaba esperando, negativo si quedo
    # atras (llego despues de un salto hacia delante).
    param($Chunk, $Done)

    if (-not $script:eventLog) { return }
    $datos = [ordered]@{
        lectura    = $state.Generation
        i          = $Chunk.Index
        ms         = Get-ReadingMs
        idioma     = $Chunk.Lang
        forma      = $Chunk.Kind
        bloque     = $Chunk.Block
        motor      = $(if ($Chunk.Engine) { $Chunk.Engine } else { $null })
        grupo      = $(if ($Chunk.GroupId) { $Chunk.GroupId } else { $null })
        ok         = [bool]$Done.Ok
        audio_s    = $(if ($Done.Ok) { ConvertTo-EventNumber ($Chunk.Duration - $Chunk.AppliedPause) 3 } else { $null })
        estimado_s = ConvertTo-EventNumber $Chunk.Estimate 3
        pausa_s    = ConvertTo-EventNumber $Chunk.AppliedPause 2
        margen_s   = $(if ($state.PlayIndex -ge 0 -or $state.WaitTarget -ge 0) { ConvertTo-EventNumber ($Chunk.Offset - (Get-GlobalPosition)) 2 } else { ConvertTo-EventNumber $Chunk.Offset 2 })
        cambiado   = ($Chunk.Text -ne $Chunk.Display)
        voz_alternativa = [bool]$Chunk.AlternateVoice
        regeneraciones = [int]$Chunk.RepairCount
    }
    # Los rasgos son los del texto que recibe la voz (con el diccionario ya
    # aplicado): es el que pesa en lo que tarda en generarse.
    foreach ($p in (Get-TextTraits $Chunk.Text).GetEnumerator()) { $datos[$p.Key] = $p.Value }
    if (-not $Done.Ok) { $datos.error = [string]$Done.Error }
    # El texto de una traduccion no se escribe en el disco ni con
    # EventLogText: solo vive en la memoria del proceso residente.
    if ($script:eventText -and $null -eq $state.Translation) {
        $datos.texto = $Chunk.Display
        if ($Chunk.Text -ne $Chunk.Display) { $datos.dicho = $Chunk.Text }
    }
    Write-Event 'fragmento' $datos
}

function Write-ReadingEvent {
    # El comienzo de una lectura. En una traduccion aun no hay fragmentos ni
    # idioma: los da despues el evento 'traduccion'.
    param([string]$Text, [string]$Requested, [string]$Lang = '', [double]$Pauses = 0, $PlanMs = $null, [int]$Reused = 0, [switch]$Translation, $FirstBatchMs = $null,
        $WindowMs = $null, [string]$Via = $script:origenAccion, [switch]$Cut)

    if (-not $script:eventLog) { return }
    $idiomas = [ordered]@{}
    $bloques = @{}
    foreach ($c in $state.Chunks) {
        if ($idiomas.Contains($c.Lang)) { $idiomas[$c.Lang]++ } else { $idiomas[$c.Lang] = 1 }
        $bloques[[string]$c.Block] = $true
    }
    $datos = [ordered]@{
        lectura    = $state.Generation
        via        = $Via
        traduccion = [bool]$Translation
        pedido     = $Requested
        idioma     = $(if ($Lang) { $Lang } else { $null })
        idiomas    = $idiomas
        fragmentos = $state.Chunks.Count
        bloques    = $bloques.Count
        guardados  = $Reused
        estimado_s = ConvertTo-EventNumber $state.Total 2
        pausas_s   = ConvertTo-EventNumber $Pauses 2
        plan_ms    = $PlanMs
        primer_lote_ms = $FirstBatchMs
        ventana_ms = $WindowMs
        plan_completo = -not $Cut
        anticipada = $(if ($null -ne $state.Ahead.Policy) { $state.Ahead.Policy.Effective })
        motores    = [ordered]@{ es = $engines['es']; en = $engines['en'] }
        qwen_listo = $(if ($engines.Values -contains 'qwen') { Test-ReadyMark -Path $synthConfig.Qwen.ReadyFile -Key ([string]$sync.QwenKey) } else { $null })
        velocidad  = $script:speed
        panel      = $script:panelVisible
    }
    foreach ($p in (Get-TextTraits $Text).GetEnumerator()) { $datos[$p.Key] = $p.Value }
    $datos.energia = Get-PowerState
    Write-Event 'lectura' $datos
}

# --------------------------------------------------------------------------
# Eventos del reproductor.
# --------------------------------------------------------------------------
function Complete-Playback {
    # La lectura llego al final.
    $autoCloseAllowed = $state.IsPlaying
    $state.WaitingForNext = $false
    $state.Finished = $true
    $state.IsPlaying = $false
    Set-PlayIcon -Playing $false
    Write-AudioWaitSummary -Reason 'terminada'

    # El panel de una traduccion queda a la vista para leerlo, salvo
    # que se haya pedido cerrarlo tambien al terminar una traduccion.
    if ($autoCloseAllowed -and (Test-PlayerAutoClose -Settings $settings -Translation ($null -ne $state.Translation))) {
        Stop-Playback
    }
}

function Connect-PlayerEvents {
    param($instancia)
    $instancia.add_MediaFailed({
        param($sender, $e)
        $slot = Get-PlayerSlot $sender
        $active = $slot -eq $state.Active
        # El pulso pudo no haber visto aun que ya sonaba la frase siguiente.
        if ($active) { Step-PcmPosition }
        $index = if ($active) { $state.PlayIndex } else { $state.PreloadIndex }
        if ($index -lt 0 -or $index -ge $state.Chunks.Count) { return }
        $chunk = $state.Chunks[$index]
        $pack = if ($active) { $state.ActivePcm } else { $null }
        $file = if ($pack) { $pack.Path } else { $chunk.Wav }
        if (!$chunk.Ready -or !$sender.Source -or $sender.Source.LocalPath -ne $file) { return }
        if ($active -and $state.WaitingForNext) { return }
        Stop-Settle -Slot $slot
        $script:settled[$slot] = $null
        if ($pack -and $pack.Live) {
            # El dispositivo no volvio o el flujo no admite el archivo: la
            # misma frase sigue, en el mismo punto, con los MediaPlayer.
            $at = Get-ActivePosition
            Write-DaemonLog ('Audio continuo: {0}. Sigue con el reproductor de respaldo.' -f $sender.LastError)
            $script:pcmFailures++
            Set-AudioOutput $false
            Start-RestOfChunk -Index $index -Offset $at -AutoPlay $state.IsPlaying
            return
        }
        if ($pack) {
            # No pudo abrir lo que faltaba de la frase: la entera, en ese punto.
            $at = Get-ActivePosition
            $sender.Close()
            Start-Chunk -Index $index -Offset $at -AutoPlay $state.IsPlaying
            return
        }
        $sender.Close()
        if ($active) {
            $state.PlayIndex = $index - 1
            $state.WaitTarget = $index
            $state.WaitingForNext = $true
            $state.PendingSeek = $null
            Start-AudioWait -Index $index -Kind 'frase'
        } else {
            $state.PreloadIndex = -1
        }
        Write-DaemonLog ("WPF no pudo abrir el fragmento {0}." -f $index)
        Set-ChunkFailure $chunk
    })

    $instancia.add_MediaOpened({
        param($sender, $e)

        $slot = Get-PlayerSlot $sender
        $expected = if ($slot -eq $state.Active) { $state.PlayIndex } else { $state.PreloadIndex }
        $pack = if ($slot -eq $state.Active) { $state.ActivePcm } else { $null }
        if ($expected -lt 0 -or $expected -ge $state.Chunks.Count -or !$sender.Source -or
            $sender.Source.LocalPath -ne $(if ($pack) { $pack.Path } else { $state.Chunks[$expected].Wav })) { return }
        if ($slot -eq $state.Active -and $state.WaitingForNext) { return }

        # El que no esta sonando solo se esta precargando. A otra velocidad se
        # prepara callado y queda pausado al principio (Start-Settle).
        if (-not [object]::ReferenceEquals($sender, (Get-ActivePlayer))) {
            if ($state.PreloadIndex -ge 0 -and !$script:pcmOutput -and (Test-SettleNeeded -Speed $script:speed -SettledSpeed $script:settled[$slot])) {
                Start-Settle -Slot $slot -Target 0 -Mode 'precarga'
            }
            return
        }

        if ($state.IsPlaying -and !$script:pcmOutput -and (Test-SettleNeeded -Speed $script:speed -SettledSpeed $script:settled[$slot])) {
            # A otra velocidad arranca callado, para no saltarse el principio.
            $destino = 0.0
            if ($null -ne $state.PendingSeek) { $destino = [double]$state.PendingSeek }
            $state.PendingSeek = $null
            Start-Settle -Slot $slot -Target $destino -Mode 'sonar'
            Set-PlayIcon -Playing $true
            Open-NextChunk
            return
        }

        if ($null -ne $state.PendingSeek) {
            $sender.Position = [timespan]::FromSeconds($state.PendingSeek)
            $state.PendingSeek = $null
        }

        if ($state.IsPlaying) {
            $sender.Play()
            Set-PlayIcon -Playing $true
        } else {
            # En pausa hay que decirlo: a un MediaPlayer recien abierto, ponerle
            # la velocidad (abajo) lo echa a sonar.
            $sender.Pause()
        }

        # MediaPlayer vuelve a 1x con cada archivo nuevo; se reaplica despues
        # de Play porque antes no siempre surte efecto.
        $sender.SpeedRatio = $script:speed
        $sender.Volume = $script:volume

        Open-NextChunk
    })

    $instancia.add_MediaEnded({
        param($sender, $e)

        if (-not [object]::ReferenceEquals($sender, (Get-ActivePlayer))) { return }

        if ($state.WaitingForNext -or $state.Finished -or $state.PlayIndex -lt 0) { return }
        $file = if ($state.ActivePcm) { $state.ActivePcm.Path } else { $state.Chunks[$state.PlayIndex].Wav }
        if (!$sender.Source -or $sender.Source.LocalPath -ne $file) { return }
        # Mientras arranca callado, el salto puede llegar al final de un audio
        # muy corto: no cuenta, porque vuelve a sonar desde el punto pedido.
        if ($null -ne (Find-Settle -Slot $state.Active)) { return }
        # Volver a oir un archivo ya terminado es arrancarlo de nuevo.
        $script:settled[$state.Active] = $null
        if ($state.ActivePcm) { $state.PlayIndex = $state.ActivePcm.Last }

        $next = $state.PlayIndex + 1

        if ($next -ge $state.Chunks.Count) {
            # Una traduccion que aun no termina, o un texto largo que se sigue
            # preparando: la lectura espera la parte siguiente, que el pulso
            # arranca en cuanto llega.
            if (Test-MoreToCome) {
                $state.WaitingForNext = $true
                Start-AudioWait -Index $next -Kind $(if ($null -ne $state.Translation) { 'traduccion' } else { 'plan' })
                return
            }
            Complete-Playback
            return
        }

        # MediaEnded puede llegar despues de pulsar pausa. Conservar el
        # relevo sin reproducir ni reabrir la frase anterior al reanudar.
        if (!$state.IsPlaying) {
            $state.WaitingForNext = $true
            $state.WaitTarget = $next
            if (!$state.Chunks[$next].Ready) { Start-AudioWait -Index $next -Kind 'frase' }
            return
        }

        if ($state.PreloadIndex -eq $next) {
            # Relevo inmediato: el siguiente ya esta abierto en el otro.
            Switch-ToPreloaded -Offset 0
            return
        }

        if ($state.Chunks[$next].Ready) {
            Start-Chunk -Index $next -Offset 0 -AutoPlay $true
        } else {
            # El siguiente fragmento aun se esta generando. El pulso lo arranca
            # en cuanto llegue; sin esta bandera la lectura se quedaba muda.
            $state.WaitingForNext = $true
            Start-AudioWait -Index $next -Kind 'frase'
        }
    })
}
foreach ($p in $players) { Connect-PlayerEvents $p }

# --------------------------------------------------------------------------
# Controles.
# --------------------------------------------------------------------------
function Toggle-Playback {
    if ($null -ne $script:muestra -and $script:muestra.Playing) { Stop-VoiceSample -NoResume }
    if ($state.Chunks.Count -eq 0 -and (!$state.Translation -or $state.Translation.Done)) { return }

    if ($state.IsPlaying) {
        $state.IsPlaying = $false
        if ($state.AudioWaits) { $state.AudioWaits.SkipProgress = $true }
        if ($state.AudioWait) { $state.AudioWait.Clock.Stop() }
        Suspend-Settle -Slot $state.Active
        (Get-ActivePlayer).Pause()
        Set-PlayIcon -Playing $false
        Write-ActionEvent 'pausa'
        return
    }

    Write-ActionEvent 'sigue' ([ordered]@{ terminada = [bool]$state.Finished })
    if ($state.AudioWait -and !$script:translationPromptOpen) { $state.AudioWait.Clock.Start() }
    if ($state.Chunks.Count -eq 0) {
        # Sigue traduciendose la primera parte, aun sin destino de salto.
        $state.IsPlaying = $true
        Set-PlayIcon -Playing $true
        return
    }

    # Se salto a un fragmento sin audio y se estaba en pausa: al reanudar se
    # sigue esperando a ese fragmento (o suena, si ya llego), no el sonido
    # viejo que quedo abierto.
    if ($state.WaitTarget -ge 0) {
        $state.IsPlaying = $true
        $destino = $state.WaitTarget
        if ($state.Chunks[$destino].AudioFailed) {
            Start-AudioWait -Index $destino -Kind 'salto'
            Request-ChunkRepair $state.Chunks[$destino]
        }
        if ($state.Chunks[$destino].Ready) {
            if ($state.PreloadIndex -eq $destino -and $destino -eq ($state.PlayIndex + 1)) {
                Switch-ToPreloaded -Offset 0
            } else {
                Start-Chunk -Index $destino -Offset 0 -AutoPlay $true
            }
        }
        Set-PlayIcon -Playing $true
        return
    }

    # Al esperar otra parte no reanudar el archivo que ya acabo.
    if ($state.WaitingForNext -and !$state.Finished) {
        $state.IsPlaying = $true
        Set-PlayIcon -Playing $true
        return
    }
    # Si ya termino, el boton vuelve a leer desde el principio.
    if ($state.Finished) {
        $state.Finished = $false
        $state.IsPlaying = $true
        Invoke-Seek -TargetSeconds 0 -Origen 'inicio'
    } elseif ($state.PlayIndex -lt 0) {
        # Antes de la primera frase el pulso ya atiende el arranque.
        # No convertir una reanudacion en un salto ni reiniciar su reloj.
        $state.IsPlaying = $true
    } else {
        $state.IsPlaying = $true
        Resume-ActivePlayer
    }

    Set-PlayIcon -Playing $true
}

$ui.BtnPlay.Add_Click({ Toggle-Playback })

$ui.BtnBack.Add_Click({ Invoke-Skip -Direction -1 })

$ui.BtnFwd.Add_Click({ Invoke-Skip -Direction 1 })

$ui.BtnSpeed.Add_Click({
    if (([datetime]::Now - $script:speedPopupCerrada).TotalMilliseconds -lt 300) { return }
    $ui.SpeedPopup.IsOpen = -not $ui.SpeedPopup.IsOpen
})
$ui.BtnSpeed.Add_MouseWheel({
    param($sender, $e)
    if ($e.Delta -gt 0) { Set-PlaybackSpeed -Direction 1 } else { Set-PlaybackSpeed -Direction -1 }
    $e.Handled = $true
})
Set-PlaybackSpeedValue $script:speed

$ui.BtnVolume.Add_Click({
    if (([datetime]::Now - $script:volumePopupCerrada).TotalMilliseconds -lt 300) { return }
    $ui.VolumePopup.IsOpen = -not $ui.VolumePopup.IsOpen
})
$ui.BtnVolume.Add_MouseWheel({
    param($sender, $e)
    if ($e.Delta -gt 0) { Set-PlaybackVolume -Direction 1 } else { Set-PlaybackVolume -Direction -1 }
    $e.Handled = $true
})
Set-PlaybackVolumeValue $script:volume

$ui.BtnText.Add_Click({ Set-TextPanel -Visible (-not $script:panelVisible) })

# Traduccion: traducir lo que se esta leyendo, copiar la traduccion y volver a
# la voz propia desde el aviso.
$ui.BtnTranslate.Add_Click({
    if ($null -eq $state.Translation -and $state.LastText) { Start-TranslationRequest -Text $state.LastText }
})
$ui.BtnCopyTranslation.Add_Click({
    $t = $state.Translation
    if ($null -eq $t) { return }
    $texto = [string]$t.Text
    if (-not $t.Done -or -not $texto) { $texto = Join-TranslatedBlocks -Blocks $t.Blocks -Translations $t.ByBlock }
    if ([string]::IsNullOrWhiteSpace($texto)) { return }
    try {
        [Windows.Clipboard]::SetText($texto)
        Set-ButtonHint $ui.BtnCopyTranslation (T 'Traduccion copiada')
    } catch {
        Write-DaemonLog ('Copiar la traduccion: {0}' -f $_.Exception.Message)
    }
})
$ui.BtnSubtitles.Add_Click({ Switch-SubtitlesMode })
function Test-AlternateVoice {
    param([string]$Expected, $Result)
    $actual = if ($Result.Engine -eq 'guardado') { $Result.CachedEngine } else { $Result.Engine }
    return [bool]$Result.Substituted -or ($Expected -and $actual -and $Expected -ne $actual)
}

function Update-AlternateVoice {
    $index = $state.PlayIndex
    $visible = $index -ge 0 -and $index -lt $state.Chunks.Count -and
        !$state.Finished -and !$state.WaitingForNext -and $state.Chunks[$index].AlternateVoice
    $row = $ui.AlternateVoice
    $button = $ui.BtnRetryVoice
    if ($visible) {
        if (!$button.Tag -or $button.Tag.Generation -ne $state.Generation -or $button.Tag.Index -ne $index) {
            $button.Tag = @{Generation=$state.Generation;Index=$index}
        }
    } else { $button.Tag = $null }
    $next = if ($visible) { 'Visible' } else { 'Collapsed' }
    if ([string]$row.Visibility -ne $next) {
        $row.Visibility = $next
        Restore-PlayerCorner
    }
}

function Restart-AlternateVoice {
    param($Target)
    if (!$Target -or $Target.Generation -ne $state.Generation -or
        $Target.Index -ne $state.PlayIndex -or $Target.Index -lt 0 -or
        $Target.Index -ge $state.Chunks.Count -or $state.WaitingForNext -or $state.Finished) { return }
    $chunk = $state.Chunks[$Target.Index]
    if (!$chunk.Ready -or !$chunk.AlternateVoice) { return }
    # Una caida del motor puede haber cambiado el motor efectivo a Piper.
    # Releer la configuracion solo al pedirlo y sin quitar GPU al traductor.
    if (!$sync.QwenHold -and (($chunk.ExpectedEngine -eq 'qwen' -and $engines[$chunk.Lang] -ne 'qwen') -or
        ($chunk.ExpectedEngine -eq 'kokoro' -and !$synthConfig.Kokoro.Active))) {
        Update-SynthSettings
    }
    # Reintento explicito del audio actual. Conservar el panel, la traduccion,
    # los otros fragmentos y la pausa manual. El anterior no vuelve a sonar.
    Stop-Settle
    $script:settled = @($null, $null)
    $state.PreloadIndex = -1
    $state.PendingSeek = $null
    $state.WaitTarget = $chunk.Index
    $state.WaitingForNext = $true
    $state.ActivePcm = $null
    $state.PlayIndex = $chunk.Index - 1
    foreach ($player in $players) { $player.Close() }
    Start-AudioWait -Index $chunk.Index -Kind 'salto'
    Request-ChunkRepair $chunk
    Update-AlternateVoice
}

$ui.BtnRetryVoice.Add_Click({ Restart-AlternateVoice $ui.BtnRetryVoice.Tag })
$ui.BtnVoiceBack.Add_Click({ Request-VoiceReturn })
$ui.BtnVoiceBasic.Add_Click({ Select-BasicVoice })

# El menu "..." de la barra angosta. Se coloca con su borde derecho en el del
# boton, y cada opcion pulsa el boton que no cupo. Como las otras listas, un
# clic en "..." con el menu abierto lo cierra y no lo vuelve a abrir.
# Los textos con tilde van aqui: el XAML de este archivo es ASCII.
foreach ($par in @(@('MoreCopy', (T ('Copiar la traducci' + [char]0xF3 + 'n'))),
                   @('MoreSubtitles', (T ('Modo subt' + [char]0xED + 'tulos'))))) {
    $ui[$par[0] + 'Text'].Text = $par[1]
    [Windows.Automation.AutomationProperties]::SetName($ui[$par[0]], $par[1])
}
$ui.MorePopup.Add_Opened({
    $ui.MorePopup.Child.UpdateLayout()
    $ui.MorePopup.HorizontalOffset = $ui.BtnMore.ActualWidth - $ui.MorePopup.Child.ActualWidth
})
$ui.BtnMore.Add_Click({
    if (-not $ui.MorePopup.IsOpen) { Update-MoreMenu }
    $ui.MorePopup.IsOpen = -not $ui.MorePopup.IsOpen
})
Enable-PopupKeys $ui.MorePopup $ui.BtnMore { @($ui.MoreCopy, $ui.MoreSubtitles, $ui.MoreSettings, $ui.MorePin) | Where-Object { $_.Visibility -eq 'Visible' } | Select-Object -First 1 }
foreach ($par in @(@('MoreCopy', 'BtnCopyTranslation'), @('MoreSubtitles', 'BtnSubtitles'),
                   @('MoreSettings', 'BtnSettings'), @('MorePin', 'BtnPin'))) {
    $ui[$par[0]].Tag = $par[1]
    $ui[$par[0]].Add_Click({
        param($sender, $e)
        $ui.MorePopup.IsOpen = $false
        $clic = New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent)
        $ui[[string]$sender.Tag].RaiseEvent($clic)
    })
}

$ui.BtnClose.Add_Click({
    Stop-Playback
})

function Update-PinButton {
    # El alfiler: clavado (y encendido) si el modo que se esta viendo no se
    # cierra al terminar. La descripcion dice a que modo se aplica.
    $p = Get-PinState -Settings $settings -Translation ($null -ne $state.Translation)
    $ui.BtnPin.Content = $(if ($p.Pinned) { [string][char]0xE840 } else { [string][char]0xE718 })
    $ui.BtnPin.Foreground = $(if ($p.Pinned) { $colores.Encendido } else { $colores.Apagado })
    $modo = $(if ($p.Translation) { T ('modo traducci' + [char]0xF3 + 'n') } else { T 'modo lectura' })
    $estado = $(if ($p.Pinned) { T 'activado' } else { T 'desactivado' })
    Set-ButtonHint $ui.BtnPin ((T 'No cerrar al terminar ({0}): {1}. Clic para cambiarlo.') -f $modo, $estado)
}

function Switch-PinButton {
    # Clic en el alfiler: cambia "cerrar al terminar" del modo que se esta
    # viendo, lo guarda y lo marca tambien en el panel de ajustes.
    $p = Get-PinState -Settings $settings -Translation ($null -ne $state.Translation)
    # Clavarlo es no cerrar al terminar.
    $cerrar = $p.Pinned
    Save-Ajuste $p.Key $cerrar
    Update-PinButton
    try { Sync-OpcionesAjuste -Grupo $(if ($p.Translation) { 'CerrarTrad' } else { 'Cerrar' }) } catch { }
    Write-ActionEvent 'cerrar_al_terminar' ([ordered]@{ traduccion = $p.Translation; activo = $cerrar })
}

$ui.BtnPin.Add_Click({ Switch-PinButton })
Update-PinButton

# El salto se decide por el valor de la barra y no por el evento del raton.
# Con el raton, un clic sobre la linea movia el control pero no llegaba a
# producir el salto; asi funcionan igual el clic, el arrastre y las flechas
# del teclado.
function Complete-SliderSeek {
    # Al soltar el raton se salta a donde quedo el control. Se lee su valor
    # actual, que es el autoritativo, y no el ultimo anotado: si el arrastre
    # termino entre dos avisos de cambio, el valor sigue siendo el bueno.
    $huboCambio = ($null -ne $state.PendingSlider)

    $state.IsSeeking = $false
    $state.PendingSlider = $null

    if ($huboCambio -and $state.Total -gt 0) {
        Invoke-Seek -TargetSeconds (($ui.Seek.Value / 100.0) * $state.Total) -Origen 'barra'
    }
}

$ui.Seek.Add_ValueChanged({
    # Cambio hecho por el reloj de la propia reproduccion, no por el usuario.
    if ($state.SyncingSlider) { return }
    if ($state.Total -le 0) { return }

    $destino = ($ui.Seek.Value / 100.0) * $state.Total

    if ($state.IsSeeking) {
        # Con el raton encima solo se toma nota. El salto se aplica al soltar,
        # porque hacerlo en cada movimiento del arrastre obligaria a reabrir el
        # audio decenas de veces.
        $state.PendingSlider = $destino
        return
    }

    Invoke-Seek -TargetSeconds $destino -Origen 'barra'
})

# La marca se pone desde el borde de la ventana, no desde la barra: WPF mueve
# el control y cambia el valor en su propio manejador, que corre antes que los
# de esta ventana. Puesta aqui, el cambio del valor ya se sabe hecho a raton y
# el salto se aplica solo al soltar, tanto si fue un clic como un arrastre.
$ui.Root.Add_PreviewMouseDown({
    param($sender, $e)

    $nodo = $e.OriginalSource

    while ($null -ne $nodo) {
        if ($nodo -is [Windows.Controls.Slider]) {
            $state.IsSeeking = $true
            return
        }

        if ($nodo -is [Windows.Media.Visual]) {
            $nodo = [Windows.Media.VisualTreeHelper]::GetParent($nodo)
        } else {
            $nodo = $null
        }
    }
})

$ui.Seek.Add_PreviewMouseUp({ Complete-SliderSeek })

# Si otro control se queda con el raton, el arrastre termina igual.
$ui.Seek.Add_LostMouseCapture({ Complete-SliderSeek })

function Move-PlayerWindow {
    param($e)

    # Doble clic: vuelve a la esquina inferior derecha.
    if ($e.ClickCount -eq 2) {
        $script:ancla = $null
        Set-PlayerPosition
        Save-PlayerState
        return
    }

    try { $window.DragMove() } catch { }

    # Donde la dejaste pasa a ser su esquina de referencia.
    $script:ancla = @{
        Right  = $window.Left + $window.ActualWidth
        Bottom = $window.Top + $window.ActualHeight
    }
    Save-PlayerState
}

# La ventana se arrastra desde la pestana de arriba y desde cualquier parte de
# la barra que no sea un control.
#
# El clic sobre la linea de la barra no lo marca nadie como atendido, asi que
# llegaba hasta aqui y arrancaba el arrastre de la ventana. DragMove se queda
# con el raton, y el salto de posicion nunca se completaba: se oia seguir en
# el mismo sitio. Por eso se ignoran los clics nacidos dentro de un control.
$ui.Root.Add_MouseLeftButtonDown({
    param($sender, $e)

    $nodo = $e.OriginalSource

    while ($null -ne $nodo) {
        if (($nodo -is [Windows.Controls.Primitives.ButtonBase]) -or
            ($nodo -is [Windows.Controls.Slider]) -or
            ($nodo -is [Windows.Controls.ScrollViewer]) -or
            ($nodo -is [Windows.Controls.Primitives.TextBoxBase]) -or
            ($nodo -is [Windows.Controls.Primitives.Thumb]) -or
            ($nodo -is [Windows.Documents.TextElement])) {
            return
        }

        if ($nodo -is [Windows.Media.Visual]) {
            $nodo = [Windows.Media.VisualTreeHelper]::GetParent($nodo)
        } else {
            $nodo = $null
        }
    }

    Move-PlayerWindow $e
})

# La pestana de arriba solo sirve para eso.
$ui.Asa.Add_MouseLeftButtonDown({
    param($sender, $e)
    Move-PlayerWindow $e
})

# El panel de ajustes, el boton de la tuerca.
. (Join-Path $PSScriptRoot 'lib\ReadAloud.Settings.ps1')

# La X oculta, no destruye: la ventana se reutiliza en la siguiente lectura.
$window.Add_Closing({
    param($sender, $e)
    $e.Cancel = $true
    Stop-Playback
})

# --------------------------------------------------------------------------
# Pulso: 60 ms. Atiende ordenes, recoge audio generado y refresca la barra.
# Sin nada que leer ni mostrar baja a 250 ms, para no despertar el procesador
# 16 veces por segundo en vano; la tuberia lo vuelve a 60 ms en cuanto llega
# una orden, asi que la lectura no espera ese cuarto de segundo.
# --------------------------------------------------------------------------
function Test-TranslationBoundary {
    param($Playback)
    if ($Playback.Chunks.Count -eq 0) { return $true }
    return ($Playback.IsPlaying -and $Playback.WaitingForNext -and
        !$Playback.IsSeeking -and ($Playback.PlayIndex + 1) -ge $Playback.Chunks.Count)
}

function Step-TranslationDelivery {
    # En B solo se retienen los eventos ordenados de la lectura actual.
    # Diccionario, medidas y notificaciones de otros servicios siguen vivos.
    if ($script:translationPromptOpen) { return }
    # Un lote completo de cache puede traer centenares de partes juntas.
    # Ceder al reloj de WPF sin adelantar el final de la traduccion.
    $left = 16
    $panel = $state.Translation
    while ($left -gt 0 -and $null -ne $panel -and $panel.Deferred.Count -gt 0) {
        $head = $panel.Deferred.Peek()
        if ($head.Kind -eq 'part' -and $head.Review -and !(Test-TranslationBoundary $state)) { break }
        $left--
        Receive-TranslateEvent -Evento ($panel.Deferred.Dequeue())
        if (![object]::ReferenceEquals($panel, $state.Translation)) { break }
    }
    $eventData = $null
    while ($left -gt 0 -and !$script:translationPromptOpen -and $sync.TranslateDone.TryDequeue([ref]$eventData)) {
        $left--
        $panel = $state.Translation
        if ($null -ne $panel -and $panel.Id -eq $eventData.Id -and
            $panel.ReviewMode -eq 'B' -and !$panel.ReadOriginal -and
            $eventData.Kind -in 'part','align','done','error') {
            if ($panel.Deferred.Count -gt 0 -or
                ($eventData.Kind -eq 'part' -and $eventData.Review -and !(Test-TranslationBoundary $state))) {
                $panel.Deferred.Enqueue($eventData)
                continue
            }
        }
        Receive-TranslateEvent -Evento $eventData
    }
}

function Receive-TranslateEvent {
    # Lo que va saliendo de una traduccion: el comienzo (con los bloques), cada
    # parte, el final, los errores y los cambios de voz. Lo de la traduccion
    # que se esta leyendo va al panel y a la lectura; la orden "translate" de
    # la tuberia, que es de prueba, deja el texto traducido en daemon.log.
    param([hashtable]$Evento)

    $tipo = [string]$Evento.Kind
    if ($tipo -eq 'done' -and $Evento.LogText) {
        $texto = [string]$Evento.Text
        if ($texto.Length -gt 600) { $texto = $texto.Substring(0, 600) + '...' }
        Write-DaemonLog ('Traduccion {0} ({1} -> {2}): {3}' -f $Evento.Id, $Evento.Source, $Evento.Target, ($texto -replace '(\r?\n)+', ' / '))
    }

    if ($tipo -eq 'measure') {
        Write-DaemonLog ('Medir este equipo: {0}.' -f $Evento.State)
        Update-MedirNota -Evento $Evento
        return
    }

    if ($tipo -eq 'dictionary-ready') {
        $script:dictAvailable = [bool]$Evento.Available
        $script:dictHayPropias = [bool]$Evento.Own
        Write-DaemonLog ('Diccionario del panel: {0}.' -f $(if ($script:dictAvailable) { 'listo' } else { 'no instalado' }))
        try { Update-DiccionarioAjuste } catch { }
        return
    }
    if ($tipo -eq 'explain') {
        try { Show-DictionaryExplain -Evento $Evento } catch {
            Write-DaemonLog ('Explicar: error al mostrarlo (linea {0}): {1}' -f $_.InvocationInfo.ScriptLineNumber, $_.Exception.Message)
        }
        return
    }
    if ($tipo -eq 'dictionary-peek') {
        try { Show-DictionaryMenuPeek -Evento $Evento } catch { Write-DaemonLog ('Diccionario: menu ({0}).' -f $_.Exception.Message) }
        return
    }
    if ($tipo -eq 'dictionary-examples') {
        try { Show-DictionaryExamples -Evento $Evento } catch {
            Write-DaemonLog ('Diccionario: error al mostrar los ejemplos (linea {0}): {1}' -f $_.InvocationInfo.ScriptLineNumber, $_.Exception.Message)
        }
        return
    }
    if ($tipo -eq 'dictionary') {
        if ($null -ne $Evento.View -and -not $script:dictAvailable) { $script:dictAvailable = $true }
        try { Show-DictionaryResult -Evento $Evento } catch {
            Write-DaemonLog ('Diccionario: error al mostrarlo (linea {0}): {1}' -f $_.InvocationInfo.ScriptLineNumber, $_.Exception.Message)
        }
        return
    }

    if ($tipo -eq 'voice') {
        # La voz propia vuelve: el aviso lo dice unos segundos, mientras carga.
        if ([string]$Evento.State -eq 'returned') { $script:voiceBackUntil = [DateTime]::UtcNow.AddSeconds(15) }
        Update-VoiceNotice -Force
        return
    }

    $t = $state.Translation
    if ($null -eq $t -or [int]$Evento.Id -ne [int]$t.Id) { return }
    try {
        switch ($tipo) {
            'start' { Start-TranslationPanel -Evento $Evento }
            'part'  { if ($t.Started) { Add-TranslationPart -Evento $Evento } }
            'align' { if ($t.Started) { Add-TranslationAlignment -Evento $Evento } }
            'done'  { Complete-TranslationReading -Evento $Evento }
            'error' { Show-TranslationError -Evento $Evento }
        }
    } catch {
        Write-DaemonLog ('Traduccion {0}: error al mostrarla ({1}, linea {2}): {3}' -f $t.Id, $tipo, $_.InvocationInfo.ScriptLineNumber, $_.Exception.Message)
    }
}

$script:voiceBackUntil = [DateTime]::MinValue
$script:voiceNoticeText = ''

function Update-VoiceNotice {
    # El aviso del reproductor cuando la voz propia le cedio la tarjeta
    # grafica al traductor: cuando vuelve sola, con un boton para volver ya.
    # El hilo de traduccion pone el estado cada pocos segundos.
    param([switch]$Force)

    $s = $sync.TranslateStatus
    $texto = ''
    $boton = $false
    $espera = Get-VoiceWaitNotice
    if ($espera) {
        $texto = $espera
    } elseif ([DateTime]::UtcNow -lt $script:voiceBackUntil) {
        $texto = T 'Vuelve la voz propia: tarda unos segundos en cargar'
    } elseif ($null -ne $s) {
        $aviso = Format-VoiceReturnNotice -VoiceHeld ([bool]$s.VoiceHeld) -ReturnActive ([bool]$s.ReturnActive) -SecondsLeft ([double]$s.ReturnSecondsLeft)
        if ($aviso.Text) {
            $texto = (T $aviso.Text) -f $aviso.Minutes
            $boton = $true
        }
    }
    if ($texto -eq '') { $texto = Get-ReadAheadNotice }
    if (-not $Force -and $texto -eq $script:voiceNoticeText) { return }
    $script:voiceNoticeText = $texto

    if ($texto -eq '') {
        $ui.VoiceNotice.Visibility = 'Collapsed'
    } else {
        $ui.VoiceNoticeText.Text = $texto
        $ui.VoiceNoticeText.ToolTip = $texto
        $ui.BtnVoiceBack.Visibility = $(if ($boton) { 'Visible' } else { 'Collapsed' })
        $ui.BtnVoiceBasic.Visibility = $(if ($espera) { 'Visible' } else { 'Collapsed' })
        $ui.VoiceNotice.Visibility = 'Visible'
    }
    # El aviso suma o quita una linea, o dos en un reproductor angosto: la
    # ventana no debe crecer hacia abajo.
    Restore-PlayerCorner
}

function Select-BasicVoice {
    # No esperar a la voz propia: la lectura sigue donde esta con la basica.
    # Vale solo para esta lectura, y hasta que se pida otra voz.
    $sync.VoiceBasic = '{0}/{1}' -f $state.Generation, $sync.RouteVersion
    [void]$sync.SynthSignal.Set()
    Write-DaemonLog 'La lectura sigue con la voz basica: pedido a mano.'
}

function Request-VoiceReturn {
    # Volver a la voz propia a mano, desde el aviso del reproductor o la
    # bandeja. El hilo de traduccion cierra el traductor de la tarjeta y la
    # voz se vuelve a cargar.
    $sync.RouteVersion++
    $sync.TranslateJobs.Enqueue(@{ Kind = 'voice'; Id = 0 })
    [void]$sync.TranslateSignal.Set()
    Write-DaemonLog 'Volver a la voz propia: pedido a mano.'
}

$pulseBusy = [timespan]::FromMilliseconds(60)
$pulseIdle = [timespan]::FromMilliseconds(250)
$timer = New-Object Windows.Threading.DispatcherTimer
if ($settings.ContinuousAudio) {
    Start-BackgroundRunspace -Name 'audio' -Variables @{ sync = $sync; source = (Join-Path $PSScriptRoot 'lib\ReadAloud.Audio.cs') } -Script {
        try { Add-Type -Path $source; $sync.PcmEngine = 'listo' }
        catch { $sync.PcmEngine = 'error'; $sync.PcmError = $_.Exception.Message }
    }
}
$timer.Interval = $pulseBusy
$sync.WakeUi = [Action]{ if ($timer.Interval -ne $pulseBusy) { $timer.Interval = $pulseBusy } }
$sync.Dispatcher = [Windows.Threading.Dispatcher]::CurrentDispatcher

$timer.Add_Tick({
    Step-UpdateCheck
    Step-AutoUpdate
    Step-SupportPrompt

    # 1. Ordenes que llegaron por la tuberia.
    $line = $null
    while ($sync.Requests.TryDequeue([ref]$line)) {
        try {
            $request = $line | ConvertFrom-Json
        } catch {
            continue
        }

        # Para el registro de eventos: los atajos marcan sus ordenes con
        # src = 'atajo'; las que no lo traen llegaron de read_aloud.ps1.
        $script:origenAccion = 'tuberia'
        if ($request.PSObject.Properties.Name -contains 'src' -and $request.src) { $script:origenAccion = [string]$request.src }

        switch ($request.cmd) {
            'speak' {
                $requested = 'Auto'
                if ($request.PSObject.Properties.Name -contains 'lang' -and $request.lang) {
                    $requested = $request.lang
                }
                Start-Speaking -Text (Select-ReadableText -Text ([string]$request.text) -ReadTables ([bool]$settings.ReadTables)) -Requested $requested
            }
            'stop'   { Stop-Playback }
            'toggle' { Toggle-Playback }
            'back'   { Invoke-Skip -Direction -1 }
            'forward'{ Invoke-Skip -Direction 1 }
            'prev'   { Invoke-SentenceStep -Direction -1 }
            'next'   { Invoke-SentenceStep -Direction 1 }
            'faster' { Set-PlaybackSpeed -Direction 1 }
            'louder' { Set-PlaybackVolume -Direction 1 }
            'quieter'{ Set-PlaybackVolume -Direction -1 }
            'panel'  { Set-TextPanel -Visible (-not $script:panelVisible) }
            'settings' {
                Show-SettingsWindow -Mostrar
                if ($ajustesVentana.IsVisible -and $request.PSObject.Properties['confirm']) {
                    Confirm-ReaderSettings -Id ([string]$request.confirm)
                }
            }
            'slower' { Set-PlaybackSpeed -Direction -1 }
            # Traduccion rapida. "translate" traduce y anota el resultado en
            # daemon.log; acepta quality, priority, model y where para
            # probar una combinacion. "translate-voice" devuelve la tarjeta a
            # la voz propia y "translate-unload" cierra los traductores.
            'translate' {
                $script:translateCount++
                $opciones = @{}
                foreach ($par in @(@{ K = 'quality'; O = 'Quality' }, @{ K = 'priority'; O = 'Priority' }, @{ K = 'model'; O = 'Model' }, @{ K = 'where'; O = 'Where' })) {
                    if ($request.PSObject.Properties.Name -contains $par.K -and $request.($par.K)) { $opciones[$par.O] = [string]$request.($par.K) }
                }
                $sync.TranslateJobs.Enqueue(@{ Kind = 'translate'; Id = $script:translateCount; Text = [string]$request.text; Options = $opciones; LogText = $true; ReviewMode = [string]$settings.TranslateReview; Glossary = $settings.TranslateGlossary })
                [void]$sync.TranslateSignal.Set()
            }
            # La de uso: traduce, abre el panel y lee la traduccion (el atajo
            # de traducir y read_aloud.ps1 -Translate la mandan).
            'translate-read' { Start-TranslationRequest -Text (Select-ReadableText -Text ([string]$request.text) -ReadTables ([bool]$settings.ReadTables)) }
            # "Medir este equipo" (ajustes, la tarea del instalador y
            # read_aloud.ps1 -MeasureDevice).
            'measure' { Start-DeviceMeasure }
            'translate-voice' {
                $sync.RouteVersion++
                $sync.TranslateJobs.Enqueue(@{ Kind = 'voice'; Id = 0 })
                [void]$sync.TranslateSignal.Set()
            }
            'translate-unload' {
                $sync.TranslateJobs.Enqueue(@{ Kind = 'unload'; Id = 0 })
                [void]$sync.TranslateSignal.Set()
            }
            'quit'   {
                Stop-Playback -Reason 'salida'
                # Ahora y no al final: el cierre puede tardar en terminar.
                Write-PendingEventLog
                $sync.Stopping = $true
                $timer.Stop()
                [Windows.Threading.Dispatcher]::CurrentDispatcher.InvokeShutdown()
                return
            }
        }
    }
    if ($sync.PcmEngine -eq 'listo' -and $null -eq $script:pcmPlayers -and $state.Chunks.Count -eq 0) { Update-AudioOutput }
    # Lo que no llega por una orden lo hizo el usuario con el raton.
    $script:origenAccion = 'raton'

    # 2. Fragmentos recien sintetizados.
    $done = $null
    $changed = $false

    # Con muchos aciertos de cache, preparar todos los WAV antes de abrir
    # el primero deja la interfaz ocupada varios segundos. Atender al menos
    # uno por pulso y ceder en cuanto este listo el audio esperado.
    $turnoAudio = [Diagnostics.Stopwatch]::StartNew()
    $procesados = 0
    while (($procesados -eq 0 -or $turnoAudio.ElapsedMilliseconds -lt 12) -and
        $sync.SynthDone.TryDequeue([ref]$done)) {
        $procesados++
        if (([string]$done.Wav) -like '*\muestra_*') { Receive-VoiceSample $done; continue }
        # Un audio que ya no se va a oir se borra: el de otra lectura, el del
        # calentamiento (indices negativos) y el de una lectura detenida, que
        # el hilo de voz termina de generar aunque ya no haya frases. Lo que
        # valga la pena ya quedo en el audio guardado.
        if ($done.Generation -ne $state.Generation -or $done.Index -lt 0 -or $done.Index -ge $state.Chunks.Count) {
            if ($done.Wav -and (Test-Path -LiteralPath $done.Wav)) {
                Remove-Item -LiteralPath $done.Wav -Force -ErrorAction SilentlyContinue
            }
            continue
        }

        $chunk = $state.Chunks[$done.Index]
        if ($chunk.Wav -ne $done.Wav -or $chunk.Ready) { continue }
        $chunk.AlternateVoice = Test-AlternateVoice -Expected $chunk.ExpectedEngine -Result $done
        $chunk.Engine = [string]$done.Engine
        $chunk.Group = [int]$done.Group
        $chunk.GroupId = [string]$done.GroupId
        $esperado = ($null -ne $state.AudioWait) -and ($state.AudioWait.Index -eq $done.Index)

        $duration = if ($done.Ok) { Get-WavDuration -Path $done.Wav } else { 0.0 }
        if ($duration -le 0) {
            if ($done.Ok) { $done.Ok = $false; $done.Error = 'WAV vacio o incompleto' }
            Write-DaemonLog ("Fallo el fragmento {0}, intento {1}." -f $done.Index, ($chunk.RepairCount + 1))
            Write-ChunkEvent -Chunk $chunk -Done $done
            Set-ChunkFailure $chunk
            continue
        }

        # No alargar una cabecera truncada ni contar una pausa que no se pudo pegar.
        $chunk.AppliedPause = 0.0
        if ($chunk.PauseAfter -gt 0) {
            try {
                $chunk.AppliedPause = Add-WavSilence -Path $done.Wav -Seconds $chunk.PauseAfter
                $duration += $chunk.AppliedPause
            }
            catch {
                Write-DaemonLog ("Fallo al preparar la pausa del fragmento {0}." -f $done.Index)
                Set-ChunkFailure $chunk
                continue
            }
        }
        $chunk.Duration = $duration
        $chunk.PauseAfter = $chunk.AppliedPause
        $chunk.Ready = $true
        $changed = $true
        Write-ChunkEvent -Chunk $chunk -Done $done
        if ($esperado) { Complete-AudioWait; break }
    }

    # Con audio real, el ritmo de esta voz se mide y lo que falta se estima con
    # el: la barra de posicion no se mueve a saltos cuando llega cada fragmento.
    if ($changed) { $state.Estimates.Dirty = $true }
    Update-ReadingEstimates

    # 2b. Lo que sale del hilo de traduccion. La voz propia no vuelve a mitad
    # de una lectura: el hilo lo sabe por Reading.
    if ($state.ActivePcm) { Step-PcmPosition }
    Step-ChunkFailure
    Step-TranslationDelivery
    # Una traduccion pedida cuenta como lectura aunque aun no tenga frases.
    $sync.Reading = (($state.Chunks.Count -gt 0) -and (-not $state.Finished)) -or
        (($null -ne $state.Translation) -and (-not $state.Translation.Done))
    if ($window.IsVisible) { Update-VoiceNotice; Update-AlternateVoice }

    # 3. Arranque del audio y salto al siguiente fragmento cuando ya esta listo.
    if ($state.Chunks.Count -gt 0 -and -not $state.Finished -and ($null -eq $state.Plan -or $null -eq $state.Plan.SeekTo)) {
        if ($state.PlayIndex -lt 0 -and $state.Chunks[0].Ready -and $state.IsPlaying) {
            Start-Chunk -Index 0 -Offset 0 -AutoPlay $true
            Open-NextChunk
        } elseif ($state.WaitingForNext -and $state.IsPlaying) {
            $next = $state.PlayIndex + 1
            if ($next -lt $state.Chunks.Count -and $state.Chunks[$next].Ready) {
                $state.WaitingForNext = $false
                Start-Chunk -Index $next -Offset 0 -AutoPlay $true
            }
        } else {
            # El fragmento siguiente puede haberse generado despues de empezar
            # a sonar el actual; aqui se precarga en cuanto esta.
            Open-NextChunk
        }
    }
    # 3b. Un tramo mas de un texto largo, con el audio ya en marcha, y hasta
    # donde se genera por delante.
    Step-ReadingPlan
    Update-ReadAhead
    # Las esperas que terminaron en este pulso y los eventos pendientes, ya
    # con el audio en marcha.
    Write-PendingWaitLog
    Write-PendingEventLog

    if ($state.Translation -and $state.Translation.ReviewSound -and
        $state.Translation.ReviewAlerts.ContainsKey($state.PlayIndex) -and
        $state.IsPlaying -and !$state.Finished -and !$state.IsSeeking -and !$state.WaitingForNext -and
        $state.WaitTarget -lt 0 -and (Get-ActivePosition) -gt 0) {
        $state.Translation.ReviewAlerts.Remove($state.PlayIndex)
        try { [System.Media.SystemSounds]::Exclamation.Play() } catch { }
    }

    if ($script:eventLog -and $state.AudioWaits -and !$state.AudioWaits.SkipProgress -and
        $null -eq $state.AudioWaits.FirstProgressMs) { Measure-FirstProgress }

    # 4. Barra de progreso, reloj, frase y palabra resaltadas.
    if ($window.IsVisible -and $state.Chunks.Count -gt 0) {
        Update-Highlight
        if ($script:panelVisible) { Update-WordHighlight }

        $position = Get-GlobalPosition

        if (-not $state.IsSeeking -and $state.Total -gt 0) {
            # La bandera evita que este refresco se confunda con un cambio
            # hecho por el usuario y dispare un salto en cada pulso.
            $state.SyncingSlider = $true
            $ui.Seek.Value = [Math]::Min(100, ($position / $state.Total) * 100)
            $state.SyncingSlider = $false
        }

        $ui.TimeLabel.Text = '{0} / {1}' -f (Format-Time $position), (Format-Time $state.Total)

        $ui.BufferBar.Width = if ($state.Total -gt 0) {
            $ui.SeekArea.ActualWidth * [Math]::Min(1.0, $state.ReadyDuration / $state.Total)
        } else { 0.0 }
    }

    # 4b. "Preparando el audio..." si la primera frase se hace esperar.
    Update-PrepNotice

    # 5. Ritmo del pulso.
    $idle = (-not $window.IsVisible) -and (-not $state.IsPlaying) -and
            $sync.Requests.IsEmpty -and $sync.SynthDone.IsEmpty -and $null -eq $state.Plan
    $pulse = $pulseBusy
    if ($idle) { $pulse = $pulseIdle }
    if ($timer.Interval -ne $pulse) { $timer.Interval = $pulse }
})

# --------------------------------------------------------------------------
# Atajos de teclado globales (sin AutoHotkey) e icono en la bandeja.
#
# Los atajos se registran en la ventana del reproductor con RegisterHotKey;
# Windows los avisa con WM_HOTKEY aunque la ventana este oculta. Cada uno se
# encola y se atiende en el hilo de la interfaz, igual que una orden que llega
# por la tuberia. El icono de la bandeja es la forma de ver que Yomika-Voice
# esta activo y de cerrarlo del todo ("Salir").
# --------------------------------------------------------------------------
# Un error en cualquier manejador de la interfaz cerraba el proceso sin dejar
# rastro: ahora se registra y el proceso sigue vivo.
$window.Dispatcher.add_UnhandledException({
    param($sender, $e)
    Write-DaemonLog ('Error no controlado: {0}' -f $e.Exception.ToString())
    Write-Event 'error' ([ordered]@{ donde = 'interfaz'; mensaje = $e.Exception.Message; lectura = $state.Generation })
    $e.Handled = $true
})

$script:hotkeyQueue = New-Object System.Collections.Concurrent.ConcurrentQueue[string]
$script:hotkeyReport = @()
$hotkeyHandle = (New-Object Windows.Interop.WindowInteropHelper($window)).EnsureHandle()

$script:hotkeyDrain = {
    # Una excepcion aqui cortaria el bucle de la interfaz y cerraria el proceso:
    # se registra y se sigue.
    try {
        $nombre = $null
        while ($script:hotkeyQueue.TryDequeue([ref]$nombre)) {
            if ($nombre -eq 'read') {
                $texto = Get-SelectedText -ReadTables ([bool]$settings.ReadTables)
                if (-not [string]::IsNullOrWhiteSpace($texto)) {
                    $sync.Requests.Enqueue((@{ cmd = 'speak'; lang = 'Auto'; text = $texto; src = 'atajo' } | ConvertTo-Json -Compress))
                } else {
                    Write-DaemonLog 'Atajo de leer: no habia texto seleccionado.'
                }
            } elseif ($nombre -eq 'translate') {
                $texto = Get-SelectedText -ReadTables ([bool]$settings.ReadTables)
                if (-not [string]::IsNullOrWhiteSpace($texto)) {
                    $sync.Requests.Enqueue((@{ cmd = 'translate-read'; text = $texto; src = 'atajo' } | ConvertTo-Json -Compress))
                } else {
                    Write-DaemonLog 'Atajo de traducir: no habia texto seleccionado.'
                }
            } else {
                $sync.Requests.Enqueue((@{ cmd = $nombre; src = 'atajo' } | ConvertTo-Json -Compress))
            }
        }
        $sync.WakeUi.Invoke()
    } catch {
        Write-DaemonLog ('Error en un atajo: {0}' -f $_.Exception.Message)
    }
}

$script:hotkeyHook = [Windows.Interop.HwndSourceHook]{
    # $handled llega por valor desde PowerShell y no se puede marcar; no hace
    # falta, WM_HOTKEY puede seguir a la ventana sin efecto.
    param($hwnd, $msg, $wParam, $lParam, $handled)
    if ($msg -eq 0x0312) {
        $id = $wParam.ToInt32()
        foreach ($e in $script:hotkeyReport) {
            if ($e.Active -and $e.Id -eq $id) {
                $script:hotkeyQueue.Enqueue($e.Action)
                [void]$window.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Normal, [Action]$script:hotkeyDrain)
                break
            }
        }
    }
    return [IntPtr]::Zero
}
[Windows.Interop.HwndSource]::FromHwnd($hotkeyHandle).AddHook($script:hotkeyHook)

if ($atajosMigrados.Count -gt 0) {
    Write-DaemonLog ('Atajos de la 1.3 en settings.psd1, se usan los de ahora: {0}.' -f ($atajosMigrados -join '; '))
}
$script:hotkeyReport = Register-ReadAloudHotkeys -Handle $hotkeyHandle -Hotkeys (Get-ConfiguredHotkeys $settings)
$hotkeyFailed = @($script:hotkeyReport | Where-Object { -not $_.Active -and $_.Reason -ne 'disabled' })
foreach ($e in $script:hotkeyReport) {
    if ($e.Active) { Write-DaemonLog ('Atajo {0}: {1}' -f $e.Action, $e.Text) }
    elseif ($e.Reason -eq 'altgr') { Write-DaemonLog ('Atajo {0} ({1}) no activado: con AltGr escribe {2} en este teclado.' -f $e.Action, $e.Text, $e.Writes) }
    elseif ($e.Reason -ne 'disabled') { Write-DaemonLog ('Atajo {0} ({1}) no disponible: {2}' -f $e.Action, $e.Text, $e.Reason) }
}

function Set-AppTheme {
    # Aplica el tema (ajustes Theme y Accent) al momento: los recursos de las
    # dos ventanas y los colores que se ponen por codigo.
    $script:paleta = Get-ThemePalette -Mode (Resolve-ThemeMode -Mode ([string]$settings.Theme) -SystemLight (Test-SystemLightTheme)) -Accent ([string]$settings.Accent)
    Set-ThemeResources -Resources $window.Resources -Palette $script:paleta
    if ($ajustesVentana) { Set-ThemeResources -Resources $ajustesVentana.Resources -Palette $script:paleta }

    $nuevo = Get-RuntimeColors $script:paleta
    foreach ($nombre in @('Pendiente', 'Leido', 'Actual', 'Fondo', 'Palabra', 'Encendido', 'Apagado', 'Texto', 'Elegido')) {
        $colores[$nombre] = New-Brush $nuevo[$nombre]
    }
    if ($script:panelVisible) { $ui.BtnText.Foreground = $colores.Encendido } else { $ui.BtnText.Foreground = $colores.Apagado }
    # El texto pequeno de una traduccion se vuelve a pintar con los colores
    # nuevos, y la palabra resaltada tambien.
    if ($null -ne $state.Translation -and $null -ne $state.Translation.Pairs) {
        foreach ($par in $state.Translation.Pairs) { $par.Mark = $null }
    }
    Clear-WordHighlight
    Update-Highlight -Force
    Update-PinButton
    Update-TranslateButtons
}

function New-TrayIcon {
    # Del tamano que pide la barra de tareas con la escala de esta pantalla. No
    # sirve SystemInformation: a un proceso que no declara la escala siempre le
    # dice 16, y Windows lo estiraria.
    $escala = (Get-ItemProperty -LiteralPath 'HKCU:\Control Panel\Desktop\WindowMetrics' -Name AppliedDPI -ErrorAction SilentlyContinue).AppliedDPI
    $lado = $(if ($escala) { [int](16 * $escala / 96) } else { 16 })
    $ruta = Join-Path $paths.Root 'iconos\yomika-voice.ico'
    try { return (New-Object Drawing.Icon($ruta, $lado, $lado)) }
    catch {
        Write-DaemonLog ('No se pudo abrir el icono: {0}' -f $_.Exception.Message)
        return [Drawing.SystemIcons]::Application.Clone()
    }
}

$readKey = ($script:hotkeyReport | Where-Object { $_.Action -eq 'read' -and $_.Active } | Select-Object -First 1).Text
$script:tray = New-Object Windows.Forms.NotifyIcon
$script:tray.Icon = New-TrayIcon
$script:tray.Text = $(if ($readKey) { (T 'Yomika-Voice - {0} para leer') -f $readKey } else { 'Yomika-Voice' })
$trayMenu = New-Object Windows.Forms.ContextMenuStrip
$itemAjustes = $trayMenu.Items.Add((T 'Ajustes'))
$itemAjustes.Add_Click({ Show-SettingsWindow })
# Solo se ve mientras la voz propia le deja la tarjeta grafica al traductor.
$itemVoz = $trayMenu.Items.Add((T 'Volver a la voz propia'))
$itemVoz.Visible = $false
$itemVoz.Add_Click({ Request-VoiceReturn })
$trayMenu.Add_Opening({ $itemVoz.Visible = [bool]$sync.TranslateStatus.VoiceHeld })
# La guia de uso y reiniciar (1.5.2): reiniciar sirve si algo se traba, o
# para tomar una version nueva sin el instalador (git pull).
$itemGuia = $trayMenu.Items.Add((T ('Gu' + [char]0xED + 'a de uso')))
$itemGuia.Add_Click({ try { Start-Process (Get-DocUrl -Name 'guia.md') } catch { Write-DaemonLog ('No se pudo abrir la guia: {0}' -f $_.Exception.Message) } })
$itemReiniciar = $trayMenu.Items.Add((T 'Reiniciar Yomika-Voice'))
$itemReiniciar.Add_Click({ Restart-Lector -Motivo 'la bandeja' })
[void]$trayMenu.Items.Add('-')
$itemSalir = $trayMenu.Items.Add((T 'Salir de Yomika-Voice'))
$itemSalir.Add_Click({
    $sync.Requests.Enqueue('{"cmd":"quit"}')
    $sync.WakeUi.Invoke()
})
$script:tray.ContextMenuStrip = $trayMenu
$script:tray.Add_DoubleClick({ Show-SettingsWindow })
$script:ultimoGlobo = ''
$script:tray.Add_BalloonTipClosed({ $script:ultimoGlobo = '' })
$script:tray.Add_BalloonTipClicked({
    if ($script:ultimoGlobo -eq 'apoyo') {
        $script:ultimoGlobo = ''
        Write-DaemonLog 'Apoyo: se abrio la pagina de GitHub.'
        try { Start-Process (Get-RepoUrl) } catch { }
        return
    }
    if ($script:avisoActualizacion) {
        Show-SettingsWindow -Mostrar
        Search-Updates
    } else {
        Show-SettingsWindow -Mostrar
    }
})
$script:tray.Visible = $true

$hotkeyInUse = @($hotkeyFailed | Where-Object { $_.Reason -ne 'altgr' })
$hotkeyAltGr = @($hotkeyFailed | Where-Object { $_.Reason -eq 'altgr' })
if ($hotkeyInUse.Count -gt 0) {
    $lista = ($hotkeyInUse | ForEach-Object { $_.Text }) -join ', '
    $script:tray.ShowBalloonTip(8000, 'Yomika-Voice', ((T 'Estos atajos no se pudieron activar porque otro programa los usa: {0}. Cambialos en los ajustes.') -f $lista), [Windows.Forms.ToolTipIcon]::Warning)
} elseif ($hotkeyAltGr.Count -gt 0) {
    # Ctrl+Alt es AltGr en los teclados en espanol: un atajo que escribe un
    # caracter no se activa, para no quitarselo al usuario.
    $lista = ($hotkeyAltGr | ForEach-Object { '{0} ({1})' -f $_.Text, $_.Writes }) -join ', '
    $script:tray.ShowBalloonTip(8000, 'Yomika-Voice', ((T 'Estos atajos escriben un caracter con AltGr en tu teclado y no se activaron: {0}. Cambialos en los ajustes.') -f $lista), [Windows.Forms.ToolTipIcon]::Warning)
}

# --------------------------------------------------------------------------
# Aviso de versiones nuevas (ajuste UpdateCheck). Una consulta a GitHub al dia y
# al abrir Yomika-Voice, en otro hilo para no frenar la ventana. Solo avisa con un
# globo en la bandeja: el instalador se descarga y se abre desde los ajustes,
# con confirmacion. Si la consulta falla (sin internet), se reintenta en una hora.
# --------------------------------------------------------------------------
$script:estadoActualizaciones = Read-UpdateState -Path $paths.UpdateStateFile
$script:revisionActual = $null
$script:avisoActualizacion = $false
$script:proximaRevision = [DateTime]::UtcNow.AddSeconds(45)
# Con "Actualizar solo" se busca cada vez que se abre Yomika-Voice; solo con el
# aviso, una vez al dia.
if (-not [bool]$settings.UpdateAuto -and -not (Test-UpdateCheckDue -LastCheckUtc $script:estadoActualizaciones.LastCheckUtc -NowUtc ([DateTime]::UtcNow))) {
    $script:proximaRevision = ([datetime]$script:estadoActualizaciones.LastCheckUtc).AddHours(24)
}

# Una estrella en GitHub, ofrecida una sola vez despues de un uso minimo
# (lib\ReadAloud.Update.ps1, runtime\apoyo.json). El clic abre la pagina del
# repositorio; no se envia nada.
$script:apoyo = Read-SupportState -Path $paths.SupportStateFile
$script:apoyoPendiente = $false

function Register-SupportUse {
    # Cada lectura o traduccion cuenta. Cuando toca, el aviso espera a que no
    # suene nada (Step-SupportPrompt).
    if ([bool]$script:apoyo.Shown) { return }
    try {
        [void](Add-SupportUse -State $script:apoyo)
        Write-SupportState -Path $paths.SupportStateFile -State $script:apoyo
    } catch { }
    if (Test-SupportPromptDue -State $script:apoyo) { $script:apoyoPendiente = $true }
}

function Step-SupportPrompt {
    # En el pulso: con el aviso pendiente y sin nada sonando, el globo de la
    # bandeja, una sola vez.
    if (-not $script:apoyoPendiente -or $state.IsPlaying -or $null -eq $script:tray) { return }
    $script:apoyoPendiente = $false
    $script:apoyo.Shown = $true
    try { Write-SupportState -Path $paths.SupportStateFile -State $script:apoyo } catch { }
    $script:ultimoGlobo = 'apoyo'
    Write-DaemonLog ('Apoyo: se ofrece una estrella en GitHub, una sola vez ({0} lecturas en {1} dias).' -f $script:apoyo.Uses, @($script:apoyo.Days).Count)
    $texto = T ([string][char]0xBF + 'Te sirve Yomika-Voice? Si quieres apoyarlo, haz clic aqu' + [char]0xED + ' y dale una estrella en GitHub. Este aviso no vuelve a salir.')
    try { $script:tray.ShowBalloonTip(15000, 'Yomika-Voice', $texto, [Windows.Forms.ToolTipIcon]::Info) } catch { }
}

function Step-UpdateCheck {
    # Se llama en cada pulso: arranca la consulta cuando toca y recoge su
    # resultado. Con "Actualizar solo" (UpdateAuto, 1.5.4) una version nueva
    # se prepara y se instala sola (Start-AutoUpdate); si no, con el aviso
    # (UpdateCheck), un globo en la bandeja.
    if ($null -eq $script:revisionActual) {
        if (-not ([bool]$settings.UpdateAuto -or [bool]$settings.UpdateCheck)) { return }
        if ($null -ne $script:autoActualizacion) { return }
        if ([DateTime]::UtcNow -lt $script:proximaRevision) { return }
        $ps = [powershell]::Create()
        [void]$ps.AddScript({ param($lib) . $lib; try { Get-LatestRelease } catch { $null } }).AddArgument((Join-Path $PSScriptRoot 'lib\ReadAloud.Update.ps1'))
        $script:revisionActual = @{ PS = $ps; Handle = $ps.BeginInvoke() }
        return
    }
    if (-not $script:revisionActual.Handle.IsCompleted) { return }

    $release = $null
    try { $release = @($script:revisionActual.PS.EndInvoke($script:revisionActual.Handle))[0] } catch { }
    try { $script:revisionActual.PS.Dispose() } catch { }
    $script:revisionActual = $null

    if ($null -eq $release -or -not $release.tag_name) {
        $script:proximaRevision = [DateTime]::UtcNow.AddHours(1)
        return
    }

    $script:estadoActualizaciones.LastCheckUtc = [DateTime]::UtcNow
    $script:proximaRevision = [DateTime]::UtcNow.AddHours(24)
    $actual = Get-ReadAloudVersion -Root $paths.Root
    if (Test-NewerVersion -Current $actual -Latest $release.tag_name) {
        # Con el instalador, si ya se intento instalar esta version las veces
        # del tope y se sigue en la anterior, no se insiste: se avisa.
        $autoPermitida = ((Get-AutoUpdateKind -Root $paths.Root) -eq 'git') -or (Test-AutoInstallAllowed -State $script:estadoActualizaciones -Version ([string]$release.tag_name) -VcRuntime (Test-VcRuntime))
        if ([bool]$settings.UpdateAuto -and -not $autoPermitida) {
            Write-DaemonLog $(if (Test-VcRuntime) { 'Actualizar solo: la {0} ya se intento instalar {1} veces y sigue la {2}; solo se avisa.' -f $release.tag_name, $script:estadoActualizaciones.AutoAttempts, $actual }
                else { 'Actualizar solo: falta Visual C++ y sin ventanas no se puede pedir permiso para instalarlo; de la {0} solo se avisa.' -f $release.tag_name })
        }
        if ([bool]$settings.UpdateAuto -and $autoPermitida) {
            Start-AutoUpdate -Release $release
        } elseif ($script:estadoActualizaciones.NotifiedVersion -ne $release.tag_name) {
            $script:estadoActualizaciones.NotifiedVersion = [string]$release.tag_name
            $script:avisoActualizacion = $true
            $script:ultimoGlobo = ''
            Write-DaemonLog ('Hay una version nueva: {0} (esta es la {1}).' -f $release.tag_name, $actual)
            $script:tray.ShowBalloonTip(15000, 'Yomika-Voice', ((T 'Hay una version nueva de Yomika-Voice: {0}. Haz clic para verla e instalarla.') -f $release.tag_name), [Windows.Forms.ToolTipIcon]::Info)
        }
    }
    Write-UpdateState -Path $paths.UpdateStateFile -State $script:estadoActualizaciones
}

# --------------------------------------------------------------------------
# Actualizar solo (UpdateAuto, 1.5.4). Se prepara en otro hilo (bajar y
# comprobar el instalador, o poner al dia la copia de git) y se aplica en el
# pulso cuando no suena nada, no hay una traduccion a medias, los ajustes
# estan cerrados y paso un minuto desde lo ultimo que sono. Con el
# instalador, Yomika-Voice se cierra (el instalador lo cierra) y el instalador
# lo vuelve a abrir; con git, se reinicia.
# --------------------------------------------------------------------------
$script:autoActualizacion = $null
$script:ultimaActividad = [DateTime]::UtcNow

function Start-AutoUpdate {
    # Prepara la version nueva en otro hilo. Tambien la usa el boton
    # "Descargar e instalar" de Ajustes, con -Manual: entonces se aplica en
    # cuanto esta lista. Si ya se estaba preparando sola, pasa a ser esa.
    param($Release, [switch]$Manual)

    if ($null -ne $script:autoActualizacion) {
        if ($Manual) { $script:autoActualizacion.Manual = $true }
        return
    }
    $tipo = Get-AutoUpdateKind -Root $paths.Root
    $version = [string]$Release.tag_name
    $ps = [powershell]::Create()
    if ($tipo -eq 'git') {
        [void]$ps.AddScript({ param($lib, $raiz) . $lib; try { Update-GitCheckout -Root $raiz } catch { @{ Ok = $false; Changed = $false; Message = $_.Exception.Message } } }).AddArgument((Join-Path $PSScriptRoot 'lib\ReadAloud.Update.ps1')).AddArgument($paths.Root)
    } else {
        $asset = Select-InstallerAsset -Release $Release
        if ($null -eq $asset) {
            Write-DaemonLog ('Actualizar solo: la {0} no tiene instalador; se reintenta en 6 h.' -f $version)
            if ($Manual) { Set-ActualizarNota ((T 'No se pudo actualizar: ') + $version) }
            $script:proximaRevision = [DateTime]::UtcNow.AddHours(6)
            $ps.Dispose()
            return
        }
        [void]$ps.AddScript({ param($lib, $a) . $lib; try { @{ Ok = $true; Path = (Save-ReleaseInstaller -Asset $a) } } catch { @{ Ok = $false; Message = $_.Exception.Message } } }).AddArgument((Join-Path $PSScriptRoot 'lib\ReadAloud.Update.ps1')).AddArgument($asset)
    }
    $script:autoActualizacion = @{ Kind = $tipo; Version = $version; PS = $ps; Handle = $ps.BeginInvoke(); Ready = $false; Result = $null; Manual = [bool]$Manual }
    Write-DaemonLog ('Actualizar solo: hay una version nueva ({0}); se prepara ({1}).' -f $version, $(if ($tipo -eq 'git') { 'git pull' } else { 'instalador' }))
}

function Set-ActualizacionPedida {
    # Anota que la actualizacion se pidio a mano: al volver, Yomika-Voice abre
    # Acerca de con la version nueva, para que se vea que funciono.
    $script:estadoActualizaciones.ShowAbout = $true
    Write-UpdateState -Path $paths.UpdateStateFile -State $script:estadoActualizaciones
}

function Step-AutoUpdate {
    # En cada pulso: recoge lo preparado y, cuando se puede, lo aplica.
    # Una pausa conserva la sesion. No reiniciar el lector tras 60 s en pausa.
    $lecturaPendiente = !$state.Finished -and ($state.Chunks.Count -gt 0 -or $null -ne $state.Translation)
    if ($state.IsPlaying -or $lecturaPendiente) { $script:ultimaActividad = [DateTime]::UtcNow }
    $u = $script:autoActualizacion
    if ($null -eq $u) { return }

    if (-not $u.Ready) {
        if (-not $u.Handle.IsCompleted) { return }
        $r = $null
        try { $r = @($u.PS.EndInvoke($u.Handle))[0] } catch { $r = @{ Ok = $false; Message = $_.Exception.Message } }
        try { $u.PS.Dispose() } catch { }
        if ($null -eq $r -or -not $r.Ok) {
            Write-DaemonLog ('Actualizar solo: no se pudo preparar la {0} ({1}); se reintenta en 6 h.' -f $u.Version, $(if ($r) { $r.Message } else { 'sin respuesta' }))
            if ($u.Manual) { Set-ActualizarNota ((T 'No se pudo actualizar: ') + $(if ($r) { $r.Message })) }
            $script:autoActualizacion = $null
            $script:proximaRevision = [DateTime]::UtcNow.AddHours(6)
            return
        }
        if ($u.Kind -eq 'git' -and -not $r.Changed) {
            Write-DaemonLog ('Actualizar solo: la copia de git {0}.' -f $r.Message)
            if ($u.Manual) { Set-ActualizarNotaAlDia -Version (Get-ReadAloudVersion -Root $paths.Root) }
            $script:autoActualizacion = $null
            return
        }
        $u.Result = $r
        $u.Ready = $true
        Write-DaemonLog ('Actualizar solo: la {0} esta lista; se aplica {1}.' -f $u.Version, $(if ($u.Manual) { 'ya' } else { 'cuando no suene nada' }))
    }

    $traduciendo = ($null -ne $state.Translation) -and (-not $state.Translation.Done)
    $ajustesAbiertos = $false
    try { $ajustesAbiertos = [bool]$ajustesVentana.IsVisible } catch { }
    $inactivo = ([DateTime]::UtcNow - $script:ultimaActividad).TotalSeconds
    if (-not (Test-ReadyToApplyUpdate -IsPlaying ($state.IsPlaying -or $lecturaPendiente) -TranslationBusy $traduciendo -SettingsOpen ($ajustesAbiertos -or $null -ne $script:idiomaEnMarcha) -IdleSeconds $inactivo -Manual ([bool]$u.Manual) -Installing ($null -ne $script:idiomaEnMarcha))) { return }

    $script:autoActualizacion = $null
    if ($u.Manual) { Set-ActualizacionPedida }
    if ($u.Kind -eq 'git') {
        Restart-Lector -Motivo ('la actualizacion automatica a la {0} (git)' -f $u.Version)
        return
    }
    Write-DaemonLog ('Actualizar solo: se instala la {0} sin ventanas; el instalador cierra Yomika-Voice y lo vuelve a abrir.' -f $u.Version)
    try { $script:tray.ShowBalloonTip(8000, 'Yomika-Voice', ((T ('Yomika-Voice se actualiza a la {0}: se cierra y vuelve a abrirse solo en un minuto.')) -f $u.Version), [Windows.Forms.ToolTipIcon]::Info) } catch { }
    try {
        Save-PlayerState
        Add-AutoInstallAttempt -State $script:estadoActualizaciones -Version $u.Version
        Write-UpdateState -Path $paths.UpdateStateFile -State $script:estadoActualizaciones -Required
        Start-Process -FilePath ([string]$u.Result.Path) -ArgumentList (Get-SilentInstallArguments)
    } catch {
        Write-DaemonLog ('Actualizar solo: no se pudo abrir el instalador ({0}).' -f $_.Exception.Message)
        $script:proximaRevision = [DateTime]::UtcNow.AddHours(6)
    }
}

# Tras una actualizacion (sola o a mano), un globo con la version nueva, una
# vez.
$versionActual = Get-ReadAloudVersion -Root $paths.Root
if ($script:estadoActualizaciones.LastRunVersion -and $script:estadoActualizaciones.LastRunVersion -ne $versionActual) {
    Write-DaemonLog ('Yomika-Voice se actualizo: {0} -> {1}.' -f $script:estadoActualizaciones.LastRunVersion, $versionActual)
    try { $script:tray.ShowBalloonTip(10000, 'Yomika-Voice', ((T ('Yomika-Voice se actualiz' + [char]0xF3 + ' a la {0}. Las novedades, en GitHub.')) -f $versionActual), [Windows.Forms.ToolTipIcon]::Info) } catch { }
}
if ($script:estadoActualizaciones.ShowAbout) {
    $script:estadoActualizaciones.ShowAbout = $false
    $seActualizo = $script:estadoActualizaciones.LastRunVersion -ne $versionActual
    Write-UpdateState -Path $paths.UpdateStateFile -State $script:estadoActualizaciones
    if ($seActualizo) {
        [void]$window.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::ApplicationIdle, [Action]{
            Set-ActualizarNotaAlDia -Version $versionActual -Nueva
            Show-SettingsWindow -Mostrar -Pagina 'acerca'
        })
    }
}
if ($script:estadoActualizaciones.LastRunVersion -ne $versionActual) {
    $script:estadoActualizaciones.LastRunVersion = $versionActual
    Write-UpdateState -Path $paths.UpdateStateFile -State $script:estadoActualizaciones
}
$timer.Start()

# --------------------------------------------------------------------------
# Calentamiento: obliga a cargar los modelos ahora, para que la primera lectura
# real no pague la espera.
# --------------------------------------------------------------------------
function Start-Warmup {
    $warmIndex = 0
    foreach ($lang in @($models.Keys)) {
        # En ahorro, Qwen espera a la primera lectura: calentarlo aqui seria
        # cargarlo igual.
        if ($script:ahorro -and $engines[$lang] -eq 'qwen') { continue }
        $sync.SynthJobs.Enqueue(@{
            Generation = $sync.Generation
            Index      = -1 - $warmIndex
            Lang       = $lang
            Text       = 'Listo.'
            Wav        = (Join-Path $paths.TmpDir ('warmup_{0}.wav' -f $lang))
        })
        $warmIndex++
    }
    [void]$sync.SynthSignal.Set()
}

if (-not $NoWarmup) { Start-Warmup }

Write-DaemonLog 'Proceso residente listo.'

$salidaLimpia = $false
try {
    [Windows.Threading.Dispatcher]::Run()
    $salidaLimpia = $true
} finally {
    $sync.Stopping = $true
    [void]$sync.SynthSignal.Set()
    [void]$sync.TranslateSignal.Set()
    [void]$sync.PipeStop.Set()

    try { Write-PendingEventLog } catch { }
    Save-PlayerState

    # El hilo de traduccion cierra sus traductores al salir del bucle; lo que
    # siga abierto (si no alcanzo) se cierra aqui.
    $limite = (Get-Date).AddSeconds(4)
    while ((Get-Date) -lt $limite -and $sync.TranslatorProcesses.Count -gt 0) { Start-Sleep -Milliseconds 100 }
    foreach ($p in @($sync.TranslatorProcesses.Values)) {
        try { if (-not $p.HasExited) { $p.Kill() } } catch { }
    }

    try { Unregister-ReadAloudHotkeys -Handle $hotkeyHandle -Report $script:hotkeyReport } catch { }
    try { $script:tray.Visible = $false; $script:tray.Dispose() } catch { }
    foreach ($p in @($script:pcmPlayers)) { if ($p) { try { $p.Dispose() } catch { } } }

    # Cada hilo termina su vuelta y sale. Al que no pare a tiempo no se le
    # espera mas: antes, Dispose() del hilo de la tuberia no volvia nunca y
    # el proceso quedaba vivo con el mutex, sin dejar arrancar otro lector.
    # Un error aqui no debe saltarse lo de abajo (el mutex y la salida).
    # ToArray() y no @($runspaces): @() de un List[object] como argumento
    # falla con "Argument types do not match".
    $quedanHilos = $false
    try {
        $siguen = @(Stop-BackgroundRunspace -Entries $runspaces.ToArray() -TimeoutMs 6000)
        if ($siguen.Count -gt 0) {
            $quedanHilos = $true
            Write-DaemonLog ('Al salir, estos hilos no terminaron a tiempo y se cortan: {0}.' -f ($siguen -join ', '))
            # El hilo de voz cierra la voz propia al salir de su bucle; si no
            # llego a hacerlo, se cierra aqui.
            try { if ($sync.QwenProcess -and -not $sync.QwenProcess.HasExited) { $sync.QwenProcess.Kill() } } catch { }
        }
    } catch {
        $quedanHilos = $true
        Write-DaemonLog ('Al salir, no se pudieron cerrar los hilos: {0}' -f $_.Exception.Message)
    }
    # La consulta de versiones o la descarga de "Actualizar solo", si iban a
    # medias, tambien mantendrian vivo el proceso.
    foreach ($tarea in @($script:revisionActual, $script:autoActualizacion)) {
        if ($tarea -and $tarea.Handle -and -not $tarea.Handle.IsCompleted) { $quedanHilos = $true }
    }

    # Solo manejadores que abrio este proceso. Nunca buscar por nombre.
    foreach ($propio in @($sync.PiperProcesses.Values)) {
        try { if (-not $propio.HasExited) { $propio.Kill() } } catch { Write-Verbose $_.Exception.Message }
    }

    try { $mutex.ReleaseMutex() } catch { }
    $mutex.Dispose()
    Write-DaemonLog 'Proceso residente detenido.'
    # Sin hilos vivos, el proceso termina solo al acabar el script, en un
    # instante. Con alguno vivo no terminaria nunca: se corta aqui, como al
    # reiniciar. Solo entonces, porque [Environment]::Exit tarda unos 2 s mas
    # en Windows PowerShell 5.1.
    if ($quedanHilos) { [Environment]::Exit($(if ($salidaLimpia) { 0 } else { 1 })) }
}
