#
# ReadAloud.Setup.ps1
# Lo que setup.ps1 necesita para instalar sin consola: el archivo de avance
# que lee la pagina de Inno Setup, y la descarga que cuenta lo que lleva.
#
# El instalador corre setup.ps1 oculto (una consola a la vista confundia: no
# se sabia si habia que hacer algo) y muestra su propia pagina, que cada
# cuarto de segundo lee runtime\progreso_instalacion.txt:
#
#   estado=trabajando        trabajando | fin
#   paso=voz_en              el codigo del paso (el texto lo pone Inno, en
#                            el idioma del asistente)
#   detalle=en_US-lessac-high.onnx   lo que se baja o se arma, en ASCII
#   numero=3                 el paso que va y cuantos hay
#   pasos=9
#   bajado_kb=46284          lo que se lleva bajado de lo que se baja ahora,
#   total_kb=111296          en KiB (0 si no se sabe)
#   bajado_mb=45.2           lo mismo para leer, con un decimal
#   total_mb=108.7
#   codigo=0                 al terminar: 0, 1 o 2, como el codigo de salida
#   error=...                al terminar mal: el motivo, en ASCII
#   error_tipo=prueba        si lo que fallo es la prueba de la voz, ademas:
#   error_voz=...            la voz
#   error_causa=se_cerro     no_piper, no_voz, no_arranca, se_cerro,
#                            sin_audio, tiempo u otro (el texto lo pone Inno)
#   error_salida=0xC0000409  el codigo con que se cerro piper.exe, o '?'
#   error_detalle=...        lo ultimo que escribio piper.exe o dijo Windows
#   error_vc=falta           si ademas falta el Visual C++
#
# Solo ASCII y sin BOM: Inno lo lee con LoadStringsFromFile. Se escribe
# entero en un archivo aparte y se cambia de golpe, para que Inno nunca lea
# uno a medias.
#
# Solo ASCII: el archivo se carga tambien desde Windows PowerShell 5.1.

# --------------------------------------------------------------------------
# Texto.
# --------------------------------------------------------------------------

# --------------------------------------------------------------------------
# Los modelos de Bergamot como modelos de translateLocally.
# --------------------------------------------------------------------------

# Opciones de marian para los modelos de Mozilla (las que usa Firefox). Con
# un solo vocabulario va dos veces; {0} el modelo, {1} el de origen, {2} el
# de destino y {3} la lista corta.
$script:RA_BergamotConfig = @'
models:
  - {0}
vocabs:
  - {1}
  - {2}
shortlist:
  - {3}
  - false
beam-size: 1
normalize: 1.0
word-penalty: 0
max-length-break: 128
mini-batch-words: 1024
workspace: 128
max-length-factor: 2.0
skip-cost: true
cpu-threads: 0
quiet: true
quiet-translation: true
gemm-precision: int8shiftAlphaAll
alignment: soft
'@

function Write-BergamotModel {
    # translateLocally busca los modelos en una carpeta models junto al .exe;
    # cada modelo es una carpeta con sus archivos, model_info.json y
    # config.intgemm8bitalpha.yml, que se escriben aqui. Un modelo con dos
    # vocabularios (srcvocab y trgvocab) usa los dos.
    param(
        [string]$Folder,
        [string]$Source,
        [string]$Target,
        [string]$SourceName,
        [string]$TargetName
    )

    $archivos = @(Get-ChildItem -LiteralPath $Folder -File)
    $primero = { param($filtro) [string](@($archivos | Where-Object { $_.Name -like $filtro } | Sort-Object Name)[0]).Name }
    $modelo = & $primero 'model.*'
    $lex = & $primero 'lex.*'
    $origen = & $primero 'srcvocab.*'
    $destino = & $primero 'trgvocab.*'
    if (-not $origen -or -not $destino) { $origen = & $primero 'vocab.*'; $destino = $origen }
    if (-not $modelo -or -not $origen -or -not $lex) { throw "Faltan archivos del modelo $Source-$Target de Bergamot." }

    $utf8 = New-Object Text.UTF8Encoding($false)
    [IO.File]::WriteAllText((Join-Path $Folder 'config.intgemm8bitalpha.yml'), ($script:RA_BergamotConfig -f $modelo, $origen, $destino, $lex), $utf8)
    $corto = "$Source-$Target-base-memory"
    $info = [ordered]@{
        modelName = '{0}-{1} base-memory' -f $SourceName, $TargetName
        shortName = $corto
        type      = 'base-memory'
        src       = $SourceName
        trg       = $TargetName
        srcTags   = @{ $Source = $SourceName }
        trgTag    = $Target
        version   = 1
        API       = 1
    }
    [IO.File]::WriteAllText((Join-Path $Folder 'model_info.json'), (ConvertTo-Json -InputObject $info), $utf8)
}

function ConvertTo-AsciiText {
    # El texto sin tildes ni saltos de linea, para el archivo de avance: lo
    # que no tiene equivalente queda como '?'.
    param([string]$Text)

    if (-not $Text) { return '' }
    $sinMarcas = New-Object Text.StringBuilder
    foreach ($c in $Text.Normalize([Text.NormalizationForm]::FormD).ToCharArray()) {
        $cat = [Globalization.CharUnicodeInfo]::GetUnicodeCategory($c)
        if ($cat -eq [Globalization.UnicodeCategory]::NonSpacingMark) { continue }
        if ($c -eq "`r" -or $c -eq "`n" -or $c -eq "`t") { [void]$sinMarcas.Append(' '); continue }
        if ([int]$c -lt 32) { continue }
        if ([int]$c -gt 126) { [void]$sinMarcas.Append('?'); continue }
        [void]$sinMarcas.Append($c)
    }
    return ($sinMarcas.ToString() -replace '\s+', ' ').Trim()
}

# --------------------------------------------------------------------------
# Los pasos.
# --------------------------------------------------------------------------

function Get-SetupStepPlan {
    # Los pasos que va a dar setup.ps1 con estas opciones, en orden. Sirven
    # para decir "paso 3 de 9"; si aparece uno que no estaba (la voz mas
    # rapida, la traduccion alta que ya estaba instalada), se agrega.
    # Languages: la voz de cada idioma, en orden (voz_es, voz_en, voz_fr...;
    # el espanol siempre); sin el, el espanol y el ingles si English.
    param(
        [bool]$Engine = $true,
        [bool]$English = $true,
        [bool]$Translation = $true,
        [bool]$TranslationHigh = $false,
        [bool]$Translation7B = $false,
        [bool]$Dictionary = $true,
        [bool]$Kokoro = $false,
        [string[]]$Languages = @()
    )

    $idiomas = @($Languages | Where-Object { [string]$_ } | ForEach-Object { ([string]$_).ToLowerInvariant() })
    if ($idiomas.Count -eq 0) { $idiomas = $(if ($English) { @('es', 'en') } else { @('es') }) }
    if ($idiomas -notcontains 'es') { $idiomas = @('es') + $idiomas }

    $pasos = New-Object System.Collections.Generic.List[string]
    if ($Engine) {
        $pasos.Add('vcredist')
        $pasos.Add('motor')
        foreach ($l in $idiomas) { if (-not $pasos.Contains('voz_' + $l)) { $pasos.Add('voz_' + $l) } }
        $pasos.Add('prueba')
        if ($Kokoro) { $pasos.Add('kokoro') }
    }
    if ($Translation) {
        $pasos.Add('trad_basica')
        if ($TranslationHigh -or $Translation7B) { $pasos.Add('trad_alta') }
        if ($Translation7B) { $pasos.Add('trad_7b') }
    }
    if ($Dictionary) {
        $pasos.Add('diccionario')
        $pasos.Add('indice')
    }
    return $pasos.ToArray()
}

# --------------------------------------------------------------------------
# El archivo de avance.
# --------------------------------------------------------------------------

function New-SetupProgress {
    # El estado del avance. Sin Path no se escribe nada: las funciones de
    # abajo no hacen nada con $null.
    param(
        [string]$Path,
        [string[]]$Plan = @()
    )

    if (-not $Path) { return $null }
    $lista = New-Object System.Collections.Generic.List[string]
    foreach ($p in @($Plan)) { if ($p) { $lista.Add($p) } }
    $estado = @{
        Path    = $Path
        Plan    = $lista
        Step    = 'inicio'
        Number  = 0
        Detail  = ''
        DoneKB  = 0L
        TotalKB = 0L
        State   = 'trabajando'
        Code    = $null
        Error   = ''
        Fields  = @{}
        Clock   = [Diagnostics.Stopwatch]::StartNew()
        LastMs  = -1000000L
    }
    Write-SetupProgressFile -Progress $estado
    return $estado
}

function Set-SetupProgressStep {
    # Empieza un paso. Si no estaba en el plan, entra despues del que va. Con
    # -Replace toma el lugar del que va (el mismo numero): "preparar el
    # indice" que pasa a "armar el indice".
    param(
        [hashtable]$Progress,
        [string]$Step,
        [string]$Detail = '',
        [switch]$Replace
    )

    if ($null -eq $Progress) { return }
    $i = $Progress.Plan.IndexOf($Step)
    if ($i -lt 0 -and $Replace -and $Progress.Number -ge 1 -and $Progress.Number -le $Progress.Plan.Count) {
        $i = $Progress.Number - 1
        $Progress.Plan[$i] = $Step
    }
    if ($i -lt 0) {
        $i = [Math]::Min($Progress.Number, $Progress.Plan.Count)
        $Progress.Plan.Insert($i, $Step)
    }
    $Progress.Step = $Step
    $Progress.Number = $i + 1
    $Progress.Detail = ConvertTo-AsciiText $Detail
    $Progress.DoneKB = 0L
    $Progress.TotalKB = 0L
    Write-SetupProgressFile -Progress $Progress
}

function Set-SetupProgressDetail {
    # Lo que se esta haciendo dentro del paso (otro archivo, por ejemplo).
    param(
        [hashtable]$Progress,
        [string]$Detail
    )

    if ($null -eq $Progress) { return }
    $Progress.Detail = ConvertTo-AsciiText $Detail
    $Progress.DoneKB = 0L
    $Progress.TotalKB = 0L
    Write-SetupProgressFile -Progress $Progress
}

function Set-SetupProgressBytes {
    # Lo bajado de lo que se baja ahora. Se escribe como mucho cada
    # IntervalMs (una descarga avisa muchas veces por segundo), salvo con
    # -Force.
    param(
        [hashtable]$Progress,
        [long]$Done,
        [long]$Total = 0,
        [int]$IntervalMs = 250,
        [switch]$Force
    )

    if ($null -eq $Progress) { return }
    # Los dos redondeados igual: al terminar dicen lo mismo.
    $Progress.DoneKB = [long][Math]::Ceiling($Done / 1024)
    $Progress.TotalKB = $(if ($Total -gt 0) { [long][Math]::Ceiling($Total / 1024) } else { 0L })
    $ahora = $Progress.Clock.ElapsedMilliseconds
    if (-not $Force -and ($ahora - $Progress.LastMs) -lt $IntervalMs) { return }
    Write-SetupProgressFile -Progress $Progress
}

function Complete-SetupProgress {
    # El final: el codigo de salida y, si fallo, el motivo y los campos
    # sueltos que se sepan (error_tipo, error_voz...).
    param(
        [hashtable]$Progress,
        [int]$Code,
        [string]$ErrorText = '',
        [Collections.IDictionary]$Fields = @{}
    )

    if ($null -eq $Progress) { return }
    $Progress.State = 'fin'
    $Progress.Code = $Code
    $Progress.Error = ConvertTo-AsciiText $ErrorText
    $Progress.Fields = $Fields
    Write-SetupProgressFile -Progress $Progress
}

function Format-SetupProgress {
    # Las lineas clave=valor del archivo de avance.
    param([hashtable]$Progress)

    $inv = [Globalization.CultureInfo]::InvariantCulture
    $lineas = New-Object System.Collections.Generic.List[string]
    $lineas.Add('estado=' + $Progress.State)
    $lineas.Add('paso=' + $Progress.Step)
    $lineas.Add('detalle=' + $Progress.Detail)
    $lineas.Add('numero=' + [string]$Progress.Number)
    $lineas.Add('pasos=' + [string]$Progress.Plan.Count)
    $lineas.Add('bajado_kb=' + [string]$Progress.DoneKB)
    $lineas.Add('total_kb=' + [string]$Progress.TotalKB)
    $lineas.Add('bajado_mb=' + ([double]$Progress.DoneKB / 1024).ToString('0.0', $inv))
    $lineas.Add('total_mb=' + ([double]$Progress.TotalKB / 1024).ToString('0.0', $inv))
    $lineas.Add('segundos=' + [string][long]$Progress.Clock.Elapsed.TotalSeconds)
    if ($null -ne $Progress.Code) { $lineas.Add('codigo=' + [string]$Progress.Code) }
    if ($Progress.Error) { $lineas.Add('error=' + $Progress.Error) }
    if ($null -ne $Progress.Fields) {
        foreach ($clave in $Progress.Fields.Keys) {
            $valor = ConvertTo-AsciiText ([string]$Progress.Fields[$clave])
            if ($valor) { $lineas.Add([string]$clave + '=' + $valor) }
        }
    }
    return $lineas.ToArray()
}

function Write-SetupProgressFile {
    # Escribe el archivo entero en uno aparte y lo cambia de golpe. Si Inno
    # lo esta leyendo justo en ese momento, se deja para la vez siguiente: el
    # avance nunca hace fallar la instalacion.
    param([hashtable]$Progress)

    if ($null -eq $Progress) { return }
    $Progress.LastMs = $Progress.Clock.ElapsedMilliseconds
    $texto = ((Format-SetupProgress -Progress $Progress) -join "`r`n") + "`r`n"
    $parcial = $Progress.Path + '.part'
    try {
        $dir = Split-Path -Parent $Progress.Path
        if ($dir -and -not [IO.Directory]::Exists($dir)) { [void][IO.Directory]::CreateDirectory($dir) }
        [IO.File]::WriteAllText($parcial, $texto, [Text.Encoding]::ASCII)
        if ([IO.File]::Exists($Progress.Path)) {
            # Sin copia de respaldo; $null llegaria como '' y Replace falla.
            [IO.File]::Replace($parcial, $Progress.Path, [NullString]::Value)
        } else {
            [IO.File]::Move($parcial, $Progress.Path)
        }
    } catch {
        try { if ([IO.File]::Exists($parcial)) { [IO.File]::Delete($parcial) } } catch { }
    }
}

# --------------------------------------------------------------------------
# Descargar contando lo que se lleva.
# --------------------------------------------------------------------------

function Save-UrlToFile {
    # Baja Url a Path leyendo por partes, con el proxy del sistema, y llama a
    # OnProgress (bajado, total) mientras baja; total es 0 si el servidor no
    # lo dice. Devuelve los bytes bajados. Un error se lanza tal cual: los
    # reintentos los decide quien llama. Sirve tambien con file:///, para las
    # pruebas.
    param(
        [string]$Url,
        [string]$Path,
        [scriptblock]$OnProgress = $null,
        [int]$TimeoutSeconds = 60
    )

    $pedido = [Net.WebRequest]::Create($Url)
    if ($pedido -is [Net.HttpWebRequest]) {
        $proxy = [Net.WebRequest]::GetSystemWebProxy()
        if ($proxy) {
            $proxy.Credentials = [Net.CredentialCache]::DefaultCredentials
            $pedido.Proxy = $proxy
        }
        $pedido.UserAgent = 'ReadAloud-setup'
        $pedido.Timeout = $TimeoutSeconds * 1000
        $pedido.ReadWriteTimeout = $TimeoutSeconds * 1000
        $pedido.AllowAutoRedirect = $true
    }

    $respuesta = $pedido.GetResponse()
    $bajado = 0L
    try {
        $total = [long]$respuesta.ContentLength
        if ($total -lt 0) { $total = 0L }
        $entrada = $respuesta.GetResponseStream()
        $salida = [IO.File]::Create($Path)
        try {
            $buffer = New-Object byte[] 262144
            if ($null -ne $OnProgress) { & $OnProgress 0L $total }
            while (($n = $entrada.Read($buffer, 0, $buffer.Length)) -gt 0) {
                $salida.Write($buffer, 0, $n)
                $bajado += $n
                if ($null -ne $OnProgress) { & $OnProgress $bajado $total }
            }
        } finally {
            $salida.Dispose()
            $entrada.Dispose()
        }
        if ($total -gt 0 -and $bajado -ne $total) {
            throw ('La descarga se corto: llegaron {0} de {1} bytes.' -f $bajado, $total)
        }
    } finally {
        $respuesta.Close()
    }
    return $bajado
}

function Get-DesktopPSModulePath {
    # Las carpetas de modulos para Windows PowerShell 5.1, sin las de
    # PowerShell 7. Un 5.1 abierto desde PowerShell 7 (una terminal, o un
    # programa abierto desde ella, como el instalador) hereda su
    # PSModulePath y carga sus modulos: el Expand-Archive de la 7 falla en
    # 5.1 con "Cannot find an overload for ExtractToDirectory and the argument
    # count: 3" (visto el 30 nov al probar el instalador). Se quitan
    # Documentos\PowerShell\Modules, Program Files\PowerShell\Modules, las de
    # PowerShell\7 y las de la version de la Microsoft Store.
    param([string]$Path)
    $quedan = foreach ($p in @(([string]$Path) -split ';')) {
        $t = $p.Trim()
        if (-not $t) { continue }
        $sin = $t.TrimEnd('\')
        if ($sin -match '(^|\\)PowerShell\\Modules$') { continue }
        if ($sin -match '(^|\\)PowerShell\\\d+(\\|$)') { continue }
        if ($sin -match '\\Microsoft\.PowerShell_[^\\]*(\\|$)') { continue }
        $t
    }
    return (@($quedan) -join ';')
}

function New-AppShortcuts {
    # "Yomika-Voice" en cada carpeta (escritorio y menu Inicio), para volver a
    # abrirlo despues de cerrarlo: abre el programa si hace falta y muestra los
    # ajustes. Uno que ya existe no se toca: puede ser de la instalacion con el
    # instalador. El que dejo esta misma copia con el nombre anterior (hasta la
    # 1.11) se quita. Devuelve los creados.
    param([string]$Root, [string]$IconPath, [string[]]$Folders)
    $shell = New-Object -ComObject WScript.Shell
    foreach ($carpeta in $Folders) {
        if (-not $carpeta -or -not (Test-Path -LiteralPath $carpeta)) { continue }
        $anterior = Join-Path $carpeta 'Read Aloud.lnk'
        if ((Test-Path -LiteralPath $anterior) -and ($shell.CreateShortcut($anterior).WorkingDirectory.TrimEnd('\') -eq $Root.TrimEnd('\'))) {
            Remove-Item -LiteralPath $anterior -Force
        }
        $ruta = Join-Path $carpeta 'Yomika-Voice.lnk'
        if (Test-Path -LiteralPath $ruta) { continue }
        $a = $shell.CreateShortcut($ruta)
        $a.TargetPath = Join-Path ([Environment]::SystemDirectory) 'wscript.exe'
        $a.Arguments = '"' + (Join-Path $Root 'abrir_ajustes_read_aloud.vbs') + '"'
        $a.WorkingDirectory = $Root
        if (Test-Path -LiteralPath $IconPath) { $a.IconLocation = $IconPath }
        $a.Description = 'Yomika-Voice'
        $a.Save()
        $ruta
    }
}
