#
# ReadAloud.VoiceModels.Tests.ps1
# Los modelos de voz de cada idioma (lib\ReadAloud.VoiceModels.ps1): las
# carpetas de voces de Qwen3-TTS, con que motor y voz se lee cada idioma y los
# nombres que pone la persona.

BeforeAll {
    $raiz = Split-Path -Parent $PSScriptRoot
    . (Join-Path $raiz 'lib\ReadAloud.Core.ps1')
    . (Join-Path $raiz 'lib\ReadAloud.VoiceModels.ps1')

    function New-CarpetaDeVoz {
        param([string]$Dir, [hashtable]$Ajuste = @{ modelo_base = 'X' }, [switch]$Lora, [switch]$SinHuella)
        New-Item -ItemType Directory -Path $Dir -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $Dir 'ajuste.json'), (ConvertTo-Json $Ajuste))
        if (-not $SinHuella) { [IO.File]::WriteAllBytes((Join-Path $Dir 'voz.safetensors'), [byte[]](1, 2)) }
        if ($Lora) { [IO.File]::WriteAllBytes((Join-Path $Dir 'lora.safetensors'), [byte[]](1, 2)) }
    }

    $script:trabajo = Join-Path $TestDrive 'trabajo'
    $script:runtime = Join-Path $TestDrive 'runtime'
    New-CarpetaDeVoz -Dir (Join-Path $script:trabajo 'modelos\voz_app') -Lora
    New-CarpetaDeVoz -Dir (Join-Path $script:trabajo 'modelos\voces\otra') -Ajuste @{ modelo_base = 'X'; nombre = 'Cuentos' }
    New-CarpetaDeVoz -Dir (Join-Path $script:trabajo 'modelos\voces\a_medias') -SinHuella
    New-CarpetaDeVoz -Dir (Join-Path $script:runtime 'voces_qwen\alta-fr') -Ajuste @{ modelo_base = 'X'; idioma = 'fr'; nombre = 'siwis' }
    $script:voces = @(Get-QwenVoiceFolders -WorkDir $script:trabajo -RuntimeDir $script:runtime)
}

Describe 'Get-QwenVoiceFolders' {
    It 'junta las propias y las de alta calidad, sin las incompletas' {
        @($script:voces | ForEach-Object { $_.Id }) | Should -Be @('voz_app', 'otra', 'alta-fr')
        @($script:voces | ForEach-Object { $_.Kind }) | Should -Be @('propia', 'propia', 'alta')
        @($script:voces | ForEach-Object { $_.Trained }) | Should -Be @($true, $false, $false)
    }

    It 'la de alta calidad es de su idioma; las propias, de cualquiera' {
        ($script:voces | Where-Object { $_.Id -eq 'alta-fr' }).Lang | Should -BeExactly 'fr'
        ($script:voces | Where-Object { $_.Id -eq 'voz_app' }).Lang | Should -BeExactly ''
        ($script:voces | Where-Object { $_.Id -eq 'otra' }).DefaultName | Should -BeExactly 'Cuentos'
    }

    It 'sin carpeta de trabajo no hay ninguna' {
        @(Get-QwenVoiceFolders -WorkDir '' -RuntimeDir $script:runtime).Count | Should -Be 0
    }

    It 'un id con ruta no vale' {
        Test-VoiceId -Id '..\fuera' | Should -BeFalse
        Test-VoiceId -Id 'alta-fr' | Should -BeTrue
    }
}

Describe 'Resolve-LanguageVoice' {
    BeforeAll {
        function Resolver {
            param([hashtable]$Ajustes, [string]$Lang, [bool]$Entorno = $true, [double]$Vram = 8, [object[]]$Voces = $script:voces)
            return Resolve-LanguageVoice -Settings $Ajustes -Lang $Lang -Voices $Voces -Runtime $Entorno -VramGB $Vram -MinVramGB 7
        }
    }

    It 'auto: es y en usan la voz propia entrenada; los demas, Piper' {
        (Resolver @{} 'es').Engine | Should -BeExactly 'qwen'
        (Resolver @{} 'es').VoiceId | Should -BeExactly 'voz_app'
        (Resolver @{ EngineEn = 'auto' } 'en').Engine | Should -BeExactly 'qwen'
        (Resolver @{} 'fr').Engine | Should -BeExactly 'piper'
    }

    It 'auto sin voz propia o sin tarjeta lee con Piper sin avisar' {
        $r = Resolver @{} 'es' -Vram 4
        $r.Engine | Should -BeExactly 'piper'
        (Resolver @{} 'es' -Voces @()).Engine | Should -BeExactly 'piper'
    }

    It 'qwen usa la voz elegida de cada idioma' {
        $a = @{ Engines = @{ fr = 'qwen' }; QwenVoices = @{ fr = 'alta-fr' } }
        $r = Resolver $a 'fr'
        $r.Engine | Should -BeExactly 'qwen'
        $r.VoiceId | Should -BeExactly 'alta-fr'
        $r.VoiceDir | Should -Match 'alta-fr$'
    }

    It 'los ajustes guardados en JSON (objetos) sirven igual' {
        $a = @{ Engines = ([pscustomobject]@{ fr = 'qwen' }); QwenVoices = ([pscustomobject]@{ fr = 'alta-fr' }) }
        (Resolver $a 'fr').VoiceId | Should -BeExactly 'alta-fr'
    }

    It 'qwen sin la voz, sin entorno o sin tarjeta: Piper y dice por que' {
        foreach ($r in @((Resolver @{ EngineEs = 'qwen'; QwenVoices = @{ es = 'no_esta' } } 'es'),
                         (Resolver @{ EngineEs = 'qwen' } 'es' -Entorno $false),
                         (Resolver @{ EngineEs = 'qwen' } 'es' -Vram 4))) {
            $r.Engine | Should -BeExactly 'piper'
            $r.Reason | Should -Not -BeNullOrEmpty
        }
    }

    It 'piper siempre es Piper' {
        (Resolver @{ EngineEs = 'piper' } 'es').Engine | Should -BeExactly 'piper'
    }
}

Describe 'Los nombres de las voces' {
    It 'el nombre puesto gana al de fabrica, y vacio lo quita' {
        $a = @{ VoiceNames = @{ 'qwen:voz_app' = 'Narradora' } }
        Get-VoiceName -Settings $a -Key 'qwen:voz_app' -Default 'Mi voz' | Should -BeExactly 'Narradora'
        Get-VoiceName -Settings $a -Key 'piper:x' -Default 'claude' | Should -BeExactly 'claude'
        $b = Get-VoiceNamesUpdate -Settings $a -Key 'qwen:voz_app' -Name '   '
        $b.ContainsKey('qwen:voz_app') | Should -BeFalse
    }

    It 'limpia saltos de linea y corta a 40 letras' {
        ConvertTo-VoiceName -Text "  Mi`r`n  voz  " | Should -BeExactly 'Mi voz'
        (ConvertTo-VoiceName -Text ('a' * 60)).Length | Should -Be 40
    }
}

Describe 'Test-QwenSpeakerModel' {
    It 'solo si CustomVoice esta bajado entero' {
        $hf = Join-Path $TestDrive 'hf'
        Test-QwenSpeakerModel -HfHome $hf | Should -BeFalse
        Test-QwenSpeakerModel -HfHome '' | Should -BeFalse
        $repo = Join-Path $hf 'hub\models--Qwen--Qwen3-TTS-12Hz-1.7B-CustomVoice'
        New-Item -ItemType Directory -Path (Join-Path $repo 'refs'), (Join-Path $repo 'snapshots\abc') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $repo 'refs\main'), 'abc')
        Test-QwenSpeakerModel -HfHome $hf | Should -BeFalse
        [IO.File]::WriteAllBytes((Join-Path $repo 'snapshots\abc\model.safetensors'), [byte[]](1))
        Test-QwenSpeakerModel -HfHome $hf | Should -BeTrue
    }
}

Describe 'Voces que trae la persona' {
    BeforeAll {
        function New-Safetensors {
            param([string]$Path, [hashtable]$Tensores)
            $cabecera = @{}
            foreach ($k in $Tensores.Keys) { $cabecera[$k] = @{ dtype = 'F32'; shape = $Tensores[$k]; data_offsets = @(0, 4) } }
            $bytes = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $cabecera -Depth 5 -Compress))
            [IO.File]::WriteAllBytes($Path, [byte[]]([BitConverter]::GetBytes([long]$bytes.Length) + $bytes + (New-Object byte[] 4)))
        }
        function New-PiperFalsa {
            param([string]$Dir, [string]$Nombre, [string]$Codigo)
            New-Item -ItemType Directory -Path $Dir -Force | Out-Null
            $onnx = Join-Path $Dir "$Nombre.onnx"
            [IO.File]::WriteAllBytes($onnx, [byte[]](1))
            $json = @{ audio = @{ sample_rate = 22050; quality = 'high' }; espeak = @{ voice = 'es' }; language = @{ code = $Codigo }; phoneme_id_map = @{ a = @(1) } }
            [IO.File]::WriteAllText("$onnx.json", (ConvertTo-Json -InputObject $json -Depth 5))
            return $onnx
        }
        function New-VozFalsa {
            param([string]$Dir, [hashtable]$Ajuste, [int[]]$Forma = @(1, 2048))
            New-Item -ItemType Directory -Path $Dir -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $Dir 'ajuste.json'), (ConvertTo-Json -InputObject $Ajuste))
            New-Safetensors -Path (Join-Path $Dir 'voz.safetensors') -Tensores @{ voz = $Forma }
            return (Join-Path $Dir 'ajuste.json')
        }
    }

    It 'una voz de Piper toma un nombre que la app entiende, sin repetir' {
        $onnx = New-PiperFalsa -Dir (Join-Path $TestDrive 'p1') -Nombre 'Mi Voz Rara' -Codigo 'es_AR'
        $r = Get-VoiceImport -Path $onnx -Languages @('es')
        $r.Error | Should -BeNullOrEmpty
        $r.Id | Should -Be 'es_AR-mi_voz_rara-high'
        @($r.Files.To) | Should -Be @('es_AR-mi_voz_rara-high.onnx', 'es_AR-mi_voz_rara-high.onnx.json')
        (Get-VoiceImport -Path $onnx -Languages @('es') -Taken @($r.Id)).Id | Should -Be 'es_AR-mi_voz_rara_2-high'
    }

    It 'rechaza una voz de Piper sin su json o de un idioma que no esta' {
        $dir = Join-Path $TestDrive 'p2'
        $onnx = New-PiperFalsa -Dir $dir -Nombre 'fr_FR-x-medium' -Codigo 'fr_FR'
        (Get-VoiceImport -Path $onnx -Languages @('es')).Error | Should -Match 'idioma'
        Remove-Item -LiteralPath "$onnx.json"
        (Get-VoiceImport -Path $onnx -Languages @('es', 'fr')).Error | Should -Match 'onnx\.json'
    }

    It 'acepta una voz de Qwen con su huella y rechaza la que no lo es' {
        $ok = New-VozFalsa -Dir (Join-Path $TestDrive 'Voz Clara') -Ajuste @{ modelo_base = 'Qwen/Qwen3-TTS-12Hz-1.7B-Base'; idioma = 'es' }
        $r = Get-VoiceImport -Path $ok -Taken @('voz_clara')
        $r.Error | Should -BeNullOrEmpty
        $r.Id | Should -Be 'voz_clara_2'
        @($r.Files.To) | Should -Be @('ajuste.json', 'voz.safetensors')

        $mala = New-VozFalsa -Dir (Join-Path $TestDrive 'mala') -Ajuste @{} -Forma @(5, 5, 5)
        (Get-VoiceImport -Path $mala).Error | Should -Match 'huella'
        $ajena = New-VozFalsa -Dir (Join-Path $TestDrive 'ajena') -Ajuste @{ modelo_base = 'Otro/Modelo' }
        (Get-VoiceImport -Path $ajena).Error | Should -Match 'modelo base'
    }

    It 'un paquete exportado se comprueba antes de copiar nada' {
        $dir = Join-Path $TestDrive 'paquete'
        $ok = New-VozFalsa -Dir $dir -Ajuste @{ modelo_base = 'Qwen/Qwen3-TTS-12Hz-1.7B-Base'; idioma = 'es' }
        function Write-Paquete {
            param($Formato = 'paquete-voz/1', $Motor = 'qwen3-tts', [string[]]$Archivos = @('ajuste.json', 'voz.safetensors'))
            $sumas = @{}
            foreach ($a in $Archivos) { $sumas[$a] = $(if (Test-Path (Join-Path $dir $a)) { (Get-FileHash (Join-Path $dir $a)).Hash.ToLowerInvariant() } else { '00' }) }
            [IO.File]::WriteAllText((Join-Path $dir 'paquete.json'), (ConvertTo-Json @{ formato = $Formato; motor = $Motor; archivos = $sumas }))
        }
        Write-Paquete
        $r = Get-VoiceImport -Path $ok
        $r.Error | Should -BeNullOrEmpty
        @($r.Files.To) | Should -Be @('ajuste.json', 'voz.safetensors', 'paquete.json')
        Write-Paquete -Formato 'paquete-voz/2'
        (Get-VoiceImport -Path $ok).Error | Should -Match 'otro formato'
        Write-Paquete -Motor 'otro'
        (Get-VoiceImport -Path $ok).Error | Should -Match 'motor'
        Write-Paquete -Archivos 'ajuste.json'
        (Get-VoiceImport -Path $ok).Error | Should -Match 'falta un archivo'
        Write-Paquete -Archivos 'ajuste.json', 'voz.safetensors', '..\fuera.txt'
        (Get-VoiceImport -Path $ok).Error | Should -Match 'sobra'
        [IO.File]::WriteAllText((Join-Path $dir 'paquete.json'), '{ roto')
        (Get-VoiceImport -Path $ok).Error | Should -Match 'paquete\.json'
        Write-Paquete
        [IO.File]::AppendAllText((Join-Path $dir 'voz.safetensors'), 'x')
        (Get-VoiceImport -Path $ok).Error | Should -Match 'cambio'
    }

    It 'un modelo base necesita ser Base y traer solo safetensors' {
        $dir = Join-Path $TestDrive 'modelo'
        New-Item -ItemType Directory -Path (Join-Path $dir 'speech_tokenizer') -Force | Out-Null
        Test-BaseModelFolder -Dir $dir | Should -Match 'config\.json'
        [IO.File]::WriteAllText((Join-Path $dir 'config.json'), '{"tts_model_type":"custom_voice"}')
        Test-BaseModelFolder -Dir $dir | Should -Match 'Base'
        [IO.File]::WriteAllText((Join-Path $dir 'config.json'), '{"tts_model_type":"base"}')
        Test-BaseModelFolder -Dir $dir | Should -Match 'faltan'
        [IO.File]::WriteAllBytes((Join-Path $dir 'model.safetensors'), [byte[]](1))
        [IO.File]::WriteAllBytes((Join-Path $dir 'speech_tokenizer\model.safetensors'), [byte[]](1))
        Test-BaseModelFolder -Dir $dir | Should -BeNullOrEmpty
        [IO.File]::WriteAllBytes((Join-Path $dir 'pytorch_model.bin'), [byte[]](1))
        Test-BaseModelFolder -Dir $dir | Should -Match 'PyTorch'
    }

    It 'en la tarjeta cabe un modelo: la voz de otro se lee con Piper' {
        $voces = @(@{ Id = 'otra'; Dir = 'x'; Kind = 'propia'; Trained = $false; Base = 'D:\modelos\otro' })
        $ajustes = @{ Engines = @{ fr = 'qwen' }; QwenVoices = @{ fr = 'otra' } }
        $args_ = @{ Settings = $ajustes; Lang = 'fr'; Voices = $voces; Runtime = $true; VramGB = 8; MinVramGB = 7 }
        (Resolve-LanguageVoice @args_).Engine | Should -Be 'qwen'
        (Resolve-LanguageVoice @args_).Base | Should -Be 'D:\modelos\otro'
        $r = Resolve-LanguageVoice @args_ -Base 'Qwen/Qwen3-TTS-12Hz-1.7B-Base'
        $r.Engine | Should -Be 'piper'
        $r.Reason | Should -Match 'modelo base'
    }

    It 'las voces agregadas se ven y no esconden a las demas' {
        $nombres = @('fr_FR-siwis-medium', 'fr_FR-mia-high')
        @(Select-VisibleVoice -Names $nombres -Added @('fr_FR-mia-high')) | Should -Be $nombres
    }
}
