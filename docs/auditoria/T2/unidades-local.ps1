$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/../../../lib/ReadAloud.Text.ps1"
. "$PSScriptRoot/../../../lib/ReadAloud.TranslationQueue.ps1"
$ok = @(
    '5 kilograms|5 kg','5 dollars|5 dólares','10 minutes|10 minutos',
    '2.5 kg|2,5 kilogramos','1.234,56 euros|1,234.56 euros','3 million|3 millones',
    '3 million dollars|3 millones de dólares','5 GB|5 gigabytes','5 kilometers|5 kilómetros',
    '3 months|3 meses','2 days|2 días','12 x 20 cm|12 x 20 centímetros',
    '1 milliliter|1 mL','5% - 10%|5%-10%','1 year|1 año','2 seconds|2 s',
    '3 trillion|3 billones','24 meters|24 metros','2.5%|2,5%','10 items|10 artículos'
)
$bad = @(
    '5 ML|5 mL','5 KG|5 KM','5 kilograms|5 miligramos','3 hours|3 segundos','3 million|3 mil','3 days|3 meses',
    '5 liters|5 mililitros','5 hours|5 días','5 pounds|5 pesos','5 km|5 KM',
    '3 million dollars|3 millones de pesos','3 billion|3 billones','2 MB|2 Mb',
    '3 GHz|3 MHz','5 mL|5 L','5 kWh|5 Wh','-5%|5%','$10|10','10 km/h|10 km',
    '+2|2','12 x 20 cm|12 20 cm','1.234|1,234','1.234 kg|1,234 kg','4 ms|4 s',
    '12 + 7 = 19|12 - 7 = 19','1.10.3|1103','5% - 10%|5% 10%','32 °F|32 °C',
    '1/2|12','1.2|1,2','2 megabytes|2 megabits','5 kg and 6 g|5 g y 6 kg'
)
$count = 0
foreach ($pair in ($ok + $bad)) {
    $a,$b = $pair.Split('|')
    $expected = $ok -ccontains $pair
    if ((Test-StableTranslation $a $b) -ne $expected -or (Test-StableTranslation $b $a) -ne $expected) {
        throw "Diferencia: $pair"
    }
    $count += 2
}
$rows = Import-Csv "$PSScriptRoot/../T0/cifras.tsv" -Delimiter ([char]9) -Encoding utf8
if ($rows.Count -ne 64) { throw 'Corpus incompleto' }
foreach ($row in $rows) {
    $t = $row.texto
    if (!(Test-StableTranslation $t $t) -or (Test-StableTranslation $t "$t 98765")) { throw $t }
    $count += 2
}
"OK $count"
