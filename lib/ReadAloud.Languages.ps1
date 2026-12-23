#
# ReadAloud.Languages.ps1
# Los idiomas que conoce Yomika-Voice (docs\adr\0018-paquetes-de-idiomas.md):
# el catalogo (config\idiomas.psd1, con los datos de cada idioma en
# config\idiomas\<codigo>.json) y los ajustes que dependen de el: los idiomas
# activos, el idioma principal, el segundo idioma y a cual se traduce un
# texto.
#
# Necesita lib\ReadAloud.Core.ps1 cargado antes (Read-PowerShellDataFile,
# Test-LanguageCode, ConvertTo-LanguageList).
#
# Solo ASCII: lo que tiene tildes va en los .json, en UTF-8.

function Import-LanguageData {
    # Los datos de un idioma (config\idiomas\<codigo>.json, en UTF-8) como un
    # hashtable: cada lista de JSON queda como [string[]] y lo demas, como
    # texto o numero. Un archivo que falta da un hashtable vacio; uno roto,
    # un error.
    param([string]$Path)

    $datos = @{}
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return $datos }
    $json = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8) | ConvertFrom-Json
    foreach ($p in $json.PSObject.Properties) {
        $v = $p.Value
        if ($v -is [Array]) {
            $datos[$p.Name] = [string[]]@($v | ForEach-Object { [string]$_ })
        } elseif ($v -is [Management.Automation.PSCustomObject]) {
            $datos[$p.Name] = ConvertTo-PlainHashtable -Value $v
        } else {
            $datos[$p.Name] = $v
        }
    }
    return $datos
}

function Import-LanguageCatalog {
    # El catalogo de idiomas: config\idiomas.psd1 con los datos de cada idioma
    # (DataDir, por defecto config\idiomas) en Idiomas.<codigo>.Datos.
    # Agrega Codigos: los idiomas en su Orden. Un .json que falta deja Datos
    # vacio; uno roto, tambien, con un aviso: un error en el nombre de un
    # idioma no debe dejar mudo al lector.
    param([string]$Path, [string]$DataDir = '')

    $catalogo = Read-PowerShellDataFile -Path $Path
    if (-not $DataDir) { $DataDir = Join-Path (Split-Path -Parent $Path) 'idiomas' }
    if ($null -eq $catalogo.Idiomas) { $catalogo.Idiomas = @{} }
    if ($null -eq $catalogo.Pares) { $catalogo.Pares = @{} }

    foreach ($codigo in @($catalogo.Idiomas.Keys)) {
        $idioma = $catalogo.Idiomas[$codigo]
        $archivo = Join-Path $DataDir ($codigo + '.json')
        try {
            $idioma.Datos = Import-LanguageData -Path $archivo
        } catch {
            Write-Warning ("No pude leer {0}: {1}" -f $archivo, $_.Exception.Message)
            $idioma.Datos = @{}
        }
    }
    $catalogo.Codigos = @(Get-CatalogLanguages -Catalog $catalogo)
    return $catalogo
}

function Get-CatalogLanguages {
    # Los codigos del catalogo en su Orden (los que no lo dicen, al final y
    # por codigo).
    param([hashtable]$Catalog)

    if ($null -eq $Catalog -or $null -eq $Catalog.Idiomas) { return @() }
    $filas = foreach ($codigo in @($Catalog.Idiomas.Keys)) {
        if (-not (Test-LanguageCode -Code $codigo)) { continue }
        $orden = 1000
        if ($null -ne $Catalog.Idiomas[$codigo].Orden) { $orden = [int]$Catalog.Idiomas[$codigo].Orden }
        [pscustomobject]@{ Codigo = [string]$codigo; Orden = $orden }
    }
    return @($filas | Sort-Object Orden, Codigo | ForEach-Object { $_.Codigo })
}

function Get-LanguageEntry {
    # La fila del catalogo de un idioma, o $null.
    param([hashtable]$Catalog, [string]$Lang)
    if ($null -eq $Catalog -or $null -eq $Catalog.Idiomas) { return $null }
    $lang = ([string]$Lang).ToLowerInvariant()
    if (-not $Catalog.Idiomas.ContainsKey($lang)) { return $null }
    return $Catalog.Idiomas[$lang]
}

function Get-LanguageName {
    # El nombre de un idioma en su propio idioma ("Francais" con su tilde,
    # del .json), para que cada quien encuentre el suyo. Con -English, el
    # nombre en ingles ("French"). Sin datos, el codigo en mayusculas.
    param([hashtable]$Catalog, [string]$Lang, [switch]$English)

    $fila = Get-LanguageEntry -Catalog $Catalog -Lang $Lang
    if ($null -ne $fila) {
        if ($English -and [string]$fila.NombreIngles) { return [string]$fila.NombreIngles }
        if (-not $English -and $null -ne $fila.Datos -and [string]$fila.Datos.Nombre) { return [string]$fila.Datos.Nombre }
    }
    return ([string]$Lang).ToUpperInvariant()
}

function Get-LanguageStatus {
    # 'estable' o 'demo'. Un idioma sin Estado es demo: estable es solo el que
    # paso las pruebas de calidad de es-en.
    param([hashtable]$Catalog, [string]$Lang)
    $fila = Get-LanguageEntry -Catalog $Catalog -Lang $Lang
    if ($null -ne $fila -and ([string]$fila.Estado) -eq 'estable') { return 'estable' }
    return 'demo'
}

function Test-LanguageHighOnly {
    # Si un idioma se lee solo con la voz de alta calidad (SoloAlta en el
    # catalogo): su voz de Piper no paso las pruebas y no se ofrece para leer.
    param([hashtable]$Catalog, [string]$Lang)
    $fila = Get-LanguageEntry -Catalog $Catalog -Lang $Lang
    return ($null -ne $fila -and $fila.SoloAlta -eq $true)
}

function Get-LanguageDefaultVoice {
    # La voz de Piper por defecto de un idioma (Voz del catalogo), o la mas
    # liviana con -Fast (VozRapida). '' si no hay.
    param([hashtable]$Catalog, [string]$Lang, [switch]$Fast)
    $fila = Get-LanguageEntry -Catalog $Catalog -Lang $Lang
    if ($null -eq $fila) { return '' }
    if ($Fast) { return [string]$fila.VozRapida }
    return [string]$fila.Voz
}

function ConvertTo-LanguageCode {
    # Un idioma pedido (por -Language, por la tuberia o por un ajuste) como
    # codigo: 'Spanish' y 'English' (los nombres de la 1.5), un codigo ('fr')
    # o el nombre en ingles del catalogo ('French'). 'auto', '' o $null dan
    # 'auto'. Lo que no se reconoce da ''.
    param([string]$Value, [hashtable]$Catalog = $null)

    $v = ([string]$Value).Trim()
    if ($v -eq '' -or $v -ieq 'auto') { return 'auto' }
    if ($v -ieq 'Spanish') { return 'es' }
    if ($v -ieq 'English') { return 'en' }
    $codigo = $v.ToLowerInvariant()
    if (Test-LanguageCode -Code $codigo) { return $codigo }
    if ($null -ne $Catalog -and $null -ne $Catalog.Idiomas) {
        foreach ($c in @($Catalog.Idiomas.Keys)) {
            if (([string]$Catalog.Idiomas[$c].NombreIngles) -ieq $v) { return ([string]$c).ToLowerInvariant() }
        }
    }
    return ''
}

function Get-ActiveLanguages {
    # Los idiomas activos (el ajuste Languages) que estan en el catalogo, en
    # el orden del ajuste, con el espanol primero siempre. Sin catalogo, los
    # del ajuste tal cual.
    param([hashtable]$Settings, [hashtable]$Catalog = $null)

    $lista = @(ConvertTo-LanguageList -Value $Settings['Languages'])
    if ($null -eq $Catalog -or $null -eq $Catalog.Idiomas) { return $lista }
    return @($lista | Where-Object { $_ -eq 'es' -or $Catalog.Idiomas.ContainsKey($_) })
}

function Resolve-MainLanguage {
    # El idioma principal: al que se traduce y en el que el diccionario da la
    # traduccion (ADR 0018, opcion B). 'auto' es el de la aplicacion
    # (UiLanguage: 'es' o 'en', ya resuelto con Resolve-UiLanguage). Un
    # idioma que ya no esta activo tambien vuelve al de la aplicacion; si
    # ese tampoco esta, el espanol.
    param([string]$Setting = 'auto', [string]$UiLanguage = 'es', [string[]]$Active = @('es', 'en'))

    $activos = @($Active | ForEach-Object { ([string]$_).ToLowerInvariant() })
    $pedido = ([string]$Setting).Trim().ToLowerInvariant()
    if ($pedido -ne 'auto' -and (Test-LanguageCode -Code $pedido) -and $activos -contains $pedido) { return $pedido }
    $ui = ([string]$UiLanguage).Trim().ToLowerInvariant()
    if ($activos -contains $ui) { return $ui }
    return 'es'
}

function Resolve-SecondLanguage {
    # El segundo idioma: al que se traduce un texto que ya esta en el
    # principal. 'auto' es el ingles, o el espanol si el principal es el
    # ingles. Uno elegido que no esta activo, o que es el mismo principal,
    # cuenta como 'auto'. Si el de 'auto' tampoco esta activo, el primer
    # activo que no es el principal; '' si no hay otro.
    param([string]$Setting = 'auto', [string]$Main = 'es', [string[]]$Active = @('es', 'en'))

    $activos = @($Active | ForEach-Object { ([string]$_).ToLowerInvariant() })
    $principal = ([string]$Main).ToLowerInvariant()
    $pedido = ([string]$Setting).Trim().ToLowerInvariant()
    if ($pedido -ne 'auto' -and $pedido -ne $principal -and $activos -contains $pedido) { return $pedido }
    $auto = $(if ($principal -eq 'en') { 'es' } else { 'en' })
    if ($activos -contains $auto) { return $auto }
    foreach ($a in $activos) { if ($a -ne $principal) { return $a } }
    return ''
}

function Get-TranslationTarget {
    # A que idioma se traduce un texto de Source: al principal; si ya esta en
    # el principal, al segundo. Con es y en es lo mismo que la 1.5: el ingles
    # al espanol y el espanol al ingles. '' si no hay a donde.
    param([string]$Source, [string]$Main, [string]$Second)

    $origen = ([string]$Source).ToLowerInvariant()
    if ($origen -ne ([string]$Main).ToLowerInvariant()) { return ([string]$Main).ToLowerInvariant() }
    return ([string]$Second).ToLowerInvariant()
}

function Get-TranslationChoice {
    # Entre que idiomas se traduce y a cual. Languages: el espanol y el ingles
    # (su traduccion no depende de tener voz, como en la 1.5) y cada idioma
    # nuevo que se lee (Detect de Get-ReaderLanguages: con su voz lista). Main
    # es el principal (Resolve-MainLanguage) y Second el segundo, entre esos.
    param([hashtable]$Settings, [string[]]$Detect = @(), [string]$UiLanguage = 'es')

    $lista = New-Object System.Collections.Generic.List[string]
    foreach ($c in @(@('es', 'en') + @($Detect))) {
        $codigo = ([string]$c).Trim().ToLowerInvariant()
        if ((Test-LanguageCode -Code $codigo) -and -not $lista.Contains($codigo)) { $lista.Add($codigo) }
    }
    $disponibles = $lista.ToArray()
    $principal = Resolve-MainLanguage -Setting ([string]$Settings['MainLanguage']) -UiLanguage $UiLanguage -Active $disponibles
    $segundo = Resolve-SecondLanguage -Setting ([string]$Settings['SecondLanguage']) -Main $principal -Active $disponibles
    return @{ Languages = $disponibles; Main = $principal; Second = $segundo }
}

function Get-TranslationLanguageNames {
    # Los nombres en ingles de los idiomas del catalogo (NombreIngles), para
    # pedirle una traduccion a Hy-MT2.
    param([hashtable]$Catalog)

    $nombres = @{}
    if ($null -eq $Catalog -or $null -eq $Catalog.Idiomas) { return $nombres }
    foreach ($c in @($Catalog.Idiomas.Keys)) {
        $n = [string]$Catalog.Idiomas[$c].NombreIngles
        if ($n) { $nombres[([string]$c).ToLowerInvariant()] = $n }
    }
    return $nombres
}

# --------------------------------------------------------------------------
# Los modelos de Bergamot de un idioma (Pares.<xx-en>.Traduccion).
# --------------------------------------------------------------------------

function Get-TranslationPairNames {
    # Los pares de traduccion del catalogo que tocan un idioma ('fr-en' y
    # 'en-fr'), en orden. El espanol y el ingles no tienen: su traduccion es
    # la de config\traduccion.psd1.
    param([hashtable]$Catalog, [string]$Lang)

    $lang = ([string]$Lang).ToLowerInvariant()
    if ($null -eq $Catalog -or $null -eq $Catalog.Pares -or $lang -eq 'es' -or $lang -eq 'en') { return @() }
    return @($Catalog.Pares.Keys | Where-Object { $null -ne $Catalog.Pares[$_].Traduccion -and (([string]$_) -split '-') -contains $lang } | Sort-Object)
}

function Get-TranslationPieces {
    # Las piezas que setup.ps1 baja para traducir un idioma, como copias con
    # la Url ya resuelta (la '{Bergamot}/...' de Origenes) y su par (Pair).
    param([hashtable]$Catalog, [string]$Lang)

    $piezas = New-Object System.Collections.Generic.List[object]
    foreach ($par in @(Get-TranslationPairNames -Catalog $Catalog -Lang $Lang)) {
        foreach ($p in @($Catalog.Pares[$par].Traduccion.Piezas)) {
            $copia = @{}
            foreach ($k in $p.Keys) { $copia[$k] = $p[$k] }
            $url = [string]$p.Url
            if ($url -match '^\{([A-Za-z0-9]+)\}') {
                $origen = $Matches[1]
                if ($null -eq $Catalog.Origenes -or -not $Catalog.Origenes.ContainsKey($origen)) { throw "El origen '$origen' no esta en Origenes." }
                $url = ([string]$Catalog.Origenes[$origen]).TrimEnd('/') + $url.Substring($Matches[0].Length)
            }
            $copia.Url = $url
            $copia.Pair = [string]$par
            $piezas.Add($copia)
        }
    }
    return $piezas.ToArray()
}

function Get-LanguageDownloadInfo {
    # Lo que baja agregar un idioma: su voz, mas los modelos de traduccion y
    # los diccionarios si se piden (lo que esta instalado). Bytes y Licenses.
    param([hashtable]$Catalog, [string]$Lang, [bool]$Translation = $false, [bool]$Dictionary = $false)

    $lang = ([string]$Lang).ToLowerInvariant()
    $bytes = [long]0
    $licencias = New-Object System.Collections.Generic.List[string]
    $voz = (Get-PiperVoiceCatalog -Catalog $Catalog)[[string]$Catalog.Idiomas[$lang].Voz]
    if ($null -ne $voz) { $bytes += [long]$voz.Bytes; if ($voz.License) { $licencias.Add([string]$voz.License) } }
    if ($Translation) {
        foreach ($p in @(Get-TranslationPieces -Catalog $Catalog -Lang $lang)) {
            $bytes += [long]$p.Bytes
            $l = [string]$Catalog.Pares[$p.Pair].Traduccion.Licencia
            if ($l -and -not $licencias.Contains($l)) { $licencias.Add($l) }
        }
    }
    if ($Dictionary -and $lang -ne 'es' -and $lang -ne 'en' -and $null -ne $Catalog.Pares) {
        foreach ($par in @($Catalog.Pares.Keys | Where-Object { (([string]$_) -split '-') -contains $lang })) {
            $pieza = $Catalog.Pares[$par].Bilingue
            if ($null -eq $pieza) { continue }
            $bytes += [long]$pieza.Bytes
            if ($pieza.Licencia -and -not $licencias.Contains([string]$pieza.Licencia)) { $licencias.Add([string]$pieza.Licencia) }
        }
    }
    return @{ Bytes = $bytes; Licenses = $licencias.ToArray() }
}

function Get-UiLanguageToSave {
    # El idioma elegido al empezar el instalador (-UiLanguage) pasa a ser el
    # de la aplicacion (ADR 0018), salvo que la persona ya tenga uno puesto:
    # en sus ajustes (UserSettings, runtime\ajustes.json) o en los de config.
    param([hashtable]$Settings, [hashtable]$UserSettings = @{}, [string]$UiLanguage = '')

    $pedido = ([string]$UiLanguage).Trim().ToLowerInvariant()
    if ($pedido -ne 'es' -and $pedido -ne 'en') { return '' }
    if ($null -ne $UserSettings -and $UserSettings.ContainsKey('Language')) { return '' }
    $actual = ([string]$Settings['Language']).Trim().ToLowerInvariant()
    if ($actual -and $actual -ne 'auto') { return '' }
    return $pedido
}

function Get-LanguageSettings {
    # Lo que la app necesita saber de los idiomas, resuelto una vez: Active
    # (los activos del catalogo), Main, Second y, por idioma activo, Voice
    # (la de los ajustes o la del catalogo), Engine ('auto', 'piper' o 'qwen';
    # la voz propia solo existe en es y en: los demas van con Piper), Name y
    # Status.
    param([hashtable]$Settings, [hashtable]$Catalog, [string]$UiLanguage = 'es')

    $activos = @(Get-ActiveLanguages -Settings $Settings -Catalog $Catalog)
    $principal = Resolve-MainLanguage -Setting ([string]$Settings['MainLanguage']) -UiLanguage $UiLanguage -Active $activos
    $segundo = Resolve-SecondLanguage -Setting ([string]$Settings['SecondLanguage']) -Main $principal -Active $activos

    $porIdioma = @{}
    foreach ($lang in $activos) {
        $motor = 'piper'
        if ($lang -eq 'es' -and [string]$Settings['EngineEs']) { $motor = [string]$Settings['EngineEs'] }
        if ($lang -eq 'en' -and [string]$Settings['EngineEn']) { $motor = [string]$Settings['EngineEn'] }
        $porIdioma[$lang] = @{
            Voice  = Get-LanguageVoiceName -Settings $Settings -Lang $lang -Default (Get-LanguageDefaultVoice -Catalog $Catalog -Lang $lang)
            Engine = $motor
            Name   = Get-LanguageName -Catalog $Catalog -Lang $lang
            Status = Get-LanguageStatus -Catalog $Catalog -Lang $lang
        }
    }
    return @{ Active = $activos; Main = $principal; Second = $segundo; Languages = $porIdioma }
}

function Get-ReaderLanguages {
    # Los idiomas con los que lee el lector (el proceso residente, y
    # read_aloud.ps1 -Direct y -ShowPlan), segun los activos y las voces que
    # hay instaladas:
    #   Active     los activos del catalogo (Get-ActiveLanguages)
    #   Voices     idioma -> Get-VoiceModelPath (la voz de los ajustes o la
    #              del catalogo) de cada activo
    #   WithVoice  los activos con su propia voz lista, en orden
    #   Detect     los que se detectan al leer: el espanol; el ingles si esta
    #              activo, con su voz o, como en la 1.5, con la espanola; y
    #              cada idioma nuevo activo solo si su voz esta lista (sin
    #              ella, el lector no tendria con que leerlo)
    #   Models     idioma -> .onnx de los que se detectan; el ingles, siempre
    #              (sin su voz, o sin estar activo, con la espanola, como en
    #              la 1.5: -Language English lo pide aunque no se detecte)
    #   Missing    los idiomas nuevos activos sin su voz
    #   OnlyHigh   los idiomas con su voz de Piper lista que se leen solo con
    #              la de alta calidad (SoloAlta) y todavia no tienen una
    #              elegida: no se detectan, para no leerlos con la que no paso
    # Con es y en activos, lo mismo que la 1.5.
    param([hashtable]$Paths, [hashtable]$Settings, [hashtable]$Catalog = $null)

    $activos = @(Get-ActiveLanguages -Settings $Settings -Catalog $Catalog)
    $voces = @{}
    $conVoz = New-Object System.Collections.Generic.List[string]
    foreach ($lang in $activos) {
        $v = Get-VoiceModelPath -Paths $Paths -Settings $Settings -Lang $lang -Default (Get-LanguageDefaultVoice -Catalog $Catalog -Lang $lang)
        $voces[$lang] = $v
        if ($v.Ready) { $conVoz.Add($lang) }
    }

    $detectar = New-Object System.Collections.Generic.List[string]
    $modelos = @{}
    $faltan = New-Object System.Collections.Generic.List[string]
    $soloAlta = New-Object System.Collections.Generic.List[string]
    $motores = ConvertTo-PlainHashtable -Value $Settings['Engines']
    $es = $voces['es']
    foreach ($lang in $activos) {
        $v = $voces[$lang]
        if ($v.Ready -and (Test-LanguageHighOnly -Catalog $Catalog -Lang $lang) -and ([string]$motores[$lang]).Trim().ToLowerInvariant() -ne 'qwen') {
            $soloAlta.Add($lang)
        } elseif ($v.Ready) {
            $detectar.Add($lang)
            $modelos[$lang] = $v.Model
        } elseif ($lang -eq 'es') {
            # Sin la voz espanola el proceso residente ofrece repararla.
            $detectar.Add('es')
        } elseif ($lang -eq 'en') {
            $detectar.Add('en')
            if ($null -ne $es -and $es.Ready) { $modelos['en'] = $es.Model }
        } else {
            $faltan.Add($lang)
        }
    }
    if (-not $modelos.ContainsKey('en') -and $null -ne $es -and $es.Ready) { $modelos['en'] = $es.Model }

    return @{
        Active    = $activos
        Voices    = $voces
        WithVoice = $conVoz.ToArray()
        Detect    = $detectar.ToArray()
        Models    = $modelos
        Missing   = $faltan.ToArray()
        OnlyHigh  = $soloAlta.ToArray()
    }
}

# --------------------------------------------------------------------------
# Las voces de Piper del catalogo (Voces y Origenes.VocesPiper).
# --------------------------------------------------------------------------

function Get-PiperVoiceCatalog {
    # Las voces de Piper que sabe instalar setup.ps1, por nombre, con la
    # direccion de sus dos archivos ya armada (Origenes.VocesPiper + Ruta):
    # Name, Lang, ModelUrl, ConfigUrl, Bytes, Sha256, JsonSha256, License y
    # Attribution. Una voz sin Ruta, o con un nombre que no sirve como nombre
    # de archivo, no entra; sin Origenes.VocesPiper no entra ninguna.
    param([hashtable]$Catalog)

    $voces = @{}
    if ($null -eq $Catalog -or $null -eq $Catalog.Voces) { return $voces }
    $base = ''
    if ($null -ne $Catalog.Origenes) { $base = ([string]$Catalog.Origenes.VocesPiper).TrimEnd('/') }
    if (-not $base) { return $voces }
    foreach ($nombre in @($Catalog.Voces.Keys)) {
        $v = $Catalog.Voces[$nombre]
        if (-not (Test-VoiceName -Name $nombre) -or $null -eq $v -or -not [string]$v.Ruta) { continue }
        $url = $base + '/' + ([string]$v.Ruta).TrimStart('/')
        $voces[[string]$nombre] = @{
            Name        = [string]$nombre
            Lang        = ([string]$v.Idioma).ToLowerInvariant()
            ModelUrl    = $url + '.onnx'
            ConfigUrl   = $url + '.onnx.json'
            Bytes       = [long]$v.Bytes
            Sha256      = ([string]$v.Sha256).ToLowerInvariant()
            JsonSha256  = ([string]$v.JsonSha256).ToLowerInvariant()
            License     = [string]$v.Licencia
            Attribution = [string]$v.Atribucion
        }
    }
    return $voces
}

function Get-LanguageVoiceNames {
    # Los nombres de las voces del catalogo de un idioma, ordenados.
    param([hashtable]$Catalog, [string]$Lang)

    $lang = ([string]$Lang).ToLowerInvariant()
    if ($null -eq $Catalog -or $null -eq $Catalog.Voces) { return @() }
    return @($Catalog.Voces.Keys | Where-Object { ([string]$Catalog.Voces[$_].Idioma).ToLowerInvariant() -eq $lang } | Sort-Object)
}

function Get-FasterVoiceMap {
    # La voz mas liviana de la voz por defecto de cada idioma (Voz ->
    # VozRapida), para un equipo lento (lib\ReadAloud.Voices.ps1). Los
    # idiomas sin VozRapida no estan.
    param([hashtable]$Catalog)

    $mapa = @{}
    if ($null -eq $Catalog -or $null -eq $Catalog.Idiomas) { return $mapa }
    foreach ($codigo in @($Catalog.Idiomas.Keys)) {
        $fila = $Catalog.Idiomas[$codigo]
        if ([string]$fila.Voz -and [string]$fila.VozRapida -and [string]$fila.Voz -ne [string]$fila.VozRapida) {
            $mapa[[string]$fila.Voz] = [string]$fila.VozRapida
        }
    }
    return $mapa
}

# --------------------------------------------------------------------------
# Que idiomas instala o quita setup.ps1.
# --------------------------------------------------------------------------

function Get-SetupLanguagePlan {
    # Que voces de idioma instala setup.ps1 y que guarda en el ajuste
    # Languages (runtime\ajustes.json):
    #
    #   -Languages es,en,fr  esos (el espanol siempre); se guardan antes de
    #                        instalar, para que "Instalar o reparar las
    #                        voces" termine lo que falte
    #   -AddLanguage fr      solo la voz de ese; los activos con el se
    #                        guardan (setup.ps1 lo hace despues de instalarla
    #                        y medirla: si falla, no queda a medias)
    #   -RemoveLanguage fr   ninguna voz; los activos sin el se guardan, y
    #                        Remove dice de cual borrar las voces. El espanol
    #                        no se quita.
    #   (nada)               las de los activos (Current), sin guardar nada
    #   -SkipEnglish         sin el ingles, como en la 1.5: no se instala su
    #                        voz y, sin -Languages, no se guarda nada (el
    #                        lector solo usa los idiomas con su voz lista)
    #
    # Devuelve Install (codigos), Active (los activos despues), Save ($true
    # si hay que guardar Active), Remove ('' o el codigo) y Mode ('normal',
    # 'add' o 'remove'). Un idioma que el catalogo no tiene, o pedir dos de
    # -Languages, -AddLanguage y -RemoveLanguage a la vez, es un error.
    param(
        [hashtable]$Catalog,
        [string[]]$Current = @('es', 'en'),
        [string[]]$Languages = @(),
        [string]$Add = '',
        [string]$Remove = '',
        [switch]$SkipEnglish
    )

    $hayLista = @($Languages | Where-Object { [string]$_ }).Count -gt 0
    $pedidos = 0
    foreach ($b in @($hayLista, [bool]([string]$Add), [bool]([string]$Remove))) { if ($b) { $pedidos++ } }
    if ($pedidos -gt 1) { throw 'Usa solo una de -Languages, -AddLanguage y -RemoveLanguage.' }

    $conocido = {
        param([string]$Codigo)
        return $Codigo -eq 'es' -or ($null -ne $Catalog -and $null -ne $Catalog.Idiomas -and $Catalog.Idiomas.ContainsKey($Codigo))
    }
    $activos = @(ConvertTo-LanguageList -Value $Current)

    if ([string]$Remove) {
        $quitar = ([string]$Remove).Trim().ToLowerInvariant()
        if (-not (Test-LanguageCode -Code $quitar)) { throw ("'{0}' no es un codigo de idioma (dos letras, como fr)." -f $Remove) }
        if ($quitar -eq 'es') { throw 'El espanol no se quita: es el idioma base de Yomika-Voice.' }
        return @{ Mode = 'remove'; Install = @(); Active = @($activos | Where-Object { $_ -ne $quitar }); Save = $true; Remove = $quitar }
    }

    if ([string]$Add) {
        $agregar = ([string]$Add).Trim().ToLowerInvariant()
        if (-not (Test-LanguageCode -Code $agregar) -or -not (& $conocido $agregar)) { throw ("No conozco el idioma '{0}' (config\idiomas.psd1)." -f $Add) }
        $despues = @(ConvertTo-LanguageList -Value (@($activos) + $agregar))
        return @{ Mode = 'add'; Install = @($agregar); Active = $despues; Save = $true; Remove = '' }
    }

    $guardar = $false
    if ($hayLista) {
        $pedidosLista = @(ConvertTo-LanguageList -Value $Languages)
        # ConvertTo-LanguageList ya dejo fuera lo que no es un codigo; lo
        # que se escribio y no quedo tambien es un error.
        $escritos = @(foreach ($v in $Languages) { ([string]$v) -split '[,;\s]+' } ) | Where-Object { $_ } | ForEach-Object { $_.Trim().ToLowerInvariant() }
        foreach ($e in $escritos) {
            if (-not (Test-LanguageCode -Code $e) -or -not (& $conocido $e)) { throw ("No conozco el idioma '{0}' (config\idiomas.psd1)." -f $e) }
        }
        $activos = $pedidosLista
        $guardar = $true
    } else {
        $activos = @($activos | Where-Object { & $conocido $_ })
    }
    if ($SkipEnglish) { $activos = @($activos | Where-Object { $_ -ne 'en' }) }
    return @{ Mode = 'normal'; Install = @($activos); Active = @($activos); Save = $guardar; Remove = '' }
}

function Get-VoicesToRemove {
    # Las voces que se borran al quitar un idioma: las del catalogo de ese
    # idioma y la elegida para el (Voices), menos las que use otro idioma
    # que sigue activo.
    param([hashtable]$Catalog, [hashtable]$Settings, [string]$Lang, [string[]]$Active = @())

    $lang = ([string]$Lang).ToLowerInvariant()
    $nombres = New-Object System.Collections.Generic.List[string]
    foreach ($n in @(Get-LanguageVoiceNames -Catalog $Catalog -Lang $lang)) { if (-not $nombres.Contains($n)) { $nombres.Add($n) } }
    $elegida = Get-LanguageVoiceName -Settings $Settings -Lang $lang
    if ((Test-VoiceName -Name $elegida) -and -not $nombres.Contains($elegida)) { $nombres.Add($elegida) }

    $enUso = @(foreach ($a in @($Active)) {
        $c = ([string]$a).ToLowerInvariant()
        if ($c -eq $lang) { continue }
        Get-LanguageVoiceName -Settings $Settings -Lang $c -Default (Get-LanguageDefaultVoice -Catalog $Catalog -Lang $c)
        Get-LanguageDefaultVoice -Catalog $Catalog -Lang $c -Fast
    })
    return @($nombres | Where-Object { $enUso -notcontains $_ })
}
