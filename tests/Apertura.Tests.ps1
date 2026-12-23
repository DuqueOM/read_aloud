# El acceso directo avisa al lector abierto por su tuberia, sin esperar a PowerShell.
Describe 'Acceso directo de Ajustes' {
    It 'manda la orden a la tuberia de su propia copia' {
        $app = Join-Path $TestDrive 'app con espacio'
        [void](New-Item -ItemType Directory "$app\lib" -Force)
        Copy-Item "$PSScriptRoot/../abrir_ajustes_read_aloud.vbs" $app
        $id = [guid]::NewGuid().ToString('N')
        $core = [IO.File]::ReadAllText("$PSScriptRoot/../lib/ReadAloud.Core.ps1")
        $core.Contains("'read_aloud_pipe'") | Should -BeTrue
        [IO.File]::WriteAllText("$app\lib\ReadAloud.Core.ps1", $core.Replace("'read_aloud_pipe'", "'read_aloud_pipe_lab_$id'"))
        # La confirmacion de siempre, reducida a dejar constancia.
        [IO.File]::WriteAllText("$app\read_aloud.ps1", 'param([switch]$ShowSettings) if ($ShowSettings) { Set-Content -LiteralPath "$PSScriptRoot\confirmado" 1 }')
        $server = [IO.Pipes.NamedPipeServerStream]::new("read_aloud_pipe_lab_$id", 'In', 1, 'Byte', 'Asynchronous')
        try {
            $espera = $server.WaitForConnectionAsync()
            $p = Start-Process wscript.exe -ArgumentList '//B', "`"$app\abrir_ajustes_read_aloud.vbs`"" -PassThru
            $espera.Wait(10000) | Should -BeTrue
            $linea = [IO.StreamReader]::new($server).ReadLine()
            ($linea | ConvertFrom-Json).cmd | Should -Be 'settings'
            [void]$p.WaitForExit(10000)
        } finally { $server.Dispose() }
        $r = [Diagnostics.Stopwatch]::StartNew()
        while (!(Test-Path -LiteralPath "$app\confirmado") -and $r.Elapsed.TotalSeconds -lt 15) { Start-Sleep -Milliseconds 100 }
        Test-Path -LiteralPath "$app\confirmado" | Should -BeTrue
    }
}
