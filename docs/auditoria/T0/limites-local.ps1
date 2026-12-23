$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/../../../lib/ReadAloud.Text.ps1"
$count = 0
foreach ($amount in '10 000-20 000 metros','5 mg','2.5 kg','20 km/h','3 millones de pesos',
    '12 + 7 = 19','5 %','12 de enero de 2026','10 000-20 000 dollars','1.500,20 euros-2.500,30 euros',
    '5 % - 10 %','4 GB/s','3 million dollars','32 °C','2 × 12 cm','1 000 000 pesos','5 − 3 = 2') {
    $text = ('palabra ' * 6) + $amount + ' ' + ('continuar ' * 14) + 'fin.'
    foreach ($limit in 49..(49 + $amount.Length)) {
        $parts = @(Split-LongText -Text $text -Limits @($limit,105,180))
        if (($parts -join ' ') -cne $text -or !($parts | Where-Object { $_.Contains($amount) })) {
            throw "$limit $amount -> $($parts -join '|')"
        }
        $count++
    }
}
"OK $count limites"
