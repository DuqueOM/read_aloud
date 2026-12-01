#
# ReadAloud.Languages.ps1
# Los idiomas que conoce Read Aloud (docs\adr\0018-paquetes-de-idiomas.md):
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
    # 'estable' o 'beta'. Un idioma sin Estado es beta: estable es solo el que
    # paso las pruebas de calidad de es-en.
    param([hashtable]$Catalog, [string]$Lang)
    $fila = Get-LanguageEntry -Catalog $Catalog -Lang $Lang
    if ($null -ne $fila -and ([string]$fila.Estado) -eq 'estable') { return 'estable' }
    return 'beta'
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
