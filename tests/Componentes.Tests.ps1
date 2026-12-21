#
# Componentes.Tests.ps1
# Las piezas que se bajan aparte (lib\ReadAloud.Components.ps1): su estado, lo
# que se va al quitarlas, las sumas y las opciones guardadas; y que setup.ps1 y
# el instalador las respeten. Con archivos de mentira, sin red. Solo ASCII.

BeforeAll {
    $script:raiz = Split-Path -Parent $PSScriptRoot
    foreach ($m in 'Core', 'Languages', 'Dictionary', 'Voices', 'Components') { . (Join-Path $raiz "lib\ReadAloud.$m.ps1") }
    $script:catalogo = Import-LanguageCatalog -Path (Join-Path $raiz 'config\idiomas.psd1')
    $script:traduccion = Read-PowerShellDataFile -Path (Join-Path $raiz 'config\traduccion.psd1')
    $script:setup = [IO.File]::ReadAllText((Join-Path $raiz 'setup.ps1'), [Text.Encoding]::UTF8)

    function New-Base {
        $script:rutas = Get-ReadAloudPaths -PiperBaseDir (Join-Path $TestDrive ([Guid]::NewGuid().ToString('N')))
    }
    function New-Archivo {
        # Un archivo de ese tamano, sin escribirlo entero (disperso).
        param([string]$Ruta, [long]$Largo = 10)
        [void](New-Item -ItemType Directory -Path (Split-Path -Parent $Ruta) -Force)
        $f = [IO.File]::Create($Ruta); $f.Dispose()
        if ($Largo -gt 1MB) { & fsutil.exe sparse setflag $Ruta | Out-Null }
        $f = [IO.File]::OpenWrite($Ruta); $f.SetLength($Largo); $f.Dispose()
    }
    function Get-Estado {
        param([string]$Id, [string[]]$Langs = @('es', 'en'), [hashtable]$Voices = @{})
        return Get-ComponentState -Id $Id -Paths $rutas -Catalog $catalogo -TranslateCatalog $traduccion -Langs $Langs -Voices $Voices
    }
    function Add-Modelo { param([string]$Id) $i = @($traduccion.Alta) + @($traduccion.Modelo7B) | Where-Object { $_.Id -eq $Id }; New-Archivo (Join-Path $rutas.TranslateDir $i.Destino) ([long]$i.Bytes) }
    function Add-Llama { New-Archivo (Join-Path $rutas.TranslateDir 'llama\llama-server.exe') 100 }
}

Describe 'El estado de cada pieza' {
    BeforeEach { New-Base }

    It 'sin nada, falta, y dice cuanto se baja y de donde' {
        foreach ($id in 'basic', 'high', '7b', 'dictionary') { (Get-Estado $id).State | Should -BeExactly 'missing' -Because $id }
        (Get-Estado 'high').Missing | Should -Be (39192861 + 1133080448)
        (Get-Estado 'high').Hosts | Should -Be @('github.com', 'huggingface.co')
        (Get-Estado 'basic').Missing | Should -Be (@($traduccion.Basica | ForEach-Object { [long]$_.Bytes }) | Measure-Object -Sum).Sum
        (Get-Estado 'dictionary').Missing | Should -Be (9616299 + 7322670 + 3673548 + 987049)
    }

    It 'con el 7B y llama.cpp, el 7B esta y la alta falta: solo se bajaria su modelo' {
        Add-Llama; Add-Modelo 'hymt2-7b'
        (Get-Estado '7b').State | Should -BeExactly 'installed'
        $alta = Get-Estado 'high'
        $alta.State | Should -BeExactly 'missing'
        $alta.Missing | Should -Be 1133080448
    }

    It 'un modelo a medias, o sin llama.cpp, esta incompleto' {
        Add-Modelo 'hymt2-1.8b'
        (Get-Estado 'high').State | Should -BeExactly 'partial'
        (Get-Estado 'high').Missing | Should -Be 39192861
        Add-Llama
        (Get-Estado 'high').State | Should -BeExactly 'installed'
        New-Archivo (Join-Path $rutas.TranslateDir 'modelos\Hy-MT2-1.8B-Q4_K_M.gguf') 500
        (Get-Estado 'high').State | Should -BeExactly 'partial'
        (Get-Estado 'high').Missing | Should -Be 1133080448
    }

    It 'la basica cuenta los modelos de los demas idiomas activos' {
        (Get-Estado 'basic' -Langs 'es', 'en', 'fr').Missing | Should -BeGreaterThan (Get-Estado 'basic').Missing
    }

    It 'las voces son Piper y la voz de cada idioma' {
        $voz = 'es_MX-claude-high'
        New-Archivo $rutas.PiperExe
        (Get-Estado 'voices' -Voices @{ es = $voz }).State | Should -BeExactly 'partial'
        New-Archivo (Join-Path $rutas.VoicesDir "$voz.onnx") ((Get-PiperVoiceCatalog -Catalog $catalogo)[$voz].Bytes)
        (Get-Estado 'voices' -Voices @{ es = $voz }).State | Should -BeExactly 'partial' -Because 'falta su .json'
        New-Archivo (Join-Path $rutas.VoicesDir "$voz.onnx.json")
        (Get-Estado 'voices' -Voices @{ es = $voz }).State | Should -BeExactly 'installed'
    }

    It 'la alta pide 12 GB de RAM y AVX2, y el 7B, ademas, una tarjeta de 8 GB' {
        $bueno = @{ RamGB = 31.8; Avx2 = $true; VramGB = 7.996 }
        foreach ($id in 'voices', 'basic', 'high', '7b', 'dictionary') { Get-ComponentBlock -Id $id -Limits $bueno | Should -BeExactly '' -Because $id }
        Get-ComponentBlock -Id 'kokoro' -Limits @{ RamGB = 7.8; Avx2 = $true; VramGB = 0 } | Should -BeExactly ''
        Get-ComponentBlock -Id 'kokoro' -Limits @{ RamGB = 3.9; Avx2 = $true; VramGB = 0 } | Should -BeExactly 'ram8'
        Get-ComponentBlock -Id 'kokoro' -Limits @{ RamGB = 16; Avx2 = $false; VramGB = 0 } | Should -BeExactly 'avx2'
        Get-ComponentBlock -Id 'high' -Limits @{ RamGB = 11.7; Avx2 = $true; VramGB = 0 } | Should -BeExactly ''
        Get-ComponentBlock -Id '7b' -Limits @{ RamGB = 31.8; Avx2 = $true; VramGB = 6 } | Should -BeExactly 'vram'
        Get-ComponentBlock -Id 'high' -Limits @{ RamGB = 7.9; Avx2 = $true; VramGB = 8 } | Should -BeExactly 'ram'
        Get-ComponentBlock -Id 'high' -Limits @{ RamGB = 31.8; Avx2 = $false; VramGB = 8 } | Should -BeExactly 'avx2'
        Get-ComponentBlock -Id 'basic' -Limits @{ RamGB = 4; Avx2 = $false; VramGB = 0 } | Should -BeExactly ''
        (Get-ComponentLimits).RamGB | Should -BeGreaterThan 1
    }

    It 'los tamanos se leen bien' {
        (Format-ComponentSize 1172273309) | Should -Match '^1[.,]17 GB$'
        Format-ComponentSize 111829498 | Should -BeExactly '112 MB'
        Format-ComponentSize 10 | Should -BeExactly '1 MB'
    }
}

Describe 'Quitar una pieza' {
    BeforeEach { New-Base; Add-Llama; Add-Modelo 'hymt2-1.8b' }

    It 'llama.cpp se va con el ultimo modelo, no antes' {
        Get-ComponentPaths -Id 'high' -Paths $rutas | Should -Be @((Join-Path $rutas.TranslateDir 'modelos\Hy-MT2-1.8B-Q4_K_M.gguf'), (Join-Path $rutas.TranslateDir 'llama'))
        Add-Modelo 'hymt2-7b'
        Get-ComponentPaths -Id 'high' -Paths $rutas | Should -Be @((Join-Path $rutas.TranslateDir 'modelos\Hy-MT2-1.8B-Q4_K_M.gguf'))
    }

    It 'las opciones guardadas siguen a lo que hay' {
        Get-SetupOptionsText -Paths $rutas | Should -BeExactly '-SkipBasicTranslation -TranslationHigh -SkipDictionary'
        Get-SetupOptionsText -Paths $rutas -Wanted @{ kokoro = $true } | Should -BeExactly '-SkipBasicTranslation -TranslationHigh -SkipDictionary -Kokoro'
        Get-SetupOptionsText -Paths $rutas -Wanted @{ high = $false } | Should -BeExactly '-SkipTranslation -SkipDictionary'
        Get-SetupOptionsText -Paths $rutas -Wanted @{ basic = $true; '7b' = $true; dictionary = $true } | Should -BeExactly '-TranslationHigh -Translation7B'
    }

    It 'setup.ps1 no baja el 1.8B a quien solo tiene el 7B, ni la basica a quien la quito' {
        $f = [regex]::Match($setup, '(?s)function Install-Translation \{.*?\n\}').Value
        $script:pedido = New-Object System.Collections.Generic.List[string]
        function Install-BasicTranslation { $script:pedido.Add('basic'); $true }
        function Install-HighTranslation { $script:pedido.Add('high'); $true }
        function Install-7BTranslation { $script:pedido.Add('7b'); $true }
        . ([scriptblock]::Create($f))
        $paths = $rutas; $TranslationHigh = $false; $Translation7B = $true; $SkipBasicTranslation = $true
        Remove-Item -LiteralPath (Join-Path $rutas.TranslateDir 'modelos\Hy-MT2-1.8B-Q4_K_M.gguf')
        Install-Translation | Should -BeTrue
        $pedido | Should -Be @('high', '7b')
        $pedido.Clear(); Add-Modelo 'hymt2-7b'
        Install-Translation | Should -BeTrue
        $pedido | Should -Be @('7b')
        # Una Alta cancelada deja llama.cpp solo: la actualizacion no la retoma.
        $pedido.Clear(); $Translation7B = $false
        Remove-Item -LiteralPath (Join-Path $rutas.TranslateDir 'modelos') -Recurse
        Test-Path -LiteralPath (Join-Path $rutas.TranslateDir 'llama\llama-server.exe') | Should -BeTrue
        Install-Translation | Should -BeTrue
        $pedido.Count | Should -Be 0
    }

    It 'las voces no se quitan' {
        [regex]::Match($setup, '(?s)function Remove-SetupComponent \{.*?\n\}').Value | Should -Match "-notin 'basic', 'high', '7b', 'dictionary', 'kokoro'\) \{ throw"
    }
}

Describe 'Las sumas de lo extraido' {
    BeforeEach { New-Base; New-Archivo (Join-Path $rutas.TranslateDir 'llama\a.dll'); New-Archivo (Join-Path $rutas.TranslateDir 'llama\sub\b.dll'); New-Archivo (Join-Path $rutas.TranslateDir 'm\c.bin') }

    It 'sin anotar, bien, cambiado y borrado' {
        $dir = $rutas.TranslateDir
        Test-ComponentSums -Dir $dir -Item 'llama' | Should -BeExactly 'sin'
        Save-ComponentSums -Dir $dir -Item 'llama'; Save-ComponentSums -Dir $dir -Item 'm\c.bin'
        Test-ComponentSums -Dir $dir -Item 'llama' | Should -BeExactly 'ok'
        Set-Content -LiteralPath (Join-Path $dir 'llama\sub\b.dll') -Value 'otro'
        Test-ComponentSums -Dir $dir -Item 'llama' | Should -BeExactly 'mal'
        Save-ComponentSums -Dir $dir -Item 'llama'
        Test-ComponentSums -Dir $dir -Item 'llama' | Should -BeExactly 'ok'
        Remove-Item -LiteralPath (Join-Path $dir 'm\c.bin')
        Test-ComponentSums -Dir $dir -Item 'm\c.bin' | Should -BeExactly 'mal'
    }

    It 'lo que deja una descarga cancelada se borra, y nada mas' {
        $id = [Guid]::NewGuid().ToString('N')
        $another = [Guid]::NewGuid().ToString('N')
        $own = Join-Path $rutas.TranslateDir "_descarga_${id}_0a1b2c3d\x.part"
        $other = Join-Path $rutas.TranslateDir "_descarga_${another}_0a1b2c3d\x.part"
        $legacy = Join-Path $rutas.TranslateDir '_descarga_0a1b2c3d\x.part'
        $personal = Join-Path $rutas.TranslateDir '_descarga_mia\y'
        foreach ($file in $own,$other,$legacy,$personal) { New-Archivo $file }
        Remove-PartialDownloads -Paths $rutas
        Test-Path -LiteralPath $own | Should -BeTrue
        Remove-PartialDownloads -Paths $rutas -DownloadId $id
        Test-Path -LiteralPath $own | Should -BeFalse
        foreach ($file in $other,$legacy,$personal) { Test-Path -LiteralPath $file | Should -BeTrue }
        Test-Path -LiteralPath (Join-Path $rutas.TranslateDir 'llama') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $rutas.TranslateDir 'm') | Should -BeTrue
    }
}

Describe 'La actualizacion automatica respeta lo que se quito' {
    It 'el instalador usa las opciones guardadas y no las pisa' {
        $iss = [IO.File]::ReadAllText((Join-Path $raiz 'instalador\read_aloud.iss'), [Text.Encoding]::UTF8)
        $iss | Should -Match '(?s)function ConOpcionesGuardadas: Boolean;\s+begin\s+Result := EsActualizacionAutomatica and'
        $iss | Should -Match '(?s)if not ConOpcionesGuardadas then\s+SaveStringToFile\(Runtime \+ ''\\opciones_instalacion\.txt'''
        $setup | Should -Match "opcionesElegibles = @\([^)]*'SkipBasicTranslation'"
    }
}
