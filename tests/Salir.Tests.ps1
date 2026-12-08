#
# Salir.Tests.ps1
# Que el proceso residente termine al salir (read_aloud.ps1 -Quit, Salir en la
# bandeja). El 7 dic 2026 se quedaba vivo con el mutex: Dispose() del hilo de
# la tuberia, parado en WaitForConnection(), no volvia nunca, y un lector nuevo
# no arrancaba. Se prueba con el bucle de la tuberia tal como esta en
# read_aloud_daemon.ps1, en una tuberia de nombre propio: no toca un lector
# abierto.

BeforeAll {
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Core.ps1')
    $script:daemon = (Resolve-Path (Join-Path $PSScriptRoot '..\read_aloud_daemon.ps1')).Path
    $script:daemonTexto = [IO.File]::ReadAllText($script:daemon)

    # El cuerpo de $pipeScript del proceso residente, sacado con el analizador.
    $ast = [Management.Automation.Language.Parser]::ParseFile($script:daemon, [ref]$null, [ref]$null)
    $asignacion = $ast.Find({
        param($n)
        $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$pipeScript'
    }, $true)
    $script:pipeScript = $asignacion.Right.Expression.ScriptBlock.GetScriptBlock().ToString()

    function Start-HiloDePrueba {
        # Como Start-BackgroundRunspace del proceso residente.
        param([string]$Nombre, [string]$Script, [hashtable]$Variables)
        $rs = [runspacefactory]::CreateRunspace()
        $rs.ApartmentState = 'MTA'
        $rs.ThreadOptions = 'ReuseThread'
        $rs.Open()
        foreach ($k in $Variables.Keys) { $rs.SessionStateProxy.SetVariable($k, $Variables[$k]) }
        $ps = [powershell]::Create()
        $ps.Runspace = $rs
        [void]$ps.AddScript($Script)
        return @{ Name = $Nombre; Runspace = $rs; PowerShell = $ps; Handle = $ps.BeginInvoke() }
    }
}

Describe 'Send-PipeWakeUp y Stop-BackgroundRunspace' {
    It 'el hilo de la tuberia del proceso residente sale al despertarlo y se cierra enseguida' {
        $script:pipeScript | Should -Match 'WaitForConnection\(\)'
        $sync = [hashtable]::Synchronized(@{
            Stopping = $false
            Requests = New-Object 'Collections.Concurrent.ConcurrentQueue[string]'
            Dispatcher = $null
        })
        $nombre = 'read_aloud_prueba_' + [guid]::NewGuid().ToString('N')
        $hilo = Start-HiloDePrueba -Nombre 'tuberia' -Script $script:pipeScript -Variables @{ sync = $sync; pipeName = $nombre }
        try {
            # La tuberia ya escucha: una orden llega a la cola.
            Send-ReadAloudCommand -PipeName $nombre -Command @{ cmd = 'ping' } -TimeoutMs 5000 | Should -Be 'ok'
            $limite = (Get-Date).AddSeconds(5)
            while ($sync.Requests.Count -lt 1 -and (Get-Date) -lt $limite) { Start-Sleep -Milliseconds 20 }
            $sync.Requests.Count | Should -Be 1

            # Con Stopping y sin cliente, el hilo sigue esperando: es lo que
            # dejaba colgado el cierre.
            Start-Sleep -Milliseconds 300
            $sync.Stopping = $true
            $hilo.Handle.AsyncWaitHandle.WaitOne(500) | Should -BeFalse

            $reloj = [Diagnostics.Stopwatch]::StartNew()
            Send-PipeWakeUp -PipeName $nombre -TimeoutMs 2000 | Should -BeTrue
            $siguen = @(Stop-BackgroundRunspace -Entries @($hilo) -TimeoutMs 5000)
            $reloj.Elapsed.TotalSeconds | Should -BeLessThan 3
            $siguen.Count | Should -Be 0
            $hilo.Handle.IsCompleted | Should -BeTrue
            [string]$hilo.Runspace.RunspaceStateInfo.State | Should -Be 'Closed'
        } finally {
            # Si fallo, que el hilo no deje viva la sesion de Pester.
            $sync.Stopping = $true
            if (-not $hilo.Handle.IsCompleted) {
                [void](Send-PipeWakeUp -PipeName $nombre -TimeoutMs 2000)
                [void]$hilo.Handle.AsyncWaitHandle.WaitOne(3000)
                try { $hilo.PowerShell.Dispose(); $hilo.Runspace.Dispose() } catch { }
            }
        }
    }

    It 'no se queda esperando a un hilo que no para, y lo devuelve por su nombre' {
        $evento = New-Object Threading.ManualResetEvent($false)
        $bloqueado = Start-HiloDePrueba -Nombre 'bloqueado' -Script '[void]$evento.WaitOne()' -Variables @{ evento = $evento }
        $libre = Start-HiloDePrueba -Nombre 'libre' -Script 'Start-Sleep -Milliseconds 100' -Variables @{}
        try {
            $reloj = [Diagnostics.Stopwatch]::StartNew()
            $siguen = @(Stop-BackgroundRunspace -Entries @($bloqueado, $libre) -TimeoutMs 500 -StopMs 300)
            $reloj.Elapsed.TotalSeconds | Should -BeLessThan 3
            $siguen | Should -Be @('bloqueado')
            [string]$libre.Runspace.RunspaceStateInfo.State | Should -Be 'Closed'
            [string]$bloqueado.Runspace.RunspaceStateInfo.State | Should -Be 'Opened'
        } finally {
            [void]$evento.Set()
            [void]$bloqueado.Handle.AsyncWaitHandle.WaitOne(3000)
            try { $bloqueado.PowerShell.Dispose(); $bloqueado.Runspace.Dispose() } catch { }
            $evento.Dispose()
        }
    }

    It 'acepta los hilos tal como los guarda el proceso residente (un List[object])' {
        $lista = New-Object System.Collections.Generic.List[object]
        $lista.Add((Start-HiloDePrueba -Nombre 'a' -Script 'Start-Sleep -Milliseconds 50' -Variables @{}))
        $lista.Add((Start-HiloDePrueba -Nombre 'b' -Script 'Start-Sleep -Milliseconds 50' -Variables @{}))
        @(Stop-BackgroundRunspace -Entries $lista.ToArray() -TimeoutMs 3000).Count | Should -Be 0
        foreach ($h in $lista) { [string]$h.Runspace.RunspaceStateInfo.State | Should -Be 'Closed' }
    }

    It 'sin nadie escuchando, Send-PipeWakeUp devuelve $false y no falla' {
        Send-PipeWakeUp -PipeName ('read_aloud_nadie_' + [guid]::NewGuid().ToString('N')) -TimeoutMs 100 | Should -BeFalse
    }
}

Describe 'El cierre de read_aloud_daemon.ps1' {
    BeforeAll {
        $i = $script:daemonTexto.IndexOf('[Windows.Threading.Dispatcher]::Run()')
        $script:cierre = $script:daemonTexto.Substring($i)
    }

    It 'despierta la tuberia antes de cerrar los hilos' {
        $despertar = $script:cierre.IndexOf('Send-PipeWakeUp -PipeName $paths.PipeName')
        $cerrar = $script:cierre.IndexOf('Stop-BackgroundRunspace -Entries')
        $despertar | Should -BeGreaterThan 0
        $cerrar | Should -BeGreaterThan $despertar
    }

    # @($runspaces) como argumento fallaba con "Argument types do not match"
    # (un List[object]) y el error se saltaba el mutex y el registro.
    It 'pasa los hilos con ToArray(), dentro de un try' {
        $script:cierre | Should -Match 'try \{\s+\$siguen = @\(Stop-BackgroundRunspace -Entries \$runspaces\.ToArray\(\)'
        $script:cierre | Should -Not -Match 'Entries @\(\$runspaces\)'
    }

    It 'no cierra un hilo con Dispose() sin saber si termino' {
        $script:cierre | Should -Not -Match '\$entry\.PowerShell\.Dispose\(\)'
        $script:cierre | Should -Not -Match '\$entry\.Runspace\.Dispose\(\)'
    }

    It 'suelta el mutex, lo anota y termina el proceso, en ese orden' {
        $soltar = $script:cierre.IndexOf('$mutex.ReleaseMutex()')
        $anotar = $script:cierre.IndexOf("Write-DaemonLog 'Proceso residente detenido.'")
        $salir = $script:cierre.IndexOf('[Environment]::Exit(')
        $soltar | Should -BeGreaterThan 0
        $anotar | Should -BeGreaterThan $soltar
        $salir | Should -BeGreaterThan $anotar
    }

    # [Environment]::Exit corta un hilo que no paro, pero tarda unos 2 s mas
    # que dejar terminar el script: solo se usa si queda alguno vivo.
    It 'usa [Environment]::Exit solo si queda un hilo vivo' {
        $script:cierre | Should -Match 'if \(\$quedanHilos\) \{ \[Environment\]::Exit\('
        ([regex]::Matches($script:cierre, '\[Environment\]::Exit\(')).Count | Should -Be 1
        $script:cierre | Should -Match '\$script:revisionActual, \$script:autoActualizacion'
    }

    It 'cada hilo de fondo lleva nombre, para el registro' {
        $llamadas = @([regex]::Matches($script:daemonTexto, '(?m)^Start-BackgroundRunspace .*$') | ForEach-Object { $_.Value })
        $llamadas.Count | Should -Be 3
        foreach ($l in $llamadas) { $l | Should -Match "-Name '\w+'" }
    }
}
