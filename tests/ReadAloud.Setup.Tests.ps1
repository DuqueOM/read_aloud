#
# ReadAloud.Setup.Tests.ps1
# La instalacion sin consola: el archivo de avance que escribe setup.ps1
# (lib\ReadAloud.Setup.ps1), la descarga que cuenta lo bajado, y la pagina de
# avance del asistente de Inno Setup que lo lee.

BeforeAll {
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Setup.ps1')

    function Read-Progress {
        # El archivo de avance como tabla clave -> valor.
        param([string]$Path)
        $t = @{}
        foreach ($l in [IO.File]::ReadAllLines($Path)) {
            $i = $l.IndexOf('=')
            if ($i -gt 0) { $t[$l.Substring(0, $i)] = $l.Substring($i + 1) }
        }
        return $t
    }
}

Describe 'ConvertTo-AsciiText' {
    It 'quita las tildes y la enie, y los saltos de linea' {
        ConvertTo-AsciiText ('Conexi' + [char]0xF3 + 'n rechazada' + "`r`n" + 'en el a' + [char]0xF1 + 'o') | Should -Be 'Conexion rechazada en el ano'
    }

    It 'lo que no tiene equivalente queda como ?' {
        ConvertTo-AsciiText ('5 ' + [char]0x20AC) | Should -Be '5 ?'
    }

    It 'vacio da vacio' {
        ConvertTo-AsciiText '' | Should -Be ''
    }
}

Describe 'Get-SetupStepPlan' {
    It 'setup.ps1 pide el permiso de Visual C++ antes de bajar nada mas' {
        $t = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\setup.ps1'), [Text.Encoding]::UTF8)
        $t.IndexOf("' 'vcredist'") | Should -BeGreaterThan 0
        $t.IndexOf("' 'vcredist'") | Should -BeLessThan $t.IndexOf("Write-Step 'Motor Piper' 'motor'")
    }

    It 'por defecto: el motor, las dos voces, la prueba, la traduccion basica y el diccionario' {
        Get-SetupStepPlan | Should -Be @('vcredist', 'motor', 'voz_es', 'voz_en', 'prueba', 'trad_basica', 'diccionario', 'indice')
    }

    It 'con la alta y el 7B, sus pasos; sin ingles, sin la voz inglesa' {
        $p = Get-SetupStepPlan -English $false -TranslationHigh $true -Translation7B $true
        $p | Should -Not -Contain 'voz_en'
        $p | Should -Contain 'trad_alta'
        $p | Should -Contain 'trad_7b'
    }

    It 'solo el diccionario' {
        Get-SetupStepPlan -Engine $false -Translation $false | Should -Be @('diccionario', 'indice')
    }

    It 'con -Languages, la voz de cada idioma en su orden, el espanol siempre (ADR 0018)' {
        Get-SetupStepPlan -Languages @('es', 'en', 'fr') -Translation $false -Dictionary $false | Should -Be @('vcredist', 'motor', 'voz_es', 'voz_en', 'voz_fr', 'prueba')
        Get-SetupStepPlan -Languages @('fr') -Translation $false -Dictionary $false | Should -Be @('vcredist', 'motor', 'voz_es', 'voz_fr', 'prueba')
        Get-SetupStepPlan -Languages @('es', 'fr', 'fr') -Translation $false -Dictionary $false | Should -Be @('vcredist', 'motor', 'voz_es', 'voz_fr', 'prueba')
    }
}

Describe 'El archivo de avance' {
    BeforeEach {
        $script:ruta = Join-Path $TestDrive ('avance_' + [guid]::NewGuid().ToString('n') + '.txt')
    }

    It 'sin ruta no se escribe nada y las funciones no fallan' {
        $a = New-SetupProgress -Path '' -Plan @('motor')
        $a | Should -BeNullOrEmpty
        { Set-SetupProgressStep -Progress $a -Step 'motor'; Set-SetupProgressBytes -Progress $a -Done 1 -Total 2; Complete-SetupProgress -Progress $a -Code 0 } | Should -Not -Throw
    }

    It 'al empezar dice trabajando, el paso inicio y cuantos pasos hay' {
        [void](New-SetupProgress -Path $script:ruta -Plan @('motor', 'voz_es'))
        $t = Read-Progress $script:ruta
        $t.estado | Should -Be 'trabajando'
        $t.paso | Should -Be 'inicio'
        $t.pasos | Should -Be '2'
    }

    It 'cada paso dice su numero; un paso que no estaba entra despues del que va' {
        $a = New-SetupProgress -Path $script:ruta -Plan @('motor', 'voz_es', 'prueba', 'diccionario')
        Set-SetupProgressStep -Progress $a -Step 'prueba'
        (Read-Progress $script:ruta).numero | Should -Be '3'
        Set-SetupProgressStep -Progress $a -Step 'voz_rapida' -Detail 'en_US-lessac-medium'
        $t = Read-Progress $script:ruta
        $t.paso | Should -Be 'voz_rapida'
        $t.numero | Should -Be '4'
        $t.pasos | Should -Be '5'
        $t.detalle | Should -Be 'en_US-lessac-medium'
        Set-SetupProgressStep -Progress $a -Step 'diccionario'
        (Read-Progress $script:ruta).numero | Should -Be '5'
    }

    It 'lo bajado va en KiB y en MB con punto, y se escribe como mucho cada cuarto de segundo' {
        $a = New-SetupProgress -Path $script:ruta -Plan @('voz_en')
        Set-SetupProgressStep -Progress $a -Step 'voz_en' -Detail 'en_US-lessac-high.onnx'
        Set-SetupProgressBytes -Progress $a -Done (45 * 1MB + 200KB) -Total (108 * 1MB + 700KB) -Force
        $t = Read-Progress $script:ruta
        $t.bajado_kb | Should -Be ([string](45 * 1024 + 200))
        $t.total_kb | Should -Be ([string](108 * 1024 + 700))
        $t.bajado_mb | Should -Be '45.2'
        $t.total_mb | Should -Be '108.7'
        # Enseguida otra vez, sin -Force: no se escribe.
        Set-SetupProgressBytes -Progress $a -Done (50 * 1MB) -Total (108 * 1MB + 700KB)
        (Read-Progress $script:ruta).bajado_mb | Should -Be '45.2'
    }

    It 'un paso nuevo empieza sin bytes' {
        $a = New-SetupProgress -Path $script:ruta -Plan @('voz_es', 'voz_en')
        Set-SetupProgressBytes -Progress $a -Done 5MB -Total 10MB -Force
        Set-SetupProgressStep -Progress $a -Step 'voz_en'
        (Read-Progress $script:ruta).total_kb | Should -Be '0'
    }

    It 'al terminar dice fin, el codigo y el motivo en ASCII' {
        $a = New-SetupProgress -Path $script:ruta -Plan @('motor')
        Complete-SetupProgress -Progress $a -Code 1 -ErrorText ('No pude descargar piper: conexi' + [char]0xF3 + 'n cerrada')
        $t = Read-Progress $script:ruta
        $t.estado | Should -Be 'fin'
        $t.codigo | Should -Be '1'
        $t.error | Should -Be 'No pude descargar piper: conexion cerrada'
    }

    It 'el archivo es ASCII, sin BOM, y no deja el .part' {
        $a = New-SetupProgress -Path $script:ruta -Plan @('motor')
        Set-SetupProgressStep -Progress $a -Step 'motor' -Detail ('se' + [char]0xF1 + 'al')
        $bytes = [IO.File]::ReadAllBytes($script:ruta)
        @($bytes | Where-Object { $_ -gt 127 }).Count | Should -Be 0
        Test-Path -LiteralPath ($script:ruta + '.part') | Should -BeFalse
    }

    It 'si el archivo esta abierto por otro (Inno leyendolo), no falla: lo deja para la vez siguiente' {
        $a = New-SetupProgress -Path $script:ruta -Plan @('motor', 'voz_es')
        $abierto = [IO.File]::Open($script:ruta, 'Open', 'Read', 'None')
        try {
            { Set-SetupProgressStep -Progress $a -Step 'voz_es' } | Should -Not -Throw
        } finally {
            $abierto.Dispose()
        }
        Set-SetupProgressStep -Progress $a -Step 'voz_es'
        (Read-Progress $script:ruta).paso | Should -Be 'voz_es'
    }
}

Describe 'Save-UrlToFile' {
    It 'baja el archivo entero y cuenta lo bajado' {
        $origen = Join-Path $TestDrive 'origen.bin'
        $datos = New-Object byte[] (600KB + 17)
        (New-Object Random 7).NextBytes($datos)
        [IO.File]::WriteAllBytes($origen, $datos)
        $destino = Join-Path $TestDrive 'destino.bin'
        $script:avisos = New-Object System.Collections.Generic.List[object]
        $n = Save-UrlToFile -Url ([Uri]$origen).AbsoluteUri -Path $destino -OnProgress { param($hecho, $total) $script:avisos.Add(@($hecho, $total)) }
        $n | Should -Be $datos.Length
        (Get-FileHash -LiteralPath $destino).Hash | Should -Be (Get-FileHash -LiteralPath $origen).Hash
        $script:avisos.Count | Should -BeGreaterThan 2
        $script:avisos[0][0] | Should -Be 0
        $script:avisos[$script:avisos.Count - 1][0] | Should -Be $datos.Length
        $script:avisos[$script:avisos.Count - 1][1] | Should -Be $datos.Length
    }

    It 'una direccion que no existe lanza el error' {
        { Save-UrlToFile -Url ([Uri](Join-Path $TestDrive 'no_existe.bin')).AbsoluteUri -Path (Join-Path $TestDrive 'x.bin') } | Should -Throw
    }
}

Describe 'setup.ps1 y el avance' {
    BeforeAll {
        $script:setupA = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\setup.ps1') -Raw
        $script:issA = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\instalador\read_aloud.iss'), [Text.Encoding]::UTF8)
        $codigos = New-Object System.Collections.Generic.List[string]
        foreach ($m in [regex]::Matches($script:setupA, "Write-Step '[^']*' '([a-z0-9_]+)'")) { $codigos.Add($m.Groups[1].Value) }
        foreach ($m in [regex]::Matches($script:setupA, "Set-SetupProgressStep -Progress \`$script:avance -Step '([a-z0-9_]+)'")) { $codigos.Add($m.Groups[1].Value) }
        foreach ($c in (Get-SetupStepPlan -TranslationHigh $true -Translation7B $true)) { $codigos.Add($c) }
        $script:codigos = @($codigos | Sort-Object -Unique)
    }

    It 'tiene -ProgressFile y carga lib\ReadAloud.Setup.ps1' {
        $script:setupA | Should -Match '\[string\]\$ProgressFile'
        $script:setupA | Should -Match "lib\\ReadAloud\.Setup\.ps1"
        $script:setupA | Should -Match 'New-SetupProgress -Path \$ProgressFile'
    }

    It 'baja con Save-UrlToFile, que cuenta lo bajado, y ya no con WebClient' {
        $f = [regex]::Match($script:setupA, '(?s)function Get-RemoteFile \{.*?\n\}').Value
        $f | Should -Match 'Save-UrlToFile'
        $f | Should -Match 'Set-SetupProgressBytes'
        $f | Should -Not -Match 'Net\.WebClient'
    }

    It 'al final deja el codigo y el motivo en el archivo de avance, antes de salir' {
        $script:setupA | Should -Match 'Complete-SetupProgress -Progress \$script:avance -Code \$exitCode'
        $script:setupA.IndexOf('Complete-SetupProgress') | Should -BeLessThan $script:setupA.LastIndexOf('exit $exitCode')
    }

    It 'cada paso tiene su texto en el asistente, en espanol y en ingles' {
        $script:codigos.Count | Should -BeGreaterThan 8
        foreach ($c in $script:codigos) {
            $script:issA | Should -Match ("(?m)^es\.Step_$c=.+") -Because $c
            $script:issA | Should -Match ("(?m)^en\.Step_$c=.+") -Because $c
        }
    }
}

Describe 'El asistente corre setup.ps1 sin consola, con su pagina de avance' {
    BeforeAll {
        $script:issB = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\instalador\read_aloud.iss'), [Text.Encoding]::UTF8)
        $script:pasoB = [regex]::Match($script:issB, '(?s)procedure CurStepChanged.*?\r?\nend;').Value
        $script:ejecutar = [regex]::Match($script:issB, '(?s)function EjecutarConAvance.*?\r?\nend;').Value
    }

    It 'setup.ps1 va por EjecutarConAvance, con -ProgressFile y sin -PauseOnError' {
        $script:pasoB | Should -Match "EjecutarConAvance\('-NoProfile -ExecutionPolicy Bypass -File ""' \+ ExpandConstant\('\{app\}\\setup\.ps1'\)"
        $script:pasoB | Should -Match '-ProgressFile'
        $script:pasoB | Should -Not -Match 'PauseOnError'
        $script:pasoB | Should -Not -Match 'SW_SHOWNORMAL'
    }

    It 'lo corre oculto, sin esperar, y lee el codigo que deja cmd al terminar' {
        $script:ejecutar | Should -Match 'SW_HIDE, ewNoWait'
        $script:ejecutar | Should -Match 'call echo %\^ERRORLEVEL%>'
        $script:ejecutar | Should -Match 'while not FileExists\(ArchivoCodigo\) do'
        $script:ejecutar | Should -Match 'Sleep\(250\)'
        $script:ejecutar | Should -Match 'Pagina\.Hide'
    }

    It 'la pagina dice que no hace falta hacer nada, el paso, lo bajado y el tiempo, en los dos idiomas' {
        foreach ($idioma in 'es', 'en') {
            foreach ($m in 'ProgressTitle', 'ProgressSubtitle', 'StepOf', 'Downloaded', 'Elapsed', 'StepMeasure', 'FailReason') {
                $script:issB | Should -Match ("(?m)^$idioma\.$m=.+") -Because "$idioma.$m"
            }
        }
        $script:issB | Should -Match '(?m)^es\.ProgressSubtitle=No hace falta hacer nada; puede tardar varios minutos\.'
    }

    It 'si falla, el aviso dice como seguir y el motivo' {
        $script:pasoB | Should -Match "SuppressibleMsgBox\(AvisoDeVoces\("
        $aviso = [regex]::Match($script:issB, '(?s)function AvisoDeVoces.*?\r?\nend;').Value
        $aviso | Should -Match "ConMotivo\(CustomMessage\('VoicesFailed'\), Motivo\)"
        $script:pasoB | Should -Match "ConMotivo\(CustomMessage\('TranslationFailed'\), Motivo\)"
    }

    It 'medir el equipo tambien va con la pagina, sin dejar la ventana congelada' {
        $script:pasoB | Should -Match "EjecutarConAvance\('-NoProfile -ExecutionPolicy Bypass -File ""' \+ ExpandConstant\('\{app\}\\read_aloud\.ps1'\) \+ '"" -MeasureDevice'"
        $script:pasoB | Should -Not -Match 'ewWaitUntilTerminated'
    }
}

Describe 'Get-DesktopPSModulePath' {
    # Windows PowerShell 5.1 abierto desde PowerShell 7 hereda sus carpetas
    # de modulos y su Expand-Archive falla (30 nov, instalador de prueba).
    It 'quita las carpetas de PowerShell 7 y deja las de Windows PowerShell' {
        $heredado = @(
            'C:\Users\yo\OneDrive\Documents\PowerShell\Modules'
            'C:\Program Files\PowerShell\Modules'
            'c:\program files\windowsapps\microsoft.powershell_7.7.0.0_x64__8wekyb3d8bbwe\Modules'
            'C:\Program Files\PowerShell\7\Modules'
            'C:\Program Files\WindowsPowerShell\Modules'
            'C:\Windows\system32\WindowsPowerShell\v1.0\Modules'
            'C:\Users\yo\Documents\WindowsPowerShell\Modules'
        ) -join ';'
        Get-DesktopPSModulePath -Path $heredado | Should -Be (@(
            'C:\Program Files\WindowsPowerShell\Modules'
            'C:\Windows\system32\WindowsPowerShell\v1.0\Modules'
            'C:\Users\yo\Documents\WindowsPowerShell\Modules'
        ) -join ';')
    }

    It 'no cambia la de un Windows PowerShell abierto normalmente' {
        $normal = 'C:\Users\yo\Documents\WindowsPowerShell\Modules;C:\Program Files\WindowsPowerShell\Modules;C:\Windows\system32\WindowsPowerShell\v1.0\Modules;C:\Program Files\Mi programa\Modules\'
        Get-DesktopPSModulePath -Path $normal | Should -Be $normal
    }

    It 'sin nada, nada' {
        Get-DesktopPSModulePath -Path '' | Should -Be ''
        Get-DesktopPSModulePath -Path ';;' | Should -Be ''
    }

    It 'setup.ps1 la aplica en Windows PowerShell antes de instalar' {
        $setup = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\setup.ps1'))
        $setup | Should -Match "if \(\`$PSVersionTable\.PSEdition -ne 'Core'\) \{ \`$env:PSModulePath = Get-DesktopPSModulePath -Path \`$env:PSModulePath \}"
        $setup.IndexOf('Get-DesktopPSModulePath -Path') | Should -BeLessThan $setup.IndexOf('Expand-Archive -LiteralPath')
    }
}

Describe 'El acceso directo al instalar desde el repositorio' {
    # Solo el instalador los creaba: quien lo usaba desde el repositorio y lo
    # cerraba no tenia como volver a abrirlo.
    BeforeAll {
        . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Setup.ps1')
        $script:raizA = Join-Path $TestDrive 'con espacio'
        $script:uno = Join-Path $TestDrive 'escritorio'; $script:dos = Join-Path $TestDrive 'inicio'
        foreach ($d in $raizA, $uno, $dos) { [void](New-Item -ItemType Directory -Path $d) }
    }
    It 'queda en las dos carpetas y abre el programa con sus ajustes' {
        $creados = @(New-AppShortcuts -Root $raizA -IconPath 'x:\no.ico' -Folders $uno, $dos, '')
        $creados.Count | Should -Be 2
        $a = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $dos 'Yomika-Voice.lnk'))
        $a.TargetPath | Should -Match 'wscript\.exe$'
        $a.Arguments | Should -BeExactly ('"' + $raizA + '\abrir_ajustes_read_aloud.vbs"')
    }
    It 'quita el de esta copia con el nombre anterior y deja el de otra' {
        $sh = New-Object -ComObject WScript.Shell; $antes = Join-Path $uno 'Read Aloud.lnk'
        foreach ($caso in @{ Raiz = $raizA; Queda = $false }, @{ Raiz = 'C:\Otra'; Queda = $true }) {
            $l = $sh.CreateShortcut($antes); $l.TargetPath = 'C:\Windows\System32\wscript.exe'; $l.WorkingDirectory = $caso.Raiz; $l.Save()
            [void]@(New-AppShortcuts -Root $raizA -IconPath '' -Folders $uno)
            Test-Path -LiteralPath $antes | Should -Be $caso.Queda
        }
    }
    It 'no toca uno que ya existe' {
        $ruta = Join-Path $uno 'Yomika-Voice.lnk'
        [IO.File]::WriteAllText($ruta, 'otro')
        @(New-AppShortcuts -Root $raizA -IconPath '' -Folders $uno).Count | Should -Be 0
        [IO.File]::ReadAllText($ruta) | Should -BeExactly 'otro'
    }
    It 'setup.ps1 lo crea solo al correrlo a mano' {
        $s = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\setup.ps1'))
        $s.LastIndexOf('New-AppShortcuts') | Should -BeGreaterThan $s.LastIndexOf('if (-not $NoStartupPrompt)')
    }
}
