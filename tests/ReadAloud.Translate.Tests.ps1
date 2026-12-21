#
# ReadAloud.Translate.Tests.ps1
# La logica de la traduccion rapida (lib\ReadAloud.Translate.ps1), sin
# procesos: direccion, troceo, peticiones a los motores, eleccion del
# traductor, regla de memoria y vuelta a la voz propia.

BeforeAll {
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Text.ps1')
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Translate.ps1')
}

Describe 'Get-TranslationDirection' {
    It 'ingles va a espanol' {
        $d = Get-TranslationDirection -Text 'The meeting was moved to Thursday because the room is not available.'
        $d.Source | Should -Be 'en'
        $d.Target | Should -Be 'es'
    }

    It 'espanol va a ingles' {
        $d = Get-TranslationDirection -Text 'La reunion se movio al jueves porque la sala no esta disponible.'
        $d.Source | Should -Be 'es'
        $d.Target | Should -Be 'en'
    }

    It 'un texto ambiguo usa el idioma de respaldo como origen (<Respaldo>)' -ForEach @(
        @{ Respaldo = 'es'; Destino = 'en' }
        @{ Respaldo = 'en'; Destino = 'es' }
    ) {
        $d = Get-TranslationDirection -Text 'OK 42' -Fallback $Respaldo
        $d.Source | Should -Be $Respaldo
        $d.Target | Should -Be $Destino
    }
}

Describe 'Split-TranslationParts' {
    It 'un bloque por parrafo, en orden' {
        $r = Split-TranslationParts -Text "First paragraph here.`n`nSecond paragraph here."
        $r.Blocks.Count | Should -Be 2
        $r.Parts.Count | Should -Be 2
        $r.Parts[0].Text | Should -Be 'First paragraph here.'
        $r.Parts[0].Block | Should -Be 0
        $r.Parts[1].Block | Should -Be 1
        $r.Parts[0].First | Should -BeTrue
        $r.Parts[1].First | Should -BeFalse
    }

    It 'con -FirstSentence la primera frase va sola y el resto del parrafo despues' {
        $texto = "The first sentence is short. The second one follows. And a third.`n`nAnother paragraph."
        $r = Split-TranslationParts -Text $texto -FirstSentence
        $r.Parts.Count | Should -Be 3
        $r.Parts[0].Text | Should -Be 'The first sentence is short.'
        $r.Parts[1].Text | Should -Be 'The second one follows. And a third.'
        $r.Parts[0].Block | Should -Be 0
        $r.Parts[1].Block | Should -Be 0
        $r.Parts[2].Block | Should -Be 1
    }

    It 'sin -FirstSentence el primer parrafo va entero' {
        $r = Split-TranslationParts -Text 'One sentence. Two sentences.'
        $r.Parts.Count | Should -Be 1
        $r.Parts[0].Text | Should -Be 'One sentence. Two sentences.'
    }

    It 'un parrafo de una sola frase no se parte' {
        $r = Split-TranslationParts -Text 'Only one sentence here.' -FirstSentence
        $r.Parts.Count | Should -Be 1
    }

    It 'un parrafo mas largo que MaxChars se parte entre frases' {
        $frases = 1..10 | ForEach-Object { "This is sentence number $_ of the text." }
        $r = Split-TranslationParts -Text ($frases -join ' ') -MaxChars 120
        $r.Parts.Count | Should -BeGreaterThan 3
        foreach ($p in $r.Parts) { $p.Text.Length | Should -BeLessOrEqual 120 }
        ($r.Parts | ForEach-Object { $_.Text }) -join ' ' | Should -Be ($frases -join ' ')
    }

    It 'los titulos pierden las almohadillas y las vinetas guardan su marca aparte' {
        $r = Split-TranslationParts -Text "## Getting started`n`n- Install the program`n- Open the settings"
        $r.Blocks[0].Kind | Should -Be 'titulo'
        $r.Blocks[0].Source | Should -Be 'Getting started'
        $r.Blocks[1].Kind | Should -Be 'vineta'
        $r.Blocks[1].Prefix | Should -Be '-'
        $r.Blocks[1].Source | Should -Be 'Install the program'
        $r.Parts[1].Text | Should -Be 'Install the program'
    }

    It 'las lineas de un arbol y los bloques sin letras no se traducen' {
        $arbol = [string][char]0x251C + [string][char]0x2500 + ' src'
        $r = Split-TranslationParts -Text "Project layout:`n$arbol`n`n12345"
        @($r.Blocks | Where-Object { $_.Kind -eq 'arbol' })[0].Translate | Should -BeFalse
        $r.Blocks[$r.Blocks.Count - 1].Translate | Should -BeFalse
        @($r.Parts | Where-Object { $_.Text -match 'src|12345' }).Count | Should -Be 0
    }

    It 'la pausa de cada bloque es la de la lectura' {
        $r = Split-TranslationParts -Text "One paragraph.`n`nAnother one."
        $r.Blocks[0].PauseAfter | Should -Be 0.35
        $r.Blocks[1].PauseAfter | Should -Be 0.0
    }

    It 'un texto vacio no tiene partes' {
        $r = Split-TranslationParts -Text "  `n  "
        $r.Parts.Count | Should -Be 0
        $r.Blocks.Count | Should -Be 0
    }

    It 'con -Sentences, una parte por frase, con su bloque y su numero en el bloque (1.5.1)' {
        $r = Split-TranslationParts -Text "The bank is open. It closes at five.`n`nSee you there." -Sentences
        $r.Parts.Count | Should -Be 3
        @($r.Parts | ForEach-Object { $_.Text }) | Should -Be @('The bank is open.', 'It closes at five.', 'See you there.')
        @($r.Parts | ForEach-Object { $_.Block }) | Should -Be @(0, 0, 1)
        @($r.Parts | ForEach-Object { $_.SentenceFrom }) | Should -Be @(0, 1, 0)
        @($r.Parts | ForEach-Object { $_.SentenceTo }) | Should -Be @(0, 1, 0)
        @($r.Parts | ForEach-Object { $_.Closes }) | Should -Be @($false, $true, $true)
        $r.Parts[0].First | Should -BeTrue
        $r.Parts[1].First | Should -BeFalse
    }

    It 'cada bloque trae sus frases, las mismas que las partes' {
        $r = Split-TranslationParts -Text "The bank is open. It closes at five.`n`nSee you there." -Sentences
        @($r.Blocks[0].Sentences) | Should -Be @('The bank is open.', 'It closes at five.')
        @($r.Blocks[1].Sentences) | Should -Be @('See you there.')
        # Sin -Sentences las frases del bloque tambien estan.
        @((Split-TranslationParts -Text 'One. Two.').Blocks[0].Sentences).Count | Should -Be 2
    }

    It 'con -Sentences, lo que no se traduce no tiene frases ni partes' {
        $arbol = [string][char]0x251C + [string][char]0x2500 + ' src'
        $r = Split-TranslationParts -Text "Project layout:`n$arbol`n`n12345" -Sentences
        foreach ($b in @($r.Blocks | Where-Object { -not $_.Translate })) {
            @($b.Sentences).Count | Should -Be 0
            @($r.Parts | ForEach-Object { $_.Block }) | Should -Not -Contain $b.Index
        }
        @($r.Parts | Where-Object { $_.Text -match 'src|12345' }).Count | Should -Be 0
    }

    It 'sin -Sentences, cada parte dice que frases de su bloque trae (un modelo de lenguaje)' {
        $r = Split-TranslationParts -Text "First one here. Second one there. Third.`n`nAnother paragraph. With two." -FirstSentence
        $r.Parts.Count | Should -Be 3
        @($r.Parts | ForEach-Object { '{0}:{1}-{2}' -f $_.Block, $_.SentenceFrom, $_.SentenceTo }) | Should -Be @('0:0-0', '0:1-2', '1:0-1')
        @($r.Parts | ForEach-Object { $_.Closes }) | Should -Be @($false, $true, $true)
        $r.Parts[1].Text | Should -BeExactly 'Second one there. Third.'
    }

    It 'un bloque largo partido entre frases sigue sabiendo sus frases' {
        $frases = 1..6 | ForEach-Object { "This is sentence number $_ of the long paragraph." }
        $r = Split-TranslationParts -Text ($frases -join ' ') -MaxChars 120
        $r.Parts.Count | Should -BeGreaterThan 1
        $r.Parts[0].SentenceFrom | Should -Be 0
        $r.Parts[$r.Parts.Count - 1].SentenceTo | Should -Be 5
        for ($i = 1; $i -lt $r.Parts.Count; $i++) { $r.Parts[$i].SentenceFrom | Should -Be ($r.Parts[$i - 1].SentenceTo + 1) }
    }
}

Describe 'Get-TranslationRequest' {
    It 'Hy-MT2 usa el chat con la instruccion de su ficha' {
        $p = Get-TranslationRequest -Family 'hymt2' -Text 'Hola mundo' -Source 'es' -Target 'en'
        $p.Path | Should -Be '/v1/chat/completions'
        $p.Body.messages[0].role | Should -Be 'user'
        $p.Body.messages[0].content | Should -BeLike 'Translate the following text into English.*Hola mundo'
        $p.Body.stream | Should -BeTrue
        $p.Body.temperature | Should -Be 0.7
        $p.Body.top_k | Should -Be 20
    }

    It 'TranslateGemma usa el prompt crudo, sin <bos>, y para en <end_of_turn>' {
        $p = Get-TranslationRequest -Family 'tgemma' -Text '  Good morning  ' -Source 'en' -Target 'es'
        $p.Path | Should -Be '/completion'
        $p.Body.prompt | Should -BeLike '<start_of_turn>user*English (en) to Spanish (es)*Good morning<end_of_turn>*<start_of_turn>model*'
        $p.Body.prompt | Should -Not -BeLike '*<bos>*'
        $p.Body.stop | Should -Contain '<end_of_turn>'
        $p.Body.temperature | Should -Be 0.0
    }

    It 'el tope de tokens es 0.8 por caracter mas 64, con un minimo de 64' {
        Get-TranslationMaxTokens -Text '' | Should -Be 64
        Get-TranslationMaxTokens -Text ('x' * 100) | Should -Be 144
        Get-TranslationMaxTokens -Text ('x' * 101) | Should -Be 144
    }

    It 'una familia desconocida es un error' {
        { Get-TranslationRequest -Family 'otra' -Text 'x' -Source 'en' -Target 'es' } | Should -Throw
    }

    It 'el cuerpo se serializa a JSON' {
        $p = Get-TranslationRequest -Family 'hymt2' -Text 'Hi' -Source 'en' -Target 'es'
        $json = ConvertTo-Json -InputObject $p.Body -Compress -Depth 5
        ($json | ConvertFrom-Json).messages[0].content | Should -BeLike '*into Spanish*'
    }
}

Describe 'ConvertFrom-TranslationStreamLine' {
    It 'lee el trozo de texto del chat' {
        $r = ConvertFrom-TranslationStreamLine -Family 'hymt2' -Line 'data: {"choices":[{"delta":{"content":"Hola"},"finish_reason":null}]}'
        $r.Text | Should -Be 'Hola'
        $r.Done | Should -BeFalse
    }

    It 'reconoce el final del chat y sus tiempos' {
        $r = ConvertFrom-TranslationStreamLine -Family 'hymt2' -Line 'data: {"choices":[{"delta":{},"finish_reason":"stop"}],"timings":{"predicted_n":12}}'
        $r.Done | Should -BeTrue
        $r.Timings.predicted_n | Should -Be 12
    }

    It 'lee el texto de /completion' {
        $r = ConvertFrom-TranslationStreamLine -Family 'tgemma' -Line 'data: {"content":" mundo","stop":false}'
        $r.Text | Should -Be ' mundo'
        $r.Done | Should -BeFalse
        (ConvertFrom-TranslationStreamLine -Family 'tgemma' -Line 'data: {"content":"","stop":true}').Done | Should -BeTrue
    }

    It '[DONE] es el final' {
        (ConvertFrom-TranslationStreamLine -Family 'hymt2' -Line 'data: [DONE]').Done | Should -BeTrue
    }

    It 'una linea vacia, un comentario o un JSON roto no traen nada' -ForEach @(
        @{ Linea = '' }
        @{ Linea = ': ping' }
        @{ Linea = 'data: {roto' }
    ) {
        ConvertFrom-TranslationStreamLine -Family 'hymt2' -Line $Linea | Should -BeNullOrEmpty
    }
}

Describe 'ConvertTo-BergamotMessage' {
    It 'lleva el largo del JSON delante, en 4 bytes little-endian' {
        $m = ConvertTo-BergamotMessage -Id 7 -Command 'Translate' -Data (Get-BergamotTranslateData -Text 'Hola' -Source 'es' -Target 'en')
        $largo = [BitConverter]::ToUInt32($m, 0)
        $largo | Should -Be ($m.Length - 4)
        $json = [Text.Encoding]::UTF8.GetString($m, 4, $m.Length - 4)
        $d = $json | ConvertFrom-Json
        $d.id | Should -Be 7
        $d.command | Should -Be 'Translate'
        $d.data.src | Should -Be 'es'
        $d.data.trg | Should -Be 'en'
        $d.data.html | Should -BeFalse
    }

    It 'cuenta bytes, no caracteres, con tildes' {
        $texto = 'Canci' + [char]0x00F3 + 'n'
        $m = ConvertTo-BergamotMessage -Id 1 -Command 'Translate' -Data (Get-BergamotTranslateData -Text $texto -Source 'es' -Target 'en')
        [BitConverter]::ToUInt32($m, 0) | Should -Be ($m.Length - 4)
        ([Text.Encoding]::UTF8.GetString($m, 4, $m.Length - 4) | ConvertFrom-Json).data.text | Should -Be $texto
    }
}

Describe 'Get-InstalledTranslators' {
    BeforeEach {
        $dir = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $dir | Out-Null
    }

    It 'sin la carpeta no hay traductores' {
        @(Get-InstalledTranslators -TranslateDir (Join-Path $dir 'no_existe')).Count | Should -Be 0
    }

    It 'reconoce Bergamot y los GGUF del catalogo, con su tamano' {
        New-Item -ItemType Directory -Path (Join-Path $dir 'translateLocally\models\en-es-base-memory') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $dir 'translateLocally\translateLocally.exe') -Value 'x'
        New-Item -ItemType Directory -Path (Join-Path $dir 'llama') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $dir 'llama\llama-server.exe') -Value 'x'
        New-Item -ItemType Directory -Path (Join-Path $dir 'modelos') -Force | Out-Null
        [IO.File]::WriteAllBytes((Join-Path $dir 'modelos\Hy-MT2-1.8B-Q4_K_M.gguf'), (New-Object byte[] (3MB)))
        Set-Content -LiteralPath (Join-Path $dir 'modelos\otro-modelo.gguf') -Value 'x'

        $t = @(Get-InstalledTranslators -TranslateDir $dir)
        $t.Count | Should -Be 2
        $t[0].Id | Should -Be 'bergamot'
        $t[0].Path | Should -BeLike '*translateLocally.exe'
        $t[1].Id | Should -Be 'hymt2-1.8b'
        $t[1].FileMiB | Should -Be 3
        $t[1].Server | Should -BeLike '*llama-server.exe'
    }

    It 'un GGUF sin llama-server no cuenta' {
        New-Item -ItemType Directory -Path (Join-Path $dir 'modelos') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $dir 'modelos\Hy-MT2-7B-Q4_K_M.gguf') -Value 'x'
        @(Get-InstalledTranslators -TranslateDir $dir).Count | Should -Be 0
    }

    It 'no cambia el catalogo' {
        New-Item -ItemType Directory -Path (Join-Path $dir 'translateLocally\models') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $dir 'translateLocally\translateLocally.exe') -Value 'x'
        [void](Get-InstalledTranslators -TranslateDir $dir)
        (Get-TranslatorCatalog | Where-Object { $_.Id -eq 'bergamot' }).ContainsKey('Path') | Should -BeFalse
    }
}

Describe 'Eleccion del traductor' {
    BeforeAll {
        function New-TestTranslator {
            param([string]$Id, [double]$FileMiB)
            $t = @{} + @(Get-TranslatorCatalog | Where-Object { $_.Id -eq $Id })[0]
            $t.FileMiB = $FileMiB
            return $t
        }

        $bergamot = New-TestTranslator 'bergamot' 112
        $hy18 = New-TestTranslator 'hymt2-1.8b' 1081
        $hy7 = New-TestTranslator 'hymt2-7b' 4411
        $todos = @($bergamot, $hy18, $hy7)

        # El equipo del ADR 0016 de noche: 8 GB de tarjeta con la voz propia
        # cargada (2.8 GB libres), 16 nucleos fisicos y unos 6 GB de RAM libre.
        function New-AdrDevice {
            param([double]$Ram = 6000, [double]$Gpu = 2867, [bool]$Busy = $false)
            return @{ RamAvailableMiB = $Ram; GpuFreeMiB = $Gpu; GpuBusy = $Busy; PhysicalCores = 16 }
        }
        $conVoz = New-VoiceState -Available $true -Loaded $true
    }

    Context 'Get-TranslatorThreads' {
        It '<Nucleos> nucleos fisicos usan <Hilos> hilos' -ForEach @(
            @{ Nucleos = 16; Hilos = 4 }
            @{ Nucleos = 8; Hilos = 4 }
            @{ Nucleos = 6; Hilos = 3 }
            @{ Nucleos = 4; Hilos = 2 }
            @{ Nucleos = 2; Hilos = 1 }
            @{ Nucleos = 1; Hilos = 1 }
            @{ Nucleos = 0; Hilos = 1 }
        ) {
            Get-TranslatorThreads -PhysicalCores $Nucleos | Should -Be $Hilos
        }
    }

    Context 'Automatica en el equipo del ADR' {
        It 'elige la voz propia con Hy-MT2 1.8B en el procesador' {
            $r = Select-TranslationCombo -Translators $todos -Device (New-AdrDevice) -Voice $conVoz -Options @{ Priority = 'auto' }
            $r.Combo.Id | Should -Be 'qwen+hymt2-1.8b@cpu'
            $r.Combo.Threads | Should -Be 4
            [Math]::Round($r.Combo.Score, 1) | Should -Be 7.6
        }

        It 'la mejor sin la voz propia es el 7B en la tarjeta, con menos nota' {
            $r = Select-TranslationCombo -Translators $todos -Device (New-AdrDevice) -Voice $conVoz -Options @{}
            $siete = @($r.Candidates | Where-Object { $_.Id -eq 'piper+hymt2-7b@gpu' })[0]
            $siete.Fits | Should -BeTrue
            [Math]::Round($siete.Score, 1) | Should -Be 6.9
        }

        It 'ningun modelo de lenguaje cabe en la tarjeta junto a la voz' {
            $r = Select-TranslationCombo -Translators $todos -Device (New-AdrDevice) -Voice $conVoz -Options @{}
            @($r.Candidates | Where-Object { $_.Voice -eq 'qwen' -and $_.Where -eq 'gpu' -and $_.Fits }).Count | Should -Be 0
        }
    }

    Context 'Prioridad, calidad y seccion avanzada' {
        It 'Traduccion: la voz propia cede la tarjeta al 7B' {
            $r = Select-TranslationCombo -Translators $todos -Device (New-AdrDevice) -Voice $conVoz -Options @{ Priority = 'translation' }
            $r.Combo.Id | Should -Be 'piper+hymt2-7b@gpu'
        }

        It 'Voz propia: lo mejor que cabe a su lado' {
            $r = Select-TranslationCombo -Translators $todos -Device (New-AdrDevice) -Voice $conVoz -Options @{ Priority = 'voice' }
            $r.Combo.Id | Should -Be 'qwen+hymt2-1.8b@cpu'
        }

        It 'Traduccion con la tarjeta ocupada por otro programa: junto a la voz propia y con una nota' {
            $r = Select-TranslationCombo -Translators $todos -Device (New-AdrDevice -Busy $true) -Voice $conVoz -Options @{ Priority = 'translation' }
            $r.Combo.Id | Should -Be 'qwen+hymt2-1.8b@cpu'
            $r.Notes -join ' ' | Should -BeLike '*ningun traductor cabe en la tarjeta*'
        }

        It 'Basica: Bergamot' {
            $r = Select-TranslationCombo -Translators $todos -Device (New-AdrDevice) -Voice $conVoz -Options @{ Quality = 'basic' }
            $r.Combo.Id | Should -Be 'qwen+bergamot@cpu'
        }

        It 'Alta: solo modelos de lenguaje' {
            $r = Select-TranslationCombo -Translators $todos -Device (New-AdrDevice) -Voice $conVoz -Options @{ Quality = 'high' }
            $r.Combo.Translator.Engine | Should -Be 'llama'
        }

        It 'un modelo elegido a mano' {
            $r = Select-TranslationCombo -Translators $todos -Device (New-AdrDevice) -Voice $conVoz -Options @{ Priority = 'translation'; Model = 'hymt2-1.8b' }
            $r.Combo.Id | Should -Be 'piper+hymt2-1.8b@gpu'
        }

        It 'Procesador con prioridad de traduccion: no hay nada en la tarjeta y se traduce junto a la voz' {
            $r = Select-TranslationCombo -Translators $todos -Device (New-AdrDevice) -Voice $conVoz -Options @{ Priority = 'translation'; Where = 'cpu' }
            $r.Combo.Id | Should -Be 'qwen+hymt2-1.8b@cpu'
        }

        It 'Tarjeta grafica con prioridad Voz propia: el modelo no cabe y queda el basico' {
            $r = Select-TranslationCombo -Translators $todos -Device (New-AdrDevice) -Voice $conVoz -Options @{ Priority = 'voice'; Where = 'gpu'; Quality = 'high' }
            $r.Combo.Id | Should -Be 'qwen+bergamot@cpu'
            $r.Notes -join ' ' | Should -BeLike '*se usa el basico*'
        }
    }

    Context 'Regla de memoria y paso a lo mas ligero' {
        It 'con poca RAM, Bergamot, y la nota dice por que no cupo el 1.8B' {
            $r = Select-TranslationCombo -Translators $todos -Device (New-AdrDevice -Ram 2000) -Voice $conVoz -Options @{ Priority = 'voice' }
            $r.Combo.Id | Should -Be 'qwen+bergamot@cpu'
            $r.Notes -join ' ' | Should -BeLike '*No cabe qwen+hymt2-1.8b@cpu: en la RAM necesita 2*888 MiB y hay 2*000*'
        }

        It 'lo que ya esta cargado cabe sin comprobarlo' {
            $r = Select-TranslationCombo -Translators $todos -Device (New-AdrDevice -Ram 500) -Voice $conVoz -Options @{ Priority = 'voice' } -Loaded 'qwen+hymt2-1.8b@cpu'
            $r.Combo.Id | Should -Be 'qwen+hymt2-1.8b@cpu'
        }

        It 'sin el basico y sin memoria no hay traductor' {
            $r = Select-TranslationCombo -Translators @($hy18) -Device (New-AdrDevice -Ram 500 -Gpu -1) -Voice (New-VoiceState) -Options @{}
            $r.Combo | Should -BeNullOrEmpty
            $r.Notes -join ' ' | Should -BeLike '*no esta instalado el basico*'
        }

        It 'sin traductores instalados no hay combinacion' {
            $r = Select-TranslationCombo -Translators @() -Device (New-AdrDevice) -Voice $conVoz -Options @{}
            $r.Combo | Should -BeNullOrEmpty
        }

        It 'tarjeta: 600 MiB de margen sobre el modelo, la cache y 400 MiB, descontando lo que la voz toma al leer' {
            # 1081 + 256 + 400 + 600 = 2337, mas 1434 de la voz al leer.
            $justo = New-AdrDevice -Gpu (2337 + 1434)
            (Test-TranslatorFits -Translator $hy18 -Where 'gpu' -Device $justo -Voice $conVoz -VoiceName 'qwen').Fits | Should -BeTrue
            $falta = New-AdrDevice -Gpu (2337 + 1434 - 1)
            (Test-TranslatorFits -Translator $hy18 -Where 'gpu' -Device $falta -Voice $conVoz -VoiceName 'qwen').Fits | Should -BeFalse
        }

        It 'tarjeta: si la voz propia cede, lo suyo cuenta como libre' {
            $r = Test-TranslatorFits -Translator $hy7 -Where 'gpu' -Device (New-AdrDevice) -Voice $conVoz -VoiceName 'piper'
            $r.HaveMiB | Should -Be (2867 + 5120)
            $r.NeedMiB | Should -Be (4411 + 512 + 400 + 600)
            $r.Fits | Should -BeTrue
        }

        It 'tarjeta: si la voz propia aun no carga pero va a leer, se descuenta todo lo suyo' {
            $sinCargar = New-VoiceState -Available $true -Loaded $false
            $r = Test-TranslatorFits -Translator $hy18 -Where 'gpu' -Device (New-AdrDevice -Gpu 7800) -Voice $sinCargar -VoiceName 'qwen'
            $r.HaveMiB | Should -Be (7800 - 1434 - 5120)
        }

        It 'si lo de la voz propia deja el saldo bajo cero, dice que no queda nada libre' {
            $sinCargar = New-VoiceState -Available $true -Loaded $false
            $r = Test-TranslatorFits -Translator $hy7 -Where 'gpu' -Device (New-AdrDevice -Gpu 2030) -Voice $sinCargar -VoiceName 'qwen'
            $r.HaveMiB | Should -BeLessThan 0
            $r.Fits | Should -BeFalse
            $r.Reason | Should -BeLike 'en la tarjeta necesita * MiB y no queda nada libre'
        }

        It 'procesador: 1.25 veces el archivo mas 1.5 GB' {
            $r = Test-TranslatorFits -Translator $hy18 -Where 'cpu' -Device (New-AdrDevice -Ram 2888) -Voice $conVoz -VoiceName 'qwen'
            $r.NeedMiB | Should -Be 2888
            $r.Fits | Should -BeTrue
            (Test-TranslatorFits -Translator $hy18 -Where 'cpu' -Device (New-AdrDevice -Ram 2887) -Voice $conVoz -VoiceName 'qwen').Fits | Should -BeFalse
        }

        It 'sin tarjeta NVIDIA o con la tarjeta ocupada, nada va a la tarjeta' {
            (Test-TranslatorFits -Translator $hy18 -Where 'gpu' -Device (New-AdrDevice -Gpu -1) -Voice $conVoz).Reason | Should -Be 'no hay tarjeta NVIDIA'
            (Test-TranslatorFits -Translator $hy18 -Where 'gpu' -Device (New-AdrDevice -Busy $true) -Voice $conVoz).Fits | Should -BeFalse
        }
    }

    Context 'Equipos sin voz propia' {
        It 'sin NVIDIA: Hy-MT2 1.8B en el procesador, leyendo con Piper' {
            $r = Select-TranslationCombo -Translators $todos -Device (New-AdrDevice -Gpu -1) -Voice (New-VoiceState) -Options @{}
            $r.Combo.Id | Should -Be 'piper+hymt2-1.8b@cpu'
        }

        It 'con NVIDIA y sin voz propia: el 7B en la tarjeta' {
            $r = Select-TranslationCombo -Translators $todos -Device (New-AdrDevice -Gpu 7600) -Voice (New-VoiceState) -Options @{ Priority = 'voice' }
            $r.Combo.Id | Should -Be 'piper+hymt2-7b@gpu'
        }

        It 'solo con el basico instalado: Bergamot' {
            $r = Select-TranslationCombo -Translators @($bergamot) -Device (New-AdrDevice -Gpu -1) -Voice (New-VoiceState) -Options @{}
            $r.Combo.Id | Should -Be 'piper+bergamot@cpu'
        }
    }

    Context 'Perfil del equipo' {
        It 'manda sobre las cifras del ADR' {
            $perfil = '{"combinaciones":{"qwen+hymt2-1.8b@cpu":{"primer_sonido_s":12.0,"freno_voz":0.04}}}' | ConvertFrom-Json
            $r = Select-TranslationCombo -Translators $todos -Device (New-AdrDevice) -Voice $conVoz -Options @{ Priority = 'voice' } -Perfil $perfil
            $r.Combo.Id | Should -Be 'qwen+bergamot@cpu'
            (@($r.Candidates | Where-Object { $_.Id -eq 'qwen+hymt2-1.8b@cpu' })[0]).Metrics.Source | Should -Be 'perfil'
        }

        It 'sin la combinacion en el perfil, se usa el ADR y, si no se midio, una estimacion' {
            $perfil = @{ combinaciones = @{} }
            (Get-ComboMetrics -Voice 'qwen' -Translator $hy18 -Where 'cpu' -Perfil $perfil).Source | Should -Be 'adr'
            $e = Get-ComboMetrics -Voice 'qwen' -Translator $hy7 -Where 'gpu' -Perfil $perfil
            $e.Source | Should -Be 'estimado'
            $e.FirstSound | Should -Be 3.4
        }
    }

    Context 'Test-PriorityChoiceNeeded' {
        It 'aparece si el mejor traductor no cabe junto a la voz propia' {
            Test-PriorityChoiceNeeded -Translators $todos -Device (New-AdrDevice) -Voice $conVoz | Should -BeTrue
        }

        It 'no aparece si el mejor cabe a su lado' {
            Test-PriorityChoiceNeeded -Translators @($bergamot, $hy18) -Device (New-AdrDevice) -Voice $conVoz | Should -BeFalse
        }

        It 'no aparece sin voz propia ni sin traductores' {
            Test-PriorityChoiceNeeded -Translators $todos -Device (New-AdrDevice) -Voice (New-VoiceState) | Should -BeFalse
            Test-PriorityChoiceNeeded -Translators @() -Device (New-AdrDevice) -Voice $conVoz | Should -BeFalse
        }
    }
}

Describe 'Get-VoiceReturnState' {
    BeforeAll {
        $ultima = [DateTime]'2026-11-27T10:00:00'
    }

    It 'si la voz propia no cedio la tarjeta no hay nada que hacer' {
        $r = Get-VoiceReturnState -VoiceYielded $false -Priority 'translation' -LastTranslation $ultima -Now $ultima.AddHours(2)
        $r.Due | Should -BeFalse
        $r.Active | Should -BeFalse
    }

    It 'con <Prioridad>, cuenta los minutos desde la ultima traduccion' -ForEach @(
        @{ Prioridad = 'translation' }
        @{ Prioridad = 'auto' }
    ) {
        $r = Get-VoiceReturnState -VoiceYielded $true -Priority $Prioridad -Minutes 15 -LastTranslation $ultima -Now $ultima.AddMinutes(10)
        $r.Active | Should -BeTrue
        $r.Due | Should -BeFalse
        $r.SecondsLeft | Should -Be 300
        (Get-VoiceReturnState -VoiceYielded $true -Priority $Prioridad -Minutes 15 -LastTranslation $ultima -Now $ultima.AddMinutes(15)).Due | Should -BeTrue
    }

    It 'nunca vuelve a mitad de una lectura' {
        $r = Get-VoiceReturnState -VoiceYielded $true -Priority 'translation' -Minutes 15 -LastTranslation $ultima -Now $ultima.AddMinutes(40) -Reading $true
        $r.Due | Should -BeFalse
        $r.SecondsLeft | Should -Be 0
    }

    It 'con la opcion desactivada se queda donde esta' {
        $r = Get-VoiceReturnState -VoiceYielded $true -Priority 'translation' -AutoReturn $false -LastTranslation $ultima -Now $ultima.AddHours(5)
        $r.Due | Should -BeFalse
        $r.Active | Should -BeFalse
    }

    It 'con la prioridad Voz propia vuelve enseguida, aunque la opcion este desactivada' {
        (Get-VoiceReturnState -VoiceYielded $true -Priority 'voice' -AutoReturn $false -LastTranslation $ultima -Now $ultima).Due | Should -BeTrue
        (Get-VoiceReturnState -VoiceYielded $true -Priority 'voice' -LastTranslation $ultima -Now $ultima -Reading $true).Due | Should -BeFalse
    }

    It 'menos de un minuto cuenta como uno' {
        $r = Get-VoiceReturnState -VoiceYielded $true -Priority 'translation' -Minutes 0 -LastTranslation $ultima -Now $ultima.AddSeconds(30)
        $r.SecondsLeft | Should -Be 30
    }
}

Describe 'Los traductores en el proceso residente' {
    BeforeAll {
        function New-TestTranslator {
            param([string]$Id, [string]$Path = 'C:\t\modelo.gguf')
            $t = @{} + @(Get-TranslatorCatalog | Where-Object { $_.Id -eq $Id })[0]
            $t.Path = $Path
            $t.FileMiB = 1081
            return $t
        }
        function New-TestCombo {
            param([string]$Voice, [string]$Id, [string]$Where)
            return @{ Voice = $Voice; Translator = (New-TestTranslator $Id); Where = $Where }
        }
    }

    Context 'ConvertFrom-VulkanDeviceList' {
        It 'encuentra la NVIDIA aunque no sea la primera' {
            $lineas = @(
                'load_backend: loaded Vulkan backend from ggml-vulkan.dll'
                'Available devices:'
                '  Vulkan0: Intel(R) RaptorLake-S Mobile Graphics Controller (7993 MiB, 7337 MiB free)'
                '  Vulkan1: NVIDIA GeForce RTX 5070 Laptop GPU (7891 MiB, 7123 MiB free)'
            )
            ConvertFrom-VulkanDeviceList -Lines $lineas | Should -BeExactly 'Vulkan1'
        }

        It 'sin NVIDIA no devuelve nada' {
            ConvertFrom-VulkanDeviceList -Lines @('Available devices:', '  Vulkan0: AMD Radeon(TM) Graphics (512 MiB, 400 MiB free)') | Should -BeExactly ''
            ConvertFrom-VulkanDeviceList -Lines @() | Should -BeExactly ''
        }
    }

    Context 'ConvertFrom-NvidiaSmiMemory' {
        It 'lee libre, usada y total' {
            $m = ConvertFrom-NvidiaSmiMemory -Lines @('2349, 5543, 8151')
            $m.FreeMiB | Should -Be 2349
            $m.UsedMiB | Should -Be 5543
            $m.TotalMiB | Should -Be 8151
        }

        It 'con dos tarjetas se queda con la de mas memoria libre' {
            (ConvertFrom-NvidiaSmiMemory -Lines @('1000, 7000, 8000', '11000, 1000, 12000')).FreeMiB | Should -Be 11000
        }

        It 'sin lineas validas no hay NVIDIA' {
            (ConvertFrom-NvidiaSmiMemory -Lines @()).FreeMiB | Should -Be -1
            (ConvertFrom-NvidiaSmiMemory -Lines @('[N/A], [N/A], [N/A]', 'NVIDIA-SMI has failed')).FreeMiB | Should -Be -1
        }
    }

    Context 'Get-LlamaServerArgs' {
        It 'en el procesador: --device none, sin capas en la tarjeta y los hilos pedidos' {
            $a = Get-LlamaServerArgs -Translator (New-TestTranslator 'hymt2-1.8b') -Where 'cpu' -Threads 4 -Port 8123
            ($a -join ' ') | Should -Match '-dev none -ngl 0'
            ($a -join ' ') | Should -Match '-t 4 -tb 4'
            ($a -join ' ') | Should -Match '--port 8123'
            $a | Should -Not -Contain '-lm'
        }

        It 'en la tarjeta: todas las capas en la NVIDIA y sin mapear el archivo' {
            $a = Get-LlamaServerArgs -Translator (New-TestTranslator 'hymt2-7b') -Where 'gpu' -Threads 4 -Port 8123 -Device 'Vulkan0'
            ($a -join ' ') | Should -Match '-dev Vulkan0 -ngl 99 -lm none'
        }

        It 'en la tarjeta sin dispositivo es un error' {
            { Get-LlamaServerArgs -Translator (New-TestTranslator 'hymt2-7b') -Where 'gpu' -Threads 4 -Port 8123 } | Should -Throw
        }

        It 'siempre: solo local, sin internet, sin ajuste propio de memoria y sin cache de prompts en la RAM' {
            $a = Get-LlamaServerArgs -Translator (New-TestTranslator 'hymt2-1.8b') -Where 'cpu' -Threads 2 -Port 9000 -LogFile 'C:\r\llama.log'
            $linea = $a -join ' '
            $linea | Should -Match '--host 127\.0\.0\.1'
            $linea | Should -Match '--offline'
            $linea | Should -Match '--fit off'
            $linea | Should -Match '--cache-ram 0'
            $linea | Should -Match '-c 4096 -np 1'
            $linea | Should -Match '--log-file C:\\r\\llama\.log'
            $a[0] | Should -Be '-m'
            $a[1] | Should -Be 'C:\t\modelo.gguf'
        }

        It '--jinja solo para Hy-MT2, que usa la plantilla del modelo' {
            Get-LlamaServerArgs -Translator (New-TestTranslator 'hymt2-1.8b') -Where 'cpu' -Threads 4 -Port 1 | Should -Contain '--jinja'
            Get-LlamaServerArgs -Translator (New-TestTranslator 'translategemma-4b') -Where 'cpu' -Threads 4 -Port 1 | Should -Not -Contain '--jinja'
        }
    }

    Context 'ConvertTo-CommandLine' {
        It 'pone comillas solo donde hay espacios' {
            ConvertTo-CommandLine -Arguments @('-m', 'C:\Mis modelos\a.gguf', '-t', '4') | Should -BeExactly '-m "C:\Mis modelos\a.gguf" -t 4'
        }

        It 'un argumento vacio no desaparece' {
            ConvertTo-CommandLine -Arguments @('-a', '') | Should -BeExactly '-a ""'
        }
    }

    Context 'Test-GpuBusyFile' {
        It 'cuenta si el proceso de la marca sigue vivo' {
            $f = Join-Path $TestDrive 'gpu_ocupada'
            Set-Content -LiteralPath $f -Value $PID
            Test-GpuBusyFile -BusyFile $f | Should -BeTrue
        }

        It 'no cuenta sin marca, con una marca rota o de un proceso que ya termino' {
            Test-GpuBusyFile -BusyFile '' | Should -BeFalse
            Test-GpuBusyFile -BusyFile (Join-Path $TestDrive 'no_existe') | Should -BeFalse
            $f = Join-Path $TestDrive 'rota'
            Set-Content -LiteralPath $f -Value 'abc'
            Test-GpuBusyFile -BusyFile $f | Should -BeFalse
            Set-Content -LiteralPath $f -Value 999999
            Test-GpuBusyFile -BusyFile $f | Should -BeFalse
        }
    }

    Context 'Get-TranslatorTransition' {
        It 'sin nada cargado abre el servidor y no toca la voz si no hay voz propia' {
            $r = Get-TranslatorTransition -Combo (New-TestCombo 'piper' 'hymt2-1.8b' 'cpu')
            $r.StartServer | Should -BeTrue
            $r.StopServer | Should -BeFalse
            $r.HoldVoice | Should -BeFalse
        }

        It 'el mismo modelo en el mismo lugar no se recarga' {
            $r = Get-TranslatorTransition -Combo (New-TestCombo 'qwen' 'hymt2-1.8b' 'cpu') -Server @{ Id = 'hymt2-1.8b'; Where = 'cpu' } -QwenAvailable $true
            $r.StartServer | Should -BeFalse
            $r.StopServer | Should -BeFalse
            $r.HoldVoice | Should -BeFalse
            $r.ReleaseVoice | Should -BeFalse
        }

        It 'otro modelo u otro lugar cierra el servidor antes de abrir el nuevo' {
            $r = Get-TranslatorTransition -Combo (New-TestCombo 'qwen' 'hymt2-1.8b' 'cpu') -Server @{ Id = 'hymt2-1.8b'; Where = 'gpu' }
            $r.StopServer | Should -BeTrue
            $r.StartServer | Should -BeTrue
        }

        It 'Bergamot se abre si no esta, y el servidor del procesador se queda' {
            $r = Get-TranslatorTransition -Combo (New-TestCombo 'qwen' 'bergamot' 'cpu') -Server @{ Id = 'hymt2-1.8b'; Where = 'cpu' } -QwenAvailable $true
            $r.StartBergamot | Should -BeTrue
            $r.StopServer | Should -BeFalse
            (Get-TranslatorTransition -Combo (New-TestCombo 'qwen' 'bergamot' 'cpu') -BergamotRunning $true).StartBergamot | Should -BeFalse
        }

        It 'una combinacion con Piper hace que la voz propia ceda la tarjeta' {
            $r = Get-TranslatorTransition -Combo (New-TestCombo 'piper' 'hymt2-7b' 'gpu') -QwenAvailable $true
            $r.HoldVoice | Should -BeTrue
            $r.StartServer | Should -BeTrue
            (Get-TranslatorTransition -Combo (New-TestCombo 'piper' 'hymt2-7b' 'gpu') -QwenAvailable $true -VoiceHeld $true).HoldVoice | Should -BeFalse
        }

        It 'volver a una combinacion con la voz propia cierra lo que hay en la tarjeta' {
            $r = Get-TranslatorTransition -Combo (New-TestCombo 'qwen' 'bergamot' 'cpu') -Server @{ Id = 'hymt2-7b'; Where = 'gpu' } -VoiceHeld $true -QwenAvailable $true -Priority 'auto'
            $r.ReleaseVoice | Should -BeTrue
            $r.StopServer | Should -BeTrue
        }

        It 'con la prioridad Traduccion la voz no vuelve aunque se traduzca junto a ella' {
            $r = Get-TranslatorTransition -Combo (New-TestCombo 'qwen' 'hymt2-1.8b' 'cpu') -Server @{ Id = 'hymt2-7b'; Where = 'gpu' } -VoiceHeld $true -QwenAvailable $true -Priority 'translation'
            $r.ReleaseVoice | Should -BeFalse
            $r.StartServer | Should -BeTrue
        }

        It 'sin combinacion no hace nada' {
            $r = Get-TranslatorTransition -Combo $null -QwenAvailable $true
            @($r.psbase.Values | Where-Object { $_ }).Count | Should -Be 0
        }
    }

    Context 'Test-GpuServerYield' {
        It 'cede enseguida si un paso pesado marco la tarjeta' {
            (Test-GpuServerYield -UsedMiB 6000 -BaselineMiB 6000 -Busy $true).Yield | Should -BeTrue
        }

        It 'la primera vez toma la memoria usada como base' {
            $r = Test-GpuServerYield -UsedMiB 6000
            $r.Yield | Should -BeFalse
            $r.Baseline | Should -Be 6000
        }

        It 'cede si otro programa usa 1.5 GB mas tras un minuto sin traducir' {
            (Test-GpuServerYield -UsedMiB 7600 -BaselineMiB 6000 -QuietSeconds 61).Yield | Should -BeTrue
            (Test-GpuServerYield -UsedMiB 7600 -BaselineMiB 6000 -QuietSeconds 30).Yield | Should -BeFalse
            (Test-GpuServerYield -UsedMiB 7000 -BaselineMiB 6000 -QuietSeconds 120).Yield | Should -BeFalse
        }

        It 'la base baja cuando otro programa suelta memoria' {
            $r = Test-GpuServerYield -UsedMiB 5000 -BaselineMiB 6000 -QuietSeconds 120
            $r.Baseline | Should -Be 5000
            (Test-GpuServerYield -UsedMiB 6600 -BaselineMiB $r.Baseline -QuietSeconds 120).Yield | Should -BeTrue
        }

        It 'lo que la voz propia toma al leer no cuenta como otro programa' {
            (Test-GpuServerYield -UsedMiB 7500 -BaselineMiB 6000 -QuietSeconds 120 -AllowanceMiB 1434).Yield | Should -BeFalse
            (Test-GpuServerYield -UsedMiB 9000 -BaselineMiB 6000 -QuietSeconds 120 -AllowanceMiB 1434).Yield | Should -BeTrue
        }

        It 'sin lectura de nvidia-smi no cede' {
            (Test-GpuServerYield -UsedMiB -1 -BaselineMiB 6000 -QuietSeconds 120).Yield | Should -BeFalse
        }
    }

    Context 'Test-TranslatorIdle' {
        BeforeAll { $usado = [DateTime]'2026-11-27T10:00:00' }

        It 'se cierra tras los minutos sin traducir' {
            Test-TranslatorIdle -LastUse $usado -Now $usado.AddMinutes(9) -Minutes 10 | Should -BeFalse
            Test-TranslatorIdle -LastUse $usado -Now $usado.AddMinutes(10) -Minutes 10 | Should -BeTrue
        }

        It 'con 0 minutos no se cierra nunca' {
            Test-TranslatorIdle -LastUse $usado -Now $usado.AddDays(1) -Minutes 0 | Should -BeFalse
        }

        It 'el que tiene la tarjeta de la voz propia se queda hasta que la voz vuelva' {
            Test-TranslatorIdle -LastUse $usado -Now $usado.AddHours(2) -Minutes 10 -Keep $true | Should -BeFalse
        }
    }

    Context 'El texto traducido' {
        It 'una parte queda en una sola linea y sin espacios en los bordes' {
            Format-PartTranslation -Text "  Hola.`n`nAdios.  " | Should -BeExactly 'Hola. Adios.'
        }

        It 'une los bloques, con la marca de cada vineta y los arboles sin traducir' {
            $arbol = '+' + [char]0x2500 + [char]0x2500 + ' src/'
            $partes = Split-TranslationParts -Text "Title`n`nFirst paragraph here.`n`n- one item`n$arbol"
            $traducciones = @{ 0 = 'Titulo'; 1 = 'Primer parrafo.'; 2 = 'un elemento' }
            Join-TranslatedBlocks -Blocks $partes.Blocks -Translations $traducciones | Should -BeExactly "Titulo`n`nPrimer parrafo.`n`n- un elemento`n`n$arbol"
        }

        It 'un bloque sin traduccion se deja en el original' {
            $partes = Split-TranslationParts -Text "One.`n`nTwo."
            Join-TranslatedBlocks -Blocks $partes.Blocks -Translations @{ 0 = 'Uno.' } | Should -BeExactly "Uno.`n`nTwo."
        }
    }
}

Describe 'La lectura de una traduccion' {
    Context 'Get-TranslationReadingMode' {
        It 'normalmente se lee la traduccion con la voz del destino (<Origen> -> <Destino>)' -ForEach @(
            @{ Origen = 'en'; Destino = 'es'; Pedido = 'Spanish' }
            @{ Origen = 'es'; Destino = 'en'; Pedido = 'English' }
        ) {
            $m = Get-TranslationReadingMode -Source $Origen -Target $Destino
            $m.ReadOriginal | Should -BeFalse
            $m.Lang | Should -Be $Destino
            $m.Requested | Should -Be $Pedido
        }

        It 'en el modo practica se lee el original en ingles' {
            $m = Get-TranslationReadingMode -Source 'en' -Target 'es' -Practice $true
            $m.ReadOriginal | Should -BeTrue
            $m.Lang | Should -Be 'en'
            $m.Requested | Should -Be 'English'
        }

        It 'en el modo subtitulos, un original en espanol se lee en espanol' {
            $m = Get-TranslationReadingMode -Source 'es' -Target 'en' -Subtitles $true
            $m.ReadOriginal | Should -BeTrue
            $m.Lang | Should -Be 'es'
            $m.Requested | Should -Be 'Spanish'
        }

        It 'un idioma sin voz conocida no activa el modo subtitulos' {
            $m = Get-TranslationReadingMode -Source 'fr' -Target 'es' -Subtitles $true
            $m.ReadOriginal | Should -BeFalse
            $m.Lang | Should -Be 'es'
        }
    }

    Context 'Test-SubtitlesMode' {
        It '<Nuevo> / <Viejo> da <Esperado>' -ForEach @(
            @{ Nuevo = $false; Viejo = $false; Esperado = $false }
            @{ Nuevo = $true; Viejo = $false; Esperado = $true }
            @{ Nuevo = $false; Viejo = $true; Esperado = $true }
        ) {
            Test-SubtitlesMode -Settings @{ TranslateSubtitles = $Nuevo; TranslatePractice = $Viejo } | Should -Be $Esperado
        }

        It 'sin ajustes, apagado' {
            Test-SubtitlesMode -Settings $null | Should -BeFalse
            Test-SubtitlesMode -Settings @{} | Should -BeFalse
        }
    }

    Context 'Get-PartSentences' {
        It 'parte la traduccion de un parrafo en las mismas frases que el original' {
            $r = Get-PartSentences -Translation 'El banco abre.  Cierra a las cinco.' -Count 2
            $r | Should -Be @('El banco abre.', 'Cierra a las cinco.')
        }

        It 'si el modelo junto o partio frases, nada: el panel la muestra entera' {
            Get-PartSentences -Translation 'El banco abre y cierra a las cinco.' -Count 2 | Should -BeNullOrEmpty
            Get-PartSentences -Translation 'Uno. Dos. Tres.' -Count 2 | Should -BeNullOrEmpty
        }

        It 'una frase sola va tal cual, aunque el modelo la parta' {
            $r = Get-PartSentences -Translation ' Uno. Dos. ' -Count 1
            $r | Should -Be @('Uno. Dos.')
        }

        It 'devuelve una lista aunque tenga una sola frase: [0] es la frase, no su primera letra' {
            $r = Get-PartSentences -Translation 'El banco abre hoy.' -Count 1
            $r[0] | Should -BeExactly 'El banco abre hoy.'
            (Get-PartSentences -Translation 'Uno. Dos.' -Count 2)[1] | Should -BeExactly 'Dos.'
        }
    }
    Context 'Get-TranslationPairAt' {
        BeforeAll {
            # Tres frases: la primera no se lee (antes de StartAt), la segunda
            # con los fragmentos 0-1 y la tercera con el 2.
            $script:pares = @(@{ From = -1; To = -1 }, @{ From = 0; To = 1 }, @{ From = 2; To = 2 })
        }

        It 'el fragmento <Actual> esta en la frase <Esperada>' -ForEach @(
            @{ Actual = 0; Esperada = 1 }
            @{ Actual = 1; Esperada = 1 }
            @{ Actual = 2; Esperada = 2 }
            @{ Actual = 9; Esperada = 2 }
        ) {
            Get-TranslationPairAt -Pairs $script:pares -Current $Actual -Default 0 | Should -Be $Esperada
        }

        It 'sin nada sonando, la de por defecto' {
            Get-TranslationPairAt -Pairs $script:pares -Current -1 -Default 1 | Should -Be 1
            Get-TranslationPairAt -Pairs @() -Current 3 -Default 0 | Should -Be 0
        }
    }
    Context 'Get-MarkSegments (las partes del texto pequeno, 1.5.3)' {
        It 'una traduccion de varias frases se parte en sus frases' {
            $r = Get-MarkSegments -Text 'The strategy needs to be analyzed. We can copy them from the account we pay for.'
            $r | Should -Be @('The strategy needs to be analyzed.', 'We can copy them from the account we pay for.')
        }

        It 'una sola frase larga se parte en sus trozos entre comas, punto y coma o dos puntos' {
            $r = Get-MarkSegments -Text 'Hay que analizar la estrategia para los mensajes, se pueden copiar de la cuenta que pagamos; y dejarlos en una base de datos dentro del negocio'
            $r | Should -Be @('Hay que analizar la estrategia para los mensajes,', 'se pueden copiar de la cuenta que pagamos;', 'y dejarlos en una base de datos dentro del negocio')
        }

        It 'un trozo corto se junta con el de al lado' {
            $r = Get-MarkSegments -Text 'Sin embargo, la estrategia para los mensajes del canal tiene que cambiar pronto'
            $r.Count | Should -Be 1
        }

        It 'juntas dan el texto, sin espacios de mas' {
            $t = "Uno, dos y tres,   cuatro cinco seis siete ocho nueve; diez once doce trece catorce quince"
            ((Get-MarkSegments -Text $t) -join ' ') | Should -BeExactly (($t -replace '\s+', ' ').Trim())
        }

        It 'devuelve una lista aunque tenga una sola parte, y nada si no hay texto' {
            $r = Get-MarkSegments -Text 'Hola.'
            $r[0] | Should -BeExactly 'Hola.'
            # Sin @(): la lista llega con una coma, y @() la meteria en otra.
            $v = Get-MarkSegments -Text '   '
            $v.Count | Should -Be 0
        }
    }

    Context 'Get-MarkIndex (que parte va con lo que suena)' {
        It 'por proporcion: tres fragmentos iguales y tres partes iguales van a la par' {
            Get-MarkIndex -Lengths @(10, 10, 10) -Current 0 -Segments @(20, 20, 20) | Should -Be 0
            Get-MarkIndex -Lengths @(10, 10, 10) -Current 1 -Segments @(20, 20, 20) | Should -Be 1
            Get-MarkIndex -Lengths @(10, 10, 10) -Current 2 -Segments @(20, 20, 20) | Should -Be 2
        }

        It 'dentro de un fragmento, la palabra que suena la hace avanzar' {
            Get-MarkIndex -Lengths @(30) -Current 0 -Within 0.1 -Segments @(10, 10, 10) | Should -Be 0
            Get-MarkIndex -Lengths @(30) -Current 0 -Within 0.9 -Segments @(10, 10, 10) | Should -Be 2
        }

        It 'sin partes, -1; con fragmentos vacios o fuera de rango, la primera' {
            Get-MarkIndex -Lengths @(10) -Current 0 -Segments @() | Should -Be -1
            Get-MarkIndex -Lengths @(0) -Current 0 -Segments @(5) | Should -Be 0
            Get-MarkIndex -Lengths @(10) -Current 3 -Segments @(5, 5) | Should -Be 0
        }
    }

    Context 'La marca exacta (que trozo corresponde a cual, 1.6.0)' {
        It 'los trozos de una frase son lo que va entre signos, y juntos dan el texto' {
            $t = 'Este nuevo entorno tiene otros recursos, por lo que la nueva poblacion necesita otras cosas; y no las de antes.'
            $r = Get-AlignSegments -Text $t
            $r.Count | Should -Be 3
            ($r -join ' ') | Should -BeExactly $t
        }
        It 'un trozo corto se junta con el de al lado' {
            $r = Get-AlignSegments -Text 'Pronto, los policias entraron en el patio.'
            $r.Count | Should -Be 1
        }
        It 'las etiquetas escapan solo los tres signos de HTML' {
            ConvertTo-AlignHtml -Segments @('a < b & c', 'd > e') | Should -BeExactly '<span id="0">a &lt; b &amp; c</span> <span id="1">d &gt; e</span>'
        }
        It 'lee la traduccion con etiquetas, con el orden cambiado' {
            $r = ConvertFrom-AlignHtml -Html '<span id="0">The UN</span> <span id="1">to</span> <span id="0">complete &amp; more</span>'
            @($r | ForEach-Object { $_.Id }) | Should -Be @(0, -1, 1, -1, 0)
            (@($r | ForEach-Object { $_.Text }) -join '') | Should -BeExactly 'The UN to complete & more'
        }
        It 'la traduccion del basico toma las etiquetas tal cual' {
            $ref = ConvertFrom-AlignHtml -Html '<span id="0">Argentina es conocida</span> <span id="1">por su equipo de polo.</span>'
            $r = Get-AlignedPieces -Reference $ref -Translation 'Argentina es conocida por su equipo de polo.'
            $r.Count | Should -Be 2
            $r[0].Text | Should -BeExactly 'Argentina es conocida'
            $r[0].Id | Should -Be 0
            $r[1].Text | Should -BeExactly 'por su equipo de polo.'
            $r[1].Id | Should -Be 1
        }
        It 'una traduccion con otras palabras (un modelo de lenguaje) sigue a la del basico' {
            $ref = ConvertFrom-AlignHtml -Html '<span id="0">Las Naciones Unidas esperan crear un fondo</span> <span id="1">para ayudar a los paises afectados por el calentamiento.</span>'
            $t = 'Las Naciones Unidas confian en establecer un fondo que sirva para ayudar a los paises perjudicados por el calentamiento.'
            $r = Get-AlignedPieces -Reference $ref -Translation $t
            (@($r | ForEach-Object { $_.Text }) -join ' ') | Should -BeExactly $t
            $r[0].Id | Should -Be 0
            $r[0].Text | Should -Match 'establecer un fondo'
            $r[-1].Id | Should -Be 1
            $r[-1].Text | Should -Match 'paises perjudicados por el calentamiento'
        }
        It 'el cambio de trozo se lleva al signo que tiene al lado' {
            $ids = [int[]]@(0, 0, 0, 1, 1, 1, 1, 1)
            Repair-AlignIds -Ids $ids -Words @('fueron', 'los', 'primeros', 'que', 'aprendieron', 'a', 'volar.', 'Su')
            ($ids -join ',') | Should -BeExactly '0,0,0,0,0,0,0,1'
            $ids = [int[]]@(0, 0, 1, 1, 1, 1, 1)
            Repair-AlignIds -Ids $ids -Words @('si', 'cuenta', 'o', 'no,', 'pero', 'la', 'mayoria')
            ($ids -join ',') | Should -BeExactly '0,0,0,0,1,1,1'
            $ids = [int[]]@(0, 0, 0, 0, 1, 1)
            Repair-AlignIds -Ids $ids -Words @('son', 'comodos,', 'y', 'muy', 'resistentes', 'hoy')
            ($ids -join ',') | Should -BeExactly '0,0,1,1,1,1'
        }
        It 'una palabra suelta vuelve al trozo que la rodea' {
            $ids = [int[]]@(1, 1, 0, 1, 1)
            Repair-AlignIds -Ids $ids -Words @('en', 'vigesimo', 'lugar', 'del', 'Super')
            ($ids -join ',') | Should -BeExactly '1,1,1,1,1'
        }
        It 'si la traduccion no se parece en nada, no hay correspondencia' {
            $ref = ConvertFrom-AlignHtml -Html '<span id="0">uno dos tres cuatro cinco</span>'
            Get-AlignedPieces -Reference $ref -Translation 'completamente distinta frase inventada aparte' | Should -BeNullOrEmpty
        }
        It 'una frase de un solo trozo no se traduce otra vez' {
            $llamadas = @{ n = 0 }
            $a = Get-SentenceAlignment -Original 'Hola a todos.' -Translation 'Hello everyone.' -Translate { param($h) $llamadas.n++; $h }
            $a | Should -BeNullOrEmpty
            $llamadas.n | Should -Be 0
        }
        It 'da los trozos del original y los de la traduccion' {
            $a = Get-SentenceAlignment -Original 'When the meeting ends, we will send the report.' -Translation 'Cuando termine la reunion, enviaremos el informe.' -Translate {
                param($h) '<span id="0">Cuando termine la reunion,</span> <span id="1">enviaremos el informe.</span>' }
            @($a.Source | ForEach-Object { $_.Id }) | Should -Be @(0, 1)
            @($a.Target | ForEach-Object { $_.Id }) | Should -Be @(0, 1)
            $a.Target[1].Text | Should -BeExactly 'enviaremos el informe.'
        }
        It 'marca el trozo que corresponde a lo que suena, aunque se lea en varios fragmentos' {
            $trozos = @(@{ Text = 'Primer trozo de la frase,'; Id = 1 }, @{ Text = 'segundo trozo de la frase.'; Id = 0 })
            Get-AlignedMark -Lengths @(26, 26) -Current 0 -Within 0.5 -Parts $trozos | Should -Be 1
            Get-AlignedMark -Lengths @(26, 26) -Current 1 -Within 0.5 -Parts $trozos | Should -Be 0
            Get-AlignedMark -Lengths @(52) -Current 0 -Within 0.9 -Parts $trozos | Should -Be 0
            Get-AlignedMark -Lengths @(52) -Current 0 -Parts @() | Should -Be -1
        }
        It 'con etiquetas la orden pide html' {
            (Get-BergamotTranslateData -Text '<span id="0">a</span>' -Source 'es' -Target 'en' -Html).html | Should -BeTrue
        }
    }

    Context 'Get-PairMarkMode (TranslateMarkOther)' {
        It '<Ajuste> con <Fragmentos> fragmento(s) y <Partes> parte(s): <Modo>' -ForEach @(
            @{ Ajuste = 'auto'; Fragmentos = 1; Partes = 1; Modo = 'none' }
            @{ Ajuste = 'auto'; Fragmentos = 1; Partes = 3; Modo = 'none' }
            @{ Ajuste = 'auto'; Fragmentos = 3; Partes = 3; Modo = 'part' }
            @{ Ajuste = 'auto'; Fragmentos = 3; Partes = 1; Modo = 'all' }
            @{ Ajuste = 'always'; Fragmentos = 1; Partes = 2; Modo = 'all' }
            @{ Ajuste = 'always'; Fragmentos = 2; Partes = 2; Modo = 'part' }
            @{ Ajuste = 'never'; Fragmentos = 3; Partes = 3; Modo = 'none' }
            @{ Ajuste = ''; Fragmentos = 2; Partes = 2; Modo = 'part' }
        ) {
            Get-PairMarkMode -Setting $Ajuste -ChunkCount $Fragmentos -SegmentCount $Partes | Should -BeExactly $Modo
        }
    }
    Context 'ConvertTo-ReadingChunks' {
        BeforeAll {
            $plan = (Build-SpeechPlan -Text 'La primera frase es esta. Y esta es la segunda frase del texto.' -Requested 'Spanish').Chunks
        }

        It 'todos los fragmentos van al bloque del panel, con su tipo' {
            $c = @(ConvertTo-ReadingChunks -PlanChunks $plan -Block 3 -Kind 'vineta' -ClosesBlock $true -PauseAfter 0.35)
            $c.Count | Should -Be $plan.Count
            foreach ($x in $c) {
                $x.Block | Should -Be 3
                $x.Kind | Should -Be 'vineta'
                $x.Lang | Should -Be 'es'
            }
        }

        It 'solo el ultimo lleva la pausa, si el trozo cierra el bloque' {
            $c = @(ConvertTo-ReadingChunks -PlanChunks $plan -Block 0 -ClosesBlock $true -PauseAfter 0.35)
            $c[$c.Count - 1].PauseAfter | Should -Be 0.35
            if ($c.Count -gt 1) { $c[0].PauseAfter | Should -Be 0.0 }
            $sin = @(ConvertTo-ReadingChunks -PlanChunks $plan -Block 0 -ClosesBlock $false -PauseAfter 0.35)
            $sin[$sin.Count - 1].PauseAfter | Should -Be 0.0
        }

        It 'no cambia el plan de origen' {
            [void](ConvertTo-ReadingChunks -PlanChunks $plan -Block 9 -ClosesBlock $true -PauseAfter 1.0)
            $plan[0].Block | Should -Be 0
        }

        It 'un plan vacio no da fragmentos' {
            @(ConvertTo-ReadingChunks -PlanChunks @() -Block 0).Count | Should -Be 0
        }
    }

    Context 'Get-PartFirstChunkChars' {
        It 'solo la parte que empieza la lectura tiene el primer fragmento corto' {
            Get-PartFirstChunkChars -StartsReading $true -FirstChunkChars 70 -MaxChunkChars 180 | Should -Be 70
            Get-PartFirstChunkChars -StartsReading $false -FirstChunkChars 70 -MaxChunkChars 180 | Should -Be 180
        }
    }

    Context 'Format-TranslationBadge y Format-VoiceReturnNotice' {
        It 'la etiqueta lleva los dos idiomas' {
            Format-TranslationBadge -Source 'en' -Target 'es' | Should -Be ('EN ' + [char]0x203A + ' ES')
        }

        It 'sin la voz en pausa no hay aviso' {
            (Format-VoiceReturnNotice -VoiceHeld $false -ReturnActive $true -SecondsLeft 300).Text | Should -Be ''
        }

        It 'con la vuelta activada dice los minutos que faltan, redondeados hacia arriba' {
            $a = Format-VoiceReturnNotice -VoiceHeld $true -ReturnActive $true -SecondsLeft 601
            $a.Text | Should -Be 'Voz propia en pausa: vuelve en {0} min'
            $a.Minutes | Should -Be 11
            (Format-VoiceReturnNotice -VoiceHeld $true -ReturnActive $true -SecondsLeft 30).Text | Should -BeLike '*menos de un minuto'
        }

        It 'con la vuelta desactivada solo dice que esta en pausa' {
            (Format-VoiceReturnNotice -VoiceHeld $true -ReturnActive $false).Text | Should -Be 'Voz propia en pausa mientras traduces'
        }
    }
}

Describe 'Medir este equipo' {
    BeforeAll {
        $hy18 = @{} + @(Get-TranslatorCatalog | Where-Object { $_.Id -eq 'hymt2-1.8b' })[0]
        $hy18.FileMiB = 1081
        $hy7 = @{} + @(Get-TranslatorCatalog | Where-Object { $_.Id -eq 'hymt2-7b' })[0]
        $hy7.FileMiB = 4411
        $berg = @{} + @(Get-TranslatorCatalog | Where-Object { $_.Id -eq 'bergamot' })[0]
        $berg.FileMiB = 112

        function New-Registro {
            # Una sesion del lector con tres lecturas normales con la voz
            # propia, una con Piper, una traduccion y una con audio guardado.
            return @(
                '2026-11-27 08:00:00  Inicio. Temporales eliminados: 0'
                '2026-11-27 08:01:00  Lectura 1: 3 fragmentos, 0.0 s de pausas, idioma es, 0 con audio guardado'
                '2026-11-27 08:01:03  Espera de audio: lectura 1, fragmento 1 de 3, 3.00 s (arranque), motor qwen, grupo de 2'
                '2026-11-27 08:02:00  Lectura 2: 3 fragmentos, 0.0 s de pausas, idioma es, 0 con audio guardado'
                '2026-11-27 08:02:03  Espera de audio: lectura 2, fragmento 1 de 3, 2.00 s (arranque), motor qwen, grupo de 2'
                '2026-11-27 08:03:00  Lectura 3: 3 fragmentos, 0.0 s de pausas, idioma es, 0 con audio guardado'
                '2026-11-27 08:03:04  Espera de audio: lectura 3, fragmento 1 de 3, 4.00 s (arranque), motor qwen, grupo de 2'
                '2026-11-27 08:04:00  Lectura 4: 2 fragmentos, 0.0 s de pausas, idioma en, 3 con audio guardado'
                '2026-11-27 08:04:00  Espera de audio: lectura 4, fragmento 1 de 2, 0.05 s (arranque), motor guardado, grupo de -'
                '2026-11-27 08:05:00  Traduccion 1: pedida, 260 caracteres.'
                '2026-11-27 08:05:09  Espera de audio: lectura 5, fragmento 1 de 6, 9.00 s (arranque), motor qwen, grupo de 1'
            )
        }
    }

    It 'Get-Median con un numero par e impar de valores' {
        Get-Median -Values @(3, 1, 2) | Should -Be 2
        Get-Median -Values @(4, 1, 2, 3) | Should -Be 2.5
        Get-Median -Values @() | Should -BeNullOrEmpty
    }

    It 'el primer sonido de la voz propia es la mediana de las lecturas normales' {
        $v = Get-VoiceFirstSoundFromLog -Lines (New-Registro)
        $v.qwen.Seconds | Should -Be 3.0
        $v.qwen.Samples | Should -Be 3
        $v.qwen.Source | Should -Be 'registro'
    }

    It 'no cuentan las traducciones, lo guardado ni otra sesion del lector' {
        $lineas = @(New-Registro) + @(
            '2026-11-27 09:00:00  Inicio. Temporales eliminados: 0'
            '2026-11-27 09:00:09  Espera de audio: lectura 1, fragmento 1 de 3, 9.00 s (arranque), motor qwen, grupo de 2'
        )
        (Get-VoiceFirstSoundFromLog -Lines $lineas).qwen.Seconds | Should -Be 3.0
    }

    It 'con pocas lecturas usa la cifra del ADR' {
        $v = Get-VoiceFirstSoundFromLog -Lines (New-Registro)
        $v.piper.Source | Should -Be 'adr'
        $v.piper.Seconds | Should -Be 0.5
        (Get-VoiceFirstSoundFromLog -Lines @()).qwen.Seconds | Should -Be 3.1
    }

    It 'solo cuentan las ultimas lecturas' {
        $lineas = New-Object System.Collections.Generic.List[string]
        [void]$lineas.Add('2026-11-27 08:00:00  Inicio.')
        for ($i = 1; $i -le 30; $i++) {
            $s = $(if ($i -le 10) { '9.00' } else { '2.00' })
            [void]$lineas.Add(('2026-11-27 08:00:00  Lectura {0}: 1 fragmentos' -f $i))
            [void]$lineas.Add(('2026-11-27 08:00:01  Espera de audio: lectura {0}, fragmento 1 de 1, {1} s (arranque), motor piper, grupo de 1' -f $i, $s))
        }
        $v = Get-VoiceFirstSoundFromLog -Lines $lineas.ToArray() -Last 20
        $v.piper.Seconds | Should -Be 2.0
        $v.piper.Samples | Should -Be 20
    }

    It 'la voz cuenta con la cifra de referencia del ADR' {
        $r = Get-ReferenceVoiceFirstSound
        $r.qwen.Seconds | Should -Be 3.1
        $r.piper.Seconds | Should -Be 0.5
        $r.qwen.Source | Should -Be 'referencia'
    }

    It 'lo que tarda la voz en el uso diario queda como dato, sin contar en la nota' {
        $diario = @{ qwen = @{ Seconds = 7.05; Samples = 20; Source = 'registro' }; piper = @{ Seconds = 0.5; Samples = 0; Source = 'adr' } }
        $medido = @(@{ Translator = $hy18; Where = 'cpu'; Seconds = 0.59 })
        $p = New-DeviceProfile -Measured $medido -VoiceFirstSound (Get-ReferenceVoiceFirstSound) -ObservedVoice $diario -QwenAvailable $true
        $p.combinaciones['qwen+hymt2-1.8b@cpu'].primer_sonido_s | Should -Be 3.69
        $p.voz.qwen.primer_sonido_s | Should -Be 3.1
        $p.voz.qwen.uso_diario_s | Should -Be 7.05
        $p.voz.qwen.uso_diario_muestras | Should -Be 20
    }

    It 'el perfil suma la voz y el traductor, y lleva el freno del ADR' {
        $voz = @{ qwen = @{ Seconds = 3.0; Samples = 5; Source = 'registro' }; piper = @{ Seconds = 0.4; Samples = 0; Source = 'adr' } }
        $medido = @(
            @{ Translator = $hy18; Where = 'cpu'; Seconds = 0.86 }
            @{ Translator = $berg; Where = 'cpu'; Seconds = 0.004 }
        )
        $p = New-DeviceProfile -Measured $medido -VoiceFirstSound $voz -QwenAvailable $true -Now ([DateTime]'2026-11-27T21:00:00')
        $p.version | Should -Be 1
        $p.fecha | Should -Be '2026-11-27 21:00'
        $p.combinaciones.Keys | Should -Be @('qwen+hymt2-1.8b@cpu', 'qwen+bergamot@cpu')
        $c = $p.combinaciones['qwen+hymt2-1.8b@cpu']
        $c.primer_sonido_s | Should -Be 3.86
        $c.freno_voz | Should -Be 0.04
        $c.fuente_freno | Should -Be 'adr'
        $p.combinaciones['qwen+bergamot@cpu'].traductor_s | Should -Be 0.004
        $p.voz.qwen.Contains('uso_diario_s') | Should -BeFalse
    }

    It 'con voz propia, Piper solo con el traductor en la tarjeta; sin ella, todo con Piper' {
        $voz = @{ qwen = @{ Seconds = 3.0 }; piper = @{ Seconds = 0.4 } }
        $medido = @(@{ Translator = $hy7; Where = 'gpu'; Seconds = 0.5 }, @{ Translator = $hy18; Where = 'cpu'; Seconds = 1.0 })
        $con = New-DeviceProfile -Measured $medido -VoiceFirstSound $voz -QwenAvailable $true
        $con.combinaciones.Keys | Should -Contain 'piper+hymt2-7b@gpu'
        $con.combinaciones.Keys | Should -Not -Contain 'piper+hymt2-1.8b@cpu'
        $sin = New-DeviceProfile -Measured $medido -VoiceFirstSound $voz -QwenAvailable $false
        $sin.combinaciones.Keys | Should -Be @('piper+hymt2-7b@gpu', 'piper+hymt2-1.8b@cpu')
    }

    It 'Select-TranslationCombo lee el perfil escrito en JSON' {
        $voz = @{ qwen = @{ Seconds = 3.0 }; piper = @{ Seconds = 0.4 } }
        $medido = @(@{ Translator = $hy18; Where = 'cpu'; Seconds = 9.0 }, @{ Translator = $berg; Where = 'cpu'; Seconds = 0.3 })
        $json = New-DeviceProfile -Measured $medido -VoiceFirstSound $voz -QwenAvailable $true | ConvertTo-Json -Depth 6
        $perfil = $json | ConvertFrom-Json
        $equipo = @{ RamAvailableMiB = 6000; GpuFreeMiB = 2867; GpuBusy = $false; PhysicalCores = 16 }
        $r = Select-TranslationCombo -Translators @($berg, $hy18) -Device $equipo -Voice (New-VoiceState -Available $true -Loaded $true) -Options @{} -Perfil $perfil
        $r.Combo.Id | Should -Be 'qwen+bergamot@cpu'
        $r.Combo.Metrics.Source | Should -Be 'perfil'
    }
}

Describe 'Explicar en esta frase' {
    It 'dos preguntas: la traduccion y la explicacion, en el idioma de destino' {
        $p = @(Get-WordExplainRequests -Word 'bank' -Sentence 'The bank of the river   was covered.' -Target 'es')
        $p.Count | Should -Be 2
        $p[0].Kind | Should -Be 'Translation'
        $p[0].Content | Should -BeLike '*"The bank of the river was covered."*'
        $p[0].Content | Should -BeLike '*Spanish translation of the word "bank"*'
        $p[1].Kind | Should -Be 'Explanation'
        $p[1].Content | Should -BeLike 'Explain in Spanish*'
        $p[1].MaxTokens | Should -BeGreaterThan $p[0].MaxTokens
    }

    It 'hacia el ingles, y sin comillas dobles que rompan la pregunta' {
        $p = @(Get-WordExplainRequests -Word 'orilla' -Sentence 'Dijo "hola" en la orilla.' -Target 'en')
        $p[1].Content | Should -BeLike 'Explain in English*'
        $p[0].Content | Should -BeLike "*Dijo 'hola' en la orilla.*"
    }

    It 'la respuesta corta queda limpia: <Entrada>' -ForEach @(
        @{ Entrada = 'orilla'; Esperada = 'orilla' }
        @{ Entrada = '"orilla".'; Esperada = 'orilla' }
        @{ Entrada = "proyecto de ley`nmas texto"; Esperada = 'proyecto de ley' }
        @{ Entrada = '  Banco  '; Esperada = 'Banco' }
    ) {
        Format-ModelWordAnswer -Text $Entrada | Should -Be $Esperada
    }
}

Describe 'El modo subtitulos no espera al traductor' {
    It 'avisa el comienzo antes de abrir el traductor solo si se lee el original' {
        Test-EarlyTranslationStart -Source 'en' -Target 'es' -Subtitles $true | Should -BeTrue
        Test-EarlyTranslationStart -Source 'es' -Target 'en' -Subtitles $true | Should -BeTrue
        Test-EarlyTranslationStart -Source 'en' -Target 'es' -Subtitles $false | Should -BeFalse
        Test-EarlyTranslationStart -Source 'fr' -Target 'es' -Subtitles $true | Should -BeFalse
    }

    It 'el hilo manda el comienzo antes de Use-Combo, una sola vez, y el lector le pasa el modo' {
        $d = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\read_aloud_daemon.ps1'), [Text.Encoding]::UTF8)
        $f = [regex]::Match($d, '(?s)function Invoke-TranslateJob \{.*?\n    \}').Value
        $f.IndexOf("if (`$temprano) {") | Should -BeLessThan $f.IndexOf('Use-Combo -Combo $combo')
        $f | Should -Match "if \(-not \`$temprano\) \{\s+Send-TranslateEvent @\{ Kind = 'start'"
        $f | Should -Match 'Split-TranslationParts -Text \$texto -Sentences'
        $d | Should -Match "Kind = 'translate'; Id = \`$id; Text = \`$Text; Options = @\{\}; LogText = \`$false; Subtitles = \(Test-SubtitlesMode -Settings \`$settings\)"
    }
}

Describe 'La marca exacta en el panel (1.6.0)' {
    BeforeAll {
        Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
        $ruta = Join-Path $PSScriptRoot '..\read_aloud_daemon.ps1'
        $errores = $null
        $ast = [Management.Automation.Language.Parser]::ParseFile((Resolve-Path $ruta).Path, [ref]$null, [ref]$errores)
        foreach ($nombre in 'Set-PairSecondary', 'Add-TranslationAlignment', 'Update-PairHighlight',
                              'Add-TranslationPart', 'Join-PairTranslation', 'Set-PairTranslation') {
            $f = $ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $nombre }, $true)
            Invoke-Expression $f.Extent.Text
        }
        $script:colores = @{ Leido = [Windows.Media.Brushes]::Gray; Encendido = [Windows.Media.Brushes]::Orange }
        $script:settings = @{ TranslateMarkOther = 'auto' }
        $script:wordMark = @{ Chunk = -1; Word = -1 }
        $script:runs = New-Object System.Collections.Generic.List[object]

        function New-Escena {
            # Una frase de una traduccion que se lee en dos fragmentos, con su
            # texto pequeno debajo.
            param([string]$Arriba1, [string]$Arriba2, [string]$Abajo, [bool]$Subtitulos = $false)
            $par = @{ Block = 0; PartFirst = 0; PartLast = 0; AlignmentCount = 1; Second = (New-Object Windows.Documents.Paragraph); SecondRuns = $null; SecondText = ''; PrimaryParts = $null; Mark = $null; ChunkFrom = 0; ChunkTo = 1 }
            Set-PairSecondary -Par $par -Text $Abajo
            $pares = New-Object System.Collections.Generic.List[object]
            [void]$pares.Add($par)
            $script:state = @{ HighlightIndex = 0; Chunks = @(@{ Display = $Arriba1 }, @{ Display = $Arriba2 })
                               Translation = @{ Id = 71; Pairs = $pares; FirstPair = @{ 0 = 0 }; ReadOriginal = $Subtitulos } }
            return $par
        }
        function Get-Encendido {
            param([hashtable]$Par)
            return (@($Par.SecondRuns | Where-Object { $_.Run.Foreground -eq $colores.Encendido } | ForEach-Object { $_.Run.Text }) -join ' | ')
        }
        $script:alineado = @{
            Source = @(@{ Text = 'When the meeting ends,'; Id = 0 }, @{ Text = 'we will send the report.'; Id = 1 })
            # La traduccion dice primero lo segundo.
            Target = @(@{ Text = 'Enviaremos el informe'; Id = 1 }, @{ Text = 'cuando termine la reunion.'; Id = 0 })
        }
    }

    It 'conserva las dos frases de origen al unir subtitulos y resalta la parte activa' {
        function Update-Highlight { param([switch]$Force) }
        $doc = New-Object Windows.Documents.FlowDocument
        $ui = @{ TextView = @{ Document = $doc } }
        $items = New-Object System.Collections.Generic.List[object]
        foreach ($i in 0,1) {
            $item = @{ Main=(New-Object Windows.Documents.Paragraph); Second=(New-Object Windows.Documents.Paragraph)
                       Block=0; ChunkFrom=$i; ChunkTo=$i; Mark=$null }
            $doc.Blocks.Add($item.Main)
            $doc.Blocks.Add($item.Second)
            Set-PairSecondary -Par $item -Text '...'
            [void]$items.Add($item)
        }
        $script:state = @{ HighlightIndex=0; Chunks=@(@{Display='When the meeting ends.'},@{Display='We will send the report.'})
            Translation=@{Id=72;Pairs=$items;FirstPair=@{0=0};ReadOriginal=$true;ByBlock=@{}} }
        $eventData = @{Id=72; Block=0; SentenceFrom=0; SentenceTo=1; Closes=$true
            Text='Enviaremos el informe cuando termine la reunion.'}
        Add-TranslationPart -Evento $eventData
        $items[0].ChunkTo | Should -Be 1
        $doc.Blocks.Count | Should -Be 3
        $items[1].Second | Should -BeNullOrEmpty
        $eventData.Pairs = @($alineado)
        Add-TranslationAlignment -Evento $eventData
        Get-Encendido -Par $items[0] | Should -BeExactly 'cuando termine la reunion.'
        Update-PairHighlight -Current 1
        Get-Encendido -Par $items[0] | Should -BeExactly 'Enviaremos el informe'
        Add-TranslationPart -Evento $eventData
        $state.Translation.ByBlock[0] | Should -BeExactly $eventData.Text
        $doc.Blocks.Count | Should -Be 3
    }

    It 'al leer la traduccion, enciende el trozo del original que corresponde aunque cambie el orden' {
        $par = New-Escena -Arriba1 'Enviaremos el informe' -Arriba2 'cuando termine la reunion.' -Abajo 'When the meeting ends, we will send the report.'
        Add-TranslationAlignment -Evento @{ Id = 71; Block = 0; SentenceFrom = 0; SentenceTo = 0; Pairs = @($alineado) }
        Get-Encendido -Par $par | Should -BeExactly 'we will send the report.'
        Update-PairHighlight -Current 1
        Get-Encendido -Par $par | Should -BeExactly 'When the meeting ends,'
        $par.SecondText | Should -BeExactly 'When the meeting ends, we will send the report.'
    }

    It 'en el modo subtitulos, enciende la traduccion de lo que suena del original' {
        $par = New-Escena -Arriba1 'When the meeting ends,' -Arriba2 'we will send the report.' -Abajo 'Enviaremos el informe cuando termine la reunion.' -Subtitulos $true
        Add-TranslationAlignment -Evento @{ Id = 71; Block = 0; SentenceFrom = 0; SentenceTo = 0; Pairs = @($alineado) }
        Get-Encendido -Par $par | Should -BeExactly 'cuando termine la reunion.'
        Update-PairHighlight -Current 1
        Get-Encendido -Par $par | Should -BeExactly 'Enviaremos el informe'
    }

    It 'sin correspondencia marca por proporcion, como antes' {
        $par = New-Escena -Arriba1 'Primera mitad de la frase traducida,' -Arriba2 'segunda mitad de la frase traducida.' -Abajo 'First half of the original sentence, second half of the original sentence.'
        Update-PairHighlight -Current 1
        Get-Encendido -Par $par | Should -BeExactly 'second half of the original sentence.'
        $par.PrimaryParts | Should -BeNullOrEmpty
    }

    It 'una frase sin correspondencia en la lista se deja como estaba' {
        $par = New-Escena -Arriba1 'a' -Arriba2 'b' -Abajo 'uno dos tres.'
        Add-TranslationAlignment -Evento @{ Id = 71; Block = 0; SentenceFrom = 0; SentenceTo = 0; Pairs = @($null) }
        $par.PrimaryParts | Should -BeNullOrEmpty
        @($par.SecondRuns).Count | Should -Be 1
    }
}

Describe '"play" de un audio no es jugar (Repair-PlaySense, 1.6.1)' {
    # Las traducciones son las que dio Bergamot el 15 dic de 2026.
    It '<En>' -ForEach @(
        @{ En = 'The first sentence plays right away.'; Es = 'La primera frase se juega de inmediato.'; Bien = 'La primera frase se reproduce de inmediato.' }
        @{ En = 'The reader plays each sentence in order.'; Es = 'El lector juega cada frase en orden.'; Bien = 'El lector reproduce cada frase en orden.' }
        @{ En = 'The app is playing a podcast.'; Es = 'La aplicación está jugando un podcast.'; Bien = 'La aplicación está reproduciendo un podcast.' }
        @{ En = 'He played the message twice.'; Es = 'Él tocó el mensaje dos veces.'; Bien = 'Él reprodujo el mensaje dos veces.' }
        @{ En = 'Play the next sentence.'; Es = 'Juega la siguiente frase.'; Bien = 'Reproduce la siguiente frase.' }
        @{ En = 'You can play each word separately.'; Es = 'Puedes jugar cada palabra por separado.'; Bien = 'Puedes reproducir cada palabra por separado.' }
        @{ En = 'Click a sentence to play it.'; Es = 'Haga clic en una frase para jugarla.'; Bien = 'Haga clic en una frase para reproducirla.' }
        @{ En = 'The recordings were played in court.'; Es = 'Las grabaciones se tocaban en la corte.'; Bien = 'Las grabaciones se reproducían en la corte.' }
        @{ En = 'Select a word and the app plays it. The word plays twice.'; Es = 'Selecciona una palabra y la app la reproduce. La palabra se juega dos veces.'; Bien = 'Selecciona una palabra y la app la reproduce. La palabra se reproduce dos veces.' }
    ) {
        Repair-PlaySense -Source $En -Translation $Es | Should -BeExactly $Bien
    }

    It 'lo que suena se reproduce, no reproduce: <En>' -ForEach @(
        @{ En = 'The message is playing now.'; Es = 'El mensaje está jugando ahora.'; Bien = 'El mensaje se está reproduciendo ahora.' }
        @{ En = 'The sentence that is playing is highlighted.'; Es = 'La frase que está jugando se resalta.'; Bien = 'La frase que se está reproduciendo se resalta.' }
        @{ En = 'The words play one by one.'; Es = 'Las palabras juegan uno por uno.'; Bien = 'Las palabras se reproducen uno por uno.' }
    ) {
        Repair-PlaySense -Source $En -Translation $Es | Should -BeExactly $Bien
    }

    It 'jugar y tocar de verdad quedan igual: <En>' -ForEach @(
        @{ En = 'The children play in the park.'; Es = 'Los niños juegan en el parque.' }
        @{ En = 'They play a word game in class.'; Es = 'Juegan un juego de palabras en clase.' }
        @{ En = 'She played the violin in the recording.'; Es = 'Tocó el violín en la grabación.' }
        @{ En = 'Sound plays a key part in the film.'; Es = 'El sonido juega un papel clave en la película.' }
        @{ En = 'The children in the video play with a ball.'; Es = 'Los niños del video juegan con una pelota.' }
        @{ En = 'The audio team plays cards at lunch.'; Es = 'El equipo de audio juega a las cartas en el almuerzo.' }
        @{ En = 'The message says that the team plays on Monday.'; Es = 'El mensaje dice que el equipo juega el lunes.' }
        @{ En = 'They play each sentence as a song on the piano.'; Es = 'Tocan cada frase como una canción en el piano.' }
        @{ En = 'The orchestra plays the first track.'; Es = 'La orquesta toca la primera pista.' }
        @{ En = 'The song played on the radio.'; Es = 'La canción se tocó en la radio.' }
    ) {
        Repair-PlaySense -Source $En -Translation $Es | Should -BeExactly $Es
    }

    It 'no toca otro verbo de la frase' {
        $es = 'Toca la pantalla y el audio se reproduce.'
        Repair-PlaySense -Source 'Touch the screen and the audio plays.' -Translation $es | Should -BeExactly $es
        $es = 'Le toca leer cuando el audio se reproduce.'
        Repair-PlaySense -Source 'She has to read when the audio plays.' -Translation $es | Should -BeExactly $es
    }

    It 'con un "play" de cada clase, la traduccion queda como llego' {
        $es = 'Los niños juegan. El audio se juega.'
        Repair-PlaySense -Source 'The children play. The audio plays.' -Translation $es | Should -BeExactly $es
    }

    It 'sin "play" no mira nada' {
        Repair-PlaySense -Source 'Touch the text.' -Translation 'Toca el texto.' | Should -BeExactly 'Toca el texto.'
    }

    It 'vale con las etiquetas de la marca, y las deja en su sitio' {
        $r = Repair-PlaySense -Source '<span id="0">The message is playing now,</span> <span id="1">so wait.</span>' -Translation '<span id="0">El mensaje está jugando ahora,</span> <span id="1">así que espera.</span>'
        $r | Should -BeExactly '<span id="0">El mensaje se está reproduciendo ahora,</span> <span id="1">así que espera.</span>'
    }
}

Describe 'Una tabla se traduce celda por celda' {
    It 'cada celda es una parte, con Bergamot y con un modelo de lenguaje' -ForEach @(@{ S = $true }, @{ S = $false }) {
        $r = Split-TranslationParts -Text "Choose one plan.`nPlan`tPrice`tBest for`n| Basic | 15 dollars. Monthly. |" -Sentences:$S
        @($r.Parts | ForEach-Object { $_.Text }) | Should -Be @('Choose one plan.', 'Plan', 'Price', 'Best for', 'Basic', '15 dollars.', 'Monthly.')
        @($r.Parts | Where-Object { $_.Closes }).Count | Should -Be 3
    }
}
