#
# RutasPiper.Tests.ps1
# Regresion del 5 dic: en un equipo cuya carpeta de usuario tiene tilde o enie,
# piper.exe no abria el modelo ni los datos de espeak y la instalacion acababa
# con "La prueba de funcionamiento no genero audio". Aqui: la ruta que se le
# pasa, el motivo estructurado de la prueba, el reintento con el motor que ya
# estaba y lo que el instalador dice.

BeforeAll {
    $script:raiz = Split-Path -Parent $PSScriptRoot
    . (Join-Path $script:raiz 'lib\ReadAloud.Voices.ps1')
    . (Join-Path $script:raiz 'lib\ReadAloud.Setup.ps1')

    $script:jose = 'Jos' + [char]0x00E9 + ' N' + [char]0x00FA + [char]0x00F1 + 'ez'

    function Get-FunctionText {
        # La definicion de una funcion de un archivo, para correrla aparte.
        param([string]$File, [string]$Name)
        $tokens = $null
        $errores = $null
        $arbol = [Management.Automation.Language.Parser]::ParseFile($File, [ref]$tokens, [ref]$errores)
        $f = $arbol.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $Name }, $true)
        return $f.Extent.Text
    }
}

Describe 'Get-PiperArgPath' {
    It 'una ruta ASCII queda igual (la instalacion normal no cambia)' {
        $ruta = 'C:\Users\ana\AppData\Local\Programs\Read Aloud\read_aloud_piper\voices\es_MX-claude-high.onnx'
        Get-PiperArgPath -Path $ruta -From 'C:\Users\ana\AppData\Local\Programs\Read Aloud\read_aloud_piper\bin\piper' | Should -Be $ruta
    }

    It 'con tildes o enie en la carpeta del usuario, la voz y espeak van relativos a la carpeta de piper' {
        $base = "C:\Users\$($script:jose)\AppData\Local\Programs\Read Aloud\read_aloud_piper"
        Get-PiperArgPath -Path "$base\voices\es_MX-claude-high.onnx" -From "$base\bin\piper" | Should -Be '..\..\voices\es_MX-claude-high.onnx'
        Get-PiperArgPath -Path "$base\bin\piper\espeak-ng-data" -From "$base\bin\piper" | Should -Be 'espeak-ng-data'
        Get-PiperArgPath -Path "$base\tmp\diccionario_1.wav" -From "$base\bin\piper" | Should -Be '..\..\tmp\diccionario_1.wav'
    }

    It 'las letras fuera de la pagina de codigos de Windows tambien' {
        $base = 'C:\Users\' + [char]0x0141 + 'ukasz\read_aloud_piper'
        Get-PiperArgPath -Path "$base\voices\v.onnx" -From "$base\bin\piper" | Should -Be '..\..\voices\v.onnx'
    }

    It 'si la parte que no es ASCII queda por debajo de lo comun, o es otra unidad, no la cambia' {
        $voz = "C:\Users\ana\read_aloud_piper\voices\$($script:jose).onnx"
        Get-PiperArgPath -Path $voz -From 'C:\Users\ana\read_aloud_piper\bin\piper' | Should -Be $voz
        $otra = "D:\$($script:jose)\voices\v.onnx"
        Get-PiperArgPath -Path $otra -From "C:\$($script:jose)\bin\piper" | Should -Be $otra
    }

    It 'vacio queda vacio' {
        Get-PiperArgPath -Path '' -From 'C:\x' | Should -Be ''
    }
}

Describe 'El motivo de una prueba que falla' {
    It 'el codigo de salida como lo muestra Windows' {
        Format-ExitCode -1073740791 | Should -Be '0xC0000409'
        Format-ExitCode -1073741515 | Should -Be '0xC0000135'
        Format-ExitCode 1 | Should -Be '1'
        Format-ExitCode $null | Should -Be '?'
    }

    It 'sin piper.exe o sin la voz, la causa lo dice' {
        $r = Measure-PiperVoice -PiperExe (Join-Path $TestDrive 'no\piper.exe') -EspeakData 'x' -Model (Join-Path $TestDrive 'v.onnx') -Lang 'es' -WorkDir $TestDrive
        $r.Cause | Should -Be 'no_piper'
        $falso = Join-Path $TestDrive 'piper.cmd'
        Set-Content -LiteralPath $falso -Encoding Ascii -Value '@exit /b 0'
        $r = Measure-PiperVoice -PiperExe $falso -EspeakData 'x' -Model (Join-Path $TestDrive 'v.onnx') -Lang 'es' -WorkDir $TestDrive
        $r.Cause | Should -Be 'no_voz'
    }

    It 'si piper se cierra, la causa, el codigo y lo ultimo que escribio' {
        $dir = Join-Path $TestDrive 'falso'
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        $falso = Join-Path $dir 'piper.cmd'
        Set-Content -LiteralPath $falso -Encoding Ascii -Value @('@echo off', 'echo no pude abrir los datos 1>&2', 'exit /b 3')
        $voz = Join-Path $dir 'voz.onnx'
        Set-Content -LiteralPath $voz -Value 'x'
        $r = Measure-PiperVoice -PiperExe $falso -EspeakData $dir -Model $voz -Lang 'es' -WorkDir (Join-Path $dir 'tmp')
        $r.Ok | Should -BeFalse
        $r.Cause | Should -Be 'se_cerro'
        $r.ExitCode | Should -Be 3
        $r.Detail | Should -Match 'no pude abrir los datos'
        Get-PiperFailureText -Result $r | Should -Match 'codigo de salida 3; .*no pude abrir los datos'
    }

    It 'con Piper instalado junto al repositorio, mide desde una carpeta con tildes' -Skip:(-not (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'read_aloud_piper\bin\piper\piper.exe'))) {
        $origen = Join-Path $script:raiz 'read_aloud_piper'
        $base = Join-Path $TestDrive ($script:jose + '\read_aloud_piper')
        New-Item -ItemType Directory -Path (Join-Path $base 'bin'), (Join-Path $base 'voices') -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $origen 'bin\piper') -Destination (Join-Path $base 'bin') -Recurse
        Copy-Item -LiteralPath (Join-Path $origen 'voices\es_MX-claude-high.onnx'), (Join-Path $origen 'voices\es_MX-claude-high.onnx.json') -Destination (Join-Path $base 'voices')
        $r = Measure-PiperVoice -PiperExe (Join-Path $base 'bin\piper\piper.exe') -EspeakData (Join-Path $base 'bin\piper\espeak-ng-data') `
            -Model (Join-Path $base 'voices\es_MX-claude-high.onnx') -Lang 'es' -WorkDir (Join-Path $base 'tmp')
        $r.Ok | Should -BeTrue -Because $r.Error
    }
}

Describe 'Los campos del fallo en el archivo de avance' {
    It 'cada campo en su linea, en ASCII, y sin los vacios' {
        $ruta = Join-Path $TestDrive 'avance.txt'
        $a = New-SetupProgress -Path $ruta -Plan @('prueba')
        $campos = [ordered]@{ error_tipo = 'prueba'; error_voz = 'es_MX-claude-high'; error_causa = 'se_cerro'; error_salida = '0xC0000409'; error_detalle = ('conexi' + [char]0xF3 + 'n' + "`r`n" + 'rota'); error_vc = '' }
        Complete-SetupProgress -Progress $a -Code 1 -ErrorText 'x' -Fields $campos
        $lineas = [IO.File]::ReadAllLines($ruta)
        $lineas | Should -Contain 'error_tipo=prueba'
        $lineas | Should -Contain 'error_salida=0xC0000409'
        $lineas | Should -Contain 'error_detalle=conexion rota'
        @($lineas | Where-Object { $_ -like 'error_vc=*' }).Count | Should -Be 0
    }
}

Describe 'setup.ps1 cuando la prueba falla' {
    BeforeAll {
        $script:setup = Join-Path $script:raiz 'setup.ps1'
        . (Join-Path $script:raiz 'lib\ReadAloud.Core.ps1')
        foreach ($n in 'Set-VoiceTestFailure', 'Get-VoiceTestFailureText', 'Repair-PiperEngine') {
            . ([scriptblock]::Create((Get-FunctionText -File $script:setup -Name $n)))
        }
    }

    BeforeEach {
        $script:llamadas = New-Object System.Collections.Generic.List[string]
        $script:motorYaEstaba = $true
        $script:pruebaEs = @{ Ok = $false; Error = 'piper.exe se cerro sin generar el audio'; Cause = 'se_cerro'; ExitCode = 1; Detail = 'phontab' }
        Set-VoiceTestFailure -Voice 'es_MX-claude-high' -Result $script:pruebaEs
        function Write-Step { param($Message, $Code) $script:llamadas.Add('paso ' + $Code) }
        function Install-Piper { param([switch]$Reinstall) $script:llamadas.Add('motor ' + [bool]$Reinstall) }
        function Test-Installation { $script:llamadas.Add('prueba'); return $true }
    }

    It 'el fallo lleva la voz y la causa en campos sueltos' {
        $script:falloPrueba.error_tipo | Should -Be 'prueba'
        $script:falloPrueba.error_voz | Should -Be 'es_MX-claude-high'
        $script:falloPrueba.error_causa | Should -Be 'se_cerro'
        $script:falloPrueba.error_salida | Should -Be '1'
        Get-VoiceTestFailureText | Should -Match 'Voz es_MX-claude-high: .*codigo de salida 1; phontab'
    }

    It 'con el motor que ya estaba, lo instala de nuevo una vez y repite la prueba' {
        Repair-PiperEngine | Should -BeTrue
        $script:llamadas -join ',' | Should -Be 'paso motor_reparar,motor True,paso prueba,prueba'
    }

    It 'con el motor recien bajado no reintenta' {
        $script:motorYaEstaba = $false
        Repair-PiperEngine | Should -BeFalse
        $script:llamadas.Count | Should -Be 0
    }

    It 'sin la voz (no hubo medida) tampoco: cambiar el motor no sirve' {
        $script:pruebaEs = $null
        Repair-PiperEngine | Should -BeFalse
        $script:llamadas.Count | Should -Be 0
    }

    It 'si no se puede volver a bajar, queda el fallo de la prueba' {
        function Install-Piper { param([switch]$Reinstall) throw 'sin red' }
        Repair-PiperEngine | Should -BeFalse
        $script:falloPrueba.error_causa | Should -Be 'se_cerro'
        Get-VoiceTestFailureText | Should -Match 'phontab'
    }

    It 'la instalacion usa el reintento y deja los campos en el avance' {
        $texto = [IO.File]::ReadAllText($script:setup)
        $texto | Should -Match 'if \(-not \(Test-Installation\) -and -not \(Repair-PiperEngine\)\) \{ throw \(Get-VoiceTestFailureText\) \}'
        $texto | Should -Match '(?s)Complete-SetupProgress .{0,200}-Fields \$\(if \(\$exitCode -eq 1\) \{ \$script:falloPrueba \}'
    }
}

Describe 'El instalador dice que fallo la prueba, no la descarga' {
    BeforeAll {
        $script:iss = [IO.File]::ReadAllText((Join-Path $script:raiz 'instalador\read_aloud.iss'), [Text.Encoding]::UTF8)
    }

    It 'cada causa que puede salir tiene su texto en los dos idiomas' {
        $voces = [IO.File]::ReadAllText((Join-Path $script:raiz 'lib\ReadAloud.Voices.ps1'))
        $causas = @([regex]::Matches($voces, "\.Cause = '([a-z_]+)'") | ForEach-Object { $_.Groups[1].Value }) + @('no_voz', 'no_piper') | Sort-Object -Unique
        $causas.Count | Should -BeGreaterThan 5
        foreach ($idioma in 'es', 'en') {
            foreach ($c in $causas) { $script:iss | Should -Match ("(?m)^$idioma\.Cause_$c=.+") -Because "$idioma.Cause_$c" }
            foreach ($m in 'VoiceTestFailed', 'CauseDetail', 'CauseVc') { $script:iss | Should -Match ("(?m)^$idioma\.$m=.+") -Because "$idioma.$m" }
        }
    }

    It 'el aviso de la prueba lleva la voz y la causa y no dice que fallo la descarga' {
        foreach ($idioma in 'es', 'en') {
            $linea = [regex]::Match($script:iss, "(?m)^$idioma\.VoiceTestFailed=.+").Value
            $linea | Should -Match '%1.*%2'
            $linea | Should -Not -Match 'descargar|download'
        }
        $script:iss | Should -Match "ValorDe\(Lineas, 'error_tipo'\) = 'prueba'"
        $script:iss | Should -Match "AvisoDeVoces\(Runtime \+ '\\progreso_instalacion\.txt', Motivo\)"
    }
}

Describe 'Todo el que llama a piper.exe le da la ruta que entiende' {
    It 'ningun --model ni --espeak_data va sin Get-PiperArgPath' {
        foreach ($f in 'read_aloud_daemon.ps1', 'read_aloud.ps1', 'lib\ReadAloud.Voices.ps1') {
            $texto = [IO.File]::ReadAllText((Join-Path $script:raiz $f))
            foreach ($m in [regex]::Matches($texto, "'--(model|espeak_data)', \('""' \+ ([^\r\n]+)")) {
                $m.Groups[2].Value | Should -Match '^\(Get-PiperArgPath|^\$(modeloArg|espeakArg)' -Because "$f : $($m.Value)"
            }
        }
    }

    It 'el hilo de voz y la lectura directa cargan la biblioteca' {
        $daemon = [IO.File]::ReadAllText((Join-Path $script:raiz 'read_aloud_daemon.ps1'))
        $daemon | Should -Match '(?s)\$synthScript = \{.{0,600}?\. \$cfg\.VoicesLib'
        $daemon | Should -Match "(?s)\`$synthConfig = @\{.{0,800}?VoicesLib\s+= \(Join-Path \`$paths\.LibDir 'ReadAloud\.Voices\.ps1'\)"
        [IO.File]::ReadAllText((Join-Path $script:raiz 'read_aloud.ps1')) | Should -Match "lib\\ReadAloud\.Voices\.ps1"
    }
}
