#
# ReadAloud.Core.Tests.ps1
# Pruebas de lib\ReadAloud.Core.ps1 que no necesitan Piper, la tarjeta
# grafica ni el proceso residente: ajustes, eleccion del motor y WAV.

BeforeAll {
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Core.ps1')

    function New-TestPaths {
        # Rutas de ajustes dentro de una carpeta temporal de la prueba.
        param([string]$Dir)
        return @{
            SettingsFile      = Join-Path $Dir 'settings.psd1'
            LocalSettingsFile = Join-Path $Dir 'settings.local.psd1'
            UserSettingsFile  = Join-Path $Dir 'ajustes.json'
        }
    }

    function Invoke-Settings {
        # Get-ReadAloudSettings separando los ajustes de los avisos.
        param([hashtable]$Paths)
        $salida = @(Get-ReadAloudSettings -Paths $Paths 3>&1)
        return @{
            Ajustes = $salida | Where-Object { $_ -is [hashtable] } | Select-Object -First 1
            Avisos  = @($salida | Where-Object { $_ -is [Management.Automation.WarningRecord] })
        }
    }

    function New-TestWav {
        # WAV PCM de 16 bits, mono, en silencio. -Extra agrega un bloque LIST
        # antes de los datos; -Despues, uno detras.
        param(
            [string]$Path,
            [double]$Seconds,
            [int]$Rate = 22050,
            [switch]$Extra,
            [switch]$Despues
        )

        $datos = [int]($Seconds * $Rate) * 2
        $stream = [IO.File]::Create($Path)
        $w = New-Object IO.BinaryWriter($stream)
        $ascii = [Text.Encoding]::ASCII

        $bloques = 4 + (8 + 16) + (8 + $datos)
        if ($Extra) { $bloques += 8 + 4 }
        if ($Despues) { $bloques += 8 + 4 }

        $w.Write($ascii.GetBytes('RIFF')); $w.Write([uint32]$bloques); $w.Write($ascii.GetBytes('WAVE'))
        $w.Write($ascii.GetBytes('fmt ')); $w.Write([uint32]16)
        $w.Write([uint16]1); $w.Write([uint16]1); $w.Write([uint32]$Rate); $w.Write([uint32]($Rate * 2))
        $w.Write([uint16]2); $w.Write([uint16]16)
        if ($Extra) { $w.Write($ascii.GetBytes('LIST')); $w.Write([uint32]4); $w.Write($ascii.GetBytes('INFO')) }
        $w.Write($ascii.GetBytes('data')); $w.Write([uint32]$datos); $w.Write((New-Object byte[] $datos))
        if ($Despues) { $w.Write($ascii.GetBytes('LIST')); $w.Write([uint32]4); $w.Write($ascii.GetBytes('INFO')) }
        $w.Dispose()
    }
}

Describe 'Get-ReadAloudPaths' {
    It 'arma las rutas desde la raíz del repositorio' {
        $p = Get-ReadAloudPaths
        $p.Root | Should -Be (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
        $p.BaseDir | Should -Be (Join-Path $p.Root 'read_aloud_piper')
        $p.PiperExe | Should -Be (Join-Path $p.Root 'read_aloud_piper\bin\piper\piper.exe')
        $p.UserSettingsFile | Should -Be (Join-Path $p.Root 'read_aloud_piper\runtime\ajustes.json')
    }

    It 'acepta otra carpeta para Piper' {
        $p = Get-ReadAloudPaths -PiperBaseDir 'C:\otro'
        $p.VoicesDir | Should -Be 'C:\otro\voices'
        $p.TermsFile | Should -Be (Join-Path $p.Root 'config\terms_es.tsv')
    }

    It 'los traductores van en read_aloud_piper\traduccion, fuera del repositorio' {
        $p = Get-ReadAloudPaths -PiperBaseDir 'C:\otro'
        $p.TranslateDir | Should -Be 'C:\otro\traduccion'
        $p.LlamaLog | Should -Be 'C:\otro\runtime\llama.log'
    }
}

Describe 'Read-PowerShellDataFile' {
    It 'lee los valores literales' {
        $f = Join-Path $TestDrive 'bien.psd1'
        Set-Content -LiteralPath $f -Value "@{ A = 1; B = 'dos'; C = @(3, 4); D = `$true }"
        $v = Read-PowerShellDataFile -Path $f
        $v.A | Should -Be 1
        $v.B | Should -BeExactly 'dos'
        $v.C | Should -Be @(3, 4)
        $v.D | Should -BeTrue
    }

    It 'no ejecuta nada: rechaza un valor que no es literal' {
        $f = Join-Path $TestDrive 'orden.psd1'
        $marca = Join-Path $TestDrive 'ejecutado.txt'
        Set-Content -LiteralPath $f -Value "@{ A = (Set-Content -LiteralPath '$marca' -Value 'si') }"
        { Read-PowerShellDataFile -Path $f } | Should -Throw
        Test-Path -LiteralPath $marca | Should -BeFalse
    }

    It 'avisa la línea de un error de sintaxis' {
        $f = Join-Path $TestDrive 'roto.psd1'
        Set-Content -LiteralPath $f -Value "@{`n  A = 1`n  B = "
        { Read-PowerShellDataFile -Path $f } | Should -Throw '*linea*'
    }

    It 'rechaza un archivo sin tabla de valores' {
        $f = Join-Path $TestDrive 'sin_tabla.psd1'
        Set-Content -LiteralPath $f -Value "'hola'"
        { Read-PowerShellDataFile -Path $f } | Should -Throw '*tabla*'
    }
}

Describe 'Atajos de la 1.3 en settings.psd1 (P11)' {
    BeforeAll {
        # Los de fabrica de la 1.2.0 a la 1.3.5, como venian en settings.psd1.
        $script:viejo = @'
@{
    HotkeyRead = 'Ctrl+Alt+V'
    HotkeyStop = 'Ctrl+Shift+Q'
    HotkeyToggle = 'Ctrl+Shift+Space'
    HotkeyBack = 'Ctrl+Shift+,'
    HotkeyForward = 'Ctrl+Shift+.'
    HotkeyFaster = 'Ctrl+Shift+]'
    HotkeySlower = 'Ctrl+Shift+['
}
'@
    }
    BeforeEach {
        $dir = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        New-Item -ItemType Directory -Path $dir | Out-Null
        $p = New-TestPaths -Dir $dir
        $migrados = New-Object System.Collections.Generic.List[string]
    }

    It 'los seis de fabrica viejos pasan a los de ahora y se anotan' {
        Set-Content -LiteralPath $p.SettingsFile -Value $script:viejo
        $a = Get-ReadAloudSettings -Paths $p -Migrados $migrados
        $a.HotkeyStop | Should -BeExactly 'Ctrl+Alt+X'
        $a.HotkeyToggle | Should -BeExactly 'Ctrl+Alt+P'
        $a.HotkeyBack | Should -BeExactly 'Ctrl+Alt+,'
        $a.HotkeyForward | Should -BeExactly 'Ctrl+Alt+.'
        $a.HotkeyFaster | Should -BeExactly 'Ctrl+Alt+R'
        $a.HotkeySlower | Should -BeExactly 'Ctrl+Alt+L'
        $a.HotkeyRead | Should -BeExactly 'Ctrl+Alt+V'
        $migrados.Count | Should -Be 6
        $migrados | Should -Contain 'Stop: Ctrl+Shift+Q pasa a Ctrl+Alt+X'
    }

    It 'no reescribe settings.psd1' {
        Set-Content -LiteralPath $p.SettingsFile -Value $script:viejo
        $antes = [IO.File]::ReadAllText($p.SettingsFile)
        $null = Get-ReadAloudSettings -Paths $p
        [IO.File]::ReadAllText($p.SettingsFile) | Should -BeExactly $antes
    }

    It 'un valor cambiado a mano se respeta, tambien un atajo viejo de otra tecla' {
        Set-Content -LiteralPath $p.SettingsFile -Value "@{ HotkeyStop = 'Ctrl+Shift+Z'; HotkeyBack = 'Ctrl+Shift+Q'; HotkeyToggle = '' }"
        $a = Get-ReadAloudSettings -Paths $p -Migrados $migrados
        $a.HotkeyStop | Should -BeExactly 'Ctrl+Shift+Z'
        $a.HotkeyBack | Should -BeExactly 'Ctrl+Shift+Q'
        $a.HotkeyToggle | Should -BeExactly ''
        $migrados.Count | Should -Be 0
    }

    It 'lo guardado desde el panel manda, aunque sea el atajo viejo' {
        Set-Content -LiteralPath $p.SettingsFile -Value $script:viejo
        Set-Content -LiteralPath $p.UserSettingsFile -Value '{ "HotkeyStop": "Ctrl+Shift+Q" }'
        $a = Get-ReadAloudSettings -Paths $p -Migrados $migrados
        $a.HotkeyStop | Should -BeExactly 'Ctrl+Shift+Q'
        $a.HotkeyToggle | Should -BeExactly 'Ctrl+Alt+P'
        $migrados.Count | Should -Be 5
    }

    It 'lo de settings.local.psd1 tambien se respeta' {
        Set-Content -LiteralPath $p.SettingsFile -Value $script:viejo
        Set-Content -LiteralPath $p.LocalSettingsFile -Value "@{ HotkeySlower = 'Ctrl+Shift+[' }"
        $a = Get-ReadAloudSettings -Paths $p
        $a.HotkeySlower | Should -BeExactly 'Ctrl+Shift+['
        $a.HotkeyFaster | Should -BeExactly 'Ctrl+Alt+R'
    }

    It 'si el atajo nuevo ya lo usa otra accion, se deja el viejo' {
        Set-Content -LiteralPath $p.SettingsFile -Value $script:viejo
        Set-Content -LiteralPath $p.UserSettingsFile -Value '{ "HotkeyRead": "alt+control+p" }'
        $a = Get-ReadAloudSettings -Paths $p -Migrados $migrados
        $a.HotkeyToggle | Should -BeExactly 'Ctrl+Shift+Space'
        $a.HotkeyStop | Should -BeExactly 'Ctrl+Alt+X'
        $migrados.Count | Should -Be 5
    }

    It 'el lector anota en el registro lo que cambio' {
        $d = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\read_aloud_daemon.ps1'))
        $d | Should -Match ([regex]::Escape('Get-ReadAloudSettings -Paths $paths -Migrados $atajosMigrados'))
        $d | Should -Match 'Atajos de la 1\.3 en settings\.psd1'
    }
}

Describe 'Get-ReadAloudSettings' {
    BeforeEach {
        $dir = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        New-Item -ItemType Directory -Path $dir | Out-Null
        $p = New-TestPaths -Dir $dir
    }

    It 'sin archivos usa los valores por defecto' {
        $r = Invoke-Settings -Paths $p
        $r.Avisos.Count | Should -Be 0
        $r.Ajustes.MinChunkChars | Should -Be 25
        $r.Ajustes.EngineEs | Should -BeExactly 'auto'
        $r.Ajustes.QwenWorkDir | Should -BeExactly ''
    }

    It 'las traducciones no cierran el reproductor por defecto; las lecturas si' {
        $a = (Invoke-Settings -Paths $p).Ajustes
        $a.PlayerAutoClose | Should -BeTrue
        $a.PlayerAutoCloseTranslation | Should -BeFalse
    }

    It 'el modo practica de la 1.4 activa el modo subtitulos' {
        Set-Content -LiteralPath $p.UserSettingsFile -Value '{ "TranslatePractice": true }'
        (Invoke-Settings -Paths $p).Ajustes.TranslateSubtitles | Should -BeTrue
    }

    It 'si ya se eligio el modo subtitulos, manda sobre el modo practica' {
        Set-Content -LiteralPath $p.UserSettingsFile -Value '{ "TranslatePractice": true, "TranslateSubtitles": false }'
        (Invoke-Settings -Paths $p).Ajustes.TranslateSubtitles | Should -BeFalse
    }

    It 'settings.local.psd1 manda sobre settings.psd1, y el panel sobre los dos' {
        Set-Content -LiteralPath $p.SettingsFile -Value "@{ MinChunkChars = 30; SkipSeconds = 5; PlayerOpacity = 0.9 }"
        Set-Content -LiteralPath $p.LocalSettingsFile -Value "@{ MinChunkChars = 40; QwenWorkDir = 'D:\voz' }"
        Set-Content -LiteralPath $p.UserSettingsFile -Value '{ "PlayerOpacity": 0.5 }'
        $a = (Invoke-Settings -Paths $p).Ajustes
        $a.SkipSeconds | Should -Be 5
        $a.MinChunkChars | Should -Be 40
        $a.QwenWorkDir | Should -BeExactly 'D:\voz'
        $a.PlayerOpacity | Should -Be 0.5
    }

    It 'del panel solo acepta claves conocidas' {
        Set-Content -LiteralPath $p.UserSettingsFile -Value '{ "SkipSeconds": 20, "ClaveRara": 1 }'
        $a = (Invoke-Settings -Paths $p).Ajustes
        $a.SkipSeconds | Should -Be 20
        $a.ContainsKey('ClaveRara') | Should -BeFalse
    }

    It 'con settings.psd1 roto avisa y sigue con los valores anteriores' {
        Set-Content -LiteralPath $p.SettingsFile -Value '@{ MinChunkChars = '
        $r = Invoke-Settings -Paths $p
        $r.Avisos.Count | Should -Be 1
        $r.Ajustes.MinChunkChars | Should -Be 25
    }

    It 'con ajustes.json roto avisa y lo ignora' {
        Set-Content -LiteralPath $p.UserSettingsFile -Value '{ no es json'
        $r = Invoke-Settings -Paths $p
        $r.Avisos.Count | Should -Be 1
        $r.Ajustes.SkipSeconds | Should -Be 10
    }
}

Describe 'Get-ReadAloudSettings: voces e idiomas (ADR 0018)' {
    BeforeEach {
        $dir = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        New-Item -ItemType Directory -Path $dir | Out-Null
        $p = New-TestPaths -Dir $dir
    }

    It 'sin archivos: Voices de es y en, iguales a VoiceEs y VoiceEn, y los idiomas es y en' {
        $a = (Invoke-Settings -Paths $p).Ajustes
        $a.Voices.es | Should -BeExactly 'es_MX-claude-high'
        $a.Voices.en | Should -BeExactly 'en_US-lessac-high'
        $a.VoiceEs | Should -BeExactly $a.Voices.es
        $a.VoiceEn | Should -BeExactly $a.Voices.en
        @($a.Languages) | Should -Be @('es', 'en')
        $a.MainLanguage | Should -BeExactly 'auto'
        $a.SecondLanguage | Should -BeExactly 'auto'
    }

    It 'la VoiceEn que guardo la 1.5 en ajustes.json (la voz mas rapida) manda sobre el Voices de settings.psd1' {
        Set-Content -LiteralPath $p.SettingsFile -Value "@{ Voices = @{ es = 'es_MX-claude-high'; en = 'en_US-lessac-high' } }"
        Set-Content -LiteralPath $p.UserSettingsFile -Value '{ "VoiceEn": "en_US-lessac-medium" }'
        $a = (Invoke-Settings -Paths $p).Ajustes
        $a.Voices.en | Should -BeExactly 'en_US-lessac-medium'
        $a.VoiceEn | Should -BeExactly 'en_US-lessac-medium'
        $a.Voices.es | Should -BeExactly 'es_MX-claude-high'
    }

    It 'un VoiceEs de settings.local.psd1 (como se hacia en la 1.5) se sigue usando' {
        Set-Content -LiteralPath $p.SettingsFile -Value "@{ Voices = @{ es = 'es_MX-claude-high' } }"
        Set-Content -LiteralPath $p.LocalSettingsFile -Value "@{ VoiceEs = 'es_ES-davefx-medium' }"
        (Invoke-Settings -Paths $p).Ajustes.Voices.es | Should -BeExactly 'es_ES-davefx-medium'
    }

    It 'en la misma capa, Voices manda sobre VoiceEn' {
        Set-Content -LiteralPath $p.UserSettingsFile -Value '{ "VoiceEn": "en_US-lessac-medium", "Voices": { "en": "en_GB-alba-medium" } }'
        (Invoke-Settings -Paths $p).Ajustes.VoiceEn | Should -BeExactly 'en_GB-alba-medium'
    }

    It 'Voices de ajustes.json agrega un idioma nuevo sin perder los de fabrica' {
        Set-Content -LiteralPath $p.UserSettingsFile -Value '{ "Voices": { "fr": "fr_FR-siwis-medium" } }'
        $a = (Invoke-Settings -Paths $p).Ajustes
        $a.Voices.fr | Should -BeExactly 'fr_FR-siwis-medium'
        $a.Voices.es | Should -BeExactly 'es_MX-claude-high'
        $a.Voices.en | Should -BeExactly 'en_US-lessac-high'
    }

    It 'ignora una voz con carpetas en el nombre o un idioma que no es un codigo' {
        Set-Content -LiteralPath $p.UserSettingsFile -Value '{ "Voices": { "es": "..\\otra", "frances": "fr_FR-siwis-medium" }, "VoiceEn": "a\\b" }'
        $a = (Invoke-Settings -Paths $p).Ajustes
        $a.Voices.es | Should -BeExactly 'es_MX-claude-high'
        $a.Voices.en | Should -BeExactly 'en_US-lessac-high'
        $a.Voices.ContainsKey('frances') | Should -BeFalse
    }

    It 'Languages de ajustes.json: con el espanol primero, sin repetir ni codigos raros' {
        Set-Content -LiteralPath $p.UserSettingsFile -Value '{ "Languages": ["en", "FR", "fr", "xyz", "de"] }'
        @((Invoke-Settings -Paths $p).Ajustes.Languages) | Should -Be @('es', 'en', 'fr', 'de')
    }

    It 'las voces elegidas en Ajustes para cada idioma y sus nombres siguen al volver a abrir' {
        . (Join-Path $PSScriptRoot '..\lib\ReadAloud.VoiceModels.ps1')
        Save-UserSetting -Paths $p -Name 'Engines' -Value @{ fr = 'qwen' }
        Save-UserSetting -Paths $p -Name 'QwenVoices' -Value @{ es = 'alta-es-serena'; fr = 'mi_voz' }
        Save-UserSetting -Paths $p -Name 'VoiceNames' -Value @{ 'qwen:mi_voz' = 'Narradora' }
        $a = (Invoke-Settings -Paths $p).Ajustes
        Get-RequestedEngine -Settings $a -Lang 'fr' | Should -BeExactly 'qwen'
        Get-ChosenQwenVoice -Settings $a -Lang 'fr' | Should -BeExactly 'mi_voz'
        Get-ChosenQwenVoice -Settings $a -Lang 'es' | Should -BeExactly 'alta-es-serena'
        Get-VoiceName -Settings $a -Key 'qwen:mi_voz' -Default 'x' | Should -BeExactly 'Narradora'
    }

    It 'todo lo que la ventana de Ajustes guarda se vuelve a leer' {
        $codigo = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\lib\ReadAloud.Settings.ps1'))
        $claves = @([regex]::Matches($codigo, "Save-Ajuste '(\w+)'") | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
        $claves.Count | Should -BeGreaterThan 5
        $conocidas = (Invoke-Settings -Paths $p).Ajustes
        foreach ($c in $claves) { $conocidas.ContainsKey($c) | Should -BeTrue -Because "$c se guarda en ajustes.json" }
    }

    It 'Languages de un solo idioma en ajustes.json sigue siendo una lista' {
        Set-Content -LiteralPath $p.UserSettingsFile -Value '{ "Languages": ["es"] }'
        $a = (Invoke-Settings -Paths $p).Ajustes
        @($a.Languages) | Should -Be @('es')
        $a.Languages.GetType().IsArray | Should -BeTrue
    }

    It 'Languages como texto (setup.ps1 -Languages es,en,fr)' {
        Set-Content -LiteralPath $p.SettingsFile -Value "@{ Languages = 'en, fr' }"
        @((Invoke-Settings -Paths $p).Ajustes.Languages) | Should -Be @('es', 'en', 'fr')
    }

    It 'MainLanguage y SecondLanguage: un codigo, en minusculas; lo demas es auto' -ForEach @(
        @{ Valor = 'FR'; Queda = 'fr' }
        @{ Valor = 'auto'; Queda = 'auto' }
        @{ Valor = 'French'; Queda = 'auto' }
        @{ Valor = ''; Queda = 'auto' }
    ) {
        Set-Content -LiteralPath $p.UserSettingsFile -Value ('{ "MainLanguage": "' + $Valor + '", "SecondLanguage": "' + $Valor + '" }')
        $a = (Invoke-Settings -Paths $p).Ajustes
        $a.MainLanguage | Should -BeExactly $Queda
        $a.SecondLanguage | Should -BeExactly $Queda
    }

    It 'Save-UserVoice guarda Voices y el nombre de la 1.5, sin tocar los otros ajustes ni idiomas' {
        Set-Content -LiteralPath $p.UserSettingsFile -Value '{ "SkipSeconds": 15, "VoiceEs": "es_ES-davefx-medium" }'
        $memoria = @{ Voices = @{ es = 'es_ES-davefx-medium'; en = 'en_US-lessac-high' }; VoiceEs = 'es_ES-davefx-medium'; VoiceEn = 'en_US-lessac-high' }
        Save-UserVoice -Paths $p -Lang 'en' -Voice 'en_US-lessac-medium' -Settings $memoria
        $u = Get-UserSettings -Paths $p
        $u.SkipSeconds | Should -Be 15
        $u.VoiceEn | Should -BeExactly 'en_US-lessac-medium'
        $u.VoiceEs | Should -BeExactly 'es_ES-davefx-medium'
        $u.Voices.en | Should -BeExactly 'en_US-lessac-medium'
        @($u.Voices.PSObject.Properties).Count | Should -Be 1
        $memoria.Voices.en | Should -BeExactly 'en_US-lessac-medium'
        $memoria.VoiceEn | Should -BeExactly 'en_US-lessac-medium'
        # Lo que se lee despues es lo mismo que se guardo.
        $a = (Invoke-Settings -Paths $p).Ajustes
        $a.VoiceEn | Should -BeExactly 'en_US-lessac-medium'
        $a.VoiceEs | Should -BeExactly 'es_ES-davefx-medium'
    }

    It 'Save-UserVoice de un idioma nuevo solo va en Voices' {
        Save-UserVoice -Paths $p -Lang 'fr' -Voice 'fr_FR-siwis-medium'
        $u = Get-UserSettings -Paths $p
        $u.Voices.fr | Should -BeExactly 'fr_FR-siwis-medium'
        $u.ContainsKey('VoiceEs') | Should -BeFalse
        $u.ContainsKey('VoiceEn') | Should -BeFalse
    }

    It 'despues de Save-UserVoice, una voz elegida con la 1.5 en el mismo archivo no se pierde' {
        Set-Content -LiteralPath $p.UserSettingsFile -Value '{ "VoiceEn": "en_GB-alba-medium" }'
        Save-UserVoice -Paths $p -Lang 'es' -Voice 'es_ES-davefx-medium'
        $a = (Invoke-Settings -Paths $p).Ajustes
        $a.VoiceEn | Should -BeExactly 'en_GB-alba-medium'
        $a.VoiceEs | Should -BeExactly 'es_ES-davefx-medium'
    }

    It 'Save-UserSetting guarda Voices y se lee igual' {
        Save-UserSetting -Paths $p -Name 'Voices' -Value @{ en = 'en_US-lessac-medium'; fr = 'fr_FR-siwis-medium' }
        $a = (Invoke-Settings -Paths $p).Ajustes
        $a.VoiceEn | Should -BeExactly 'en_US-lessac-medium'
        $a.Voices.fr | Should -BeExactly 'fr_FR-siwis-medium'
    }
}

Describe 'ConvertTo-LanguageList' {
    It '<Nombre>' -ForEach @(
        @{ Nombre = 'sin nada, solo el espanol'; Valor = $null; Queda = @('es') }
        @{ Nombre = 'texto con comas y espacios'; Valor = 'en, fr;de it'; Queda = @('es', 'en', 'fr', 'de', 'it') }
        @{ Nombre = 'el espanol va primero aunque venga despues'; Valor = @('en', 'es'); Queda = @('es', 'en') }
        @{ Nombre = 'mayusculas, repetidos y codigos raros'; Valor = @('EN', 'en', 'eng', '1', ''); Queda = @('es', 'en') }
    ) {
        @(ConvertTo-LanguageList -Value $Valor) | Should -Be $Queda
    }
}

Describe 'Get-LanguageVoiceName' {
    It 'la de Voices, si no la de VoiceEs o VoiceEn, si no la que se le da' {
        Get-LanguageVoiceName -Settings @{ Voices = @{ fr = 'fr_a' }; VoiceEs = 'es_a' } -Lang 'fr' | Should -BeExactly 'fr_a'
        Get-LanguageVoiceName -Settings @{ Voices = @{ fr = 'fr_a' }; VoiceEs = 'es_a' } -Lang 'es' | Should -BeExactly 'es_a'
        Get-LanguageVoiceName -Settings @{ VoiceEn = 'en_a' } -Lang 'EN' | Should -BeExactly 'en_a'
        Get-LanguageVoiceName -Settings @{} -Lang 'de' -Default 'de_DE-thorsten-high' | Should -BeExactly 'de_DE-thorsten-high'
        Get-LanguageVoiceName -Settings @{} -Lang 'de' | Should -BeExactly ''
    }

    It 'lee un Voices que viene de ConvertFrom-Json' {
        $voces = '{ "it": "it_IT-paola-medium" }' | ConvertFrom-Json
        Get-LanguageVoiceName -Settings @{ Voices = $voces } -Lang 'it' | Should -BeExactly 'it_IT-paola-medium'
    }
}

Describe 'Get-UserVoiceUpdate y Test-UserVoiceChoice' {
    It 'agrega la voz al Voices de ajustes.json sin tocar los otros idiomas' {
        $usuario = @{ Voices = ('{ "fr": "fr_a" }' | ConvertFrom-Json); VoiceEn = 'en_viejo' }
        $nuevo = Get-UserVoiceUpdate -UserSettings $usuario -Lang 'ES' -Voice 'es_b'
        $nuevo.es | Should -BeExactly 'es_b'
        $nuevo.fr | Should -BeExactly 'fr_a'
        $nuevo.ContainsKey('en') | Should -BeFalse
    }

    It 'sabe si la voz de un idioma se eligio en Ajustes, con el nombre de la 1.5 o con Voices' {
        Test-UserVoiceChoice -UserSettings @{ VoiceEn = 'x' } -Lang 'en' | Should -BeTrue
        Test-UserVoiceChoice -UserSettings @{ VoiceEn = 'x' } -Lang 'es' | Should -BeFalse
        Test-UserVoiceChoice -UserSettings @{ Voices = @{ fr = 'x' } } -Lang 'fr' | Should -BeTrue
        Test-UserVoiceChoice -UserSettings @{} -Lang 'fr' | Should -BeFalse
    }
}

Describe 'config\settings.psd1 del repositorio' {
    BeforeAll {
        $repo = Read-PowerShellDataFile -Path (Join-Path $PSScriptRoot '..\config\settings.psd1')
        $defecto = (Invoke-Settings -Paths (New-TestPaths -Dir (Join-Path $TestDrive 'vacio'))).Ajustes
    }

    It 'tiene las mismas claves que los valores por defecto (salvo VoiceEs y VoiceEn, que salen de Voices)' {
        @($repo.Keys | Sort-Object) | Should -Be @($defecto.Keys | Where-Object { $_ -notin @('VoiceEs', 'VoiceEn') } | Sort-Object)
    }

    It 'trae Voices de es y en, y no los nombres de la 1.5' {
        $repo.Voices.es | Should -BeExactly 'es_MX-claude-high'
        $repo.Voices.en | Should -BeExactly 'en_US-lessac-high'
        $repo.ContainsKey('VoiceEs') | Should -BeFalse
        $repo.ContainsKey('VoiceEn') | Should -BeFalse
    }

    It 'da las mismas voces que los valores por defecto' {
        $p = New-TestPaths -Dir (Join-Path $TestDrive 'repo')
        New-Item -ItemType Directory -Path (Split-Path $p.SettingsFile) -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot '..\config\settings.psd1') -Destination $p.SettingsFile
        $a = (Invoke-Settings -Paths $p).Ajustes
        $a.VoiceEs | Should -BeExactly $defecto.VoiceEs
        $a.VoiceEn | Should -BeExactly $defecto.VoiceEn
        @($a.Languages) | Should -Be @('es', 'en')
    }

    It 'no trae la carpeta de la voz propia de ningún equipo' {
        $repo.QwenWorkDir | Should -BeExactly ''
    }
}

Describe 'Save-UserSetting' {
    It 'guarda un ajuste sin perder los demás, en UTF-8 sin BOM' {
        $p = New-TestPaths -Dir $TestDrive
        Save-UserSetting -Paths $p -Name 'SkipSeconds' -Value 15
        Save-UserSetting -Paths $p -Name 'PanelOnShow' -Value 'abierto'
        $v = Get-UserSettings -Paths $p
        $v.SkipSeconds | Should -Be 15
        $v.PanelOnShow | Should -BeExactly 'abierto'
        [IO.File]::ReadAllBytes($p.UserSettingsFile)[0] | Should -Not -Be 0xEF
    }
}

Describe 'Get-VoiceModelPath' {
    BeforeAll {
        $ajustes = @{ VoiceEs = 'es_voz'; VoiceEn = 'en_voz' }
        $paths = @{ VoicesDir = $TestDrive }
        Set-Content -LiteralPath (Join-Path $TestDrive 'es_voz.onnx') -Value ''
        Set-Content -LiteralPath (Join-Path $TestDrive 'es_voz.onnx.json') -Value ''
        Set-Content -LiteralPath (Join-Path $TestDrive 'en_voz.onnx') -Value ''
    }

    It 'elige la voz del idioma' {
        (Get-VoiceModelPath -Paths $paths -Settings $ajustes -Lang 'es').Name | Should -BeExactly 'es_voz'
        (Get-VoiceModelPath -Paths $paths -Settings $ajustes -Lang 'en').Name | Should -BeExactly 'en_voz'
    }

    It 'solo está lista con el modelo y su .json' {
        (Get-VoiceModelPath -Paths $paths -Settings $ajustes -Lang 'es').Ready | Should -BeTrue
        (Get-VoiceModelPath -Paths $paths -Settings $ajustes -Lang 'en').Ready | Should -BeFalse
    }
}

Describe 'Get-QwenVoice' {
    # QwenWorkDir vacio es el valor de config\settings.psd1. Si aqui fallara,
    # el proceso residente se caeria al arrancar en cualquier equipo sin
    # settings.local.psd1.
    It 'sin carpeta de trabajo ("<Carpeta>") no está lista y no falla' -ForEach @(
        @{ Carpeta = '' }
        @{ Carpeta = '   ' }
    ) {
        $v = Get-QwenVoice -Paths @{ LibDir = 'C:\lib'; RuntimeDir = 'C:\runtime' } -Settings @{ QwenWorkDir = $Carpeta }
        $v.Ready | Should -BeFalse
        $v.Python | Should -BeExactly ''
        $v.BusyFile | Should -BeExactly ''
        $v.Script | Should -Be 'C:\lib\servidor_qwen.py'
    }

    It 'con una carpeta en una unidad que no existe no está lista y no falla' {
        $libre = [char[]]'QRSTUVWXYZ' | Where-Object { -not (Test-Path -LiteralPath ($_ + ':\')) } | Select-Object -First 1
        $v = Get-QwenVoice -Paths @{ LibDir = 'C:\lib'; RuntimeDir = 'C:\runtime' } -Settings @{ QwenWorkDir = "${libre}:\voces\mi_voz" }
        $v.Ready | Should -BeFalse
        $v.Python | Should -Be "${libre}:\voces\mi_voz\.venv_qwen\Scripts\python.exe"
    }

    It 'arma las rutas dentro de la carpeta de trabajo' {
        $v = Get-QwenVoice -Paths @{ LibDir = 'C:\lib'; RuntimeDir = 'C:\runtime' } -Settings @{ QwenWorkDir = 'C:\voz' }
        $v.Python | Should -Be 'C:\voz\.venv_qwen\Scripts\python.exe'
        $v.VoiceDir | Should -Be 'C:\voz\modelos\voz_app'
        $v.BusyFile | Should -Be 'C:\voz\gpu_ocupada'
        $v.Ready | Should -BeFalse
    }
}

Describe 'Resolve-VoiceEngine' {
    It 'pedido <Pedido>, voz lista <Lista>, <Vram> GB: <Motor>' -ForEach @(
        @{ Pedido = 'piper'; Lista = $true; Vram = 12; Motor = 'piper'; Motivo = '' }
        @{ Pedido = 'xyz'; Lista = $true; Vram = 12; Motor = 'piper'; Motivo = '' }
        @{ Pedido = 'auto'; Lista = $false; Vram = 12; Motor = 'piper'; Motivo = '' }
        @{ Pedido = 'qwen'; Lista = $false; Vram = 12; Motor = 'piper'; Motivo = 'no encontre la voz Qwen' }
        @{ Pedido = 'auto'; Lista = $true; Vram = 12; Motor = 'qwen'; Motivo = '' }
        @{ Pedido = 'QWEN'; Lista = $true; Vram = 7; Motor = 'qwen'; Motivo = '' }
    ) {
        $r = Resolve-VoiceEngine -Requested $Pedido -QwenVoice @{ Ready = $Lista } -VramGB $Vram -MinVramGB 7
        $r.Engine | Should -BeExactly $Motor
        $r.Reason | Should -BeExactly $Motivo
    }

    It 'con poca memoria en la tarjeta usa Piper y dice por qué' {
        $r = Resolve-VoiceEngine -Requested 'auto' -QwenVoice @{ Ready = $true } -VramGB 4 -MinVramGB 7
        $r.Engine | Should -BeExactly 'piper'
        $r.Reason | Should -Match 'Qwen pide 7 GB'
    }
}

Describe 'Wait-WavDuration' {
    BeforeAll {
        function New-Wav([string]$Path, [int]$Bytes) {
            $w = New-Object IO.BinaryWriter([IO.File]::Create($Path))
            $w.Write([Text.Encoding]::ASCII.GetBytes('RIFF')); $w.Write([uint32](36 + $Bytes)); $w.Write([Text.Encoding]::ASCII.GetBytes('WAVEfmt '))
            $w.Write([uint32]16); $w.Write([uint16]1); $w.Write([uint16]1); $w.Write([uint32]1000); $w.Write([uint32]2000); $w.Write([uint16]2); $w.Write([uint16]16)
            $w.Write([Text.Encoding]::ASCII.GetBytes('data')); $w.Write([uint32]$Bytes); $w.Write((New-Object byte[] $Bytes)); $w.Dispose()
        }
        function Get-Cut([string]$Path, [int]$Bytes) {
            $b = [IO.File]::ReadAllBytes($Path); [IO.File]::WriteAllBytes($Path, $b[0..($b.Length - $Bytes - 1)]); return ,$b[($b.Length - $Bytes)..($b.Length - 1)]
        }
    }

    It 'espera el ultimo trozo que el motor escribe despues de avisar' {
        $f = Join-Path $TestDrive 'tarde.wav'; New-Wav $f 2000
        [byte[]]$resto = Get-Cut $f 500
        Get-WavDuration -Path $f | Should -Be 0
        $ps = [PowerShell]::Create().AddScript({ param($f, $r) Start-Sleep -Milliseconds 300; $s = [IO.File]::Open($f, 'Append', 'Write', 'ReadWrite'); $s.Write($r, 0, $r.Length); $s.Dispose() }).AddArgument($f).AddArgument($resto)
        $h = $ps.BeginInvoke()
        try { Wait-WavDuration -Path $f | Should -Be 1 } finally { [void]$ps.EndInvoke($h); $ps.Dispose() }
    }

    It 'no espera sin fin si nunca se completa, ni si el archivo no existe o no es audio' {
        $f = Join-Path $TestDrive 'cortado.wav'; New-Wav $f 2000; [void](Get-Cut $f 500)
        Wait-WavDuration -Path $f -TimeoutMs 100 | Should -Be 0
        $otro = Join-Path $TestDrive 'texto.wav'; [IO.File]::WriteAllText($otro, 'x' * 100)
        $t = [Diagnostics.Stopwatch]::StartNew()
        Wait-WavDuration -Path $otro | Should -Be 0
        Wait-WavDuration -Path (Join-Path $TestDrive 'no_esta.wav') | Should -Be 0
        $t.ElapsedMilliseconds | Should -BeLessThan 2000
    }

    It 'con otra lectura pedida deja de esperar, y sin ella no' {
        $f = Join-Path $TestDrive 'otra.wav'; New-Wav $f 2000; [void](Get-Cut $f 500)
        $t = [Diagnostics.Stopwatch]::StartNew()
        Wait-WavDuration -Path $f -Cancel { $true } | Should -Be 0
        $t.ElapsedMilliseconds | Should -BeLessThan 1500
        $t.Restart()
        Wait-WavDuration -Path $f -TimeoutMs 300 -Cancel { $false } | Should -Be 0
        $t.ElapsedMilliseconds | Should -BeGreaterThan 250
    }

    It 'espera a que otro proceso suelte el archivo, con el mismo limite' {
        $f = Join-Path $TestDrive 'preso.wav'; New-Wav $f 2000
        $h = [IO.File]::Open($f, 'Open', 'ReadWrite', 'None')
        try {
            Wait-WavDuration -Path $f -TimeoutMs 100 | Should -Be 0
            $ps = [PowerShell]::Create().AddScript({ param($h) Start-Sleep -Milliseconds 300; $h.Dispose() }).AddArgument($h)
            $a = $ps.BeginInvoke()
            try { Wait-WavDuration -Path $f | Should -Be 1 } finally { [void]$ps.EndInvoke($a); $ps.Dispose() }
        } finally { $h.Dispose() }
    }

    It 'el hilo de voz espera el audio completo antes de guardarlo' {
        [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\read_aloud_daemon.ps1')) | Should -Match 'Wait-WavDuration -Path \$Job\.Wav -Cancel \{ \$sync\.Stopping -or \$Job\.Generation -ne \$sync\.Generation \}'
    }
}

Describe 'Get-WavDuration' {
    It 'no anuncia audio cuando el WAV esta truncado' {
        $f = Join-Path $TestDrive 'truncado.wav'
        New-TestWav -Path $f -Seconds 1
        $file = [IO.File]::OpenWrite($f)
        try { $file.SetLength(48) } finally { $file.Dispose() }
        Get-WavDuration -Path $f | Should -Be 0
        Add-WavSilence -Path $f -Seconds 1 | Should -Be 0
        (Get-Item -LiteralPath $f).Length | Should -Be 48
    }

    It 'lee la duración de la cabecera' {
        $f = Join-Path $TestDrive 'uno.wav'
        New-TestWav -Path $f -Seconds 1.5
        Get-WavDuration -Path $f | Should -Be 1.5
    }

    It 'salta los bloques que no son de audio' {
        $f = Join-Path $TestDrive 'con_list.wav'
        New-TestWav -Path $f -Seconds 2 -Extra
        Get-WavDuration -Path $f | Should -Be 2
    }

    It 'devuelve 0 si no es un WAV o no existe' {
        $f = Join-Path $TestDrive 'texto.wav'
        Set-Content -LiteralPath $f -Value 'esto no es audio'
        Get-WavDuration -Path $f | Should -Be 0
        Get-WavDuration -Path (Join-Path $TestDrive 'no_existe.wav') | Should -Be 0
    }
}

Describe 'Add-WavSilence' {
    It 'alarga el audio y corrige las cabeceras' {
        $f = Join-Path $TestDrive 'alargar.wav'
        New-TestWav -Path $f -Seconds 1
        Add-WavSilence -Path $f -Seconds 0.5 | Should -Be 0.5
        Get-WavDuration -Path $f | Should -Be 1.5
        $bytes = [IO.File]::ReadAllBytes($f)
        [BitConverter]::ToUInt32($bytes, 4) | Should -Be ($bytes.Length - 8)
    }

    It 'no hace nada con 0 segundos' {
        $f = Join-Path $TestDrive 'cero.wav'
        New-TestWav -Path $f -Seconds 1
        $antes = (Get-Item -LiteralPath $f).Length
        Add-WavSilence -Path $f -Seconds 0 | Should -Be 0
        (Get-Item -LiteralPath $f).Length | Should -Be $antes
    }

    It 'no toca un WAV con algo detrás de los datos' {
        $f = Join-Path $TestDrive 'despues.wav'
        New-TestWav -Path $f -Seconds 1 -Despues
        $antes = (Get-Item -LiteralPath $f).Length
        Add-WavSilence -Path $f -Seconds 0.5 | Should -Be 0
        (Get-Item -LiteralPath $f).Length | Should -Be $antes
    }

    It 'si otro proceso tiene abierto el WAV, omite la pausa sin fallar ni tocarlo' {
        $f = Join-Path $TestDrive 'en_uso.wav'
        New-TestWav -Path $f -Seconds 1
        $antes = (Get-Item -LiteralPath $f).Length
        # Sin compartir: es lo que ve Add-WavSilence cuando otro proceso (otro
        # lector, o el reproductor) ya tiene el archivo.
        $otro = [IO.File]::Open($f, 'Open', 'Read', 'None')
        try {
            Add-WavSilence -Path $f -Seconds 0.5 | Should -Be 0
        } finally {
            $otro.Dispose()
        }
        (Get-Item -LiteralPath $f).Length | Should -Be $antes
        Add-WavSilence -Path $f -Seconds 0.5 | Should -Be 0.5
    }

    It 'un archivo que no existe sigue siendo un error, no un archivo en uso' {
        { Add-WavSilence -Path (Join-Path $TestDrive 'no_existe.wav') -Seconds 0.5 } | Should -Throw
    }
}

Describe 'Invoke-LogRotation' {
    It 'no toca un registro pequeno' {
        $log = Join-Path $TestDrive 'a.log'
        Set-Content -LiteralPath $log -Value 'hola'
        Invoke-LogRotation -Path $log -MaxBytes 100 | Should -BeFalse
        Test-Path -LiteralPath $log | Should -BeTrue
    }

    It 'guarda el grande como .1, reemplazando al anterior' {
        $log = Join-Path $TestDrive 'b.log'
        Set-Content -LiteralPath ($log + '.1') -Value 'muy viejo'
        Set-Content -LiteralPath $log -Value ('x' * 500)
        Invoke-LogRotation -Path $log -MaxBytes 100 | Should -BeTrue
        Test-Path -LiteralPath $log | Should -BeFalse
        (Get-Content -LiteralPath ($log + '.1') -Raw).Length | Should -BeGreaterThan 400
    }

    It 'sin registro no hace nada' {
        Invoke-LogRotation -Path (Join-Path $TestDrive 'no_existe.log') | Should -BeFalse
    }
}

Describe 'Add-LogLine' {
    It 'crea el registro y agrega cada linea al final, en UTF-8 y sin perder las anteriores' {
        $log = Join-Path $TestDrive 'c.log'
        Add-LogLine -Path $log -Line 'primera' | Should -BeTrue
        Add-LogLine -Path $log -Line ('segunda ' + [char]0xF1) | Should -BeTrue
        $lineas = [IO.File]::ReadAllLines($log, [Text.Encoding]::UTF8)
        $lineas | Should -Be @('primera', ('segunda ' + [char]0xF1))
    }

    It 'escribe aunque otro proceso lo tenga abierto compartiendo (Get-Content -Wait, otro hilo)' {
        $log = Join-Path $TestDrive 'd.log'
        [IO.File]::WriteAllText($log, "antes`r`n")
        $lector = New-Object IO.FileStream($log, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        $escritor = New-Object IO.FileStream($log, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)
        try {
            Add-LogLine -Path $log -Line 'con otros abiertos' | Should -BeTrue
        } finally {
            $lector.Dispose(); $escritor.Dispose()
        }
        @([IO.File]::ReadAllLines($log)) | Should -Be @('antes', 'con otros abiertos')
    }

    It 'una carpeta que no existe, o un archivo cerrado a todos, devuelve falso y no lanza' {
        { Add-LogLine -Path (Join-Path $TestDrive 'no\hay\esta.log') -Line 'x' } | Should -Not -Throw
        Add-LogLine -Path (Join-Path $TestDrive 'no\hay\esta.log') -Line 'x' | Should -BeFalse
        $log = Join-Path $TestDrive 'e.log'
        [IO.File]::WriteAllText($log, "uno`r`n")
        $cerrado = New-Object IO.FileStream($log, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
        try {
            Add-LogLine -Path $log -Line 'no entra' | Should -BeFalse
        } finally { $cerrado.Dispose() }
        Add-LogLine -Path $log -Line 'ahora si' | Should -BeTrue
        @([IO.File]::ReadAllLines($log)) | Should -Be @('uno', 'ahora si')
    }

    It 'el demonio escribe sus tres registros con ella, y los hilos cargan Core' {
        $d = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\read_aloud_daemon.ps1'), [Text.Encoding]::UTF8)
        foreach ($f in 'Write-DaemonLog', 'Write-SynthLog', 'Write-TranslateLog') {
            [regex]::Match($d, "(?s)function $f \{.*?\r?\n\s*\}\r?\n").Value | Should -Match 'Add-LogLine' -Because $f
        }
        $d | Should -Match '\. \$cfg\.CoreLib'
        $d | Should -Match '\. \$tcfg\.CoreLib'
    }
}

Describe 'Test-VcRuntime' {
    It 'es verdadero si estan las tres bibliotecas y falso si falta una' {
        $dir = Join-Path $TestDrive 'sys'
        New-Item -ItemType Directory -Path $dir | Out-Null
        foreach ($f in 'vcruntime140.dll', 'vcruntime140_1.dll') { Set-Content -LiteralPath (Join-Path $dir $f) -Value 'x' }
        Test-VcRuntime -SystemDir $dir | Should -BeFalse
        Set-Content -LiteralPath (Join-Path $dir 'msvcp140.dll') -Value 'x'
        Test-VcRuntime -SystemDir $dir | Should -BeTrue
    }

    It 'en esta maquina, con Windows normal, se detecta' {
        Test-VcRuntime | Should -BeTrue
    }
}
