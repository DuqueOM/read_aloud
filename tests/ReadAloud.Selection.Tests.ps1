BeforeAll {
    . "$PSScriptRoot/../lib/ReadAloud.Hotkeys.ps1"
    . "$PSScriptRoot/../lib/ReadAloud.Text.ps1"
    $svg = '<svg xmlns="http://www.w3.org/2000/svg"><g class="node default" id="flowchart-B-0" transform="translate(10,20)"><text>Dos</text></g><g class="node" id="A" transform="translate(20,5)"><foreignObject><div>Uno</div></foreignObject></g><g class="node" id="C" transform="translate(40,20)">Tres</g></svg>'
    $table = '<table><thead><tr><th>Motor</th><th>Uso</th></tr></thead><tbody><tr><td>Piper</td><td>CPU</td></tr><tr><td colspan="2">Total</td></tr></tbody></table>'
}

Describe 'Seleccion estructurada' {
    It 'ordena vertical y luego horizontal conservando el texto alrededor' {
        (ConvertFrom-StructuredSelection 'Antes. DosUnoTres Final.' $svg $true).Trim() | Should -Be "Antes. `n`n- Uno`n- Dos`n- Tres`n`n Final."
    }
    It 'conserva el orden sin coordenadas y separa duplicados' {
        $h = $svg.Replace('translate(20,5)','').Replace('Tres','Dos')
        (ConvertFrom-StructuredSelection 'DosUnoDos' $h).Trim() | Should -Be "- Dos`n- Uno`n- Dos"
    }
    It 'expresa ramas y recorre un ciclo una vez' {
        $h = $svg.Replace('</svg>','<path id="L_A_B_0"/><path data-source="A" data-target="C"/><path id="L_C_A_0"/></svg>')
        (ConvertFrom-StructuredSelection 'DosUnoTres' $h).Trim() | Should -Be "- Uno (Dos o Tres)`n- Dos`n- Tres, vuelve a Uno"
    }
    It 'omite si hay suficiente prosa y se pidio omitir' {
        $t = 'Esta es la introduccion de la nueva propuesta. DosUnoTres Fin.'
        ConvertFrom-StructuredSelection $t $svg | Should -Not -Match 'Uno'
    }
    It 'respeta la seleccion parcial, ambigua o ausente' {
        foreach ($t in 'UnoTres','PreDosUnoTresMas','DosUnoTres DosUnoTres','Hola') { ConvertFrom-StructuredSelection $t $svg | Should -BeExactly $t }
    }
    It 'omite contenido activo, fragmentos rotos y entradas excesivas' {
        foreach ($h in $svg.Replace('</svg>','<script/></svg>'),$svg.Replace('Uno','&ext;'),('<!--StartFragment-->'+$svg),('x'*524289+$svg)) {
            ConvertFrom-StructuredSelection 'DosUnoTres' $h | Should -BeExactly 'DosUnoTres'
        }
    }
    It 'elimina estilos del diagrama sin perder los nodos al leer' {
        $t = ConvertFrom-StructuredSelection '#chatgpt-mermaid-id .node{stroke:red;}DosUnoTres' $svg $true
        $out = Select-ReadableText $t $true
        $out | Should -Not -Match 'stroke|mermaid'
        $out | Should -Match '(?s)Uno.*Dos.*Tres'
    }
    It 'usa solo la parte seleccionada' {
        $h = $svg + '<!--StartFragment-->' + $table + '<!--EndFragment-->'
        $t = ConvertFrom-StructuredSelection 'DosUnoTres Motor Uso Piper CPU Total' $h $true
        $t.Trim() | Should -Be "DosUnoTres `n`nMotor`tUso`nPiper`tCPU`nTotal"
    }
    It 'respeta offsets UTF8 aun con prefijo multibyte' {
        $prefix = "Version:1.0`r`nStartFragment:0000000000`r`nEndFragment:0000000000`r`n" + [char]233
        $i = [Text.Encoding]::UTF8.GetByteCount($prefix)
        $h = $prefix.Replace('StartFragment:0000000000','StartFragment:'+$i.ToString('D10')).Replace('EndFragment:0000000000','EndFragment:'+($i+$svg.Length).ToString('D10'))+$svg
        (ConvertFrom-StructuredSelection 'DosUnoTres' $h).Trim() | Should -Match '^- Uno'
    }
    It 'usa un objeto WPF en memoria para dos figuras y la ruta comun de lectura y traduccion' {
        Add-Type -AssemblyName PresentationCore
        $obj = [Windows.DataObject]::new()
        $obj.SetData('UnicodeText','DosUnoTres. Motor Uso Piper CPU Total')
        $obj.SetData('HTML Format',($svg+$table))
        $t = ConvertFrom-StructuredSelection ($obj.GetData('UnicodeText',$true)) ($obj.GetData('HTML Format',$false)) $true
        Select-ReadableText $t $true | Should -Match "(?s)Uno.*Dos.*Tres.*Motor`tUso`nPiper`tCPU.*Total"
    }
}

Describe 'Seleccion de etiquetas sin SVG' {
    BeforeAll {
        $nombres = @('Entrada','Procesamiento',('Traducci'+[char]243+'n'),('S'+[char]237+'ntesis de voz'),'Salida')
        $plano = $nombres -join ''
    }
    It 'separa el ejemplo de 51 caracteres sin cambiar letras ni orden' {
        $fragmento = "<!--StartFragment--><span>$plano</span><!--EndFragment-->"
        $plano.Length | Should -Be 51
        foreach ($leer in $true,$false) {
            $resultado = ConvertFrom-StructuredSelection $plano $fragmento $leer
            (Select-ReadableText $resultado $leer).Trim() | Should -BeExactly ('- ' + ($nombres -join "`n- "))
        }
    }
    It 'no inventa un orden al recibir otras posiciones' {
        $otro = $nombres[4,2,1,3,0] -join ''
        (ConvertFrom-StructuredSelection $otro "<div>$otro</div>") | Should -Match '(?s)^- Salida.*Entrada$'
    }
    It 'prepara las doce filas del diagrama tecnico sin CSS ni SVG para ambos motores' {
        $esperadas = @(
            'Interfaz Read Aloud · WPF', 'Controlador de lectura', 'Planificador inteligente',
            'Qwen3-TTS', 'Piper', 'CosyVoice u otros', 'Reserva de audio PCM',
            'Velocidad y procesamiento', 'NAudio · WASAPI', 'Altavoces o auriculares',
            'Reloj de reproducción', 'Palabras, subtítulos y progreso'
        )
        $texto = $esperadas -join ''
        $html = '<!--StartFragment--><span>' + $texto.Replace([string][char]183,'&middot;') + '</span><!--EndFragment-->'
        $limpio = Select-ReadableText (ConvertFrom-StructuredSelection $texto $html) $false
        foreach ($motor in 'piper','qwen') {
            $plan = Build-SpeechPlan -Text $limpio -Requested es -Engine $motor
            @($plan.Chunks | Where-Object { $_.Kind -eq 'vineta' } | ForEach-Object { $_.Text.TrimEnd('.') }) | Should -BeExactly $esperadas
        }
    }
    It 'no divide texto tecnico si hay codigo, prosa o un fragmento distinto' {
        $t = 'Motor CPUUsuario de redControl de audioArchivo de vozCopia de textoPlan inicialEstado GPUUltimo paso'
        foreach ($par in @(
            @{ T = $t; H = "<code>$t</code>" },
            @{ T = $t; H = "<span>$t oculto</span>" },
            @{ T = "$t."; H = "<span>$t.</span>" },
            @{ T = $t; H = "<script>$t</script>" },
            @{ T = $t; H = "<span>$t</span>" + (' ' * 8192) }
        )) {
            ConvertFrom-StructuredSelection $par.T $par.H | Should -BeExactly $par.T
        }
    }
    It 'conserva el orden de las cinco frases en la cola de lectura' {
        foreach ($motor in 'piper','qwen') {
            $r = Select-ReadableText (ConvertFrom-StructuredSelection $plano "<span>$plano</span>") $false
            $plan = Build-SpeechPlan -Text $r -Requested es -Engine $motor
            @($plan.Chunks | ForEach-Object { $_.Text.TrimEnd('.') }) | Should -BeExactly $nombres
        }
    }
    It 'conserva codigo, marcas, prosa y selecciones ambiguas' {
        foreach ($caso in 'GetUserDataModelFactory','GitHubPowerShellOpenAIChatGPT de pruebaFinal',
            'Esta es una frase normal','ReadUserDataModelFactory de pruebaFinal.',
            'UnoDosTresCuatro Cinco','UnoDosTresCuatroCinco','UnoDosTresCuatro y Fin') {
            ConvertFrom-StructuredSelection $caso "<span>$caso</span>" | Should -BeExactly $caso
        }
        foreach ($h in '', '<p>Otro</p>', "<code>$plano</code>", "<span>$plano</span>Extra", "<!--StartFragment-->$plano") {
            ConvertFrom-StructuredSelection $plano $h | Should -BeExactly $plano
        }
    }
}
