# Una copia de prueba incompleta no arranca (tools\copia_aislada.ps1). Lanza
# procesos de verdad, con carpetas temporales. Si el lector habitual esta
# abierto, no lo toca: su tuberia y su mutex son suyos y no se miran.

BeforeAll {
    $script:raiz = Split-Path -Parent $PSScriptRoot
    . (Join-Path $raiz 'tools\copia_aislada.ps1')
    $script:ps = (Get-Process -Id $PID).Path

    function Test-Habitual {
        # Si existen la tuberia o el mutex de siempre.
        $m = $null
        $hay = [Threading.Mutex]::TryOpenExisting('Global\read_aloud_daemon_v2', [ref]$m)
        if ($m) { $m.Dispose() }
        return $hay -or @([IO.Directory]::GetFiles('\\.\pipe\') -match 'read_aloud_pipe$').Count -gt 0
    }

    function Invoke-Daemon {
        # Arranca el residente de la copia y mira, mientras viva, si aparece algo
        # del lector habitual.
        param([string]$App)
        $abierto = Test-Habitual
        $i = New-Object Diagnostics.ProcessStartInfo($ps, "-NoProfile -ExecutionPolicy Bypass -STA -File `"$App\read_aloud_daemon.ps1`"")
        $i.UseShellExecute = $false; $i.CreateNoWindow = $true; $i.RedirectStandardError = $true; $i.RedirectStandardOutput = $true
        $p = [Diagnostics.Process]::Start($i)
        $err = $p.StandardError.ReadToEndAsync(); $toco = $false
        $c = [Diagnostics.Stopwatch]::StartNew()
        while (-not $p.HasExited -and $c.Elapsed.TotalSeconds -lt 30) { if (-not $abierto -and (Test-Habitual)) { $toco = $true }; Start-Sleep -Milliseconds 5 }
        $solo = $p.HasExited
        if (-not $solo) { $p.Kill(); $p.WaitForExit() }
        return @{ Solo = $solo; Codigo = $p.ExitCode; Error = $err.Result; Toco = $toco; Registro = (Test-Path "$App\read_aloud_piper\runtime\daemon.log") }
    }

    function New-Caso { param([hashtable]$Mas = @{}) $d = Join-Path $TestDrive ([guid]::NewGuid().ToString('N')); New-IsolatedCopy -Target $d -Id 'negativa' @Mas; return $d }

    function Assert-NoArranca {
        param($R, [string]$Dice)
        $R.Solo | Should -BeTrue
        $R.Codigo | Should -Be 64
        $R.Error | Should -Match $Dice
        $R.Toco | Should -BeFalse
        # El registro se abre antes que la tuberia y los atajos.
        $R.Registro | Should -BeFalse
    }
}

Describe 'Una copia a medias no arranca' {
    It 'si se corta despues de: <_>' -ForEach @('tope', 'archivos', 'tuberia', 'atajos', 'ajustes') {
        Assert-NoArranca (Invoke-Daemon (New-Caso @{ StopAfter = $_ })) 'sin terminar'
    }
}

Describe 'Una copia terminada a la que le falta algo no arranca' {
    BeforeAll { $script:buena = New-Caso }

    It 'completa, no le falta nada' { (Get-IsolationGap -App $buena).Count | Should -Be 0 }

    It '<Falta>' -ForEach @(
        @{ Falta = 'tuberia'; Archivo = 'lib\ReadAloud.Core.ps1' }
        @{ Falta = 'atajos'; Archivo = 'lib\ReadAloud.Hotkeys.ps1' }
        @{ Falta = 'actualizaciones'; Archivo = 'config\settings.psd1' }
    ) {
        # Repone el archivo original, como paso el 22 de diciembre.
        $app = Join-Path $TestDrive "sin-$Falta"
        Copy-Item $buena $app -Recurse
        Copy-Item (Join-Path $raiz $Archivo) (Join-Path $app $Archivo) -Force
        Assert-NoArranca (Invoke-Daemon $app) "sin aislar.*$Falta"
    }

    It 'actualizaciones activadas por los ajustes guardados' {
        $app = Join-Path $TestDrive 'sin-ajustes'
        Copy-Item $buena $app -Recurse
        [IO.File]::WriteAllText("$app\read_aloud_piper\runtime\ajustes.json", '{"UpdateAuto":true}')
        Assert-NoArranca (Invoke-Daemon $app) 'sin aislar.*actualizaciones'
    }

    It 'mutex' {
        $app = Join-Path $TestDrive 'sin-mutex'
        Copy-Item $buena $app -Recurse
        Edit-IsolatedText "$app\read_aloud_daemon.ps1" 'Global\read_aloud_daemon_lab_negativa' 'Global\read_aloud_daemon_v2'
        Assert-NoArranca (Invoke-Daemon $app) 'sin aislar.*mutex'
    }

    It 'voz: una carpeta de fuera o con una voz personal' {
        $app = Join-Path $TestDrive 'sin-voz'
        Copy-Item $buena $app -Recurse
        [IO.File]::WriteAllText("$app\read_aloud_piper\runtime\ajustes.json", (@{ QwenWorkDir = "$TestDrive" } | ConvertTo-Json))
        ((Get-IsolationGap -App $app) -contains 'voz') | Should -BeTrue
        [void](New-Item -ItemType Directory "$app\voz\modelos\voz_app")
        [IO.File]::WriteAllText("$app\read_aloud_piper\runtime\ajustes.json", (@{ QwenWorkDir = "$app\voz" } | ConvertTo-Json))
        Assert-NoArranca (Invoke-Daemon $app) 'sin aislar.*voz'
    }

    It 'sin el archivo que comprueba, tampoco' {
        $app = Join-Path $TestDrive 'sin-comprobar'
        Copy-Item $buena $app -Recurse
        Remove-Item "$app\copia_aislada.ps1"
        $r = Invoke-Daemon $app
        $r.Solo | Should -BeTrue; $r.Codigo | Should -Not -Be 0; $r.Registro | Should -BeFalse; $r.Toco | Should -BeFalse
    }

    It 'la comprobacion va antes que cualquier otra cosa del residente' {
        $e = $null
        $a = [Management.Automation.Language.Parser]::ParseFile("$buena\read_aloud_daemon.ps1", [ref]$null, [ref]$e)
        $e.Count | Should -Be 0
        $textos = @($a.EndBlock.Statements | Select-Object -First 4 | ForEach-Object { $_.Extent.Text })
        $textos[0] | Should -Match '^\$ErrorActionPreference'
        $textos[1] | Should -Match 'copia_aislada'
        $textos[2] | Should -Match 'Get-IsolationGap'
        $textos[3] | Should -Match 'exit 64'
    }
}
