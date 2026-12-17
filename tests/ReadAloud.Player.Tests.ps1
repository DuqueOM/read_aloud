#
# ReadAloud.Player.Tests.ps1
# La logica del reproductor (lib\ReadAloud.Player.ps1) sin ventana ni audio:
# duraciones, saltos, orden de generacion y pasos de velocidad y volumen.

BeforeAll {
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Player.ps1')

    function New-TestChunk {
        param([string]$Text = 'texto', [double]$Duration = 2.0, [double]$Pause = 0.0, [bool]$Ready = $false)
        [pscustomobject]@{ Text = $Text; Duration = $Duration; PauseAfter = $Pause; Offset = 0.0; Ready = $Ready }
    }

    function New-TestChunkList {
        param($Chunks)
        $lista = New-Object System.Collections.Generic.List[object]
        foreach ($c in $Chunks) { [void]$lista.Add($c) }
        return , $lista
    }
}

Describe 'Format-Time, Format-Speed y Format-VolumePercent' {
    It 'Format-Time: <Segundos> s es "<Esperado>"' -ForEach @(
        @{ Segundos = 0; Esperado = '0:00' }
        @{ Segundos = 5.9; Esperado = '0:05' }
        @{ Segundos = 65; Esperado = '1:05' }
        @{ Segundos = 30; Esperado = '0:30' }
        @{ Segundos = 45; Esperado = '0:45' }
        @{ Segundos = 90; Esperado = '1:30' }
        @{ Segundos = 163.2; Esperado = '2:43' }
        @{ Segundos = 3599; Esperado = '59:59' }
        @{ Segundos = 3600; Esperado = '60:00' }
        @{ Segundos = -4; Esperado = '0:00' }
    ) {
        Format-Time $Segundos | Should -BeExactly $Esperado
    }

    It 'Format-Speed: <Valor> es "<Esperado>"' -ForEach @(
        @{ Valor = 1; Esperado = '1x' }
        @{ Valor = 1.25; Esperado = '1.25x' }
        @{ Valor = 0.5; Esperado = '0.5x' }
        @{ Valor = 2; Esperado = '2x' }
    ) {
        Format-Speed $Valor | Should -BeExactly $Esperado
    }

    It 'Format-VolumePercent: <Valor> es "<Esperado>"' -ForEach @(
        @{ Valor = 1; Esperado = '100 %' }
        @{ Valor = 0.5; Esperado = '50 %' }
        @{ Valor = 0; Esperado = '0 %' }
        @{ Valor = 0.85; Esperado = '85 %' }
    ) {
        Format-VolumePercent $Valor | Should -BeExactly $Esperado
    }
}

Describe 'Get-EstimatedDuration' {
    It 'a 14 caracteres por segundo por defecto' {
        Get-EstimatedDuration -Text ('a' * 140) | Should -Be 10
    }

    It 'con otro ritmo' {
        Get-EstimatedDuration -Text ('a' * 140) -CharsPerSecond 20 | Should -Be 7
    }

    It 'nunca menos de 0.6 s' {
        Get-EstimatedDuration -Text 'Si.' | Should -Be 0.6
    }

    It 'un ritmo no valido usa el de por defecto' {
        Get-EstimatedDuration -Text ('a' * 140) -CharsPerSecond 0 | Should -Be 10
    }
}

Describe 'Get-SpeechRate' {
    It 'sin audio medido, el ritmo por defecto' {
        $c = New-TestChunkList @((New-TestChunk -Text ('a' * 60)), (New-TestChunk -Text ('a' * 60)))
        Get-SpeechRate -Chunks $c | Should -Be 14
    }

    It 'con muy poco audio medido tampoco se fia' {
        $c = New-TestChunkList @((New-TestChunk -Text ('a' * 30) -Duration 1.5 -Ready $true))
        Get-SpeechRate -Chunks $c | Should -Be 14
    }

    It 'mide los caracteres por segundo de lo ya generado, sin contar las pausas' {
        $c = New-TestChunkList @(
            (New-TestChunk -Text ('a' * 60) -Duration 3.5 -Pause 0.5 -Ready $true)
            (New-TestChunk -Text ('a' * 60) -Duration 3.0 -Ready $true)
            (New-TestChunk -Text ('a' * 60) -Duration 3.0 -Ready $true)
            (New-TestChunk -Text ('a' * 900) -Duration 64 -Ready $false)
        )
        Get-SpeechRate -Chunks $c | Should -Be 20
    }

    It 'queda entre 8 y 30' {
        $rapido = New-TestChunkList @((New-TestChunk -Text ('a' * 300) -Duration 1.0 -Ready $true))
        Get-SpeechRate -Chunks $rapido | Should -Be 30
        $lento = New-TestChunkList @((New-TestChunk -Text ('a' * 300) -Duration 300 -Ready $true))
        Get-SpeechRate -Chunks $lento | Should -Be 8
    }
}

Describe 'Update-ChunkEstimates y Update-ChunkOffsets' {
    BeforeEach {
        $lista = New-TestChunkList @(
            (New-TestChunk -Text ('a' * 60) -Duration 3.0 -Ready $true)
            (New-TestChunk -Text ('a' * 60) -Duration 3.0 -Ready $true)
            (New-TestChunk -Text ('a' * 60) -Duration 3.0 -Ready $true)
            (New-TestChunk -Text ('a' * 100) -Duration 999 -Pause 0.35 -Ready $false)
        )
    }

    It 'lo que falta se estima con el ritmo medido y conserva su pausa' {
        $ritmo = Update-ChunkEstimates -Chunks $lista
        $ritmo | Should -Be 20
        $lista[3].Duration | Should -Be 5.35
    }

    It 'lo que ya tiene audio no se toca' {
        [void](Update-ChunkEstimates -Chunks $lista)
        $lista[0].Duration | Should -Be 3
    }

    It 'los comienzos se acumulan y se devuelve el total' {
        $total = Update-ChunkOffsets -Chunks $lista
        @($lista | ForEach-Object { $_.Offset }) | Should -Be @(0, 3, 6, 9)
        $total | Should -Be 1008
    }
}

Describe 'Find-ChunkAt' {
    BeforeEach {
        $lista = New-TestChunkList @((New-TestChunk -Duration 2), (New-TestChunk -Duration 3), (New-TestChunk -Duration 4))
        [void](Update-ChunkOffsets -Chunks $lista)
    }

    It '<Segundo> s esta en el fragmento <Indice>' -ForEach @(
        @{ Segundo = 0; Indice = 0 }
        @{ Segundo = 1.9; Indice = 0 }
        @{ Segundo = 2; Indice = 1 }
        @{ Segundo = 4.99; Indice = 1 }
        @{ Segundo = 5; Indice = 2 }
        @{ Segundo = 100; Indice = 2 }
        @{ Segundo = -5; Indice = 0 }
    ) {
        Find-ChunkAt -Chunks $lista -Seconds $Segundo | Should -Be $Indice
    }

    It 'sin fragmentos devuelve -1' {
        Find-ChunkAt -Chunks (New-TestChunkList @()) -Seconds 3 | Should -Be -1
    }
}

Describe 'Get-SeekTarget' {
    BeforeEach {
        $lista = New-TestChunkList @(
            (New-TestChunk -Duration 2 -Ready $true)
            (New-TestChunk -Duration 3 -Ready $true)
            (New-TestChunk -Duration 4 -Ready $false)
        )
        [void](Update-ChunkOffsets -Chunks $lista)
    }

    It 'dentro de un fragmento con audio da el punto exacto' {
        $t = Get-SeekTarget -Chunks $lista -Seconds 3.5
        $t.Index | Should -Be 1
        $t.Offset | Should -Be 1.5
        $t.Ready | Should -BeTrue
    }

    It 'se puede saltar a un fragmento que aun no tiene audio: Ready es falso y empieza en 0' {
        $t = Get-SeekTarget -Chunks $lista -Seconds 7
        $t.Index | Should -Be 2
        $t.Offset | Should -Be 0
        $t.Ready | Should -BeFalse
    }

    It 'pasado el final queda en el ultimo fragmento, sin salirse' {
        $t = Get-SeekTarget -Chunks $lista -Seconds 500
        $t.Index | Should -Be 2
        $t.Seconds | Should -Be 8.85
    }

    It 'antes del comienzo es el comienzo' {
        $t = Get-SeekTarget -Chunks $lista -Seconds -10
        $t.Index | Should -Be 0
        $t.Offset | Should -Be 0
    }

    It 'en un fragmento con audio nunca pasa de su duracion menos el margen' {
        $t = Get-SeekTarget -Chunks $lista -Seconds 4.99
        $t.Index | Should -Be 1
        $t.Offset | Should -BeLessOrEqual 2.85
    }

    It 'sin fragmentos no hay destino' {
        Get-SeekTarget -Chunks (New-TestChunkList @()) -Seconds 3 | Should -BeNullOrEmpty
    }
}

Describe 'Get-SentenceTarget' {
    BeforeEach {
        $lista = New-TestChunkList @((New-TestChunk -Duration 4), (New-TestChunk -Duration 4), (New-TestChunk -Duration 4))
        [void](Update-ChunkOffsets -Chunks $lista)
    }

    It 'la anterior, con poco recorrido de la actual, va a la frase de atras' {
        Get-SentenceTarget -Chunks $lista -PlayIndex 1 -Position 5 -Direction -1 | Should -Be 0
    }

    It 'la anterior, con mas de 2 s de la actual, vuelve primero al comienzo de la actual' {
        Get-SentenceTarget -Chunks $lista -PlayIndex 1 -Position 7 -Direction -1 | Should -Be 1
    }

    It 'la anterior en la primera frase se queda en la primera' {
        Get-SentenceTarget -Chunks $lista -PlayIndex 0 -Position 0.5 -Direction -1 | Should -Be 0
    }

    It 'la siguiente' {
        Get-SentenceTarget -Chunks $lista -PlayIndex 0 -Position 1 -Direction 1 | Should -Be 1
    }

    It 'la siguiente en la ultima frase no tiene a donde ir' {
        Get-SentenceTarget -Chunks $lista -PlayIndex 2 -Position 9 -Direction 1 | Should -Be -1
    }

    It 'sin una frase sonando no hay destino' {
        Get-SentenceTarget -Chunks $lista -PlayIndex -1 -Position 0 -Direction 1 | Should -Be -1
    }
}

Describe 'Get-JobOrder' {
    It 'sin prioridad, de primero a ultimo' {
        @(Get-JobOrder -Pending @(5, 2, 9, 1)) | Should -Be @(1, 2, 5, 9)
    }

    It 'con prioridad, ese primero, luego hacia delante y al final lo que quedo atras' {
        @(Get-JobOrder -Pending @(1, 2, 5, 6, 7) -Priority 5) | Should -Be @(5, 6, 7, 1, 2)
    }

    It 'una prioridad que ya no esta pendiente sigue en el siguiente que falte' {
        @(Get-JobOrder -Pending @(1, 2, 7, 8) -Priority 5) | Should -Be @(7, 8, 1, 2)
    }

    It 'una prioridad pasada del final deja el orden normal' {
        @(Get-JobOrder -Pending @(3, 4) -Priority 10) | Should -Be @(3, 4)
    }

    It 'sin pendientes, nada' {
        @(Get-JobOrder -Pending @() -Priority 3).Count | Should -Be 0
    }
}

Describe 'Test-GroupUseless' {
    BeforeAll { $grupo = @{ Turno = '1'; Generation = 4; Indexes = @(6, 7, 8) } }
    It 'sin grupo no hay nada que cancelar' {
        Test-GroupUseless -Group $null -Generation 4 -Target 2 | Should -BeFalse
    }
    It 'el de otra lectura sobra' {
        Test-GroupUseless -Group $grupo -Generation 5 | Should -BeTrue
    }
    It 'tras un salto sobra si no trae el fragmento que se espera' {
        Test-GroupUseless -Group $grupo -Generation 4 -Target 12 | Should -BeTrue
        Test-GroupUseless -Group $grupo -Generation 4 -Target 7 | Should -BeFalse
        Test-GroupUseless -Group $grupo -Generation 4 | Should -BeFalse
    }
}

Describe 'Add-ToVoiceGroup' {
    BeforeAll {
        function Get-Reparto {
            # Los bloques de una lista de (parrafo, letras), hasta que no cabe mas.
            param([int]$Numero, $Frases)
            $g = @{}
            foreach ($f in $Frases) { $b = Add-ToVoiceGroup -Group $g -Number $Numero -Paragraph $f[0] -Chars $f[1]; $b; if ($b -lt 0) { break } }
        }
    }
    It 'las frases seguidas de un parrafo van en el mismo bloque, hasta su tope' {
        Get-Reparto 5 @((1, 60), (1, 60), (1, 60), (1, 60)) | Should -Be @(0, 0, 0, 1)
        Get-Reparto 5 @((1, 20), (1, 20), (1, 20), (1, 20), (1, 20)) | Should -Be @(0, 0, 0, 0, 1)
    }
    It 'otro parrafo empieza otro bloque, y caben tres' {
        Get-Reparto 5 @((1, 60), (2, 60), (2, 60), (3, 60), (4, 60)) | Should -Be @(0, 1, 1, 2, -1)
    }
    It 'el primer grupo es mas corto: dos bloques de 110 letras' {
        Get-Reparto 0 @((1, 60), (1, 60), (1, 60)) | Should -Be @(0, 1, -1)
        Get-Reparto 0 @((1, 12), (2, 70), (2, 30), (2, 30)) | Should -Be @(0, 1, 1, -1)
    }
    It 'los grupos crecen poco a poco' {
        # Con el segundo de 130 letras, la voz se quedaba sin audio a 1,5x.
        Get-Reparto 1 @((1, 60), (1, 40)) | Should -Be @(0, 1)
        Get-Reparto 2 @((1, 60), (1, 60), (1, 20)) | Should -Be @(0, 0, 1)
        Get-Reparto 3 @((1, 60), (1, 60), (1, 20)) | Should -Be @(0, 0, 0)
    }
    It 'una frase mas larga que el tope va sola' {
        Get-Reparto 2 @((1, 400), (1, 50)) | Should -Be @(0, 1)
    }
}

Describe 'Test-BatchFits' {
    It 'cabe mientras no se pase de fragmentos ni de caracteres' {
        Test-BatchFits -Count 1 -Chars 100 -NextChars 100 -MaxCount 4 -Budget 450 | Should -BeTrue
    }

    It 'no cabe si ya hay el maximo de fragmentos' {
        Test-BatchFits -Count 4 -Chars 40 -NextChars 10 -MaxCount 4 -Budget 450 | Should -BeFalse
    }

    It 'no cabe si se pasa del tope de caracteres' {
        Test-BatchFits -Count 2 -Chars 300 -NextChars 160 -MaxCount 4 -Budget 450 | Should -BeFalse
    }

    It 'con tope 0 solo cuenta el numero de fragmentos' {
        Test-BatchFits -Count 2 -Chars 9000 -NextChars 9000 -MaxCount 4 -Budget 0 | Should -BeTrue
    }

    It 'el tercero del primer grupo entra solo si los dos primeros son cortos' {
        Test-BatchFits -Count 2 -Chars 120 -NextChars 60 -MaxCount 3 -Budget 320 -SoftCount 2 -SoftChars 150 | Should -BeTrue
        Test-BatchFits -Count 2 -Chars 150 -NextChars 60 -MaxCount 3 -Budget 320 -SoftCount 2 -SoftChars 150 | Should -BeFalse
        Test-BatchFits -Count 2 -Chars 300 -NextChars 10 -MaxCount 3 -Budget 320 -SoftCount 2 -SoftChars 150 | Should -BeFalse
    }

    It 'el segundo fragmento no depende del largo del primero' {
        Test-BatchFits -Count 1 -Chars 140 -NextChars 60 -MaxCount 3 -Budget 320 -SoftCount 2 -SoftChars 150 | Should -BeTrue
    }

    It 'sin SoftCount se comporta como antes' {
        Test-BatchFits -Count 2 -Chars 200 -NextChars 60 -MaxCount 4 -Budget 450 | Should -BeTrue
    }
}

Describe 'Get-NextStep' {
    BeforeAll {
        $velocidades = @(0.5, 0.75, 1.0, 1.25, 1.5, 2.0)
    }

    It 'sube un paso' {
        Get-NextStep -Steps $velocidades -Current 1.0 -Direction 1 | Should -Be 1.25
    }

    It 'baja un paso' {
        Get-NextStep -Steps $velocidades -Current 1.0 -Direction -1 | Should -Be 0.75
    }

    It 'no pasa del ultimo ni del primero' {
        Get-NextStep -Steps $velocidades -Current 2.0 -Direction 1 | Should -Be 2
        Get-NextStep -Steps $velocidades -Current 0.5 -Direction -1 | Should -Be 0.5
    }

    It 'un valor que no es un paso parte del paso mas cercano' {
        Get-NextStep -Steps $velocidades -Current 1.1 -Direction 1 | Should -Be 1.25
        Get-NextStep -Steps $velocidades -Current 1.1 -Direction -1 | Should -Be 0.75
    }

    It 'sirve igual para el volumen' {
        $volumen = @(0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0)
        Get-NextStep -Steps $volumen -Current 0.5 -Direction 1 | Should -Be 0.6
        Get-NextStep -Steps $volumen -Current 1.0 -Direction 1 | Should -Be 1
    }
}


Describe 'Get-SynthReloadPlan' {
    BeforeAll {
        function New-Estado {
            param([string]$Es = 'es.onnx', [string]$En = 'en.onnx', [string]$Silencio = '0.36', [string]$Idle = '0', [string]$MotorEs = 'qwen', [string]$MotorEn = 'qwen')
            @{ Models = @{ es = $Es; en = $En }; Silence = $Silencio; QwenIdle = $Idle; Engines = @{ es = $MotorEs; en = $MotorEn } }
        }
    }

    It 'elegir otra vez la misma voz no recarga nada' {
        $p = Get-SynthReloadPlan -Before (New-Estado) -After (New-Estado)
        $p.Piper | Should -BeFalse
        $p.Qwen | Should -BeExactly 'none'
    }

    It 'cambiar la voz de Piper recarga Piper y deja Qwen cargada' {
        $p = Get-SynthReloadPlan -Before (New-Estado) -After (New-Estado -Es 'otra.onnx')
        $p.Piper | Should -BeTrue
        $p.Qwen | Should -BeExactly 'none'
    }

    It 'la pausa entre frases la leen los dos: se recargan los dos' {
        $p = Get-SynthReloadPlan -Before (New-Estado) -After (New-Estado -Silencio '0.5')
        $p.Piper | Should -BeTrue
        $p.Qwen | Should -BeExactly 'restart'
    }

    It 'el rendimiento (minutos sin leer) solo reinicia Qwen' {
        $p = Get-SynthReloadPlan -Before (New-Estado) -After (New-Estado -Idle '5')
        $p.Piper | Should -BeFalse
        $p.Qwen | Should -BeExactly 'restart'
    }

    It 'pasar a Piper en los dos idiomas cierra Qwen para liberar la tarjeta' {
        (Get-SynthReloadPlan -Before (New-Estado) -After (New-Estado -MotorEs 'piper' -MotorEn 'piper')).Qwen | Should -BeExactly 'stop'
    }

    It 'pasar de Piper a Qwen la carga, y con un idioma aun en Qwen no se toca' {
        (Get-SynthReloadPlan -Before (New-Estado -MotorEs 'piper' -MotorEn 'piper') -After (New-Estado)).Qwen | Should -BeExactly 'start'
        (Get-SynthReloadPlan -Before (New-Estado) -After (New-Estado -MotorEn 'piper')).Qwen | Should -BeExactly 'none'
    }

    It 'un idioma que entra, sale o cambia de voz recarga Piper (ADR 0018)' {
        $con = New-Estado; $con.Models.fr = 'fr.onnx'; $con.Engines.fr = 'piper'
        (Get-SynthReloadPlan -Before (New-Estado) -After $con).Piper | Should -BeTrue
        (Get-SynthReloadPlan -Before $con -After (New-Estado)).Piper | Should -BeTrue
        $otra = New-Estado; $otra.Models.fr = 'fr2.onnx'; $otra.Engines.fr = 'piper'
        (Get-SynthReloadPlan -Before $con -After $otra).Piper | Should -BeTrue
        (Get-SynthReloadPlan -Before $con -After $con).Piper | Should -BeFalse
        # Un idioma con Piper no carga ni cierra Qwen.
        (Get-SynthReloadPlan -Before (New-Estado) -After $con).Qwen | Should -BeExactly 'none'
    }
}

Describe 'Arranque a otra velocidad' {
    It 'a 1x nunca arranca callado' {
        Test-SettleNeeded -Speed 1.0 -SettledSpeed $null | Should -BeFalse
        Test-SettleNeeded -Speed 1.0 -SettledSpeed 0.9 | Should -BeFalse
    }

    It 'a <Velocidad>x arranca callado si el archivo aun no sono a esa velocidad' -ForEach @(
        @{ Velocidad = 0.9 }, @{ Velocidad = 0.5 }, @{ Velocidad = 1.25 }, @{ Velocidad = 2.0 }
    ) {
        Test-SettleNeeded -Speed $Velocidad -SettledSpeed $null | Should -BeTrue
        Test-SettleNeeded -Speed $Velocidad -SettledSpeed 1.0 | Should -BeTrue
    }

    It 'no repite el arranque callado si ya sono a esa velocidad' {
        Test-SettleNeeded -Speed 0.9 -SettledSpeed 0.9 | Should -BeFalse
        Test-SettleNeeded -Speed 1.25 -SettledSpeed 1.25 | Should -BeFalse
    }

    It 'lo repite si ya sono, pero a otra velocidad' {
        Test-SettleNeeded -Speed 1.25 -SettledSpeed 0.9 | Should -BeTrue
    }

    It 'no vuelve al punto antes de 150 ms, aunque la posicion ya haya saltado' {
        Test-SettleDone -ElapsedMs 40 -Position 0.5 -Target 0 | Should -BeFalse
        Test-SettleDone -ElapsedMs 149 -Position 0.6 -Target 0 | Should -BeFalse
    }

    It 'vuelve en cuanto el audio empezo a sonar: salto (<Posicion> s) o avance normal' -ForEach @(
        @{ Posicion = 0.5 }, @{ Posicion = 0.9 }, @{ Posicion = 0.03 }
    ) {
        Test-SettleDone -ElapsedMs 160 -Position $Posicion -Target 0 | Should -BeTrue
    }

    It 'espera mientras el audio no empieza a sonar' {
        Test-SettleDone -ElapsedMs 400 -Position 0 -Target 0 | Should -BeFalse
        Test-SettleDone -ElapsedMs 400 -Position 2.01 -Target 2.0 | Should -BeFalse
    }

    It 'cuenta desde el punto pedido, no desde el principio del archivo' {
        Test-SettleDone -ElapsedMs 200 -Position 2.6 -Target 2.0 | Should -BeTrue
    }

    It 'pasado el tope (1 s) vuelve aunque no haya empezado a sonar' {
        Test-SettleDone -ElapsedMs 1000 -Position 0 -Target 0 | Should -BeTrue
    }
}

Describe 'Arranque a otra velocidad en el lector' {
    BeforeAll {
        $script:dVel = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\read_aloud_daemon.ps1'), [Text.Encoding]::UTF8)
        function Get-DaemonFunction {
            param([string]$Name)
            [regex]::Match($script:dVel, "(?s)function $Name \{.*?\n\}").Value
        }
    }

    It 'arranca callado y, al empezar a sonar, pausa, vuelve al punto y sigue con su volumen' {
        $f = Get-DaemonFunction 'Start-Settle'
        $f | Should -Match '(?s)\$p\.Volume = 0.*\$p\.Play\(\).*\$p\.SpeedRatio = \$script:speed'
        $script:dVel | Should -Match '(?s)Test-SettleDone -ElapsedMs .*?\$p\.Pause\(\)\s+try \{ \$p\.Position = \[timespan\]::FromSeconds\(\$r\.Target\) \}.*?\$p\.Volume = \$script:volume\s+if \(\$state\.IsPlaying\) \{ \$p\.Play\(\) \}'
    }

    It 'al abrirse, el que suena arranca callado y el precargado se prepara pausado' {
        $script:dVel | Should -Match "(?s)add_MediaOpened\(\{.*?Start-Settle -Slot \`$slot -Target 0 -Mode 'precarga'.*?Start-Settle -Slot \`$slot -Target \`$destino -Mode 'sonar'"
    }

    It 'el relevo al precargado lo arranca callado si aun no esta listo a esta velocidad' {
        $f = Get-DaemonFunction 'Switch-ToPreloaded'
        $f | Should -Match 'Find-Settle -Slot \$state\.Active'
        $f | Should -Match "Test-SettleNeeded -Speed \`$script:speed -SettledSpeed \`$script:settled\[\`$state\.Active\]"
        $f | Should -Match "Start-Settle -Slot \`$state\.Active -Target \`$Offset -Mode 'sonar'"
    }

    It 'pausar corta el arranque callado y seguir lo repite si hace falta' {
        $f = Get-DaemonFunction 'Toggle-Playback'
        $f | Should -Match '(?s)Suspend-Settle -Slot \$state\.Active\s+\(Get-ActivePlayer\)\.Pause\(\)'
        $f | Should -Match 'Resume-ActivePlayer'
    }

    It 'el volumen no destapa al que arranca callado, y la barra no se adelanta con el salto' {
        Get-DaemonFunction 'Set-PlaybackVolumeValue' | Should -Match 'if \(\$null -eq \(Find-Settle -Slot \$slot\)\) \{ \$players\[\$slot\]\.Volume = \$script:volume \}'
        Get-DaemonFunction 'Get-GlobalPosition' | Should -Match '\.Offset \+ \(Get-ActivePosition\)'
    }

    It 'abrir otro archivo olvida a que velocidad sono el anterior' {
        Get-DaemonFunction 'Start-Chunk' | Should -Match '\$script:settled = @\(\$null, \$null\)'
        Get-DaemonFunction 'Open-NextChunk' | Should -Match '\$script:settled\[1 - \$state\.Active\] = \$null'
    }
}

Describe 'Cerrar el reproductor al terminar' {
    It 'una lectura usa PlayerAutoClose (<Valor>)' -ForEach @(@{ Valor = $true }, @{ Valor = $false }) {
        Test-PlayerAutoClose -Settings @{ PlayerAutoClose = $Valor; PlayerAutoCloseTranslation = (-not $Valor) } -Translation $false | Should -Be $Valor
    }

    It 'una traduccion usa PlayerAutoCloseTranslation (<Valor>)' -ForEach @(@{ Valor = $true }, @{ Valor = $false }) {
        Test-PlayerAutoClose -Settings @{ PlayerAutoClose = (-not $Valor); PlayerAutoCloseTranslation = $Valor } -Translation $true | Should -Be $Valor
    }

    It 'sin los ajustes, se cierran las lecturas y no las traducciones' {
        Test-PlayerAutoClose -Settings @{} -Translation $false | Should -BeTrue
        Test-PlayerAutoClose -Settings @{} -Translation $true | Should -BeFalse
        Test-PlayerAutoClose -Settings $null -Translation $true | Should -BeFalse
    }

    It 'la clave de cada caso' {
        Get-AutoCloseKey -Translation $false | Should -Be 'PlayerAutoClose'
        Get-AutoCloseKey -Translation $true | Should -Be 'PlayerAutoCloseTranslation'
    }

}

Describe 'Preparando el audio' {
    It 'se avisa pasado un segundo sin el primer audio, no antes' {
        Test-PrepNoticeDue -Elapsed ([TimeSpan]::FromMilliseconds(400)) | Should -BeFalse
        Test-PrepNoticeDue -Elapsed ([TimeSpan]::FromMilliseconds(1000)) | Should -BeFalse
        Test-PrepNoticeDue -Elapsed ([TimeSpan]::FromMilliseconds(1200)) | Should -BeTrue
        Test-PrepNoticeDue -Elapsed ([TimeSpan]::FromSeconds(50)) | Should -BeTrue
    }

    It 'el mismo texto mientras se prepara su primera frase se ignora' {
        Test-RepeatWhilePreparing -Text 'hola' -CurrentText 'hola' -WaitKind 'arranque' -SameKind $true | Should -BeTrue
    }

    It 'otro texto, una lectura que ya suena o una espera de otra clase empiezan de nuevo' {
        Test-RepeatWhilePreparing -Text 'otro' -CurrentText 'hola' -WaitKind 'arranque' -SameKind $true | Should -BeFalse
        Test-RepeatWhilePreparing -Text 'hola' -CurrentText 'hola' -WaitKind '' -SameKind $true | Should -BeFalse
        Test-RepeatWhilePreparing -Text 'hola' -CurrentText 'hola' -WaitKind 'frase' -SameKind $true | Should -BeFalse
        Test-RepeatWhilePreparing -Text 'hola' -CurrentText 'hola' -WaitKind 'salto' -SameKind $true | Should -BeFalse
    }

    It 'leer lo que se esta traduciendo (o al reves) no cuenta como repetir' {
        Test-RepeatWhilePreparing -Text 'hola' -CurrentText 'hola' -WaitKind 'arranque' -SameKind $false | Should -BeFalse
    }

    It 'el reproductor lo muestra en lugar de la barra, lo revisa en cada pulso y no repite la lectura' {
        $d = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\read_aloud_daemon.ps1'), [Text.Encoding]::UTF8)
        $d | Should -Match '<TextBlock x:Name="PrepNotice" Text="Preparando el audio\.\.\." Visibility="Collapsed"'
        $d | Should -Match "'PrepNotice','SeekTrack'"
        $f = [regex]::Match($d, '(?s)function Update-PrepNotice \{.*?\n\}').Value
        $f | Should -Match "Kind -eq 'arranque'"
        $f | Should -Match 'Test-PrepNoticeDue'
        $f | Should -Match "T 'Traduciendo\.\.\.'"
        $f | Should -Match "'Hidden'"
        $d | Should -Match '(?s)\$timer\.Add_Tick\(\{.*Update-PrepNotice.*# 5\. Ritmo del pulso'
        $s = [regex]::Match($d, '(?s)function Start-Speaking \{.*?\n\}').Value
        $s.IndexOf('Test-RepeatWhilePreparing') | Should -BeGreaterThan 0
        $s.IndexOf('Test-RepeatWhilePreparing') | Should -BeLessThan $s.IndexOf('Stop-Playback')
        $t = [regex]::Match($d, '(?s)function Start-TranslationRequest \{.*?\n\}').Value
        $t.IndexOf('Test-RepeatWhilePreparing') | Should -BeGreaterThan 0
        $t.IndexOf('Test-RepeatWhilePreparing') | Should -BeLessThan $t.IndexOf('Stop-Playback')
    }
}

Describe 'El alfiler y la etiqueta del modo' {
    It 'el alfiler esta clavado si el modo que se ve no se cierra al terminar' {
        $s = @{ PlayerAutoClose = $true; PlayerAutoCloseTranslation = $false }
        $l = Get-PinState -Settings $s -Translation $false
        $l.Pinned | Should -BeFalse
        $l.Key | Should -Be 'PlayerAutoClose'
        $t = Get-PinState -Settings $s -Translation $true
        $t.Pinned | Should -BeTrue
        $t.Key | Should -Be 'PlayerAutoCloseTranslation'
    }

    It 'sin el ajuste de las traducciones (antes de la 1.5) se ven clavadas, como se comportaban' {
        (Get-PinState -Settings @{ PlayerAutoClose = $true } -Translation $true).Pinned | Should -BeTrue
    }

    It 'la lectura dice auto, o el idioma forzado' {
        Get-ModeBadgeDetail -Translation $false -Requested 'Auto' | Should -Be 'auto'
        Get-ModeBadgeDetail -Translation $false -Requested '' | Should -Be 'auto'
        Get-ModeBadgeDetail -Translation $false -Requested 'English' | Should -Be 'EN'
        Get-ModeBadgeDetail -Translation $false -Requested 'Spanish' | Should -Be 'ES'
        Get-ModeBadgeDetail -Translation $false -Requested 'es' | Should -Be 'ES'
    }

    It 'con voz de un solo idioma, la lectura dice ese idioma; con dos, auto' {
        Get-ModeBadgeDetail -Translation $false -Languages @('es') | Should -Be 'ES'
        Get-ModeBadgeDetail -Translation $false -Languages @('es', 'en') | Should -Be 'auto'
        Get-ModeBadgeDetail -Translation $false -Requested 'English' -Languages @('es') | Should -Be 'EN'
        Get-VoiceLanguages -Voices @{ es = $true; en = $false } | Should -Be @('es')
        Get-VoiceLanguages -Voices @{ es = $true; en = $true } | Should -Be @('es', 'en')
        Get-VoiceLanguages -Voices @{ fr = $true; es = $true; de = $false; en = $true } | Should -Be @('es', 'en', 'fr')
    }

    It 'la traduccion dice auto y el destino, porque el origen se detecta' {
        Get-ModeBadgeDetail -Translation $true -Source 'en' -Target 'es' -Languages @('en', 'es') | Should -Be ('auto ' + [char]0x203A + ' ES')
        Get-ModeBadgeDetail -Translation $true -Languages @('en', 'es') | Should -Be 'auto'
    }

    It 'con un solo idioma de origen, la traduccion lo dice; con un solo destino, se sabe antes' {
        Get-ModeBadgeDetail -Translation $true -Source 'en' -Target 'es' -Languages @('en') | Should -Be ('EN ' + [char]0x203A + ' ES')
        Get-ModeBadgeDetail -Translation $true -Languages @('en', 'fr') -Targets @('es') | Should -Be ('auto ' + [char]0x203A + ' ES')
    }

    It 'el reproductor tiene un solo alfiler en lugar de los dos botones, y la etiqueta del modo en lugar de la del idioma' {
        $d = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\read_aloud_daemon.ps1'), [Text.Encoding]::UTF8)
        $d | Should -Match '<Button x:Name="BtnPin" Content="&#xE718;"'
        $d | Should -Not -Match 'BtnAutoCloseRead'
        $d | Should -Not -Match 'BtnAutoCloseTranslation'
        $d | Should -Match '\$ui\.BtnPin\.Add_Click\(\{ Switch-PinButton \}\)'
        $p = [regex]::Match($d, '(?s)function Update-PinButton \{.*?\n\}').Value
        $p | Should -Match 'Get-PinState -Settings \$settings -Translation \(\$null -ne \$state\.Translation\)'
        $p | Should -Match "T 'No cerrar al terminar \(\{0\}\): \{1\}\. Clic para cambiarlo\.'"
        $m = [regex]::Match($d, '(?s)function Update-ModeBadge \{.*?\n\}').Value
        $m | Should -Match 'Get-ModeBadgeDetail'
        $m | Should -Match 'Update-PinButton'
        $d | Should -Not -Match 'LangBadge\.Text = \$plan\.DocumentLang'
        $d | Should -Not -Match 'Set-ChunkBadge'
        $s = [regex]::Match($d, '(?s)function Start-Speaking \{.*?\n\}').Value
        $s | Should -Match '\$state\.Requested = \$Requested\s+Update-ModeBadge'
    }
}

Describe 'La palabra que se lee (1.5.1)' {
    It 'Get-DisplayTokens parte en palabras y espacios, y juntos dan el texto' {
        $p = @(Get-DisplayTokens -Text 'Hola,  mundo. Fin')
        @($p | ForEach-Object { $_.Text }) -join '' | Should -BeExactly 'Hola,  mundo. Fin'
        @($p | Where-Object { $_.Word } | ForEach-Object { $_.Text }) | Should -Be @('Hola,', 'mundo.', 'Fin')
        @(Get-DisplayTokens -Text '').Count | Should -Be 0
    }

    It 'una cifra pesa mas que una letra y una sigla se deletrea' {
        Get-WordWeight -Word 'casa' | Should -Be 5
        Get-WordWeight -Word '2026' | Should -Be 13
        Get-WordWeight -Word 'GB' | Should -Be 6
        Get-WordWeight -Word '...' | Should -Be 1
    }

    It 'sin silencios, el tiempo se reparte por el peso de cada palabra' {
        $s = Get-WordTimeline -Words @('aaa', 'a', 'aaa') -Duration 10
        # Pesos 4, 2 y 4: empiezan en 0, 4 y 6 segundos.
        $s[0] | Should -Be 0
        [Math]::Round($s[1], 6) | Should -Be 4
        [Math]::Round($s[2], 6) | Should -Be 6
    }

    It 'quita el silencio del final, el de cada final de frase y la pausa de cada coma' {
        # 10 s, 1 s al final, 0.5 s tras "uno." y 0.15 s tras "dos,": quedan
        # 8.35 s de voz para pesos 4 + 4 + 5.
        $s = Get-WordTimeline -Words @('uno.', 'dos,', 'tres') -Duration 10 -EndSilence 1 -SentenceSilence 0.5 -CommaPause 0.15
        $ritmo = 8.35 / 13
        [Math]::Round($s[1], 6) | Should -Be ([Math]::Round(4 * $ritmo + 0.5, 6))
        [Math]::Round($s[2], 6) | Should -Be ([Math]::Round(8 * $ritmo + 0.5 + 0.15, 6))
    }

    It 'un audio mas corto que sus silencios no da tiempos negativos' {
        $s = Get-WordTimeline -Words @('uno.', 'dos.', 'tres.') -Duration 1 -EndSilence 0.9 -SentenceSilence 0.5
        foreach ($x in $s) { $x | Should -BeGreaterOrEqual 0 }
        $s[2] | Should -BeLessThan 1
    }

    It 'sin palabras o sin audio, nada' {
        @(Get-WordTimeline -Words @() -Duration 5).Count | Should -Be 0
        @(Get-WordTimeline -Words @('a') -Duration 0).Count | Should -Be 0
    }

    It 'Get-WordIndexAt da la ultima palabra que ya empezo' {
        $s = [double[]]@(0, 1.5, 3)
        Get-WordIndexAt -Starts $s -Position 0 | Should -Be 0
        Get-WordIndexAt -Starts $s -Position 1.49 | Should -Be 0
        Get-WordIndexAt -Starts $s -Position 1.5 | Should -Be 1
        Get-WordIndexAt -Starts $s -Position 99 | Should -Be 2
        Get-WordIndexAt -Starts ([double[]]@()) -Position 1 | Should -Be -1
    }
}

Describe 'El panel con la palabra y las frases emparejadas (1.5.1)' {
    BeforeAll {
        $script:dPanel = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\read_aloud_daemon.ps1'), [Text.Encoding]::UTF8)
        $script:fChunk = [regex]::Match($script:dPanel, '(?s)function Add-ChunkRun \{.*?\n\}').Value
    }

    It 'cada frase es un Span con una pieza por palabra, todas con el fragmento en Tag' {
        $script:fChunk | Should -Match 'New-Object Windows\.Documents\.Span'
        $script:fChunk | Should -Match 'Get-DisplayTokens'
        $script:fChunk | Should -Match '\$r\.Tag = \$Index'
        $script:fChunk | Should -Match 'Words = \$palabras\.ToArray\(\)'
    }

    It 'el diccionario saca la frase del fragmento entero, no de la pieza' {
        $f = [regex]::Match($script:dPanel, '(?s)function Get-PanelWordAt \{.*?\n\}').Value
        $f | Should -Match 'Get-RunTextOffset -Run \$run'
        $f | Should -Match 'Get-SentenceAtIndex -Text \$frase -Index \$enFrase'
    }

    It 'el pulso resalta la palabra solo con el panel a la vista, y el ajuste la apaga' {
        $script:dPanel | Should -Match '(?s)Update-Highlight\s+if \(\$script:panelVisible\) \{ Update-WordHighlight \}'
        $f = [regex]::Match($script:dPanel, '(?s)function Update-WordHighlight \{.*?\n\}').Value
        $f | Should -Match '\[bool\]\$settings\.HighlightWord'
        $f | Should -Match 'Get-WordTimeline'
        # La del reproductor, salvo mientras arranca callado.
        $f | Should -Match '\$posicion = Get-ActivePosition'
    }

    It 'Bergamot traduce frase por frase y un modelo de lenguaje por parrafos, con su contexto' {
        $script:dPanel | Should -Match "\`$porFrases = \(\`$combo\.Translator\.Engine -ne 'llama'\)"
        @([regex]::Matches($script:dPanel, 'Split-TranslationParts -Text \$texto -Sentences:\$porFrases -FirstSentence:\(-not \$porFrases\)')).Count | Should -Be 2
        $script:dPanel | Should -Match 'SentenceFrom = \[int\]\$p\.SentenceFrom; SentenceTo = \[int\]\$p\.SentenceTo; Closes = \[bool\]\$p\.Closes'
    }

    It 'cada frase lleva su otra version debajo; una parte que no casa va entera' {
        $f = [regex]::Match($script:dPanel, '(?s)function Start-TranslationPanel \{.*?\n\}').Value
        $f | Should -Match 'New-SecondaryParagraph -Kind \(\[string\]\$b\.Kind\) -Last \$ultima'
        $f | Should -Match '\[void\]\$t\.Pairs\.Add\(\$par\)'
        $f | Should -Match '\$t\.FirstPair\[\$i\] = \$t\.Pairs\.Count'
        $g = [regex]::Match($script:dPanel, '(?s)function Add-TranslationPart \{.*?\n\}').Value
        $g | Should -Match 'Get-PartSentences -Translation \$texto -Count'
        $g | Should -Match 'Set-PairTranslation -Index'
        $g | Should -Match 'Join-PairTranslation -First \$primero -Last \$ultimo'
        $script:dPanel | Should -Match 'Update-PairHighlight -Current \$actual'
    }

    It 'el boton de subtitulos cambia los dos ajustes y sigue en la misma frase' {
        $script:dPanel | Should -Match 'x:Name="BtnSubtitles"'
        $script:dPanel | Should -Match '\$ui\.BtnSubtitles\.Add_Click\(\{ Switch-SubtitlesMode \}\)'
        $f = [regex]::Match($script:dPanel, '(?s)function Switch-SubtitlesMode \{.*?\n\}').Value
        $f | Should -Match "Save-Ajuste 'TranslateSubtitles' \`$nuevo"
        $f | Should -Match "Save-Ajuste 'TranslatePractice' \`$nuevo"
        $f | Should -Match 'Get-TranslationPairAt'
        $f | Should -Match 'Start-TranslationRequest -Text \(\[string\]\$t\.Original\) -StartAt \$desde -Restart'
    }
}
