#
# Desinstalar.Tests.ps1
# Lo que se borra y lo que se queda al desinstalar: quitar_descargas.ps1 y sus
# funciones (lib\ReadAloud.Components.ps1), con archivos de mentira y sin red, y
# lo que promete instalador\read_aloud.iss, leido como texto. No corre ningun
# instalador. Solo ASCII.

BeforeAll {
    $script:raiz = Split-Path -Parent $PSScriptRoot
    foreach ($m in 'Core', 'Languages', 'Dictionary', 'Voices', 'Components') { . (Join-Path $raiz "lib\ReadAloud.$m.ps1") }
    $script:iss = [IO.File]::ReadAllText((Join-Path $raiz 'instalador\read_aloud.iss'), [Text.Encoding]::UTF8)

    function New-Texto {
        param([string]$Ruta, [string]$Texto = 'x')
        [void](New-Item -ItemType Directory -Path (Split-Path -Parent $Ruta) -Force)
        [IO.File]::WriteAllText($Ruta, $Texto)
        return $Ruta
    }
    function Get-Suma { param([string]$Ruta) return (Get-FileHash -LiteralPath $Ruta -Algorithm SHA256).Hash.ToLowerInvariant() }
    function New-Instalacion {
        # Un catalogo chico con las sumas de los archivos de mentira.
        $script:base = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
        $script:rutas = Get-ReadAloudPaths -PiperBaseDir $base
        $t = $rutas.TranslateDir
        $voz = New-Texto (Join-Path $rutas.VoicesDir 'es_MX-prueba-high.onnx') 'voz descargada'
        $json = New-Texto ($voz + '.json') '{ "descargada": 1 }'
        $kokoro = New-Texto (Join-Path $rutas.KokoroDir 'model.onnx') 'kokoro'
        $exe = New-Texto (Join-Path $t 'translateLocally\translateLocally.exe') 'exe'
        $gguf = New-Texto (Join-Path $t 'modelos\Bajado.gguf') 'modelo'
        $script:par = Join-Path $t 'translateLocally\models\en-es-base-memory'
        foreach ($n in 'model.bin', 'config.intgemm8bitalpha.yml', 'model_info.json') { [void](New-Texto (Join-Path $par $n) $n) }
        [void](New-Texto (Join-Path $t 'llama\llama-server.exe')); [void](New-Texto (Join-Path $t 'llama\sub\ggml.dll'))
        Save-ComponentSums -Dir $t -Item 'translateLocally\models\en-es-base-memory\model.bin'
        $d = $rutas.DictionaryDir
        foreach ($n in 'wikdict\pieza.txt', 'wikdict\stardict.idx', 'inverso\es-en.tsv', 'inverso\es-en.txt', 'sumas.txt') { [void](New-Texto (Join-Path $d $n)) }
        $script:datos = @{
            Paths = $rutas
            Catalog = @{
                Origenes = @{ VocesPiper = 'https://x.test/voces'; Kokoro = 'https://x.test/kokoro' }
                Voces = @{ 'es_MX-prueba-high' = @{ Idioma = 'es'; Ruta = 'es/p'; Bytes = (Get-Item $voz).Length; Sha256 = (Get-Suma $voz); JsonSha256 = (Get-Suma $json) } }
                Kokoro = @{ Archivos = @(@{ Nombre = 'model.onnx'; Bytes = (Get-Item $kokoro).Length; Sha256 = (Get-Suma $kokoro) }) }
                Idiomas = @{}
                Pares = @{ 'es-en' = @{ Inverso = 'en-es' }; 'en-es' = @{ Bilingue = @{ Id = 'w'; Url = 'https://x.test/w.zip'; Destino = 'wikdict'; Archivos = @('stardict.idx') } } }
            }
            TranslateCatalog = @{
                Basica = @(
                    @{ Id = 'translatelocally'; Url = 'https://x.test/t.exe'; Bytes = 3; Sha256 = (Get-Suma $exe); Destino = 'translateLocally\translateLocally.exe'; Tipo = 'archivo' }
                    @{ Id = 'm'; Url = 'https://x.test/m.gz'; Bytes = 1; Sha256 = 'f'; Destino = 'translateLocally\models\en-es-base-memory\model.bin'; Tipo = 'gz' })
                Alta = @(
                    @{ Id = 'llama'; Url = 'https://x.test/l.zip'; Bytes = 1; Sha256 = 'f'; Destino = 'llama'; Tipo = 'zip' }
                    @{ Id = 'g'; Url = 'https://x.test/g.gguf'; Bytes = 6; Sha256 = (Get-Suma $gguf); Destino = 'modelos\Bajado.gguf'; Tipo = 'archivo' })
                Modelo7B = @()
            }
        }
    }
    function Get-Resto { if (Test-Path $base) { @(Get-ChildItem $base -Recurse -File -Force | ForEach-Object { $_.FullName.Substring((Get-Item $base).FullName.Length + 1) } | Sort-Object) } }
}

Describe 'Lo descargado y lo agregado a mano' {
    BeforeEach { New-Instalacion }

    It 'sin nada agregado, no queda nada de lo descargado, ni las carpetas' {
        $r = Remove-DownloadedItems @datos
        $r.Failed.Count | Should -Be 0
        $r.Kept.Count | Should -Be 0
        Get-Resto | Should -BeNullOrEmpty
        foreach ($d in 'voices', 'kokoro', 'traduccion', 'diccionario') { Join-Path $base $d | Should -Not -Exist }
    }

    It 'se queda lo agregado a mano: una voz, un modelo, un par de traduccion y un diccionario' {
        $mios = 'voices\en_GB-alba-medium.onnx', 'voices\en_GB-alba-medium.onnx.json', 'traduccion\modelos\translategemma-4b.gguf',
            'traduccion\translateLocally\models\en-ca-base-memory\model.bin', 'diccionario\mio\stardict.idx', 'kokoro\otra.bin'
        foreach ($m in $mios) { [void](New-Texto (Join-Path $base $m) "mio $m") }
        [void](Remove-DownloadedItems @datos)
        # El registro de sumas acompana a lo que queda.
        @(Get-Resto | Where-Object { $_ -notlike '*\sumas.txt' }) | Should -Be @($mios | Sort-Object)
        foreach ($m in $mios) { [IO.File]::ReadAllText((Join-Path $base $m)) | Should -BeExactly "mio $m" }
    }

    It 'un archivo con el nombre de uno descargado y otro contenido se queda, con el mismo tamano o con otro' {
        [void](New-Texto (Join-Path $rutas.VoicesDir 'es_MX-prueba-high.onnx') 'voz reentrenad')
        [void](New-Texto (Join-Path $rutas.TranslateDir 'modelos\Bajado.gguf') 'otro mas largo')
        [void](New-Texto (Join-Path $par 'model.bin') 'cambiado')
        $r = Remove-DownloadedItems @datos
        $r.Kept.Count | Should -Be 3
        [IO.File]::ReadAllText((Join-Path $rutas.VoicesDir 'es_MX-prueba-high.onnx')) | Should -BeExactly 'voz reentrenad'
        Join-Path $rutas.TranslateDir 'modelos\Bajado.gguf' | Should -Exist
        Join-Path $par 'model.bin' | Should -Exist
    }

    It 'los ajustes, el historial y las anclas no se tocan' {
        $mios = 'runtime\ajustes.json', 'runtime\eventos_2026-12.jsonl', 'runtime\terminos_usuario_es.tsv', 'anclas\a.wav'
        foreach ($m in $mios) { [void](New-Texto (Join-Path $base $m)) }
        [void](Remove-DownloadedItems @datos)
        Get-Resto | Should -Be @($mios | Sort-Object)
    }

    It 'las descargas a medias se van; una carpeta con un nombre parecido, no' {
        $id = [Guid]::NewGuid().ToString('N')
        [void](New-Texto (Join-Path $rutas.VoicesDir "_descarga_${id}_0123abcd\a.onnx"))
        [void](New-Texto (Join-Path $rutas.VoicesDir '_descarga_mia\a.onnx'))
        [void](Remove-DownloadedItems @datos)
        Get-Resto | Should -Be @('voices\_descarga_mia\a.onnx')
    }

    It 'un archivo en uso se anota y lo demas se borra; al soltarlo, se va' {
        $f = [IO.File]::Open((Join-Path $rutas.KokoroDir 'model.onnx'), 'Open', 'Read', 'None')
        try { $r = Remove-DownloadedItems @datos } finally { $f.Dispose() }
        $r.Failed.Count | Should -Be 1
        Get-Resto | Should -Be @('kokoro\model.onnx')
        (Remove-DownloadedItems @datos).Failed.Count | Should -Be 0
        Get-Resto | Should -BeNullOrEmpty
    }

    It 'con -ListOnly dice lo mismo y no borra nada' {
        $antes = Get-Resto
        $lista = Remove-DownloadedItems @datos -ListOnly
        Get-Resto | Should -Be $antes
        @($lista.Removed | Sort-Object) | Should -Be @((Remove-DownloadedItems @datos).Removed | Sort-Object)
    }

    It 'un archivo de solo lectura descargado tambien se va' {
        foreach ($f in (Join-Path $rutas.KokoroDir 'model.onnx'), (Join-Path $rutas.TranslateDir 'llama\sub\ggml.dll')) { (Get-Item $f).IsReadOnly = $true }
        (Remove-DownloadedItems @datos).Failed.Count | Should -Be 0
        Get-Resto | Should -BeNullOrEmpty
    }
}

Describe 'Las carpetas enlazadas' {
    BeforeEach {
        New-Instalacion
        $script:fuera = Join-Path $TestDrive ('fuera_' + [Guid]::NewGuid().ToString('N'))
    }

    It 'con <Que> enlazada a otro sitio, lo de alla no se toca' -TestCases @(
        @{ Que = 'voices' }, @{ Que = 'traduccion' }, @{ Que = 'diccionario\wikdict' }, @{ Que = 'traduccion\llama' }
    ) {
        param($Que)
        $dir = Join-Path $base $Que
        Move-Item -LiteralPath $dir -Destination $fuera
        [void](New-Item -ItemType Junction -Path $dir -Target $fuera)
        $antes = @(Get-ChildItem $fuera -Recurse -File).Count
        [void](Remove-DownloadedItems @datos)
        @(Get-ChildItem $fuera -Recurse -File).Count | Should -Be $antes
        Join-Path $rutas.KokoroDir 'model.onnx' | Should -Not -Exist
    }

    It 'con read_aloud_piper enlazada, no se borra nada' {
        Move-Item -LiteralPath $base -Destination $fuera
        [void](New-Item -ItemType Junction -Path $base -Target $fuera)
        $antes = @(Get-ChildItem $fuera -Recurse -File).Count
        (Remove-DownloadedItems @datos).Removed.Count | Should -Be 0
        @(Get-ChildItem $fuera -Recurse -File).Count | Should -Be $antes
    }

    It 'un enlace dentro de una carpeta descargada se queda, con lo de alla intacto' {
        $mio = New-Texto (Join-Path $fuera 'mio.dll') 'mio'
        [void](New-Item -ItemType Junction -Path (Join-Path $rutas.TranslateDir 'llama\enlace') -Target $fuera)
        [void](Remove-DownloadedItems @datos)
        [IO.File]::ReadAllText($mio) | Should -BeExactly 'mio'
        Join-Path $rutas.TranslateDir 'llama\llama-server.exe' | Should -Not -Exist
    }
}

Describe 'El catalogo de verdad' {
    It 'todo lo que setup.ps1 puede bajar esta en la lista, dentro de sus carpetas' {
        $r = Get-ReadAloudPaths -PiperBaseDir (Join-Path $TestDrive 'nada')
        $c = Import-LanguageCatalog -Path (Join-Path $raiz 'config\idiomas.psd1')
        $t = Read-PowerShellDataFile -Path (Join-Path $raiz 'config\traduccion.psd1')
        $lista = @(Get-DownloadedItems -Paths $r -Catalog $c -TranslateCatalog $t | ForEach-Object { $_.Path })
        $langs = @(Get-CatalogLanguages -Catalog $c)
        $langs.Count | Should -BeGreaterThan 2
        foreach ($id in 'basic', 'high', '7b', 'dictionary', 'kokoro') {
            foreach ($p in @(Get-ComponentParts -Id $id -Paths $r -Catalog $c -TranslateCatalog $t -Langs $langs)) {
                $suya = $lista -contains $p.File -or $lista -contains (Split-Path -Parent $p.File)
                $suya | Should -BeTrue -Because $p.File
            }
        }
        foreach ($v in (Get-PiperVoiceCatalog -Catalog $c).Keys) { $lista | Should -Contain (Join-Path $r.VoicesDir "$v.onnx") }
        foreach ($p in $lista) { $p | Should -BeLike (Join-Path $r.BaseDir '*') }
    }

    It 'quitar_descargas.ps1 corre desde una copia, con lo suyo y sin tocar los datos' {
        $app = Join-Path $TestDrive 'app'
        [void](New-Item -ItemType Directory -Path $app)
        foreach ($d in 'lib', 'config') { Copy-Item (Join-Path $raiz $d) $app -Recurse }
        Copy-Item (Join-Path $raiz 'quitar_descargas.ps1') $app
        foreach ($f in 'traduccion\llama\llama-server.exe', 'voices\mia.onnx', 'runtime\ajustes.json') { [void](New-Texto (Join-Path $app "read_aloud_piper\$f")) }
        $o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $app 'quitar_descargas.ps1') 2>&1
        $LASTEXITCODE | Should -Be 0 -Because ($o -join ' ')
        "$o" | Should -Match 'borrado: .*llama'
        Join-Path $app 'read_aloud_piper\traduccion' | Should -Not -Exist
        Join-Path $app 'read_aloud_piper\voices\mia.onnx' | Should -Exist
        Join-Path $app 'read_aloud_piper\runtime\ajustes.json' | Should -Exist
        Join-Path $app 'config\settings.psd1' | Should -Exist
    }
}

Describe 'Lo que promete el desinstalador (solo el texto del .iss)' {
    BeforeAll {
        $script:paso = [regex]::Match($iss, '(?s)procedure CurUninstallStepChanged.*?\nend;').Value
        $script:borrar = $paso.Substring($paso.IndexOf('if not Conservar then'))
    }

    It 'conserva por defecto y solo un No explicito borra datos' {
        $paso | Should -Match 'Conservar := True;\s+if not UninstallSilent then\s+Conservar := MsgBox\(.*MB_DEFBUTTON1\) <> IDNO;'
        $antes = $paso.Substring(0, $paso.IndexOf('if not Conservar then'))
        foreach ($d in 'config', 'copia_de_config_anterior', 'read_aloud_piper', 'read_aloud_piper\voices', 'read_aloud_piper\traduccion', 'read_aloud_piper\diccionario', 'read_aloud_piper\runtime') {
            $antes | Should -Not -Match ([regex]::Escape("Borrar('$d')"))
        }
        foreach ($d in 'config', 'copia_de_config_anterior', 'read_aloud_piper') { $borrar | Should -Match ([regex]::Escape("Borrar('$d')")) }
    }

    It 'guarda la copia ya confirmada la desinstalacion, y si falla no borra nada' {
        # InitializeUninstall corre antes de preguntar: cada cancelacion dejaria una copia.
        $iss | Should -Not -Match 'function InitializeUninstall'
        $paso | Should -Match 'usUninstall then GuardarAntesDeBorrar;'
        [regex]::Match($iss, '(?s)procedure GuardarAntesDeBorrar.*?\nend;').Value | Should -Match '(?s)if not GuardarCopia\(.*SuppressibleMsgBox.*Abort;'
    }

    It 'devuelve los ajustes antes de borrar o preguntar, sin escribir encima' {
        $paso.IndexOf('DevolverAjustes;') | Should -BeLessThan $paso.IndexOf('MsgBox')
        $f = [regex]::Match($iss, '(?s)procedure DevolverAjustes.*?\nend;').Value
        $f | Should -Match 'FileCopy\(CopiaAjustes, Destino, True\)'
        $f | Should -Match '(?s)if MismoContenido\(CopiaAjustes, Destino\) then\s+DeleteFile\(CopiaAjustes\)'
    }

    It 'ninguna copia escribe encima de otra, tampoco al actualizar' {
        @([regex]::Matches($iss, 'FileCopy\([^;]*, False\)')).Count | Should -Be 0
        [regex]::Match($iss, '(?s)function PrepareToInstall.*?\nend;').Value | Should -Match 'GuardarCopia\('
    }

    It 'no toca lo que comparte translateLocally ni sigue una carpeta enlazada' {
        $iss | Should -Not -Match 'RegDelete|\{userappdata\}'
        @([regex]::Matches($iss, 'DelTree\(')).Count | Should -Be 2
        [regex]::Match($iss, '(?s)function Borrar\(.*?\nend;').Value | Should -Match "EsEnlace\('read_aloud_piper'\) then Exit;"
    }

    It 'quita lo descargado despues de cerrar los procesos' {
        $iss.IndexOf('RunOnceId: "QuitarDescargas"') | Should -BeGreaterThan $iss.IndexOf('RunOnceId: "PararReadAloud"')
        $iss | Should -Match 'Source: "\.\.\\quitar_descargas\.ps1"; DestDir: "\{app\}"'
        $iss | Should -Match 'settings\.psd1"; DestDir: "\{app\}\\config"; Flags: onlyifdoesntexist uninsneveruninstall'
    }
}
