# Version, actualizaciones y diagnostico.
#
# La logica (comparar versiones, elegir el instalador de un release, comprobar
# su SHA-256, armar el texto del diagnostico) no toca la red ni la ventana y se
# prueba con Pester. Lo que si toca la red se limita a Get-LatestRelease, a
# Save-ReleaseInstaller y a Update-GitCheckout. Se consulta GitHub solo con
# "Actualizar solo" (UpdateAuto, 1.5.4: al abrir Yomika-Voice y una vez al dia),
# con el aviso de versiones nuevas (UpdateCheck) o al pulsar el boton. La consulta
# no incluye texto ni audio de lectura.
#
# Solo ASCII: el archivo se carga tambien desde Windows PowerShell 5.1.

# Se llamaba read_aloud hasta la 1.11; GitHub redirige el nombre anterior.
$script:RA_Repo = 'DuqueOM/yomika-voice'

function Get-ReadAloudVersion {
    # El archivo VERSION de la raiz tiene el numero ("1.2.0"; con "-dev" entre
    # releases). Si falta, 0.0.0.
    param([string]$Root)

    $file = Join-Path $Root 'VERSION'
    if (Test-Path -LiteralPath $file) {
        $text = (Get-Content -LiteralPath $file -TotalCount 1 -ErrorAction SilentlyContinue)
        if ($text) { return ([string]$text).Trim() }
    }
    return '0.0.0'
}

function ConvertTo-ReleaseVersion {
    # "v1.2.0" o "1.2.0-dev" -> @{ Version = [version]'1.2.0'; Pre = '-dev' }
    param([string]$Text)

    if ($Text -match '^\s*v?(\d+)\.(\d+)\.(\d+)(.*)$') {
        return @{ Version = [version]('{0}.{1}.{2}' -f $Matches[1], $Matches[2], $Matches[3]); Pre = $Matches[4].Trim() }
    }
    return $null
}

function Test-NewerVersion {
    # Verdadero si $Latest es posterior a $Current. Una version con sufijo
    # ("1.2.0-dev") va antes que la misma sin sufijo ("1.2.0").
    param([string]$Current, [string]$Latest)

    $c = ConvertTo-ReleaseVersion $Current
    $l = ConvertTo-ReleaseVersion $Latest
    if ($null -eq $c -or $null -eq $l) { return $false }

    if ($l.Version -gt $c.Version) { return $true }
    if ($l.Version -lt $c.Version) { return $false }
    return ($c.Pre -ne '' -and $l.Pre -eq '')
}

function Select-InstallerAsset {
    # De un release de GitHub (ya convertido desde JSON) saca el instalador y
    # su suma SHA-256. Devuelve $null si el release no trae instalador.
    param($Release)

    $tag = ([string]$Release.tag_name) -replace '^v',''
    $candidatos = @($Release.assets | Where-Object {
        $_.name -match '^Yomika-Voice-Setup-[0-9]+(\.[0-9]+){2,3}(-[A-Za-z0-9.-]+)?\.exe$' -and
        (!$tag -or $_.name -ceq "Yomika-Voice-Setup-$tag.exe")
    })
    if ($candidatos.Count -ne 1) { return $null }
    $exe = $candidatos[0]
    $suma = @($Release.assets | Where-Object { $_.name -ceq ($exe.name + '.sha256') })
    if ($suma.Count -ne 1) { return $null }
    return @{ Name = $exe.name; Url = $exe.browser_download_url; Size = [long]$exe.size; ShaUrl = $suma[0].browser_download_url }
}

function Get-ExpectedHash {
    # El .sha256 tiene "hash  nombre". Devuelve el hash en minusculas, o ''.
    param([string]$Text)

    if ($Text -match '(?i)\b([0-9a-f]{64})\b') { return $Matches[1].ToLowerInvariant() }
    return ''
}

function Test-FileHash {
    param([string]$Path, [string]$Expected)

    if ($Expected -eq '' -or -not (Test-Path -LiteralPath $Path)) { return $false }

    # Con .NET directamente y no con Get-FileHash: ese cmdlet falla si el proceso
    # hereda un PSModulePath de PowerShell 7 (por ejemplo, arrancado desde una
    # terminal de pwsh), y esta comprobacion no puede depender de eso.
    $stream = [IO.File]::OpenRead($Path)
    try {
        $sha = [Security.Cryptography.SHA256]::Create()
        $actual = ([BitConverter]::ToString($sha.ComputeHash($stream)) -replace '-', '').ToLowerInvariant()
    } finally {
        $stream.Dispose()
    }
    return ($actual -eq $Expected.ToLowerInvariant())
}

function Get-ReleaseNotesSummary {
    # Las primeras lineas de las notas, sin el formato de Markdown.
    param([string]$Body, [int]$MaxLines = 12)

    if ([string]::IsNullOrWhiteSpace($Body)) { return '' }

    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($raw in ($Body -split "`r?`n")) {
        $line = ($raw -replace '^\s*#{1,6}\s*', '' -replace '\*\*', '' -replace '`', '').TrimEnd()
        if ($line.Trim() -eq '') { continue }
        $lines.Add($line)
        if ($lines.Count -ge $MaxLines) { break }
    }
    return ($lines -join "`n")
}

function Get-LatestRelease {
    # Consulta manual o automatica del ultimo release publicado.
    # Devuelve el objeto de la API o lanza el error.
    param([string]$Repo = $script:RA_Repo, [int]$TimeoutSec = 10)

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $headers = @{ 'User-Agent' = 'ReadAloud'; 'Accept' = 'application/vnd.github+json' }
    return Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/latest" -Headers $headers -TimeoutSec $TimeoutSec
}

function Save-ReleaseInstaller {
    # Descarga el instalador a la carpeta temporal y comprueba su SHA-256 con el
    # .sha256 del release. Devuelve la ruta; si la suma no coincide (o no hay),
    # borra el archivo y lanza el error: nunca se ejecuta algo sin verificar.
    param($Asset, [int]$TimeoutSec = 120)

    if ($Asset.ShaUrl -eq '') { throw 'El release no trae la suma SHA-256 del instalador; no se descarga.' }

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $headers = @{ 'User-Agent' = 'ReadAloud' }

    $dir = Join-Path ([IO.Path]::GetTempPath()) ('ReadAloud-update-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $file = Join-Path $dir $Asset.Name

    $shaText = Invoke-RestMethod -Uri $Asset.ShaUrl -Headers $headers -TimeoutSec 20
    $expected = Get-ExpectedHash ([string]$shaText)

    Invoke-WebRequest -Uri $Asset.Url -Headers $headers -OutFile $file -TimeoutSec $TimeoutSec -UseBasicParsing

    if (-not (Test-FileHash -Path $file -Expected $expected)) {
        Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
        throw 'La suma SHA-256 del instalador no coincide: se descarto la descarga.'
    }
    return $file
}

function Get-DiagnosticText {
    # Texto para pegar en una incidencia: version, sistema, motores, atajos y
    # el final del registro. No lleva textos leidos ni rutas personales.
    param(
        [string]$Version,
        $Engines,
        $HotkeyReport,
        [string[]]$LogTail = @()
    )

    $os = [Environment]::OSVersion.Version
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add("Yomika-Voice $Version")
    $lines.Add(('Windows {0}.{1}.{2}, PowerShell {3}' -f $os.Major, $os.Minor, $os.Build, $PSVersionTable.PSVersion))
    if ($null -ne $Engines) {
        $lines.Add(('Motores: es={0}, en={1}' -f $Engines['es'], $Engines['en']))
    }
    if ($null -ne $HotkeyReport) {
        $lines.Add('Atajos:')
        foreach ($e in $HotkeyReport) {
            $state = if ($e.Active) { 'activo' } elseif ($e.Reason) { $e.Reason } else { 'no' }
            $lines.Add(('  {0}: {1} ({2})' -f $e.Action, $e.Text, $state))
        }
    }
    if ($LogTail.Count -gt 0) {
        # Solo contadores. Las excepciones pueden incluir rutas, voces y texto.
        $errores = @($LogTail | Where-Object { $_ -match 'error|fallo|no se pudo' }).Count
        $lines.Add(('Registro: {0} eventos recientes, {1} posibles errores.' -f $LogTail.Count, $errores))
    }

    # Las rutas de usuario no hacen falta para diagnosticar.
    $text = $lines -join "`r`n"
    if ($env:USERPROFILE) { $text = $text.Replace($env:USERPROFILE, '%USERPROFILE%') }
    return $text
}

function Test-UpdateCheckDue {
    # Si ya toca consultar: nunca se ha consultado, o pasaron $Hours desde la
    # ultima vez (o la fecha guardada es del futuro, por un reloj cambiado).
    param($LastCheckUtc, [datetime]$NowUtc, [double]$Hours = 24)

    if ($null -eq $LastCheckUtc) { return $true }
    try { $last = [datetime]$LastCheckUtc } catch { return $true }
    if ($last.Kind -ne 'Utc') { $last = $last.ToUniversalTime() }
    if ($last -gt $NowUtc) { return $true }
    return (($NowUtc - $last).TotalHours -ge $Hours)
}

function Read-UpdateState {
    # { LastCheckUtc, NotifiedVersion, LastRunVersion, AutoVersion,
    # AutoAttempts } de runtime\actualizaciones.json. LastRunVersion: la
    # version con la que arranco la vez anterior, para decir "se actualizo a
    # la X" (1.5.4). AutoVersion y AutoAttempts: a que version y cuantas veces
    # se corrio el instalador sin ventanas (Test-AutoInstallAllowed). ShowAbout:
    # la actualizacion se pidio a mano; al volver se abre Acerca de (1.7.2).
    param([string]$Path)

    $state = @{ LastCheckUtc = $null; NotifiedVersion = ''; LastRunVersion = ''; AutoVersion = ''; AutoAttempts = 0; ShowAbout = $false }
    if (-not (Test-Path -LiteralPath $Path)) { return $state }
    try {
        $j = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json
        if ($null -eq $j -or !$j.PSObject.Properties.Count) { throw "Estado vacio" }
        if ($j.LastCheckUtc) { $state.LastCheckUtc = [datetime]::Parse([string]$j.LastCheckUtc, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal) }
        if ($j.NotifiedVersion) { $state.NotifiedVersion = [string]$j.NotifiedVersion }
        if ($j.LastRunVersion) { $state.LastRunVersion = [string]$j.LastRunVersion }
        if ($j.AutoVersion) { $state.AutoVersion = [string]$j.AutoVersion }
        if ($j.AutoAttempts) { $state.AutoAttempts = [int]$j.AutoAttempts }
        if ($j.ShowAbout) { $state.ShowAbout = $true }
    } catch {
        $state.Damaged = $true
        if ($Path -notlike '*.bak' -and (Test-Path -LiteralPath "$Path.bak")) {
            # El respaldo es el estado anterior: puede faltarle el ultimo
            # intento, y se cuenta uno mas. Con el, las actualizaciones siguen; sin
            # respaldo sano, no se instala nada solo.
            $state = Read-UpdateState -Path "$Path.bak"
            if (-not $state.Damaged -and $state.AutoVersion) { $state.AutoAttempts++ }
        }
    }
    return $state
}

function Write-UpdateState {
    param([string]$Path, $State, [switch]$Required)
    $tmp = "$Path.$([guid]::NewGuid().ToString('N')).tmp"

    try {
        $dir = Split-Path -Parent $Path
        if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $last = ''
        if ($null -ne $State.LastCheckUtc) { $last = ([datetime]$State.LastCheckUtc).ToUniversalTime().ToString('o', [Globalization.CultureInfo]::InvariantCulture) }
        $json = @{ LastCheckUtc = $last; NotifiedVersion = [string]$State.NotifiedVersion; LastRunVersion = [string]$State.LastRunVersion; AutoVersion = [string]$State.AutoVersion; AutoAttempts = [int]$State.AutoAttempts; ShowAbout = [bool]$State.ShowAbout } | ConvertTo-Json
        if ($State.Damaged) { throw 'Estado de actualizacion danado. Revisa el archivo antes de continuar.' }
        [IO.File]::WriteAllText($tmp, $json, (New-Object Text.UTF8Encoding($false)))
        if ([IO.File]::Exists($Path)) {
            [IO.File]::Replace($tmp, $Path, "$Path.bak")
        } else { [IO.File]::Move($tmp, $Path) }
    } catch {
        if ($Required) { throw }
        Write-Verbose $_.Exception.Message
    } finally {
        if ([IO.File]::Exists($tmp)) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    }
}

# --------------------------------------------------------------------------
# Actualizar solo (UpdateAuto, 1.5.4). Al abrir Yomika-Voice y una vez al dia
# se busca el ultimo release; si es posterior, se prepara (se baja y se
# comprueba el instalador, o se pone al dia la copia de git) y se aplica
# cuando no suena nada. La comprobacion del instalador es la de siempre:
# su SHA-256 contra el .sha256 del mismo release.
# --------------------------------------------------------------------------

function Get-AutoUpdateKind {
    # Como se actualiza esta copia de Yomika-Voice: 'git' si es una copia del
    # repositorio (tiene .git: una carpeta, o un archivo en un worktree), o
    # 'installer' si la instalo el instalador. En una copia de git no se corre
    # el instalador: dejaria una segunda instalacion en otra carpeta, con dos
    # lectores que se pelean por la tuberia y los atajos.
    param([string]$Root)
    if ($Root -and (Test-Path -LiteralPath (Join-Path $Root '.git'))) { return 'git' }
    return 'installer'
}

# Veces que se corre el instalador sin ventanas para una misma version. Si
# despues de eso Yomika-Voice sigue en la version anterior (un archivo en uso,
# un corte), no se insiste: se avisa, como con "Actualizar solo" en No. Sin
# este tope, una instalacion que falla siempre cerraria Yomika-Voice en cada
# arranque.
$script:RA_AutoInstallMaxAttempts = 2

function Test-AutoInstallAllowed {
    # VcRuntime: si falta Visual C++, el instalador sin ventanas no puede pedir
    # el permiso de administrador (nadie lo ve y caduca). Se avisa, y "Descargar
    # e instalar" abre el asistente, que si lo pide a la vista.
    param($State, [string]$Version, [bool]$VcRuntime = $true)
    if ($State.Damaged -or -not $VcRuntime) { return $false }
    if ([string]$State.AutoVersion -ne $Version) { return $true }
    return ([int]$State.AutoAttempts -lt $script:RA_AutoInstallMaxAttempts)
}

function Add-AutoInstallAttempt {
    # Anota un intento antes de correr el instalador.
    param($State, [string]$Version)
    if ([string]$State.AutoVersion -ne $Version) { $State.AutoVersion = $Version; $State.AutoAttempts = 0 }
    $State.AutoAttempts = [int]$State.AutoAttempts + 1
}

function Get-SilentInstallArguments {
    # El instalador sin ventanas ni preguntas, con lo que se eligio la vez
    # anterior (Inno guarda las tareas), sin reiniciar Windows. /AUTOACTUALIZAR=1
    # le dice que vuelva a abrir Yomika-Voice al terminar (en silencio no lo
    # haria: su casilla "Abrir Yomika-Voice" es solo del asistente).
    return '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /AUTOACTUALIZAR=1'
}

function Test-ReadyToApplyUpdate {
    # Si ya se puede aplicar una actualizacion preparada: nada suena, no hay
    # una traduccion a medias, los ajustes estan cerrados y pasaron MinIdle
    # segundos desde lo ultimo que sono. Si se pidio a mano (Manual) se aplica
    # enseguida: quien pulsa el boton espera verla. Solo espera a lo que se
    # este instalando (Installing).
    param([bool]$IsPlaying, [bool]$TranslationBusy, [bool]$SettingsOpen, [double]$IdleSeconds, [double]$MinIdle = 60, [bool]$Manual = $false, [bool]$Installing = $false)
    if ($Manual) { return (-not $Installing) }
    if ($IsPlaying -or $TranslationBusy -or $SettingsOpen) { return $false }
    return ($IdleSeconds -ge $MinIdle)
}

function Update-GitCheckout {
    # Pone al dia una copia de git con origin/main, solo si se puede sin
    # riesgo: esta en main, sin cambios en archivos del repositorio (lo que
    # no se versiona, como settings.local.psd1, no cuenta) y sin commits que
    # no esten en origin/main (avanza solo hacia delante, --ff-only).
    # Devuelve @{ Ok; Changed; Message; Version }.
    param([string]$Root, [string]$Remote = 'origin', [string]$Branch = 'main')

    # En Windows PowerShell 5.1, con 'Stop', cualquier aviso de git por stderr
    # (2>&1 o 2>$null) seria un error que corta: aqui manda $LASTEXITCODE.
    $ErrorActionPreference = 'Continue'
    $git = Get-Command git -ErrorAction SilentlyContinue
    if ($null -eq $git) { return @{ Ok = $false; Changed = $false; Message = 'git no esta instalado'; Version = '' } }
    $g = $git.Source
    # Corre sin ventana: git nunca debe pedir una contrasena (el repositorio
    # es publico; si la pidiera, falla y se reintenta mas tarde).
    $env:GIT_TERMINAL_PROMPT = '0'
    $env:GCM_INTERACTIVE = 'never'
    $salida = & $g -C $Root fetch --quiet $Remote $Branch 2>&1
    if ($LASTEXITCODE -ne 0) { return @{ Ok = $false; Changed = $false; Message = ('git fetch fallo: {0}' -f (@($salida) -join ' ')); Version = '' } }
    $rama = ([string](& $g -C $Root rev-parse --abbrev-ref HEAD 2>$null)).Trim()
    if ($rama -ne $Branch) { return @{ Ok = $false; Changed = $false; Message = ('la copia esta en la rama {0}, no en {1}' -f $rama, $Branch); Version = '' } }
    $cambios = @(& $g -C $Root status --porcelain --untracked-files=no 2>$null)
    if ($cambios.Count -gt 0) { return @{ Ok = $false; Changed = $false; Message = 'la copia tiene cambios sin guardar'; Version = '' } }
    $destino = '{0}/{1}' -f $Remote, $Branch
    & $g -C $Root merge-base --is-ancestor HEAD $destino 2>$null
    if ($LASTEXITCODE -ne 0) { return @{ Ok = $false; Changed = $false; Message = ('la copia tiene commits que no estan en {0}' -f $destino); Version = '' } }
    $atras = 0
    try { $atras = [int]([string](& $g -C $Root rev-list --count ('HEAD..' + $destino) 2>$null)).Trim() } catch { }
    if ($atras -le 0) { return @{ Ok = $true; Changed = $false; Message = 'ya estaba al dia'; Version = (Get-ReadAloudVersion -Root $Root) } }
    $salida = & $g -C $Root merge --ff-only --quiet $destino 2>&1
    if ($LASTEXITCODE -ne 0) { return @{ Ok = $false; Changed = $false; Message = ('git merge fallo: {0}' -f (@($salida) -join ' ')); Version = '' } }
    return @{ Ok = $true; Changed = $true; Message = ('{0} commit(s) nuevos' -f $atras); Version = (Get-ReadAloudVersion -Root $Root) }
}

# --------------------------------------------------------------------------
# Una estrella en GitHub: se ofrece una sola vez, despues de un uso minimo
# (runtime\apoyo.json). El clic solo abre la pagina del repositorio: dar la
# estrella lo hace la persona alli, con su cuenta. No se envia nada.
# --------------------------------------------------------------------------

# Cuanto uso hace falta antes de ofrecerlo: lecturas y dias distintos.
$script:RA_SupportMinUses = 20
$script:RA_SupportMinDays = 3

function Get-RepoUrl {
    return 'https://github.com/' + $script:RA_Repo
}

function Find-OtherReaderRoot {
    # La carpeta de otro Yomika-Voice abierto (otra copia u otra instalacion),
    # a partir de las lineas de comando de los procesos de PowerShell, o ''
    # si no hay ninguno de otra carpeta. El instalador solo cierra el lector
    # de su carpeta: uno de otra se queda con la instancia unica, el nuevo no
    # arranca y se sigue viendo la version anterior (P3, 1 dic 2026).
    param([string]$Root, [object[]]$CommandLines = @())

    $propia = ''
    try { $propia = [IO.Path]::GetFullPath($Root).TrimEnd('\') } catch { $propia = ([string]$Root).TrimEnd('\') }
    foreach ($linea in $CommandLines) {
        $texto = [string]$linea
        if ($texto -notmatch '(?i)-File\s+"?([^"]*?read_aloud_daemon\.ps1)"?') { continue }
        $carpeta = ''
        try { $carpeta = [IO.Path]::GetFullPath((Split-Path -Parent $Matches[1])).TrimEnd('\') } catch { continue }
        if ($carpeta -and ($carpeta -ne $propia)) { return $carpeta }
    }
    return ''
}

function Get-DocUrl {
    # Una guia de docs\ en GitHub, donde se ve con sus imagenes (1.5.2): la
    # de uso (guia.md) y la de la voz propia (voz-personalizada.md). Con la
    # interfaz en ingles, la de uso es la inglesa; la otra solo esta en espanol.
    param([string]$Name)
    if ($Name -eq 'guia.md' -and (Get-Command Get-UiLanguage -ErrorAction SilentlyContinue) -and (Get-UiLanguage) -eq 'en') { $Name = 'guide.md' }
    return (Get-RepoUrl) + '/blob/main/docs/' + $Name
}

function Read-SupportState {
    # @{ Uses; Days (los ultimos dias distintos de uso, yyyy-MM-dd); Shown }.
    param([string]$Path)
    $estado = @{ Uses = 0; Days = @(); Shown = $false }
    if (-not $Path -or -not [IO.File]::Exists($Path)) { return $estado }
    try {
        $json = [IO.File]::ReadAllText($Path) | ConvertFrom-Json
        if ($null -ne $json.lecturas) { $estado.Uses = [int]$json.lecturas }
        if ($null -ne $json.dias) { $estado.Days = @($json.dias | ForEach-Object { [string]$_ }) }
        if ($null -ne $json.mostrado) { $estado.Shown = [bool]$json.mostrado }
    } catch { }
    return $estado
}

function Write-SupportState {
    param([string]$Path, [hashtable]$State)
    $datos = [ordered]@{ lecturas = [int]$State.Uses; dias = @($State.Days); mostrado = [bool]$State.Shown }
    $dir = Split-Path -Parent $Path
    if ($dir -and -not [IO.Directory]::Exists($dir)) { [void][IO.Directory]::CreateDirectory($dir) }
    [IO.File]::WriteAllText($Path, (ConvertTo-Json -InputObject $datos), (New-Object Text.UTF8Encoding($false)))
}

function Add-SupportUse {
    # Una lectura o traduccion mas. Guarda como mucho los ultimos diez dias.
    param([hashtable]$State, [DateTime]$Now = (Get-Date))
    $State.Uses = [int]$State.Uses + 1
    $dia = $Now.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    $dias = @($State.Days)
    if ($dias -notcontains $dia) { $dias = @($dias + $dia) }
    if ($dias.Count -gt 10) { $dias = @($dias[($dias.Count - 10)..($dias.Count - 1)]) }
    $State.Days = $dias
    return $State
}

function Test-SupportPromptDue {
    # Si toca ofrecer la estrella: nunca antes, y con el uso minimo.
    param([hashtable]$State)
    if ([bool]$State.Shown) { return $false }
    return ([int]$State.Uses -ge $script:RA_SupportMinUses) -and (@($State.Days).Count -ge $script:RA_SupportMinDays)
}
