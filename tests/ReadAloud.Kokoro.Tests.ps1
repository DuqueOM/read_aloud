#Requires -Version 5.1
# La voz Kokoro (ADR 0020): cuando lee ella y cuando Piper, que se descarga, y
# que el motor compila en las dos versiones de PowerShell. Sin el modelo.

BeforeAll {
    $script:raiz = Split-Path -Parent $PSScriptRoot
    foreach ($m in 'Core', 'Languages', 'Cache', 'Player', 'Voices', 'Setup') { . (Join-Path $raiz "lib\ReadAloud.$m.ps1") }
    $script:catalogo = Import-LanguageCatalog -Path (Join-Path $raiz 'config\idiomas.psd1')
    $script:setup = [IO.File]::ReadAllText((Join-Path $raiz 'setup.ps1')) -replace "`r`n", "`n"
    $script:dir = Join-Path $TestDrive 'kokoro'
    [void](New-Item -ItemType Directory -Path $dir)
    foreach ($a in 'model.onnx', 'voices.bin', 'tokens.txt') { [IO.File]::WriteAllText((Join-Path $dir $a), 'x') }
    function New-Medidas { param([double]$Es, [double]$En) @{ 'kokoro-es' = @{ factor = $Es }; 'kokoro-en' = @{ factor = $En } } }
}

Describe 'Quien lee sin tarjeta grafica' {
    It 'en automatica, Kokoro solo si va sobrada en sus dos idiomas' {
        Test-KokoroUse -Choice 'auto' -Dir $dir -Speeds (New-Medidas 0.25 0.28) | Should -BeTrue
        Test-KokoroUse -Choice 'auto' -Dir $dir -Speeds (New-Medidas 0.45 0.62) | Should -BeFalse
        Test-KokoroUse -Choice 'auto' -Dir $dir -Speeds (New-Medidas 0.86 0.86) | Should -BeFalse
    }
    It 'sin medir, Piper' {
        Test-KokoroUse -Choice 'auto' -Dir $dir -Speeds @{} | Should -BeFalse
        Test-KokoroUse -Choice 'auto' -Dir $dir -Speeds @{ 'es_MX-claude-high' = @{ factor = 0.05 } } | Should -BeFalse
    }
    It 'lo que eligio la persona manda, si esta instalada' {
        Test-KokoroUse -Choice 'kokoro' -Dir $dir -Speeds (New-Medidas 0.86 0.86) | Should -BeTrue
        Test-KokoroUse -Choice 'piper' -Dir $dir -Speeds (New-Medidas 0.2 0.2) | Should -BeFalse
        Test-KokoroUse -Choice 'kokoro' -Dir (Join-Path $TestDrive 'nada') -Speeds @{} | Should -BeFalse
    }
    It 'el audio guardado se busca con el motor que lee' {
        $c = @{ SentenceSilence = '0.36'; Models = @{ es = 'C:\v\es_MX-claude-high.onnx'; fr = 'C:\v\f.onnx' }; Kokoro = @{ Active = $true; Langs = @('es', 'en') } }
        Get-SynthAudioEngine -Config $c -Engine 'piper' -Lang 'es' | Should -BeExactly 'kokoro'
        Get-SynthAudioEngine -Config $c -Engine 'piper' -Lang 'fr' | Should -BeExactly 'piper'
        Get-SynthAudioEngine -Config $c -Engine 'qwen' -Lang 'es' | Should -BeExactly 'qwen'
        $con = Get-SynthAudioKey -Config $c -Engine 'kokoro' -Lang 'es' -Text 'Hola.'
        $con | Should -Not -BeNullOrEmpty
        $con | Should -Not -Be (Get-SynthAudioKey -Config $c -Engine 'piper' -Lang 'es' -Text 'Hola.')
        $c.Kokoro.Active = $false
        Get-SynthAudioEngine -Config $c -Engine 'piper' -Lang 'es' | Should -BeExactly 'piper'
    }
    It 'pasar de Piper a Kokoro recarga la voz basica y no toca Qwen' {
        $antes = @{ Models = @{ es = 'a' }; Silence = '0.36'; QwenIdle = '0'; Engines = @{ es = 'qwen' }; QwenBase = ''; Kokoro = $false }
        $despues = $antes.Clone(); $despues.Kokoro = $true
        $plan = Get-SynthReloadPlan -Before $antes -After $despues
        $plan.Piper | Should -BeTrue
        $plan.Qwen | Should -BeExactly 'none'
    }
}

Describe 'La instalacion de Kokoro' {
    It 'el catalogo trae sus cuatro archivos, de una version fija y con su suma' {
        $a = @(Get-KokoroFiles -Catalog $catalogo)
        $a.Count | Should -Be 4
        foreach ($x in $a) {
            $x.Url | Should -Match '^https://huggingface\.co/csukuangfj/kokoro-multi-lang-v1_0/resolve/[0-9a-f]{40}/'
            $x.Sha256 | Should -Match '^[0-9a-f]{64}$'
        }
        ($a | ForEach-Object { $_.Bytes } | Measure-Object -Sum).Sum | Should -Be 353773561
    }
    It 'su paso va despues de probar Piper, y solo si se pide' {
        $p = @(Get-SetupStepPlan -Kokoro $true)
        [array]::IndexOf($p, 'kokoro') | Should -Be ([array]::IndexOf($p, 'prueba') + 1)
        @(Get-SetupStepPlan) | Should -Not -Contain 'kokoro'
        [IO.File]::ReadAllText((Join-Path $raiz 'instalador\read_aloud.iss')) | Should -Match 'es\.Step_kokoro='
    }
    It 'no se descarga en un equipo donde Piper ya va justo, ni si ya se midio lenta' {
        $f = [regex]::Match($setup, '(?s)\nfunction Install-Kokoro \{.*?\n\}\n').Value
        . ([scriptblock]::Create($f))
        function Write-Step { }
        function Get-SetupVoiceName { 'es_MX-claude-high' }
        function Get-KokoroFiles { $script:bajo = $true; throw 'se bajo' }
        $paths = @{ VoiceSpeedFile = (Join-Path $TestDrive 'v.json'); KokoroDir = (Join-Path $TestDrive 'k2') }
        function Read-VoiceSpeeds { $script:medidas }
        $script:bajo = $false
        $script:medidas = @{ 'es_MX-claude-high' = @{ factor = 0.6 } }
        Install-Kokoro | Should -BeTrue
        $script:medidas = @{ 'es_MX-claude-high' = @{ factor = 0.05 }; 'kokoro-es' = @{ factor = 0.9 }; 'kokoro-en' = @{ factor = 0.9 } }
        Install-Kokoro | Should -BeTrue
        $bajo | Should -BeFalse
        # Pedida en Ajustes se intenta igual.
        Install-Kokoro -Keep | Should -BeFalse
        $bajo | Should -BeTrue
    }
}

Describe 'La descarga de archivos pequenos' {
    BeforeAll {
        . ([scriptblock]::Create([regex]::Match($setup, '(?s)\nfunction Get-RemoteFile \{.*?\n\}\n').Value))
        function Set-SetupProgressDetail { }
        function Set-SetupProgressBytes { }
        function Start-Sleep { }
        function Save-UrlToFile { param($Url, $Path, $OnProgress) [IO.File]::WriteAllText($Path, ('x' * $script:pesa)) }
        $script:LocalSource = ''
        $script:destino = Join-Path $TestDrive 'bajado\tokens.txt'
    }
    It 'tokens.txt, de 687 bytes, no se toma por vacio' {
        $script:pesa = 687
        Get-RemoteFile -Url 'https://ejemplo/tokens.txt' -Destination $destino -Bytes 687
        (Get-Item -LiteralPath $destino).Length | Should -Be 687
    }
    It 'lo que no pesa lo que debe no se acepta, y sin saberlo sigue el minimo de 1 KB' {
        $script:pesa = 600
        { Get-RemoteFile -Url 'https://ejemplo/tokens.txt' -Destination $destino -Bytes 687 } | Should -Throw '*debia pesar 687*'
        { Get-RemoteFile -Url 'https://ejemplo/tokens.txt' -Destination $destino } | Should -Throw '*vacio*'
    }
    It 'si un archivo falla, los ya comprobados se quedan y el reintento solo baja el resto' {
        . ([scriptblock]::Create([regex]::Match($setup, '(?s)\nfunction Install-Kokoro \{.*?\n\}\n').Value))
        function Write-Step { }
        function Read-VoiceSpeeds { @{} }
        function Assert-FreeSpace { }
        function Get-FileSha256 { 'bien' }
        function Get-KokoroFiles { foreach ($n in 'model.onnx', 'tokens.txt') { [pscustomobject]@{ Name = $n; Url = "https://ejemplo/$n"; Bytes = [long]5; Sha256 = 'bien' } } }
        function Get-RemoteFile {
            param($Url, $Destination, $Bytes)
            $script:pedidos.Add((Split-Path -Leaf $Destination))
            if ($Destination -like '*tokens.txt') { throw 'sin red' }
            [IO.File]::WriteAllText($Destination, '12345')
        }
        $paths = @{ VoiceSpeedFile = ''; KokoroDir = (Join-Path $TestDrive 'k3'); TmpDir = $TestDrive }
        $script:pedidos = New-Object System.Collections.Generic.List[string]
        Install-Kokoro -Keep | Should -BeFalse
        Test-Path (Join-Path $paths.KokoroDir 'model.onnx') | Should -BeTrue
        @(Get-ChildItem $paths.KokoroDir -Directory).Count | Should -Be 0
        Install-Kokoro -Keep | Should -BeFalse
        $pedidos.ToArray() | Should -Be @('model.onnx', 'tokens.txt', 'tokens.txt')
    }
}

Describe 'Lo que se baja no entra en Git' {
    It 'cada carpeta de read_aloud_piper esta en .gitignore' {
        # La 1.9.0 salio sin kokoro\: un "git add ." habria incluido el modelo.
        $ignora = [IO.File]::ReadAllLines((Join-Path $raiz '.gitignore'))
        $rutas = Get-ReadAloudPaths -PiperBaseDir 'C:\base'
        $carpetas = @($rutas.Values | Where-Object { $_ -is [string] -and $_ -match '^C:\\base\\([^\\]+)' } | ForEach-Object { ($_ -split '\\')[2] } | Where-Object { $_ -notmatch '\.' } | Sort-Object -Unique)
        $carpetas | Should -Contain 'kokoro'
        $carpetas.Count | Should -BeGreaterThan 5
        foreach ($c in $carpetas) { $ignora | Should -Contain "read_aloud_piper/$c/" -Because $c }
    }
}

Describe 'El motor' {
    It 'compila y guarda un WAV sin el silencio de los bordes' {
        if (-not ('ReadAloud.Kokoro' -as [type])) { Add-Type -Path (Join-Path $raiz 'lib\ReadAloud.Kokoro.cs') }
        $onda = New-Object 'single[]' 48000
        for ($i = 24000; $i -lt 36000; $i++) { $onda[$i] = [single]0.5 }
        $wav = Join-Path $TestDrive 'k.wav'
        $dura = [ReadAloud.Kokoro]::Save($wav, $onda, 0.05, 0.36, 1.78)
        $dura | Should -BeGreaterThan 0.99
        $dura | Should -BeLessThan 1.03
        # 0,5 con la ganancia: el pico se dobla y no llega al tope.
        $b = [IO.File]::ReadAllBytes($wav)
        $v = [BitConverter]::ToInt16($b, 44 + 2 * 6000)
        $v | Should -BeGreaterThan 26214
        $v | Should -BeLessThan 32767
        [Math]::Abs((Get-WavSeconds -Path $wav) - $dura) | Should -BeLessThan 0.01
    }
    It 'arranca con la PowerShell de Windows y sin la ruta de modulos heredada' {
        $p = New-KokoroStartInfo -PiperDir 'C:\p q' -ModelDir 'C:\m n' -Script 'C:\x y\servidor_kokoro.ps1' -SentenceSilence '0.36'
        $p.FileName | Should -Match 'WindowsPowerShell\\v1\.0\\powershell\.exe$'
        $p.Arguments | Should -Match '-File "C:\\x y\\servidor_kokoro\.ps1" -ModelDir "C:\\m n" -SentenceSilence 0\.36$'
        $p.EnvironmentVariables.ContainsKey('PSModulePath') | Should -BeFalse
    }
}
