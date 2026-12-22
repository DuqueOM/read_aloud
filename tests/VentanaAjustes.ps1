#
# VentanaAjustes.ps1
# Carga lib\ReadAloud.Settings.ps1 fuera del lector, para probar la ventana de
# Ajustes sin abrirla: con una carpeta de datos de prueba, sin reproductor, sin
# tuberia y sin registrar ningun atajo. Se carga con punto y deja $aj,
# $ajustesVentana, $settings y $paths como en el lector.
#
#   . .\VentanaAjustes.ps1 -Datos <carpeta> [-Idioma en] [-Tema light]
#
# Las funciones del lector que Ajustes llama quedan anotadas en
# $script:llamadas, para saber que se aplico. Solo ASCII.

param(
    [string]$Datos,
    [string]$Idioma = 'es',
    [string]$Tema = 'dark',
    [string]$Raiz = (Split-Path -Parent $PSScriptRoot)
)

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml, System.Windows.Forms
foreach ($modulo in (Get-ChildItem -LiteralPath (Join-Path $Raiz 'lib') -Filter 'ReadAloud.*.ps1' | Where-Object { $_.Name -ne 'ReadAloud.Settings.ps1' })) { . $modulo.FullName }

$paths = Get-ReadAloudPaths -PiperBaseDir $Datos
$paths.LocalSettingsFile = ''
$paths.DaemonScript = Join-Path $Datos 'ninguno.ps1'
foreach ($carpeta in $paths.RuntimeDir, $paths.VoicesDir) { if (-not (Test-Path -LiteralPath $carpeta)) { [void](New-Item -ItemType Directory -Path $carpeta -Force) } }
$settings = Get-ReadAloudSettings -Paths $paths
Set-UiLanguage $Idioma
$script:paleta = Get-ThemePalette -Mode $Tema -Accent ([string]$settings.Accent)
$languageCatalog = Import-LanguageCatalog -Path (Join-Path $paths.ConfigDir 'idiomas.psd1')
$qwenVoice = Get-QwenVoice -Paths $paths -Settings $settings
$vramGB = 0.0
$engines = @{ es = 'piper'; en = 'piper' }
$synthConfig = @{ Qwen = @{ WaitSeconds = 0 } }
$translateConfig = @{}
$ramTotalMiB = 16384
$procesadores = 8
$state = @{ Translation = $null; IsPlaying = $false; Chunks = @(); Total = 0.0; ReadyDuration = 0.0; Finished = $false; Ahead = (New-ReadAhead) }
$sync = [hashtable]::Synchronized(@{
        AheadFloor = 0; AheadLimit = 2; TranslateStatus = @{}; TranslateJobs = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'
        TranslateSignal = New-Object Threading.ManualResetEventSlim($false); Requests = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]' })
$ui = @{ TextPanel = (New-Object Windows.Controls.Border); BtnSettings = (New-Object Windows.Controls.Button)
         BtnBack = (New-Object Windows.Controls.Button); BtnFwd = (New-Object Windows.Controls.Button) }
$ui.TextPanel.Height = 200
$window = New-Object Windows.Window
$hotkeyHandle = [IntPtr]::Zero
$script:tray = $null
$script:opacidadReposo = 0.9
$script:fuente = 13
$script:panelAlto = 0
$script:barLayout = @{ MinWidth = 400; Width = 600 }
$script:dictAvailable = $false
$script:dictHayPropias = $false
$script:dictCredits = @()
$script:hotkeyReport = @(foreach ($accion in (Get-HotkeyActions).Keys) { @{ Action = $accion; Text = [string](Get-ConfiguredHotkeys $settings)[$accion]; Active = $true; Reason = ''; Writes = '' } })

$script:llamadas = New-Object System.Collections.Generic.List[string]
foreach ($nombreFuncion in 'Write-DaemonLog', 'Update-SynthSettings', 'Save-PlayerState', 'Set-AppTheme', 'Set-PlayerScale', 'Update-BarLayout', 'Set-PlayerPosition',
    'Clear-WordHighlight', 'Update-PinButton', 'Update-TranslateButtons', 'Update-Highlight', 'Set-TextFont', 'Start-AutoUpdate', 'Set-ActualizacionPedida',
    'Enable-SliderTrackDrag', 'Update-SpeechDictionary', 'Start-VoiceSample', 'Register-ReadAloudHotkeys', 'Unregister-ReadAloudHotkeys') {
    Set-Item -Path "function:$nombreFuncion" -Value ([scriptblock]::Create("`$script:llamadas.Add('$nombreFuncion' + ' ' + (`$args -join ' '))"))
}
Update-ProfilePolicy
function Get-AnkiFilePath { return 'C:\Estudio\palabras_anki.csv' }

. (Join-Path $Raiz 'lib\ReadAloud.Settings.ps1')

# Lo que reiniciaria el lector, solo se anota: el de verdad cierra este proceso
# y arranca otro lector. Sin "script:": en Pester, lo que se carga con punto
# queda en el bloque BeforeAll y taparia a esta.
function Restart-Lector { param([string]$Motivo = 'los ajustes') $script:llamadas.Add("Restart-Lector $Motivo") }
if ((Get-Command Restart-Lector).Definition -match 'Start-Process') { throw 'VentanaAjustes.ps1: Restart-Lector sigue siendo el de verdad' }
