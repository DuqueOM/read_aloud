#
# ReadAloud.Core.ps1
# Rutas, ajustes, utilidades de audio y comunicacion con el proceso residente.

function Get-ReadAloudRoot {
    # lib\ esta siempre un nivel debajo de la raiz del repositorio.
    return (Split-Path -Parent $PSScriptRoot)
}

function Get-ReadAloudPaths {
    param([string]$PiperBaseDir = '')

    $root = Get-ReadAloudRoot

    if ([string]::IsNullOrWhiteSpace($PiperBaseDir)) {
        $PiperBaseDir = Join-Path $root 'read_aloud_piper'
    }

    $piperDir = Join-Path $PiperBaseDir 'bin\piper'
    $voicesDir = Join-Path $PiperBaseDir 'voices'
    $runtimeDir = Join-Path $PiperBaseDir 'runtime'

    return @{
        Root        = $root
        LibDir      = Join-Path $root 'lib'
        ConfigDir   = Join-Path $root 'config'
        BaseDir     = $PiperBaseDir
        PiperDir    = $piperDir
        PiperExe    = Join-Path $piperDir 'piper.exe'
        EspeakData  = Join-Path $piperDir 'espeak-ng-data'
        VoicesDir   = $voicesDir
        RuntimeDir  = $runtimeDir
        TmpDir      = Join-Path $PiperBaseDir 'tmp'
        AudioCacheDir = Join-Path $PiperBaseDir 'tmp\cache'
        # Los traductores (ADR 0016), fuera del repositorio: translateLocally
        # con sus modelos, llama-server y los GGUF.
        TranslateDir = Join-Path $PiperBaseDir 'traduccion'
        # El diccionario del panel (ADR 0017): WordNet, WikDict y el indice
        # inverso, segun config\idiomas.psd1.
        DictionaryDir = Join-Path $PiperBaseDir 'diccionario'
        AnchorDir   = Join-Path $PiperBaseDir 'anclas'
        # La voz Kokoro (ADR 0020), si el equipo puede con ella.
        KokoroDir   = Join-Path $PiperBaseDir 'kokoro'
        LlamaLog    = Join-Path $runtimeDir 'llama.log'
        LogFile     = Join-Path $runtimeDir 'daemon.log'
        StateFile   = Join-Path $runtimeDir 'player.json'
        UserSettingsFile = Join-Path $runtimeDir 'ajustes.json'
        # Cuanto tarda cada voz de Piper en este equipo (lib\ReadAloud.Voices.ps1).
        VoiceSpeedFile = Join-Path $runtimeDir 'voces_equipo.json'
        TermsFile   = Join-Path $root 'config\terms_es.tsv'
        TermsFileEn = Join-Path $root 'config\terms_en.tsv'
        UserTermsFileEs = Join-Path $runtimeDir 'terminos_usuario_es.tsv'
        UpdateStateFile = Join-Path $runtimeDir 'actualizaciones.json'
        # El uso minimo para ofrecer una estrella en GitHub, una vez.
        SupportStateFile = Join-Path $runtimeDir 'apoyo.json'
        UserTermsFileEn = Join-Path $runtimeDir 'terminos_usuario_en.tsv'
        SettingsFile= Join-Path $root 'config\settings.psd1'
        LocalSettingsFile = Join-Path $root 'config\settings.local.psd1'
        DaemonScript= Join-Path $root 'read_aloud_daemon.ps1'
        PipeName    = 'read_aloud_pipe'
    }
}

function Get-ReadAloudSettings {
    # Los ajustes viven en config\settings.psd1 para que se puedan cambiar sin
    # tocar el codigo. Si el archivo falta o esta roto, se usan los valores por
    # defecto: el lector nunca debe quedarse mudo por un error de configuracion.
    param(
        [hashtable]$Paths,
        # Lista donde se anotan los atajos viejos que se cambiaron (para el registro).
        [System.Collections.IList]$Migrados
    )

    # Las voces de Piper van por idioma (ADR 0018): Voices = @{ es = ...;
    # en = ...; fr = ... }. Se leen tambien VoiceEs y VoiceEn, los nombres de
    # la 1.5 (Merge-VoiceLayer), y al final quedan iguales a Voices.es y
    # Voices.en para el codigo que todavia los usa.
    $voces = @{ es = 'es_MX-claude-high'; en = 'en_US-lessac-high' }

    $defaults = @{
        VoiceEs             = 'es_MX-claude-high'
        VoiceEn             = 'en_US-lessac-high'
        # Los idiomas instalados y activos (codigos ISO 639-1); el espanol
        # siempre. MainLanguage: al que se traduce y en el que el diccionario
        # da la traduccion; 'auto' es el de la aplicacion (Language).
        # SecondLanguage: al que se traduce un texto que ya esta en el
        # principal; 'auto' es el ingles, o el espanol si el principal es el
        # ingles (lib\ReadAloud.Languages.ps1).
        Languages           = @('es', 'en')
        MainLanguage        = 'auto'
        SecondLanguage      = 'auto'
        # Por idioma (lib\ReadAloud.VoiceModels.ps1): el motor de los que no son
        # es ni en, la voz de Qwen elegida y el nombre puesto a cada voz. Sin
        # estar aqui, lo guardado en ajustes.json no se vuelve a leer.
        Engines             = @{}
        QwenVoices          = @{}
        VoiceNames          = @{}
        LengthScale         = 1.06
        SentenceSilence     = 0.36
        NoiseScale          = 0.667
        NoiseW              = 0.8
        MinChunkChars       = 25
        FirstChunkChars     = 70
        MaxChunkChars       = 180
        FallbackLanguage    = 'es'
        ShowPlayer          = $true
        PlayerAutoClose     = $true
        PlayerAutoCloseTranslation = $false
        PlayerOpacity       = 0.8
        Language            = 'auto'
        ContinuousAudio     = $true
        UpdateCheck         = $true
        Theme               = 'system'
        Accent              = 'yomika'
        SkipSeconds         = 10
        HotkeyRead          = 'Ctrl+Alt+V'
        HotkeyStop          = 'Ctrl+Alt+X'
        HotkeyToggle        = 'Ctrl+Alt+P'
        HotkeyBack          = 'Ctrl+Alt+,'
        HotkeyForward       = 'Ctrl+Alt+.'
        HotkeyFaster        = 'Ctrl+Alt+R'
        HotkeySlower        = 'Ctrl+Alt+L'
        HotkeyTranslate     = 'Ctrl+Alt+T'
        PauseParagraph      = 0.35
        PauseBeforeHeading  = 0.55
        PauseAfterHeading   = 0.30
        PauseTableRow       = 0.18
        MaxTmpAgeHours      = 6
        EngineEs            = 'auto'
        EngineEn            = 'auto'
        BasicVoice          = 'auto'
        QwenWorkDir         = ''
        QwenBatch           = 4
        QwenBatchChars      = 320
        QwenBlocks          = $true
        QwenIdleMinutes     = 0
        QwenLoadWaitSeconds = 6
        QwenMinVramGB       = 7
        QwenReopen          = $true
        QwenReopenFreeGB    = 6
        QwenMinFreeRamMB    = 2400
        DeviceProfile       = 'auto'
        ReadAhead           = 'auto'
        Performance         = 'rapido'
        SaverIdleMinutes    = 5
        PlayerScale         = 1.0
        AudioCacheMinutes   = 10
        AudioCacheMB        = 300
        Translate           = $true
        TranslateQuality    = 'auto'
        TranslateReview     = 'A2'
        TranslateReviewSound = $false
        TranslateGlossary = @()
        TranslatePriority   = 'auto'
        TranslateAutoReturn = $true
        TranslateReturnMinutes = 15
        TranslatePractice   = $false
        TranslateSubtitles  = $false
        DictionaryPanel     = $true
        DictionaryAnkiFile  = ''
        DictionaryShow      = 'both'
        DictionaryOwnLanguage = $true
        TranslateModel      = ''
        TranslateDevice     = 'auto'
        TranslateIdleMinutes = 10
        TextFontSize        = 13
        PanelOnShow         = 'recordar'
        HighlightWord       = $true
        ReadTables          = $false
        TranslateMarkOther  = 'always'
        UpdateAuto          = $true
        # Registro de eventos (runtime\eventos_AAAA-MM.jsonl): si se escribe,
        # si guarda las palabras de lo que se lee y cuantos meses se conservan.
        EventLog            = $true
        EventLogText        = $false
        EventLogMonths      = 12
    }

    # Los atajos de fabrica, antes de que las capas los cambien, y los que quedan
    # tal como los trae settings.psd1 (Update-OldFactoryHotkeys).
    $fabrica = @{}
    foreach ($key in @($defaults.Keys)) {
        if ($key -like 'Hotkey*') { $fabrica[$key] = $defaults[$key] }
    }
    $deSettings = @{}

    # settings.local.psd1, ignorado por Git, lleva lo que es de este equipo (la
    # carpeta de la voz propia, por ejemplo) y manda sobre settings.psd1.
    foreach ($archivo in @($Paths.SettingsFile, $Paths.LocalSettingsFile)) {
        if (-not $archivo -or -not (Test-Path -LiteralPath $archivo)) { continue }
        try {
            $loaded = Read-PowerShellDataFile -Path $archivo
            Merge-VoiceLayer -Voices $voces -Layer $loaded
            foreach ($key in @($loaded.Keys)) {
                if ($key -eq 'Voices') { continue }
                $defaults[$key] = $loaded[$key]
                if ($archivo -eq $Paths.SettingsFile) { $deSettings[$key] = $true } else { $deSettings.Remove($key) }
            }
        } catch {
            Write-Warning "No pude leer $(Split-Path -Leaf $archivo); uso los valores anteriores. $($_.Exception.Message)"
        }
    }

    # Lo que se cambia en el panel de ajustes del reproductor manda sobre
    # settings.psd1. Solo se aceptan claves conocidas: un archivo editado a mano
    # con un error no debe meter valores raros.
    $usuario = Get-UserSettings -Paths $Paths
    Merge-VoiceLayer -Voices $voces -Layer $usuario
    foreach ($key in @($usuario.Keys)) {
        if ($key -eq 'Voices') { continue }
        if ($defaults.ContainsKey($key)) {
            $defaults[$key] = $usuario[$key]
            $deSettings.Remove($key)
        }
    }

    $cambiados = @(Update-OldFactoryHotkeys -Settings $defaults -FromFile @($deSettings.Keys) -Factory $fabrica)
    if ($null -ne $Migrados) {
        foreach ($linea in $cambiados) { [void]$Migrados.Add($linea) }
    }

    if ($defaults.TranslateReview -isnot [string] -or $defaults.TranslateReview -notin 'A1','A2','B') {
        $defaults.TranslateReview = 'A2'
    }
    if ($defaults.TranslateReviewSound -isnot [bool]) { $defaults.TranslateReviewSound = $false }
    $defaults.Voices = $voces
    $defaults.VoiceEs = [string]$voces['es']
    $defaults.VoiceEn = [string]$voces['en']
    $defaults.Languages = @(ConvertTo-LanguageList -Value $defaults.Languages)
    foreach ($clave in @('MainLanguage', 'SecondLanguage')) {
        $v = ([string]$defaults[$clave]).Trim().ToLowerInvariant()
        if (-not (Test-LanguageCode -Code $v)) { $v = 'auto' }
        $defaults[$clave] = $v
    }

    # El modo practica de la 1.4 pasa a ser el modo subtitulos: quien lo tenia
    # activo lo sigue teniendo, salvo que ya haya elegido el modo nuevo.
    if ([bool]$defaults.TranslatePractice -and -not $usuario.ContainsKey('TranslateSubtitles')) {
        $defaults.TranslateSubtitles = $true
    }

    return $defaults
}

function Test-LanguageCode {
    # Un codigo de idioma de dos letras (ISO 639-1), en minusculas.
    param([string]$Code)
    return ([string]$Code) -cmatch '^[a-z]{2}$'
}

function ConvertTo-LanguageList {
    # El ajuste Languages, venga como venga ('es,en,fr', @('es', 'en'), un
    # arreglo de JSON o nada): los codigos validos, en minusculas, sin
    # repetir y en el orden dado, con el espanol primero siempre.
    param($Value)

    $lista = New-Object System.Collections.Generic.List[string]
    $lista.Add('es')
    $piezas = foreach ($v in @($Value)) { if ($null -ne $v) { ([string]$v) -split '[,;\s]+' } }
    foreach ($p in $piezas) {
        $c = ([string]$p).Trim().ToLowerInvariant()
        if ((Test-LanguageCode -Code $c) -and -not $lista.Contains($c)) { $lista.Add($c) }
    }
    return $lista.ToArray()
}

function ConvertTo-PlainHashtable {
    # Un hashtable, o un objeto de ConvertFrom-Json (ajustes.json), como un
    # hashtable de un nivel. Cualquier otra cosa da uno vacio.
    param($Value)

    $h = @{}
    if ($null -eq $Value) { return $h }
    if ($Value -is [Collections.IDictionary]) {
        foreach ($k in @($Value.psbase.Keys)) { $h[[string]$k] = $Value[$k] }
    } elseif ($Value -is [Management.Automation.PSCustomObject]) {
        foreach ($p in $Value.PSObject.Properties) { $h[$p.Name] = $p.Value }
    }
    return $h
}

function Test-VoiceName {
    # Un nombre de voz de Piper que se puede usar como nombre de archivo:
    # sin carpetas ni caracteres raros (es_MX-claude-high, fr_FR-siwis-medium).
    param([string]$Name)
    return ([string]$Name) -match '^[A-Za-z0-9][A-Za-z0-9_.\-]*$' -and ([string]$Name) -notmatch '\.\.'
}

function Merge-VoiceLayer {
    # Pone las voces de una capa de ajustes (settings.psd1, settings.local.psd1
    # o ajustes.json) encima de Voices. Primero los nombres de la 1.5
    # (VoiceEs, VoiceEn); despues Voices de la misma capa, que manda sobre
    # ellos. La capa que se aplica despues manda sobre las anteriores: asi
    # una VoiceEn guardada por la 1.5 en ajustes.json (la voz mas rapida)
    # sigue mandando sobre el Voices de fabrica de settings.psd1.
    param([hashtable]$Voices, $Layer)

    $capa = ConvertTo-PlainHashtable -Value $Layer
    foreach ($par in @(@('VoiceEs', 'es'), @('VoiceEn', 'en'))) {
        if ($capa.ContainsKey($par[0]) -and (Test-VoiceName -Name ([string]$capa[$par[0]]))) {
            $Voices[$par[1]] = [string]$capa[$par[0]]
        }
    }
    if ($capa.ContainsKey('Voices')) {
        $v = ConvertTo-PlainHashtable -Value $capa['Voices']
        foreach ($k in @($v.Keys)) {
            $codigo = ([string]$k).ToLowerInvariant()
            if ((Test-LanguageCode -Code $codigo) -and (Test-VoiceName -Name ([string]$v[$k]))) { $Voices[$codigo] = [string]$v[$k] }
        }
    }
}

function Get-LanguageVoiceName {
    # La voz de Piper de un idioma: la de Voices; si no, VoiceEs o VoiceEn
    # (unos ajustes armados a mano, en las pruebas); si no, Default (la del
    # catalogo, config\idiomas.psd1). '' si no hay.
    param([hashtable]$Settings, [string]$Lang, [string]$Default = '')

    $lang = ([string]$Lang).ToLowerInvariant()
    $voces = ConvertTo-PlainHashtable -Value $Settings['Voices']
    if ($voces.ContainsKey($lang) -and [string]$voces[$lang]) { return [string]$voces[$lang] }
    if ($lang -eq 'es' -and [string]$Settings['VoiceEs']) { return [string]$Settings['VoiceEs'] }
    if ($lang -eq 'en' -and [string]$Settings['VoiceEn']) { return [string]$Settings['VoiceEn'] }
    return $Default
}

function Get-UserVoiceUpdate {
    # Lo que se guarda en ajustes.json para elegir la voz de un idioma: el
    # Voices que ya tenia el archivo, con esta voz. Las voces de los otros
    # idiomas no se tocan (las de fabrica siguen siendo de fabrica).
    param([hashtable]$UserSettings, [string]$Lang, [string]$Voice)

    $voces = ConvertTo-PlainHashtable -Value $UserSettings['Voices']
    $voces[([string]$Lang).ToLowerInvariant()] = $Voice
    return $voces
}

function Set-SettingsVoice {
    # Cambia la voz de un idioma en unos ajustes ya cargados (en memoria):
    # Voices y, para es y en, VoiceEs o VoiceEn, que quedan iguales.
    param([hashtable]$Settings, [string]$Lang, [string]$Voice)

    $lang = ([string]$Lang).ToLowerInvariant()
    if (-not ($Settings['Voices'] -is [hashtable])) { $Settings['Voices'] = ConvertTo-PlainHashtable -Value $Settings['Voices'] }
    $Settings['Voices'][$lang] = $Voice
    if ($lang -eq 'es') { $Settings['VoiceEs'] = $Voice }
    if ($lang -eq 'en') { $Settings['VoiceEn'] = $Voice }
}

function Save-UserVoice {
    # Guarda en ajustes.json la voz de un idioma: en Voices y, para es y en,
    # tambien con el nombre de la 1.5 (VoiceEs, VoiceEn) y el mismo valor,
    # para que una version anterior la siga leyendo. Con -Settings cambia
    # tambien los ajustes en memoria.
    param([hashtable]$Paths, [string]$Lang, [string]$Voice, [hashtable]$Settings = $null)

    $lang = ([string]$Lang).ToLowerInvariant()
    $usuario = Get-UserSettings -Paths $Paths
    $usuario['Voices'] = Get-UserVoiceUpdate -UserSettings $usuario -Lang $lang -Voice $Voice
    if ($lang -eq 'es') { $usuario['VoiceEs'] = $Voice }
    if ($lang -eq 'en') { $usuario['VoiceEn'] = $Voice }
    $json = ConvertTo-Json -InputObject $usuario
    [IO.File]::WriteAllText($Paths.UserSettingsFile, $json, (New-Object Text.UTF8Encoding($false)))
    if ($null -ne $Settings) { Set-SettingsVoice -Settings $Settings -Lang $lang -Voice $Voice }
}

function Test-UserVoiceChoice {
    # Si la persona eligio en Ajustes la voz de un idioma (ajustes.json):
    # entonces setup.ps1 no la cambia por la mas rapida.
    param([hashtable]$UserSettings, [string]$Lang)

    $lang = ([string]$Lang).ToLowerInvariant()
    if ((ConvertTo-PlainHashtable -Value $UserSettings['Voices']).ContainsKey($lang)) { return $true }
    if ($lang -eq 'es') { return $UserSettings.ContainsKey('VoiceEs') }
    if ($lang -eq 'en') { return $UserSettings.ContainsKey('VoiceEn') }
    return $false
}

function Update-OldFactoryHotkeys {
    # P11 (1.5.10). Los atajos de fabrica de la 1.2.0 a la 1.3.5 (Ctrl+Shift+...)
    # siguen en el settings.psd1 de quien instalo entonces: el instalador no
    # reemplaza ese archivo. Un valor de settings.psd1 igual, letra por letra, al
    # viejo de esa misma tecla pasa al de ahora, sin reescribir el archivo (ADR
    # 0015: perderia sus comentarios). Si el atajo nuevo ya lo usa otra accion,
    # se deja el viejo. $Settings son los ajustes ya mezclados y se cambian aqui;
    # $FromFile, las claves que ninguna capa posterior toco; $Factory, los atajos
    # de fabrica de ahora. Devuelve una linea por cada atajo cambiado.
    param([hashtable]$Settings, [string[]]$FromFile, [hashtable]$Factory)

    $viejos = @{
        HotkeyStop    = 'Ctrl+Shift+Q'
        HotkeyToggle  = 'Ctrl+Shift+Space'
        HotkeyBack    = 'Ctrl+Shift+,'
        HotkeyForward = 'Ctrl+Shift+.'
        HotkeyFaster  = 'Ctrl+Shift+]'
        HotkeySlower  = 'Ctrl+Shift+['
    }
    # Para comparar sin mirar mayusculas ni orden: "Alt+Ctrl+x" es "Ctrl+Alt+X".
    $forma = {
        param($texto)
        $partes = foreach ($p in (([string]$texto) -split '\+')) {
            $p.Trim().ToLowerInvariant() -replace '^(control|ctl)$', 'ctrl' -replace '^(windows|super)$', 'win'
        }
        (@($partes | Where-Object { $_ }) | Sort-Object) -join '+'
    }

    $candidatos = @($FromFile | Where-Object { $viejos.ContainsKey($_) -and ([string]$Settings[$_]) -ceq $viejos[$_] } | Sort-Object)

    $ocupados = @{}
    foreach ($key in @($Settings.Keys)) {
        if ($key -like 'Hotkey*' -and $candidatos -notcontains $key) {
            $f = & $forma $Settings[$key]
            if ($f) { $ocupados[$f] = $true }
        }
    }

    foreach ($key in $candidatos) {
        $nuevo = [string]$Factory[$key]
        if (-not $nuevo -or $ocupados.ContainsKey((& $forma $nuevo))) { continue }
        $viejo = [string]$Settings[$key]
        $Settings[$key] = $nuevo
        '{0}: {1} pasa a {2}' -f ($key -replace '^Hotkey', ''), $viejo, $nuevo
    }
}

function Get-UserSettings {
    # Los ajustes elegidos en el panel del reproductor (runtime\ajustes.json).
    param([hashtable]$Paths)

    $valores = @{}
    if (-not (Test-Path -LiteralPath $Paths.UserSettingsFile)) { return $valores }
    try {
        $json = Get-Content -LiteralPath $Paths.UserSettingsFile -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($p in $json.PSObject.Properties) { $valores[$p.Name] = $p.Value }
    } catch {
        Write-Warning "No pude leer $($Paths.UserSettingsFile); lo ignoro. $($_.Exception.Message)"
    }
    return $valores
}

function Invoke-LogRotation {
    # Si el registro pasa de $MaxBytes, se guarda como <nombre>.1 (reemplazando
    # al anterior) y se empieza uno nuevo: ocupa como mucho el doble y no crece
    # sin fin. Se llama al arrancar, cuando nadie mas lo esta escribiendo.
    param([string]$Path, [long]$MaxBytes = 1048576)

    try {
        if (-not (Test-Path -LiteralPath $Path)) { return $false }
        if ((Get-Item -LiteralPath $Path).Length -le $MaxBytes) { return $false }
        $old = $Path + '.1'
        if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Force }
        Move-Item -LiteralPath $Path -Destination $old -Force
        return $true
    } catch {
        return $false
    }
}

function Add-LogLine {
    # Una linea al final de un registro sin quitarle el archivo a nadie (1.5.10,
    # P23). Add-Content lo abria sin compartir la escritura: si otro hilo del
    # proceso (la traduccion, la sintesis) o quien lo lee con Get-Content -Wait
    # lo tenia abierto en ese instante, la linea se perdia. Aqui se abre con
    # FileShare.ReadWrite y, si aun asi falla, se reintenta una vez a los 30 ms.
    # Nunca lanza: el registro no debe tumbar nada. Devuelve si se escribio.
    param([string]$Path, [string]$Line)

    $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($Line + [Environment]::NewLine)
    for ($intento = 0; $intento -lt 2; $intento++) {
        try {
            $f = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write, [System.IO.FileShare]::ReadWrite)
            try { $f.Write($bytes, 0, $bytes.Length) } finally { $f.Dispose() }
            return $true
        } catch {
            if ($intento -eq 0) { Start-Sleep -Milliseconds 30 }
        }
    }
    return $false
}

function Save-UserSetting {
    # Guarda un ajuste del panel junto a los que ya habia.
    param([hashtable]$Paths, [string]$Name, $Value)

    $valores = Get-UserSettings -Paths $Paths
    $valores[$Name] = $Value
    $json = ConvertTo-Json -InputObject $valores
    [IO.File]::WriteAllText($Paths.UserSettingsFile, $json, (New-Object Text.UTF8Encoding($false)))
}

function Read-PowerShellDataFile {
    # Lee un .psd1 analizando su arbol sintactico en vez de ejecutarlo.
    # No se usa Import-PowerShellDataFile porque ese cmdlet depende de la carga
    # automatica de modulos, y esa carga falla cuando el proceso hereda una
    # ruta de modulos de otra version de PowerShell. Aqui no hay nada que
    # cargar, y el archivo nunca se ejecuta: solo se leen valores literales.
    param([string]$Path)

    $tokens = $null
    $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)

    if ($errors -and $errors.Count -gt 0) {
        throw "El archivo tiene errores de sintaxis en la linea $($errors[0].Extent.StartLineNumber)."
    }

    $hashtableAst = $ast.Find(
        { param($node) $node -is [Management.Automation.Language.HashtableAst] },
        $false)

    if (-not $hashtableAst) {
        throw 'El archivo no contiene una tabla de valores.'
    }

    return $hashtableAst.SafeGetValue()
}

function Get-VoiceModelPath {
    param(
        [hashtable]$Paths,
        [hashtable]$Settings,
        [string]$Lang,
        # La voz del catalogo para un idioma sin voz en los ajustes.
        [string]$Default = ''
    )

    $name = Get-LanguageVoiceName -Settings $Settings -Lang $Lang -Default $Default
    if (-not (Test-VoiceName -Name $name)) {
        return @{ Name = $name; Model = ''; Config = ''; Ready = $false }
    }

    $model = Join-Path $Paths.VoicesDir ($name + '.onnx')

    return @{
        Name    = $name
        Model   = $model
        Config  = ($model + '.json')
        Ready   = ((Test-Path -LiteralPath $model) -and (Test-Path -LiteralPath ($model + '.json')))
    }
}

function Select-VisibleVoice {
    # Las voces que ofrece el panel de ajustes: las de calidad alta (el nombre
    # acaba en -high) y la que esta elegida, aunque no lo sea, para no esconder
    # lo que ya se usa. Una carpeta de voces con una media que quedo de una
    # version anterior no muestra dos opciones para el mismo idioma. Un idioma
    # sin ninguna voz alta (el frances, ADR 0018) muestra las que tenga.
    param([string[]]$Names, [string[]]$Configured = @(), [string[]]$Added = @())

    # Las que agrego la persona se ven siempre y no esconden a las demas.
    $conAlta = @($Names | Where-Object { $_ -match '^[a-z]{2}_.*-high$' -and $Added -notcontains $_ } | ForEach-Object { $_.Substring(0, 2) } | Select-Object -Unique)
    foreach ($n in $Names) {
        if ($n -match '-high$' -or $Configured -contains $n -or $Added -contains $n -or ($n -match '^[a-z]{2}_' -and $conAlta -notcontains $n.Substring(0, 2))) { $n }
    }
}

function Get-QwenVoice {
    # La voz afinada con Qwen3-TTS vive en la carpeta de trabajo de la voz
    # personalizada (docs\voz-personalizada.md), con su propio entorno de
    # Python y la cache del modelo base. Aqui solo se arman las rutas y se
    # comprueba que esten.
    param([hashtable]$Paths, [hashtable]$Settings)

    $work = [string]$Settings.QwenWorkDir
    $voice = @{
        Python  = ''
        Script  = Join-Path $Paths.LibDir 'servidor_qwen.py'
        VoiceDir= ''
        HfHome  = ''
        Log     = Join-Path $Paths.RuntimeDir 'qwen.log'
        # Los pasos pesados de la carpeta de trabajo dejan aqui su numero de
        # proceso mientras usan la tarjeta grafica (scripts\gpu.py); mientras
        # tanto se lee con Piper (Test-GpuBusyFile).
        BusyFile= ''
        Ready   = $false
    }

    # Sin carpeta de trabajo no hay voz propia: las rutas de la carpeta quedan
    # vacias y la voz, no lista. Se arman con Path.Combine y no con Join-Path,
    # que falla con una ruta vacia o con una unidad que no existe en el equipo,
    # y el proceso residente se caeria al arrancar.
    if (-not [string]::IsNullOrWhiteSpace($work)) {
        $voice.Python   = [IO.Path]::Combine($work, '.venv_qwen\Scripts\python.exe')
        $voice.VoiceDir = [IO.Path]::Combine($work, 'modelos\voz_app')
        $voice.HfHome   = [IO.Path]::Combine($work, 'modelos\hf')
        $voice.BusyFile = [IO.Path]::Combine($work, 'gpu_ocupada')
        $voice.Ready = (
            (Test-Path -LiteralPath $voice.Python) -and
            (Test-Path -LiteralPath $voice.Script) -and
            (Test-Path -LiteralPath ([IO.Path]::Combine($voice.VoiceDir, 'lora.safetensors'))) -and
            (Test-Path -LiteralPath $voice.HfHome)
        )
    }

    return $voice
}

function Get-RamAvailableMiB {
    # La RAM disponible, la misma cifra que el contador \Memory\Available
    # MBytes (GlobalMemoryStatusEx); si falla, la de WMI. 0 si no se puede leer.
    try {
        Add-Type -AssemblyName Microsoft.VisualBasic -ErrorAction Stop
        $mib = [double]((New-Object Microsoft.VisualBasic.Devices.ComputerInfo).AvailablePhysicalMemory / 1MB)
        if ($mib -gt 0) { return $mib }
    } catch { $mib = 0.0 }
    try {
        return [double]((Get-CimInstance -ClassName Win32_OperatingSystem -OperationTimeoutSec 3 -ErrorAction Stop).FreePhysicalMemory / 1KB)
    } catch {
        return 0.0
    }
}

function Test-RamForVoice {
    # Si la voz propia se puede cargar sin dejar el equipo sin RAM. Cargarla se
    # lleva hasta 1,4 GB durante unos segundos, y Windows necesita 1 GB para
    # los demas programas. Una vez que no cabe, hace falta bastante mas para
    # intentarlo: con la RAM justo en el limite no se abre y se cierra sin parar.
    # NeedMiB 0: sin limite. FreeMiB 0: no se pudo leer de ninguna forma; no se
    # sabe si cabe, y no se carga.
    param([double]$FreeMiB, [double]$NeedMiB, [bool]$Blocked)
    if ($NeedMiB -le 0) { return $true }
    if ($FreeMiB -le 0) { return $false }
    return $FreeMiB -ge ($NeedMiB + $(if ($Blocked) { 400 } else { 0 }))
}

function Test-ReadyMark {
    # Si el aviso de "voz cargada" es del servidor que arranco con esa clave.
    # Uno de otro arranque (que se cerro a la fuerza, o que aun cargaba cuando
    # se abrio el siguiente) no cuenta.
    param([string]$Path, [string]$Key)

    if (-not $Key -or -not $Path -or -not [IO.File]::Exists($Path)) { return $false }
    try { return [IO.File]::ReadAllText($Path).Trim() -ceq $Key } catch { return $false }
}

function Select-NvidiaGpu {
    # La tarjeta que usa Yomika-Voice, una sola, con las lineas de "nvidia-smi
    # --query-gpu=index,uuid,name,memory.total --format=csv,noheader,nounits":
    # la de mas memoria total y, si empatan, la primera. La memoria libre no
    # cuenta: cambiaria de tarjeta segun lo que hubiera abierto. Visible es
    # CUDA_VISIBLE_DEVICES: si la persona ya eligio, manda, y si no se reconoce
    # cual es, no se usa ninguna. Devuelve Uuid, Name, TotalMiB y Count, o $null.
    param([string[]]$Lines, [string]$Visible = '')

    $todas = @(foreach ($l in @($Lines)) {
        $m = [regex]::Match([string]$l, '^\s*(\d+)\s*,\s*(GPU-[^,\s]+)\s*,\s*(.+?)\s*,\s*(\d+)\s*$')
        if ($m.Success) { @{ Index = [int]$m.Groups[1].Value; Uuid = $m.Groups[2].Value; Name = $m.Groups[3].Value; TotalMiB = [double]$m.Groups[4].Value } }
    })
    $una = $null
    $primera = ($Visible -split ',')[0].Trim()
    if ($primera) {
        $una = @($todas | Where-Object { $primera -eq [string]$_.Index -or ($primera.Length -gt 6 -and $_.Uuid.StartsWith($primera, [StringComparison]::OrdinalIgnoreCase)) })
        $una = $(if ($una.Count -eq 1) { $una[0] })
    } else {
        foreach ($g in $todas) { if ($null -eq $una -or $g.TotalMiB -gt $una.TotalMiB) { $una = $g } }
    }
    if ($null -eq $una) { return $null }
    return @{ Uuid = $una.Uuid; Name = $una.Name; TotalMiB = $una.TotalMiB; Count = $todas.Count }
}

$script:gpuElegida = @{}
function Get-SelectedGpu {
    # Select-NvidiaGpu con las tarjetas de este equipo. Se guarda: la
    # tarjeta no cambia mientras Yomika-Voice esta abierto. Una lectura fallida, no.
    param([string]$Smi)

    if (-not $Smi) { return $null }
    if ($null -eq $script:gpuElegida[$Smi]) {
        try {
            $lineas = @(& $Smi '--query-gpu=index,uuid,name,memory.total' '--format=csv,noheader,nounits' 2>$null)
            $script:gpuElegida[$Smi] = Select-NvidiaGpu -Lines $lineas -Visible ([string]$env:CUDA_VISIBLE_DEVICES)
        } catch { return $null }
    }
    return $script:gpuElegida[$Smi]
}

function Get-NvidiaVramGB {
    # Memoria de la tarjeta NVIDIA elegida, en GB, o 0 si no hay ninguna.
    # nvidia-smi viene con el controlador de NVIDIA; sin el, no hay tarjeta que
    # pueda mover Qwen3-TTS.
    $gpu = Get-SelectedGpu -Smi ([string](Get-Command 'nvidia-smi' -ErrorAction SilentlyContinue).Source)
    if ($null -eq $gpu) { return 0.0 }
    return $gpu.TotalMiB / 1024.0
}

function Test-GpuBusyFile {
    # La marca gpu_ocupada (docs\contrato-tarjeta.md): un paso pesado usa la
    # tarjeta mientras viva el proceso que la dejo. La de uno que ya termino no
    # cuenta, ni la de un numero que Windows le dio despues a otro programa. Una
    # marca que se esta escribiendo si cuenta: ante la duda, no se carga nada.
    param([string]$BusyFile)

    if (-not $BusyFile -or -not [IO.File]::Exists($BusyFile)) { return $false }
    try {
        $f = New-Object IO.FileStream($BusyFile, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
        try { $texto = (New-Object IO.StreamReader($f)).ReadToEnd().Trim() } finally { $f.Dispose() }
        $escrita = [IO.File]::GetLastWriteTimeUtc($BusyFile)
    } catch { return [IO.File]::Exists($BusyFile) }
    if ($texto -eq '') { return ([DateTime]::UtcNow - $escrita).TotalSeconds -lt 10 }
    $dueno = 0
    if (-not [int]::TryParse($texto, [ref]$dueno)) { return $false }
    $p = Get-Process -Id $dueno -ErrorAction SilentlyContinue
    if ($null -eq $p) { return $false }
    # Un minuto de margen, por si el reloj se corrigio entre medias.
    try { return $p.StartTime.ToUniversalTime() -le $escrita.AddMinutes(1) } catch { return $true }
}

function Resolve-VoiceEngine {
    # Que motor lee un idioma. 'piper' siempre es Piper. 'qwen' y 'auto' usan
    # la voz propia de Qwen3-TTS si esta instalada y hay una tarjeta NVIDIA con
    # memoria suficiente; si no, Piper. La diferencia es solo el aviso: con
    # 'qwen' se pidio esa voz y se explica en el log por que no se usa; con
    # 'auto', la que se instala por defecto, quedarse con Piper es lo normal en
    # un equipo sin esa voz o sin esa tarjeta.
    param(
        [string]$Requested,
        [hashtable]$QwenVoice,
        [double]$VramGB,
        [double]$MinVramGB
    )

    $requested = ([string]$Requested).ToLowerInvariant()
    if ($requested -ne 'qwen' -and $requested -ne 'auto') {
        return @{ Engine = 'piper'; Reason = '' }
    }
    if (-not $QwenVoice.Ready) {
        return @{ Engine = 'piper'; Reason = $(if ($requested -eq 'qwen') { 'no encontre la voz Qwen' } else { '' }) }
    }
    if ($VramGB -lt $MinVramGB) {
        return @{ Engine = 'piper'; Reason = ('la tarjeta grafica tiene {0:N1} GB y Qwen pide {1} GB' -f $VramGB, $MinVramGB) }
    }
    return @{ Engine = 'qwen'; Reason = '' }
}

function Test-PiperInstalled {
    param([hashtable]$Paths)

    return (
        (Test-Path -LiteralPath $Paths.PiperExe) -and
        (Test-Path -LiteralPath $Paths.EspeakData)
    )
}

function Test-VcRuntime {
    # piper.exe necesita las bibliotecas de Visual C++ de Microsoft. Estan en
    # System32 si el equipo tiene instalado el Visual C++ Redistributable 2015-2022.
    param([string]$SystemDir = [Environment]::SystemDirectory)

    foreach ($dll in 'vcruntime140.dll', 'vcruntime140_1.dll', 'msvcp140.dll') {
        if (-not (Test-Path -LiteralPath (Join-Path $SystemDir $dll))) { return $false }
    }
    return $true
}

function Get-WavDuration {
    # Lee la cabecera RIFF para saber cuanto dura el fragmento sin reproducirlo.
    # El reproductor necesita esto para dibujar la barra de progreso completa
    # antes de que termine de generarse todo el audio.
    param([string]$Path)

    try {
        $stream = [IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
    } catch {
        return 0.0
    }

    try {
        $reader = New-Object IO.BinaryReader($stream)

        if ([Text.Encoding]::ASCII.GetString($reader.ReadBytes(4)) -ne 'RIFF') { return 0.0 }
        if ($reader.ReadUInt32() -ne ($stream.Length - 8)) { return 0.0 }
        if ([Text.Encoding]::ASCII.GetString($reader.ReadBytes(4)) -ne 'WAVE') { return 0.0 }

        $byteRate = 0
        $dataSize = 0

        while ($stream.Position -lt ($stream.Length - 8)) {
            $chunkId = [Text.Encoding]::ASCII.GetString($reader.ReadBytes(4))
            $chunkSize = $reader.ReadUInt32()
            if ($chunkSize -gt ($stream.Length - $stream.Position)) { return 0.0 }

            if ($chunkId -eq 'fmt ') {
                if ($chunkSize -lt 16) { return 0.0 }
                $format = $reader.ReadUInt16()
                $channels = $reader.ReadUInt16()
                $rate = $reader.ReadUInt32()
                $byteRate = $reader.ReadUInt32()
                $frame = $reader.ReadUInt16()
                $bits = $reader.ReadUInt16()
                if ($channels -lt 1 -or $rate -lt 1 -or $frame -lt 1) { return 0.0 }
                if ($format -in 1,3,65534) {
                    if ($bits -lt 1 -or ($frame -ne ($channels * [Math]::Ceiling($bits / 8.0))) -or
                        ($byteRate -ne ([long]$rate * $frame))) { return 0.0 }
                }
                $remaining = $chunkSize - 16
                if ($remaining -gt 0) { $stream.Position += $remaining }
            } elseif ($chunkId -eq 'data') {
                $dataSize = $chunkSize
                break
            } else {
                $stream.Position += $chunkSize
            }

            if ($chunkSize % 2 -eq 1) { [void]$reader.ReadBytes(1) }
        }

        if ($byteRate -le 0 -or ($dataSize % $frame) -ne 0) { return 0.0 }
        return [double]$dataSize / [double]$byteRate
    } catch {
        return 0.0
    } finally {
        $stream.Dispose()
    }
}

function Test-WavPending {
    # $true si al archivo le falta parte de lo que anuncia su cabecera.
    param([string]$Path)

    $stream = $null
    try {
        $stream = [IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
        if ($stream.Length -lt 44) { return $true }
        $reader = New-Object IO.BinaryReader($stream)
        if ([Text.Encoding]::ASCII.GetString($reader.ReadBytes(4)) -ne 'RIFF') { return $false }
        return (([long]$reader.ReadUInt32() + 8) -gt $stream.Length)
    } catch [IO.IOException] {
        # Abierto en exclusiva por otro proceso: se suelta en un momento.
        return (($_.Exception.GetBaseException().HResult -band 0xffff) -in 32, 33)
    } catch {
        return $false
    } finally {
        if ($stream) { $stream.Dispose() }
    }
}

function Wait-WavDuration {
    # Piper avisa que termino antes de cerrar el archivo: con el equipo muy
    # cargado, el ultimo trozo llega despues del aviso (hasta 2 s medidos).
    # Se espera solo si al archivo le falta contenido; uno completo o danado
    # responde enseguida. Cancel: si devuelve $true (ya se pidio otra lectura)
    # no se espera mas, para no retrasar la siguiente.
    param([string]$Path, [int]$TimeoutMs = 4000, [scriptblock]$Cancel)

    $reloj = [Diagnostics.Stopwatch]::StartNew()
    while ((Test-WavPending -Path $Path) -and $reloj.ElapsedMilliseconds -lt $TimeoutMs) {
        if ($Cancel -and (& $Cancel)) { return 0.0 }
        Start-Sleep -Milliseconds 10
    }
    return (Get-WavDuration -Path $Path)
}

function Add-WavSilence {
    # Alarga un WAV con silencio al final.
    #
    # Las pausas entre bloques no se reproducen como un archivo aparte: cada
    # cambio de archivo cuesta cerca de medio segundo de arranque, asi que una
    # pausa de 0.18 s acababa durando mas de medio segundo y sonaba a corte.
    # Pegado al final del audio anterior, el silencio dura exactamente lo
    # pedido y no agrega ningun cambio de archivo.
    param(
        [string]$Path,
        [double]$Seconds
    )

    if ($Seconds -le 0) { return 0.0 }

    try {
        $stream = [IO.File]::Open($Path, 'Open', 'ReadWrite')
    } catch [IO.IOException] {
        # Si otro proceso tiene abierto el WAV, omite la pausa sin parar la lectura.
        if (($_.Exception.GetBaseException().HResult -band 0xffff) -notin 32, 33) { throw }
        return 0.0
    }

    try {
        $lector = New-Object IO.BinaryReader($stream)

        if ([Text.Encoding]::ASCII.GetString($lector.ReadBytes(4)) -ne 'RIFF') { return 0.0 }
        if ($lector.ReadUInt32() -ne ($stream.Length - 8)) { return 0.0 }
        if ([Text.Encoding]::ASCII.GetString($lector.ReadBytes(4)) -ne 'WAVE') { return 0.0 }

        $byteRate = 0
        $alineacion = 2
        $posTamanoDatos = -1
        $tamanoDatos = 0

        while ($stream.Position -lt ($stream.Length - 8)) {
            $id = [Text.Encoding]::ASCII.GetString($lector.ReadBytes(4))
            $posTamano = $stream.Position
            $tamano = $lector.ReadUInt32()
            if ($tamano -gt ($stream.Length - $stream.Position)) { return 0.0 }

            if ($id -eq 'fmt ') {
                if ($tamano -lt 16) { return 0.0 }
                [void]$lector.ReadUInt16()
                [void]$lector.ReadUInt16()
                [void]$lector.ReadUInt32()
                $byteRate = $lector.ReadUInt32()
                $alineacion = $lector.ReadUInt16()
                $resto = $tamano - 14
                if ($resto -gt 0) { $stream.Position += $resto }
            } elseif ($id -eq 'data') {
                $posTamanoDatos = $posTamano
                $tamanoDatos = $tamano
                break
            } else {
                $stream.Position += $tamano
            }

            if ($tamano % 2 -eq 1) { [void]$lector.ReadBytes(1) }
        }

        if ($byteRate -le 0 -or $posTamanoDatos -lt 0) { return 0.0 }

        # Solo se alarga si los datos llegan hasta el final del archivo; con
        # cualquier otra cosa detras, anadir al final lo corromperia.
        if (($stream.Position + $tamanoDatos) -ne $stream.Length) { return 0.0 }

        if ($alineacion -lt 1 -or $tamanoDatos -le 0 -or ($tamanoDatos % $alineacion) -ne 0) { return 0.0 }
        $aAnadir = [int]([Math]::Round($Seconds * $byteRate))
        $aAnadir = $aAnadir - ($aAnadir % $alineacion)
        if ($aAnadir -lt $alineacion) { return 0.0 }

        $escritor = New-Object IO.BinaryWriter($stream)

        $stream.Seek(0, 'End') | Out-Null
        $escritor.Write((New-Object byte[] $aAnadir))

        $stream.Seek($posTamanoDatos, 'Begin') | Out-Null
        $escritor.Write([uint32]($tamanoDatos + $aAnadir))

        $stream.Seek(4, 'Begin') | Out-Null
        $escritor.Write([uint32]($stream.Length - 8))

        $escritor.Flush()

        return [double]$aAnadir / [double]$byteRate
    } catch {
        return 0.0
    } finally {
        $stream.Dispose()
    }
}

function Send-ReadAloudCommand {
    # Manda una orden al proceso residente. Devuelve 'ok' si la entrego, o
    # $null si nadie estaba escuchando.
    #
    # El envio es de una sola direccion a proposito. Cuando el servidor
    # respondia, tenia que desconectar despues de escribir, y esa desconexion
    # descartaba la respuesta antes de que el cliente alcanzara a leerla: las
    # ordenes se perdian de forma intermitente. Conectar ya demuestra que hay
    # alguien escuchando, asi que la respuesta sobraba.
    param(
        [string]$PipeName,
        [hashtable]$Command,
        [int]$TimeoutMs = 400
    )

    $client = New-Object IO.Pipes.NamedPipeClientStream('.', $PipeName, [IO.Pipes.PipeDirection]::Out)

    try {
        $client.Connect($TimeoutMs)

        $writer = New-Object IO.StreamWriter($client, (New-Object Text.UTF8Encoding($false)))
        $writer.AutoFlush = $true
        # Un texto leido con Get-Content trae propiedades ocultas de
        # PowerShell, y ConvertTo-Json lo enviaria como un objeto en vez de
        # como texto: el lector acababa diciendo "arroba value igual" al
        # principio. Pasar cada valor a texto puro lo evita.
        $limpio = @{}
        foreach ($clave in $Command.Keys) {
            $valor = $Command[$clave]
            if ($valor -is [string]) { $valor = [string]$valor.ToString() }
            $limpio[$clave] = $valor
        }

        $writer.WriteLine(($limpio | ConvertTo-Json -Compress -Depth 5))
        $writer.Flush()

        return 'ok'
    } catch {
        return $null
    } finally {
        $client.Dispose()
    }
}

function Test-DaemonRunning {
    param([string]$PipeName)
    return ($null -ne (Send-ReadAloudCommand -PipeName $PipeName -Command @{ cmd = 'ping' } -TimeoutMs 300))
}

function Send-PipeWakeUp {
    # Despierta al hilo de la tuberia del proceso residente cuando este se
    # cierra. Ese hilo espera al siguiente cliente en WaitForConnection(), una
    # llamada de .NET que PowerShell no puede cortar: al salir, Dispose() de
    # su runspace no volvia nunca y el proceso quedaba vivo con el mutex
    # (7 dic 2026). Un cliente que se conecta y se va sin mandar nada lo
    # suelta: el hilo lee el final de la tuberia, ve Stopping y sale del bucle.
    # Devuelve $true si habia alguien escuchando.
    param(
        [string]$PipeName,
        [int]$TimeoutMs = 500
    )

    $client = New-Object IO.Pipes.NamedPipeClientStream('.', $PipeName, [IO.Pipes.PipeDirection]::Out)
    try {
        $client.Connect($TimeoutMs)
        return $true
    } catch {
        return $false
    } finally {
        $client.Dispose()
    }
}

function Stop-BackgroundRunspace {
    # Cierra los hilos de fondo del proceso residente (tuberia, voz y
    # traduccion) sin quedarse esperando a uno que no para. Cada entrada es
    # @{ Name; Runspace; PowerShell; Handle }, como las deja
    # Start-BackgroundRunspace.
    #
    # Los hilos salen solos de su bucle al ver Stopping: se espera hasta
    # TimeoutMs a que terminen, todos en el mismo plazo. Al que siga, BeginStop
    # y StopMs mas. Solo se cierran (Dispose) los que terminaron: Dispose() de
    # uno que sigue corriendo lo detiene de forma sincrona, y si esta en una
    # llamada de .NET que no vuelve (una espera de la tuberia, una lectura),
    # Dispose() tampoco vuelve. Devuelve los nombres de los que siguen.
    param(
        [object[]]$Entries,
        [int]$TimeoutMs = 6000,
        [int]$StopMs = 1000
    )

    $terminado = {
        param($Entry)
        if ($Entry.Handle.IsCompleted) { return $true }
        return ([string]$Entry.PowerShell.InvocationStateInfo.State -in @('Completed', 'Stopped', 'Failed'))
    }

    $reloj = [Diagnostics.Stopwatch]::StartNew()
    foreach ($entry in @($Entries)) {
        $resta = [Math]::Max(0, $TimeoutMs - [int]$reloj.ElapsedMilliseconds)
        try { [void]$entry.Handle.AsyncWaitHandle.WaitOne($resta) } catch { }
    }

    $paradas = New-Object System.Collections.Generic.List[object]
    foreach ($entry in @($Entries)) {
        if (& $terminado $entry) { continue }
        try { $paradas.Add($entry.PowerShell.BeginStop($null, $null)) } catch { }
    }
    $reloj.Restart()
    foreach ($parada in $paradas) {
        $resta = [Math]::Max(0, $StopMs - [int]$reloj.ElapsedMilliseconds)
        try { [void]$parada.AsyncWaitHandle.WaitOne($resta) } catch { }
    }

    $siguen = New-Object System.Collections.Generic.List[string]
    foreach ($entry in @($Entries)) {
        if (& $terminado $entry) {
            try { $entry.PowerShell.Dispose() } catch { }
            try { $entry.Runspace.Dispose() } catch { }
        } else {
            $siguen.Add([string]$entry.Name)
        }
    }
    return $siguen.ToArray()
}

function Request-ReaderSettings {
    param([hashtable]$Paths, [int]$TimeoutMs = 25000, [switch]$Silent)
    $id = [guid]::NewGuid().ToString('N')
    $evento = [Threading.EventWaitHandle]::new($false, 'ManualReset', "Local\ReadAloudSettings_$id")
    $reloj = [Diagnostics.Stopwatch]::StartNew()
    $aviso = $null
    $proceso = $null
    $intentos = 0
    $proximo = 0
    try {
        while ($reloj.ElapsedMilliseconds -lt $TimeoutMs) {
            if ($evento.WaitOne(0)) { return $true }
            if ($aviso) { [Windows.Forms.Application]::DoEvents() }
            if ($reloj.ElapsedMilliseconds -ge $proximo) {
                $enviado = Send-ReadAloudCommand -PipeName $Paths.PipeName -Command @{cmd='settings'; confirm=$id} -TimeoutMs 100
                if ($enviado) {
                    $proximo = $reloj.ElapsedMilliseconds + 3000
                } else {
                    $proximo = $reloj.ElapsedMilliseconds + 200
                    if ($intentos -lt 2 -and (!$proceso -or ($proceso.HasExited -and $reloj.ElapsedMilliseconds -gt 4500))) {
                        $argsInicio = '-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $Paths.DaemonScript + '"'
                        $proceso = Start-Process powershell.exe -ArgumentList $argsInicio -WindowStyle Hidden -PassThru
                        $intentos++
                    }
                }
            }
            if (!$Silent -and !$aviso -and $reloj.ElapsedMilliseconds -ge 120) {
                Add-Type -AssemblyName System.Windows.Forms
                if ($evento.WaitOne(0)) { return $true }
                $aviso = New-Object Windows.Forms.Form
                $aviso.StartPosition = 'CenterScreen'
                $aviso.FormBorderStyle = 'FixedToolWindow'
                $aviso.ControlBox = $false
                $aviso.ShowInTaskbar = $false
                $aviso.Text = 'Yomika-Voice'
                $aviso.ClientSize = [Drawing.Size]::new(260,55)
                $etiqueta = New-Object Windows.Forms.Label
                $etiqueta.Text = $(if ([Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -eq 'es') {'Abriendo Ajustes...'} else {'Opening settings...'})
                $etiqueta.Dock = 'Fill'
                $etiqueta.TextAlign = 'MiddleCenter'
                $aviso.Controls.Add($etiqueta)
                $aviso.Show()
            }
            if ($evento.WaitOne(40)) { return $true }
        }
        return $false
    } catch { Write-Verbose $_.Exception.Message; return $false }
    finally {
        if ($aviso) { $aviso.Dispose() }
        if ($proceso) { $proceso.Dispose() }
        $evento.Dispose()
    }
}

function Confirm-ReaderSettings {
    param([string]$Id)
    if ($Id -cnotmatch '^[0-9a-f]{32}$') { return }
    try {
        $evento = [Threading.EventWaitHandle]::OpenExisting("Local\ReadAloudSettings_$Id")
        try { [void]$evento.Set() } finally { $evento.Dispose() }
    } catch { Write-Verbose $_.Exception.Message }
}

function Start-ReadAloudDaemon {
    # Arranca el proceso residente oculto y espera a que abra la tuberia.
    param(
        [hashtable]$Paths,
        [int]$WaitSeconds = 25
    )

    $arguments = @(
        '-NoProfile'
        '-NonInteractive'
        '-WindowStyle', 'Hidden'
        '-ExecutionPolicy', 'Bypass'
        '-File', ('"' + $Paths.DaemonScript + '"')
    ) -join ' '

    Start-Process -FilePath 'powershell.exe' -ArgumentList $arguments -WindowStyle Hidden | Out-Null

    $deadline = (Get-Date).AddSeconds($WaitSeconds)
    while ((Get-Date) -lt $deadline) {
        if (Test-DaemonRunning -PipeName $Paths.PipeName) { return $true }
        Start-Sleep -Milliseconds 200
    }

    return $false
}

function Clear-OldTempAudio {
    # Los WAV temporales quedaban huerfanos cada vez que se detenia la lectura
    # a la fuerza. Aqui se limpian por edad al arrancar el proceso residente.
    param(
        [string]$TmpDir,
        [int]$MaxAgeHours = 6
    )

    if (-not (Test-Path -LiteralPath $TmpDir)) { return 0 }

    $cutoff = (Get-Date).AddHours(-1 * $MaxAgeHours)
    $removed = 0

    Get-ChildItem -LiteralPath $TmpDir -Filter '*.wav' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -lt $cutoff } |
        ForEach-Object {
            try {
                Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop
                $removed++
            } catch {
                # Un archivo en uso se limpiara en el siguiente arranque.
            }
        }

    return $removed
}
