#
# ReadAloud.Cifras.Tests.ps1
# Las cifras que Piper y Kokoro decian mal (Format-SpokenNumbers): millares con
# espacio, rangos con guion y monedas. Medido con Piper y un reconocedor local.
#
# Todo el archivo es ASCII: ~ es un espacio que no parte, ^ la raya corta y
# E el simbolo del euro.

BeforeAll {
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Text.ps1')
    function ConvertFrom-Marca { param($t) $t.Replace('~', [string][char]0xA0).Replace('^', [string][char]0x2013).Replace('EUR_', [string][char]0x20AC).Replace('MENOS', [string][char]0x2212) }
}

Describe 'Format-SpokenNumbers' {
    It '<Lang> "<De>" se dice "<A>"' -ForEach @(
        @{ Lang = 'es'; De = 'El total es 10 000 personas.'; A = 'El total es 10000 personas.' }
        @{ Lang = 'es'; De = 'Son 10~000 en total.'; A = 'Son 10000 en total.' }
        @{ Lang = 'es'; De = 'Son 12 000 000 de pesos.'; A = 'Son 12000000 de pesos.' }
        @{ Lang = 'es'; De = '10 000-20 000 metros'; A = '10000 a 20000 metros' }
        @{ Lang = 'es'; De = 'Entre 5^8 km'; A = 'Entre 5 y 8 km' }
        @{ Lang = 'es'; De = 'De 5-8 km'; A = 'De 5 a 8 km' }
        @{ Lang = 'es'; De = '5%-10%'; A = '5% a 10%' }
        @{ Lang = 'es'; De = '20 EUR_ - 30 EUR_'; A = '20 EUR_ a 30 EUR_' }
        @{ Lang = 'es'; De = '1.500,20 euros-2.500,30 euros'; A = '1.500,20 euros a 2.500,30 euros' }
        @{ Lang = 'es'; De = 'de 1990^2000'; A = 'de 1990 a 2000' }
        @{ Lang = 'es'; De = 'Abre 9:00-14:00.'; A = 'Abre 9:00 a 14:00.' }
        @{ Lang = 'es'; De = 'Tiene 1,234,567 pesos.'; A = 'Tiene 1234567 pesos.' }
        @{ Lang = 'es'; De = 'Cuesta 10,000 pesos o $1,250.50.'; A = 'Cuesta 10000 pesos o $1250.50.' }
        @{ Lang = 'en'; De = 'between $20^$30'; A = 'between 20 dollars and 30 dollars' }
        @{ Lang = 'en'; De = '5^8 km, 1 km, 11kg'; A = '5 to 8 kilometers, 1 kilometer, 11 kilograms' }
        @{ Lang = 'en'; De = '10 000-20 000 meters'; A = '10000 to 20000 meters' }
        @{ Lang = 'en'; De = '$1, $5 million and $1,234.50.'; A = '1 dollar, 5 million dollars and 1,234.50 dollars.' }
    ) {
        Format-SpokenNumbers -Text (ConvertFrom-Marca $De) -Lang $Lang | Should -BeExactly (ConvertFrom-Marca $A)
    }

    It '<Lang> "<De>" queda igual' -ForEach @(
        @{ Lang = 'es'; De = 'El 2024-12-21 y el 10-12-2024.' }
        @{ Lang = 'es'; De = 'Llama al 55 1234 5678 o al 555-1234.' }
        @{ Lang = 'es'; De = 'Ganaron 3-2 y quedan 10 - 5 = 5.' }
        @{ Lang = 'es'; De = 'Baja 5% -10% y 5%MENOS10%.' }
        @{ Lang = 'es'; De = 'Suma 5^8^10 y pesa 1,250 kg o 1,000.' }
        @{ Lang = 'es'; De = 'La 1.2.3-4, el A-10 000 y 3 100 200.' }
        @{ Lang = 'es'; De = 'En 2024 100 personas.' }
        @{ Lang = 'en'; De = 'Pages 12-15 cost $20k.' }
        @{ Lang = 'fr'; De = '10 000-20 000 euros' }
    ) {
        $t = ConvertFrom-Marca $De
        Format-SpokenNumbers -Text $t -Lang $Lang | Should -BeExactly $t
    }

    It 'solo para los motores que leen las cifras por su cuenta' {
        Normalize-ForSpeech -Text '10 000-20 000 metros' -Lang 'es' -Engine 'piper' | Should -BeExactly '10000 a 20000 metros'
        Normalize-ForSpeech -Text '10 000-20 000 metros' -Lang 'es' -Engine 'kokoro' | Should -BeExactly '10000 a 20000 metros'
        Normalize-ForSpeech -Text '10 000-20 000 metros' -Lang 'es' -Engine 'qwen' | Should -BeExactly '10 000-20 000 metros'
    }

    It 'Qwen recibe el nexo del rango en <Lang>: <De>' -ForEach @(
        @{ Lang = 'es'; De = 'mide entre 5^8 km y cuesta $20^$30'; A = 'mide entre 5 y 8 kil~metros y cuesta 20 d~lares a 30 d~lares' }
        @{ Lang = 'es'; De = 'tarda 2-3 horas, del 10^15 %'; A = 'tarda 2 a 3 horas, del 10 a 15 %' }
        @{ Lang = 'es'; De = 'un 10-15% y 5%-10%, entre 0,5^1,5 %'; A = 'un 10 a 15% y 5%-10%, entre 0,5 y 1,5 %' }
        @{ Lang = 'en'; De = '10^15% arrive late'; A = '10 to 15% arrive late' }
        @{ Lang = 'en'; De = 'it is 5^8 km and costs $20^$30'; A = 'it is 5 to 8 km and costs $20 to $30' }
        @{ Lang = 'en'; De = 'on 2026-12-19, 10-2=8'; A = 'on 2026-12-19, 10-2=8' }
    ) {
        $texto = $De.Replace('^', [string][char]0x2013)
        Normalize-ForSpeech -Text $texto -Lang $Lang -Engine 'qwen' | Should -BeExactly $A.Replace('~', [string][char]0xF3)
    }

    It 'la voz de respaldo dice bien lo preparado para Qwen en <Lang>: <De>' -ForEach @(
        @{ Lang = 'es'; De = 'Son 10 000 metros, 10,000 pesos, 5^8 km y del 10^15 %.' }
        @{ Lang = 'es'; De = 'Pagan $20^$30 en 2-3 horas, 1,234,567 personas.' }
        @{ Lang = 'en'; De = 'It is 10 000 meters, 5^8 km, $20^$30 or 10^15%.' }
        @{ Lang = 'en'; De = 'On 2026-12-19, 10-2=8 and $1,250.50.' }
    ) {
        $texto = $De.Replace('^', [string][char]0x2013)
        $piper = Normalize-ForSpeech -Text $texto -Lang $Lang -Engine 'piper'
        $qwen = Normalize-ForSpeech -Text $texto -Lang $Lang -Engine 'qwen'
        Get-EngineText -Engine 'piper' -Lang $Lang -Text $qwen | Should -BeExactly $piper
        Get-EngineText -Engine 'piper' -Lang $Lang -Text $piper | Should -BeExactly $piper
        Get-EngineText -Engine 'qwen' -Lang $Lang -Text $qwen | Should -BeExactly $qwen
    }

    It 'el residente pide y guarda el texto del motor que lee' {
        $codigo = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\read_aloud_daemon.ps1'))
        [regex]::Matches($codigo, 'Get-EngineText ').Count | Should -Be 3
        $codigo | Should -Not -Match 'Get-SynthAudioKey -Config \S+ -Engine \S+ -Lang \S+ -Text \$'
    }

    It 'un texto largo sin medidas no se atasca' {
        $t = ('1 234 567 ' * 400)
        $r = [Diagnostics.Stopwatch]::StartNew()
        [void](Format-SpokenNumbers -Text $t -Lang 'es')
        $r.ElapsedMilliseconds | Should -BeLessThan 1500
    }
}
