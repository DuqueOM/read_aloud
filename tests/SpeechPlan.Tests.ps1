#
# SpeechPlan.Tests.ps1
# El plan de lectura completo de cada texto de fixtures\textos, contra el que
# esta guardado en fixtures\planes. Si un cambio debe cambiar la lectura, se
# regeneran con tests\actualizar_planes.ps1 y se revisa el git diff.
#
# Al final, una prueba de humo de read_aloud.ps1 -ShowPlan en un proceso
# aparte, como lo corre el usuario.

BeforeDiscovery {
    . (Join-Path $PSScriptRoot 'Plan.ps1')
    $casos = @(Get-PlanCases)
}

BeforeAll {
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Text.ps1')
    . (Join-Path $PSScriptRoot 'Plan.ps1')
    Set-SpeechTerms (Import-SpeechTerms -Path (Join-Path $PSScriptRoot '..\config\terms_es.tsv'))
}

AfterAll {
    Set-SpeechTerms $null
}

Describe 'Plan de lectura de <Nombre>' -ForEach $casos {
    It 'coincide con fixtures\planes\<Nombre>.txt' {
        Test-Path -LiteralPath $Plan | Should -BeTrue -Because 'cada texto necesita su plan; se crea con tests\actualizar_planes.ps1'
        $esperado = (Get-Content -LiteralPath $Plan -Raw -Encoding UTF8) -replace "`r`n", "`n"
        $actual = Get-TestPlan -Path $Texto
        # Linea por linea: si falla, Pester dice cual es la primera distinta.
        ($actual -split "`n") | Should -Be ($esperado -split "`n")
    }
}

Describe 'read_aloud.ps1 -ShowPlan' {
    It 'muestra el plan de un texto sin leerlo' {
        $script = Join-Path $PSScriptRoot '..\read_aloud.ps1'
        $exe = (Get-Process -Id $PID).Path
        $salida = & $exe -NoProfile -ExecutionPolicy Bypass -File $script -ShowPlan -InputText 'Esta frase está escrita en español. This sentence is written in English for the test.' 2>&1
        $LASTEXITCODE | Should -Be 0
        ($salida -join "`n") | Should -Match 'Idioma del texto: '
        ($salida -join "`n") | Should -Match '\] EN  This sentence is written in English for the test\.'
    }

    It 'con el frances activo y su voz, detecta el frances (ADR 0018); sin su voz, no' {
        # Una carpeta aparte (-PiperBaseDir) con Languages es, en y fr y voces
        # falsas: -ShowPlan no las carga, solo mira que esten.
        $script = Join-Path $PSScriptRoot '..\read_aloud.ps1'
        $exe = (Get-Process -Id $PID).Path
        $base = Join-Path $TestDrive 'base_fr'
        New-Item -ItemType Directory -Path (Join-Path $base 'voices'), (Join-Path $base 'runtime') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $base 'runtime\ajustes.json'), '{ "Languages": ["es", "en", "fr"] }')
        foreach ($v in 'es_MX-claude-high', 'en_US-lessac-high') {
            [IO.File]::WriteAllText((Join-Path $base "voices\$v.onnx"), 'x')
            [IO.File]::WriteAllText((Join-Path $base "voices\$v.onnx.json"), '{}')
        }
        $texto = 'Nous avons mis le code sur le serveur parce que nous voulons le partager avec vous. This sentence is written in English for the test.'

        $sin = (& $exe -NoProfile -ExecutionPolicy Bypass -File $script -ShowPlan -PiperBaseDir $base -InputText $texto 2>&1) -join "`n"
        $LASTEXITCODE | Should -Be 0
        $sin | Should -Not -Match '\] FR  '
        $sin | Should -Match 'Puntajes: es=[0-9.]+  en=[0-9.]+  palabras='

        [IO.File]::WriteAllText((Join-Path $base 'voices\fr_FR-siwis-medium.onnx'), 'x')
        [IO.File]::WriteAllText((Join-Path $base 'voices\fr_FR-siwis-medium.onnx.json'), '{}')
        $con = (& $exe -NoProfile -ExecutionPolicy Bypass -File $script -ShowPlan -PiperBaseDir $base -InputText $texto 2>&1) -join "`n"
        $LASTEXITCODE | Should -Be 0
        $con | Should -Match '\] FR  Nous avons mis le code sur le serveur'
        $con | Should -Match '\] EN  This sentence is written in English for the test\.'
        $con | Should -Match 'Puntajes: es=[0-9.]+  en=[0-9.]+  fr=[0-9.]+  palabras='

        # Forzado por codigo.
        $forzado = (& $exe -NoProfile -ExecutionPolicy Bypass -File $script -ShowPlan -PiperBaseDir $base -Language fr -InputText 'Hola, esto se lee en frances.' 2>&1) -join "`n"
        $forzado | Should -Match 'Idioma del texto: fr'
    }

    It '-Language no acepta lo que no es Auto, Spanish, English o un codigo' {
        $script = Join-Path $PSScriptRoot '..\read_aloud.ps1'
        $exe = (Get-Process -Id $PID).Path
        # El error del otro proceso llega por stderr: en 5.1, con 2>&1, seria
        # una excepcion aqui.
        $ErrorActionPreference = 'Continue'
        $salida = (& $exe -NoProfile -ExecutionPolicy Bypass -File $script -ShowPlan -Language 'French' -InputText 'x' 2>&1 | ForEach-Object { [string]$_ }) -join "`n"
        $LASTEXITCODE | Should -Not -Be 0
        $salida | Should -Match 'Language'
    }
}
