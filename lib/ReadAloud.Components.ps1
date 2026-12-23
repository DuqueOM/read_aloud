#
# ReadAloud.Components.ps1
# Las piezas que se bajan aparte (voces, traductores y diccionario): que hay de
# cada una, cuanto ocupa, que falta, como se quita y como se comprueba. Lo usan
# setup.ps1 (-Component, -RemoveComponent, -Repair) y la pagina "Descargas y
# reparacion" de Ajustes. Solo ASCII.
#
# Piezas: voices (Piper y la voz de cada idioma), basic (Bergamot), high
# (Hy-MT2 1.8B), 7b (Hy-MT2 7B), dictionary y kokoro (la voz natural sin
# tarjeta, ADR 0020). high y 7b comparten llama.cpp.

function Get-ComponentParts {
    # Los archivos de una pieza: File, Bytes (lo que pesa su descarga), Url,
    # License y Shared (si tambien es de otra pieza). Voices: idioma -> nombre
    # de su voz de Piper. Langs: los idiomas activos.
    param([string]$Id, [hashtable]$Paths, [hashtable]$Catalog, [hashtable]$TranslateCatalog, [string[]]$Langs = @(), [hashtable]$Voices = @{})

    $items = switch ($Id) {
        'basic' { @($TranslateCatalog.Basica) + @($Langs | ForEach-Object { Get-TranslationPieces -Catalog $Catalog -Lang $_ }) }
        'high'  { $TranslateCatalog.Alta }
        '7b'    { @($TranslateCatalog.Alta | Where-Object { $_.Tipo -eq 'zip' }) + @($TranslateCatalog.Modelo7B) }
    }
    foreach ($i in @($items | Where-Object { $null -ne $_ })) {
        $destino = Join-Path $Paths.TranslateDir $i.Destino
        $tal = $i.Tipo -ne 'zip' -and $i.Tipo -ne 'gz'
        @{ File = $(if ($i.Tipo -eq 'zip') { Join-Path $destino 'llama-server.exe' } else { $destino }); Bytes = [long]$i.Bytes
            Size = $(if ($tal) { [long]$i.Bytes } else { 0 }); Url = [string]$i.Url; Shared = ($i.Tipo -eq 'zip') }
    }
    if ($Id -eq 'voices') {
        @{ File = $Paths.PiperExe; Bytes = 22477236; Size = 0; Url = 'https://github.com/rhasspy/piper'; Shared = $false }
        $conocidas = Get-PiperVoiceCatalog -Catalog $Catalog
        foreach ($l in @($Voices.Keys | Sort-Object)) {
            $v = $conocidas[[string]$Voices[$l]]
            @{ File = Join-Path $Paths.VoicesDir ([string]$Voices[$l] + '.onnx'); Bytes = $(if ($v) { [long]$v.Bytes } else { 0 })
                Size = $(if ($v) { [long]$v.Bytes } else { 0 }); Url = $(if ($v) { $v.ModelUrl } else { '' }); Shared = $false }
            @{ File = Join-Path $Paths.VoicesDir ([string]$Voices[$l] + '.onnx.json'); Bytes = 0; Size = 0; Url = $(if ($v) { $v.ModelUrl } else { '' }); Shared = $false }
        }
    }
    if ($Id -eq 'kokoro') {
        foreach ($a in @(Get-KokoroFiles -Catalog $Catalog)) {
            @{ File = Join-Path $Paths.KokoroDir $a.Name; Bytes = $a.Bytes; Size = $a.Bytes; Url = $a.Url; Shared = $false }
        }
    }
    if ($Id -eq 'dictionary') {
        foreach ($p in @(Get-DictionaryPieces -Catalog $Catalog -Langs (@(@('es', 'en') + $Langs) | Select-Object -Unique))) {
            foreach ($a in @($p.Archivos)) {
                # La descarga es una por pieza: se cuenta con su primer archivo.
                @{ File = Join-Path (Join-Path $Paths.DictionaryDir $p.Destino) $a; Bytes = $(if ($a -eq @($p.Archivos)[0]) { [long]$p.Bytes } else { 0 })
                    Size = 0; Url = [string]$p.Url; Shared = $false }
            }
        }
    }
}

function Get-ComponentPaths {
    # Lo que una pieza ocupa en el disco y lo que se va al quitarla. llama.cpp
    # es de high y de 7b: se cuenta, y se quita, con la ultima que quede.
    param([string]$Id, [hashtable]$Paths)

    $modelos = Join-Path $Paths.TranslateDir 'modelos'
    $rutas = switch ($Id) {
        'voices'     { $Paths.PiperDir; $Paths.VoicesDir }
        'basic'      { Join-Path $Paths.TranslateDir 'translateLocally' }
        'dictionary' { $Paths.DictionaryDir }
        'kokoro'     { $Paths.KokoroDir }
        { $_ -in 'high', '7b' } {
            $mio = Join-Path $modelos $(if ($Id -eq 'high') { 'Hy-MT2-1.8B-Q4_K_M.gguf' } else { 'Hy-MT2-7B-Q4_K_M.gguf' })
            $mio
            $otros = @(Get-ChildItem -LiteralPath $modelos -Filter '*.gguf' -File -ErrorAction SilentlyContinue | Where-Object { $_.FullName -ne $mio })
            if ($otros.Count -eq 0) { Join-Path $Paths.TranslateDir 'llama' }
        }
    }
    return @($rutas | Where-Object { Test-Path -LiteralPath $_ })
}

function Get-PathBytes {
    param([string[]]$Path)
    $total = [long]0
    foreach ($r in @($Path | Where-Object { $_ })) {
        foreach ($f in @(Get-ChildItem -LiteralPath $r -Recurse -File -Force -ErrorAction SilentlyContinue)) { $total += $f.Length }
    }
    return $total
}

function Get-ComponentState {
    # State: 'installed', 'partial' o 'missing'; Disk: lo que ocupa; Missing: lo
    # que se bajaria; Hosts: de donde.
    param([string]$Id, [hashtable]$Paths, [hashtable]$Catalog, [hashtable]$TranslateCatalog, [string[]]$Langs = @(), [hashtable]$Voices = @{})

    $partes = @(Get-ComponentParts @PSBoundParameters)
    $faltan = @($partes | Where-Object { -not (Test-Path -LiteralPath $_.File) -or ($_.Size -gt 0 -and (Get-Item -LiteralPath $_.File).Length -ne $_.Size) })
    $propias = @($partes | Where-Object { -not $_.Shared })
    $tiene = @($propias | Where-Object { Test-Path -LiteralPath $_.File }).Count -gt 0
    $bajar = [long]0
    # Un diccionario al que le falta cualquier archivo se baja entero.
    $urls = @($faltan | ForEach-Object { $_.Url } | Select-Object -Unique)
    foreach ($p in $partes) { if ($urls -contains $p.Url -and ($Id -eq 'dictionary' -or $faltan -contains $p)) { $bajar += $p.Bytes } }
    return @{
        Id = $Id
        State = $(if ($faltan.Count -eq 0) { 'installed' } elseif ($tiene) { 'partial' } else { 'missing' })
        Disk = Get-PathBytes -Path (Get-ComponentPaths -Id $Id -Paths $Paths)
        Missing = $bajar
        Hosts = @($(if ($urls.Count) { $urls } else { $partes | ForEach-Object { $_.Url } }) | Where-Object { $_ } | ForEach-Object { ([Uri]$_).Host } | Select-Object -Unique)
    }
}

function Get-ComponentLimits {
    # Lo que decide si el equipo puede con cada traductor, igual que en el
    # instalador: la RAM, AVX2 y la memoria de la tarjeta NVIDIA. FolderBytes:
    # lo que ocupan Folders (Qwen3-TTS, miles de archivos).
    param([string[]]$Folders = @())

    Add-Type -AssemblyName Microsoft.VisualBasic
    if (-not ('ReadAloud.Cpu' -as [type])) {
        Add-Type -Namespace ReadAloud -Name Cpu -MemberDefinition '[System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern bool IsProcessorFeaturePresent(uint feature);'
    }
    return @{
        RamGB       = (New-Object Microsoft.VisualBasic.Devices.ComputerInfo).TotalPhysicalMemory / 1GB
        Avx2        = [ReadAloud.Cpu]::IsProcessorFeaturePresent(40)
        VramGB      = Get-NvidiaVramGB
        FolderBytes = Get-PathBytes -Path $Folders
    }
}

function Get-ComponentBlock {
    # Por que el equipo no puede con una pieza: 'avx2', 'ram', 'vram' o ''. Un
    # equipo de 12 GB informa algo menos (la memoria reservada), y una tarjeta
    # de 8 GB tambien.
    param([string]$Id, [hashtable]$Limits)
    if ($null -eq $Limits -or $Limits.Unknown -or $Id -notin 'high', '7b', 'kokoro') { return '' }
    if (-not $Limits.Avx2) { return 'avx2' }
    if ($Id -eq 'kokoro') { return $(if ($Limits.RamGB -lt 7) { 'ram8' } else { '' }) }
    if ($Limits.RamGB -lt 11) { return 'ram' }
    if ($Id -eq '7b' -and $Limits.VramGB -lt 7.3) { return 'vram' }
    return ''
}

function Format-ComponentSize {
    # 1170000000 -> "1,17 GB"; 112000000 -> "112 MB" (con la coma o el punto de
    # Windows).
    param([long]$Bytes)
    if ($Bytes -ge 10e9) { return '{0:N1} GB' -f ($Bytes / 1e9) }
    if ($Bytes -ge 1e9) { return '{0:N2} GB' -f ($Bytes / 1e9) }
    return '{0:N0} MB' -f [Math]::Max(1, [Math]::Round($Bytes / 1e6))
}

# --------------------------------------------------------------------------
# Sumas de lo extraido. El catalogo trae el sha256 de cada descarga; lo que sale
# de un gz o de un zip se anota aqui al instalarlo (sumas.txt, "sha256 ruta"),
# para poder comprobarlo despues.
# --------------------------------------------------------------------------
function Read-ComponentSums {
    param([string]$Dir)
    $sumas = [ordered]@{}
    $archivo = Join-Path $Dir 'sumas.txt'
    if (Test-Path -LiteralPath $archivo) {
        foreach ($l in [IO.File]::ReadAllLines($archivo)) { if ($l -match '^([0-9a-f]{64}) (.+)$') { $sumas[$Matches[2]] = $Matches[1] } }
    }
    return $sumas
}

function Get-ComponentItemFiles {
    # Los archivos de Item (uno, o una carpeta entera), como rutas dentro de Dir.
    param([string]$Dir, [string]$Item)
    $ruta = Join-Path $Dir $Item
    $raiz = (Get-Item -LiteralPath $Dir).FullName.TrimEnd('\') + '\'
    return @(Get-ChildItem -LiteralPath $ruta -Recurse -File -Force -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName.Substring($raiz.Length) })
}

function Save-ComponentSums {
    param([string]$Dir, [string]$Item)
    $sumas = Read-ComponentSums -Dir $Dir
    foreach ($k in @($sumas.Keys)) { if ($k -eq $Item -or $k.StartsWith($Item + '\', [StringComparison]::OrdinalIgnoreCase)) { $sumas.Remove($k) } }
    foreach ($f in @(Get-ComponentItemFiles -Dir $Dir -Item $Item)) { $sumas[$f] = (Get-FileHash -LiteralPath (Join-Path $Dir $f) -Algorithm SHA256).Hash.ToLowerInvariant() }
    [IO.File]::WriteAllLines((Join-Path $Dir 'sumas.txt'), [string[]]@($sumas.Keys | ForEach-Object { $sumas[$_] + ' ' + $_ }))
}

function Test-ComponentSums {
    # 'ok', 'mal' (algo falta o cambio) o 'sin' (se instalo antes de que se
    # anotaran las sumas).
    param([string]$Dir, [string]$Item)
    $sumas = Read-ComponentSums -Dir $Dir
    $suyas = @($sumas.Keys | Where-Object { $_ -eq $Item -or $_.StartsWith($Item + '\', [StringComparison]::OrdinalIgnoreCase) })
    if ($suyas.Count -eq 0) { return 'sin' }
    foreach ($f in $suyas) {
        $ruta = Join-Path $Dir $f
        if (-not (Test-Path -LiteralPath $ruta) -or (Get-FileHash -LiteralPath $ruta -Algorithm SHA256).Hash -ne $sumas[$f]) { return 'mal' }
    }
    return 'ok'
}

function Get-SetupOptionsText {
    # Las opciones de runtime\opciones_instalacion.txt segun lo que hay en el
    # disco: sin esto, "Instalar o reparar" y la actualizacion volverian a
    # bajar lo que la persona quito. Wanted: pieza -> si se quiere, para la que
    # se acaba de bajar o de quitar, aunque haya quedado a medias.
    param([hashtable]$Paths, [hashtable]$Wanted = @{})

    $modelos = Join-Path $Paths.TranslateDir 'modelos'
    $hay = @{
        basic      = Test-Path -LiteralPath (Join-Path $Paths.TranslateDir 'translateLocally\translateLocally.exe')
        high       = Test-Path -LiteralPath (Join-Path $modelos 'Hy-MT2-1.8B-Q4_K_M.gguf')
        '7b'       = Test-Path -LiteralPath (Join-Path $modelos 'Hy-MT2-7B-Q4_K_M.gguf')
        dictionary = Test-Path -LiteralPath (Join-Path $Paths.DictionaryDir 'wikdict-en-es')
        kokoro     = Test-KokoroInstalled -Dir $Paths.KokoroDir
    }
    foreach ($k in $Wanted.Keys) { $hay[$k] = [bool]$Wanted[$k] }
    $opciones = @(
        if (-not ($hay.basic -or $hay.high -or $hay['7b'])) { '-SkipTranslation' }
        elseif (-not $hay.basic) { '-SkipBasicTranslation' }
        if ($hay.high) { '-TranslationHigh' }
        if ($hay['7b']) { '-Translation7B' }
        if (-not $hay.dictionary) { '-SkipDictionary' }
        if ($hay.kokoro) { '-Kokoro' }
    )
    return ($opciones -join ' ')
}

function Remove-ToRecycleBin {
    # A la Papelera. Si algo no cabe en ella, Windows pregunta antes de borrarlo
    # del todo; si la persona dice que no, o un archivo esta en uso, falla.
    param([string[]]$Path)
    Add-Type -AssemblyName Microsoft.VisualBasic
    foreach ($r in @($Path | Where-Object { $_ })) {
        if (Test-Path -LiteralPath $r -PathType Container) { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($r, 'OnlyErrorDialogs', 'SendToRecycleBin', 'ThrowException') }
        elseif (Test-Path -LiteralPath $r) { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($r, 'OnlyErrorDialogs', 'SendToRecycleBin', 'ThrowException') }
    }
}

function Remove-PartialDownloads {
    # Solo carpetas temporales de esta operacion. No seguir enlaces y no
    # adivinar la propiedad de restos antiguos ni de otros instaladores.
    param([hashtable]$Paths, [string]$DownloadId)
    if ($DownloadId -cnotmatch '\A[0-9a-f]{32}\z') { return }
    $pattern = '\A_(descarga|extraer)_' + $DownloadId + '_[0-9a-f]{8}\z'
    foreach ($dir in $Paths.TranslateDir, $Paths.DictionaryDir, $Paths.VoicesDir, $Paths.KokoroDir) {
        if (!$dir -or ![IO.Path]::IsPathRooted($dir)) { continue }
        try {
            $root = Get-Item -LiteralPath $dir -Force -ErrorAction Stop
            if (!$root.PSIsContainer -or ($root.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
            foreach ($d in $root.EnumerateDirectories()) {
                if ($d.Name -cnotmatch $pattern -or $d.Parent.FullName -ne $root.FullName) { continue }
                $pending = [Collections.Generic.Stack[IO.DirectoryInfo]]::new()
                $pending.Push($d)
                $safe = $true
                while ($pending.Count -and $safe) {
                    $next = $pending.Pop()
                    if ($next.Attributes -band [IO.FileAttributes]::ReparsePoint) { $safe = $false; break }
                    foreach ($item in $next.EnumerateFileSystemInfos()) {
                        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { $safe = $false; break }
                        if ($item -is [IO.DirectoryInfo]) { $pending.Push($item) }
                    }
                }
                if ($safe) { Remove-Item -LiteralPath $d.FullName -Recurse -Force -ErrorAction Stop }
            }
        } catch { continue }
    }
}

# --------------------------------------------------------------------------
# Al desinstalar (quitar_descargas.ps1): se va lo que bajo setup.ps1 y se queda
# lo que alguien agrego a mano en las mismas carpetas (una voz de Piper, otro
# modelo .gguf, otro diccionario).
# --------------------------------------------------------------------------
function Get-DownloadedItems {
    # Lo que setup.ps1 puede haber instalado, de todos los idiomas y voces del
    # catalogo. Tree: la carpeta entera es suya (setup.ps1 la reemplaza entera).
    # Sha256 y Bytes: lo que tiene que ser para darlo por suyo, si se sabe.
    param([hashtable]$Paths, [hashtable]$Catalog, [hashtable]$TranslateCatalog)

    foreach ($v in (Get-PiperVoiceCatalog -Catalog $Catalog).Values) {
        $modelo = Join-Path $Paths.VoicesDir ($v.Name + '.onnx')
        @{ Path = $modelo; Bytes = $v.Bytes; Sha256 = $v.Sha256 }
        @{ Path = $modelo + '.json'; Bytes = 0; Sha256 = $v.JsonSha256 }
    }
    foreach ($a in @(Get-KokoroFiles -Catalog $Catalog)) { @{ Path = Join-Path $Paths.KokoroDir $a.Name; Bytes = $a.Bytes; Sha256 = $a.Sha256 } }

    $sumas = Read-ComponentSums -Dir $Paths.TranslateDir
    $piezas = @($TranslateCatalog.Basica) + @($TranslateCatalog.Alta) + @($TranslateCatalog.Modelo7B) +
        @(Get-CatalogLanguages -Catalog $Catalog | ForEach-Object { Get-TranslationPieces -Catalog $Catalog -Lang $_ })
    foreach ($i in @($piezas | Where-Object { $null -ne $_ })) {
        $ruta = Join-Path $Paths.TranslateDir $i.Destino
        if ($i.Tipo -eq 'zip') { @{ Path = $ruta; Tree = $true } }
        elseif ($i.Tipo -eq 'gz') {
            # Lo extraido: su suma, si se anoto al instalarlo.
            @{ Path = $ruta; Bytes = 0; Sha256 = [string]$sumas[[string]$i.Destino] }
            foreach ($n in 'config.intgemm8bitalpha.yml', 'model_info.json') { @{ Path = Join-Path (Split-Path -Parent $ruta) $n; Bytes = 0; Sha256 = '' } }
        } else { @{ Path = $ruta; Bytes = [long]$i.Bytes; Sha256 = [string]$i.Sha256 } }
    }
    foreach ($p in @(Get-DictionaryPieces -Catalog $Catalog)) { @{ Path = Join-Path $Paths.DictionaryDir $p.Destino; Tree = $true } }
    foreach ($i in @(Get-DictionaryReverseIndexes -Catalog $Catalog -DictionaryDir $Paths.DictionaryDir)) {
        @{ Path = $i.Path; Bytes = 0; Sha256 = '' }
        @{ Path = [IO.Path]::ChangeExtension($i.Path, '.txt'); Bytes = 0; Sha256 = '' }
    }
}

function Test-LinkInPath {
    # Si Path, o una carpeta entre Base y Path (Base incluida), es un enlace: lo
    # que hay detras puede ser de otra carpeta y no se toca.
    param([string]$Path, [string]$Base)
    $raiz = [IO.Path]::GetFullPath($Base).TrimEnd('\')
    $ruta = [IO.Path]::GetFullPath($Path).TrimEnd('\')
    if ($ruta -ne $raiz -and -not $ruta.StartsWith($raiz + '\', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    while ($true) {
        $a = try { [IO.File]::GetAttributes($ruta) } catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] { [IO.FileAttributes]::Normal } catch { return $true }
        if ($a -band [IO.FileAttributes]::ReparsePoint) { return $true }
        if ($ruta.Length -le $raiz.Length) { return $false }
        $ruta = [IO.Path]::GetDirectoryName($ruta)
    }
}

function Remove-FolderNoLinks {
    # Borra una carpeta sin entrar en los enlaces que tenga: esos se quedan.
    param([string]$Path)
    foreach ($f in [IO.Directory]::GetFiles($Path)) {
        if ([IO.File]::GetAttributes($f) -band [IO.FileAttributes]::ReparsePoint) { continue }
        [IO.File]::SetAttributes($f, [IO.FileAttributes]::Normal)
        [IO.File]::Delete($f)
    }
    foreach ($d in [IO.Directory]::GetDirectories($Path)) {
        if (-not ([IO.File]::GetAttributes($d) -band [IO.FileAttributes]::ReparsePoint)) { Remove-FolderNoLinks -Path $d }
    }
    if ([IO.Directory]::GetFileSystemEntries($Path).Count -eq 0) { [IO.Directory]::Delete($Path) }
}

function Remove-EmptyFolders {
    # Quita Path y sus subcarpetas si quedaron vacias.
    param([string]$Path)
    if (-not [IO.Directory]::Exists($Path) -or ([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::ReparsePoint)) { return }
    foreach ($d in [IO.Directory]::GetDirectories($Path)) { Remove-EmptyFolders -Path $d }
    if ([IO.Directory]::GetFileSystemEntries($Path).Count -eq 0) { try { [IO.Directory]::Delete($Path) } catch { return } }
}

function Remove-DownloadedItems {
    # Borra lo de Get-DownloadedItems que esta en el disco y es lo que bajo
    # setup.ps1. Un archivo con el nombre de uno suyo pero otro contenido se
    # queda. Devuelve Removed, Kept (otro contenido o detras de un enlace) y
    # Failed (en uso o sin permiso).
    # HashMax: por encima, un archivo con el nombre y el tamano exactos del
    # catalogo se da por suyo sin leerlo (el modelo de 4,6 GB).
    param([hashtable]$Paths, [hashtable]$Catalog, [hashtable]$TranslateCatalog, [switch]$ListOnly, [long]$HashMax = 500MB)

    $r = @{ Removed = New-Object System.Collections.Generic.List[string]; Kept = New-Object System.Collections.Generic.List[string]; Failed = New-Object System.Collections.Generic.List[string] }
    $vistos = @{}
    foreach ($i in @(Get-DownloadedItems -Paths $Paths -Catalog $Catalog -TranslateCatalog $TranslateCatalog)) {
        $ruta = [string]$i.Path
        if ($vistos.ContainsKey($ruta) -or -not (Test-Path -LiteralPath $ruta)) { continue }
        $vistos[$ruta] = $true
        if (Test-LinkInPath -Path $ruta -Base $Paths.BaseDir) { $r.Kept.Add($ruta); continue }
        try {
            if ($i.Tree) {
                if (-not $ListOnly) {
                    Remove-FolderNoLinks -Path $ruta
                    if ([IO.Directory]::Exists($ruta)) { $r.Kept.Add($ruta); continue }
                }
            } else {
                $f = New-Object IO.FileInfo($ruta)
                if (-not $f.Exists -or ($i.Bytes -gt 0 -and $f.Length -ne $i.Bytes)) { $r.Kept.Add($ruta); continue }
                if ($i.Sha256 -and ($i.Bytes -le 0 -or $f.Length -le $HashMax) -and
                    (Get-FileHash -LiteralPath $ruta -Algorithm SHA256 -ErrorAction Stop).Hash -ne $i.Sha256) { $r.Kept.Add($ruta); continue }
                if (-not $ListOnly) { $f.IsReadOnly = $false; $f.Delete() }
            }
            $r.Removed.Add($ruta)
        } catch { $r.Failed.Add($ruta) }
    }
    if ($ListOnly) { return $r }

    $carpetas = @($Paths.VoicesDir, $Paths.KokoroDir, $Paths.TranslateDir, $Paths.DictionaryDir)
    foreach ($d in $carpetas) {
        if (-not (Test-Path -LiteralPath $d) -or (Test-LinkInPath -Path $d -Base $Paths.BaseDir)) { continue }
        # Las descargas a medias llevan un nombre que solo pone setup.ps1.
        foreach ($s in @([IO.Directory]::GetDirectories($d))) {
            if ([IO.Path]::GetFileName($s) -cmatch '\A_(?:descarga|extraer)_([0-9a-f]{32})_[0-9a-f]{8}\z') { Remove-PartialDownloads -Paths $Paths -DownloadId $Matches[1] }
        }
        # sumas.txt es el registro de lo descargado: se va si no queda nada mas.
        Remove-EmptyFolders -Path $d
        $sumas = Join-Path $d 'sumas.txt'
        if ([IO.File]::Exists($sumas) -and [IO.Directory]::GetFileSystemEntries($d).Count -eq 1) { try { [IO.File]::Delete($sumas) } catch { $r.Failed.Add($sumas) } }
        Remove-EmptyFolders -Path $d
    }
    return $r
}
