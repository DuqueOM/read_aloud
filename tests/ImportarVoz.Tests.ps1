# Agregar una voz desde un archivo: al catalogo solo llega entera y probada. Y el
# estado de las actualizaciones, si su archivo se dana.
Describe 'Agregar una voz de Piper' {
    BeforeAll {
        $arbol = [Management.Automation.Language.Parser]::ParseFile((Resolve-Path "$PSScriptRoot/../setup.ps1").Path, [ref]$null, [ref]$null)
        foreach ($n in 'Clear-VoiceStaging', 'Add-SetupImportedVoice') {
            $f = $arbol.Find({ param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $n }, $true)
            . ([scriptblock]::Create($f.Extent.Text))
        }
        function Write-Step { }
        function Get-QwenVoice { @{ HfHome = '' } }
        function Get-VoiceImport { @{ Error = ''; Kind = 'piper'; Id = 'es_ES-mia-medium'; Lang = 'es'; Files = @(
                    @{ From = "$raiz\origen\v.onnx"; To = 'es_ES-mia-medium.onnx' }, @{ From = "$raiz\origen\v.onnx.json"; To = 'es_ES-mia-medium.onnx.json' }) } }
        function Save-PiperSample { param($PiperExe, $EspeakData, $Model, $Text, $OutFile, $TimeoutSeconds)
            $script:probada = @{ Modelo = $Model; Catalogo = @(Get-ChildItem -LiteralPath $paths.VoicesDir -File).Count }
            if ($script:falla) { throw 'no suena' } }
        $settings = @{ Languages = @('es') }
        $languageCatalog = @{ Idiomas = @{ es = @{ Datos = @{ Referencia = 'Hola.' } } } }
    }
    BeforeEach {
        $raiz = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $paths = @{ VoicesDir = "$raiz\piper\voices"; TmpDir = "$raiz\piper\tmp"; PiperExe = "$raiz\piper.exe"; EspeakData = '' }
        foreach ($d in "$raiz\origen", $paths.VoicesDir, $paths.TmpDir) { [void](New-Item -ItemType Directory $d -Force) }
        foreach ($a in $paths.PiperExe, "$raiz\origen\v.onnx", "$raiz\origen\v.onnx.json") { Set-Content -LiteralPath $a 'x' }
        $script:falla = $false; $script:probada = $null
    }
    It 'la prueba fuera del catalogo y solo entonces la agrega' {
        Add-SetupImportedVoice -Path "$raiz\origen\v.onnx" 6>$null
        $script:probada.Catalogo | Should -Be 0
        $script:probada.Modelo | Should -Not -BeLike "$($paths.VoicesDir)*"
        @(Get-ChildItem -LiteralPath $paths.VoicesDir).Name | Sort-Object | Should -Be @('es_ES-mia-medium.agregada', 'es_ES-mia-medium.onnx', 'es_ES-mia-medium.onnx.json')
        @(Get-ChildItem -LiteralPath "$raiz\piper" -Filter 'prueba_*').Count | Should -Be 0
    }
    It 'si no suena o la copia falla, no deja nada' {
        $script:falla = $true
        { Add-SetupImportedVoice -Path "$raiz\origen\v.onnx" } | Should -Throw '*no se agrego*'
        $script:falla = $false
        Remove-Item -LiteralPath "$raiz\origen\v.onnx.json"
        { Add-SetupImportedVoice -Path "$raiz\origen\v.onnx" } | Should -Throw '*no se agrego*'
        @(Get-ChildItem -LiteralPath $paths.VoicesDir).Count | Should -Be 0
        @(Get-ChildItem -LiteralPath "$raiz\piper" -Filter 'prueba_*').Count | Should -Be 0
    }
    It 'limpia solo sus restos de mas de un dia' {
        $viejo = "$raiz\piper\prueba_" + ('a' * 32); $nuevo = "$raiz\piper\prueba_" + ('b' * 32); $ajeno = "$raiz\piper\prueba_mia"
        foreach ($d in $viejo, $nuevo, $ajeno) { [void](New-Item -ItemType Directory $d) }
        foreach ($d in $viejo, $ajeno) { (Get-Item -LiteralPath $d).LastWriteTimeUtc = [datetime]::UtcNow.AddDays(-3) }
        Clear-VoiceStaging "$raiz\piper"
        Test-Path -LiteralPath $viejo | Should -BeFalse
        Test-Path -LiteralPath $nuevo | Should -BeTrue
        Test-Path -LiteralPath $ajeno | Should -BeTrue
    }
}

Describe 'Estado de las actualizaciones danado' {
    BeforeAll { . "$PSScriptRoot/../lib/ReadAloud.Update.ps1" }
    BeforeEach { $archivo = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '.json') }
    It 'sigue con el respaldo, contando un intento mas, y se repara al escribir' {
        $e = Read-UpdateState -Path $archivo
        Add-AutoInstallAttempt $e 'v9.0.0'
        Write-UpdateState -Path $archivo -State $e -Required
        Write-UpdateState -Path $archivo -State $e -Required
        [IO.File]::WriteAllText($archivo, '{"Aut')
        $e = Read-UpdateState -Path $archivo
        [bool]$e.Damaged | Should -BeFalse
        $e.AutoAttempts | Should -Be 2
        Test-AutoInstallAllowed -State $e -Version 'v9.0.0' | Should -BeFalse
        Test-AutoInstallAllowed -State $e -Version 'v9.1.0' | Should -BeTrue
        Write-UpdateState -Path $archivo -State $e -Required
        (Read-UpdateState -Path $archivo).AutoAttempts | Should -Be 2
    }
    It 'sin respaldo sano no instala nada solo ni pisa el archivo' {
        [IO.File]::WriteAllText($archivo, '{"Aut')
        $e = Read-UpdateState -Path $archivo
        Test-AutoInstallAllowed -State $e -Version 'v9.0.0' | Should -BeFalse
        { Write-UpdateState -Path $archivo -State $e -Required } | Should -Throw
        [IO.File]::ReadAllText($archivo) | Should -BeExactly '{"Aut'
        [IO.File]::WriteAllText("$archivo.bak", 'roto')
        Test-AutoInstallAllowed -State (Read-UpdateState -Path $archivo) -Version 'v9.0.0' | Should -BeFalse
    }
}
