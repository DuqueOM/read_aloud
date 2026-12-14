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
