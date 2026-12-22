#
# El hilo de voz entero (el $synthScript del lector) con motores en memoria: una
# lectura que ya sono con la voz propia no pasa a la basica sin que se pida.
# No abre procesos ni audio.
#

BeforeAll {
    $script:raiz = Split-Path -Parent $PSScriptRoot
    $arbol = [Management.Automation.Language.Parser]::ParseFile((Join-Path $raiz 'read_aloud_daemon.ps1'), [ref]$null, [ref]$null)
    $a = $arbol.Find({ param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$synthScript' }, $true)
    $cuerpo = $a.Right.Find({ param($n) $n -is [Management.Automation.Language.ScriptBlockAst] }, $true)
    $bucle = $cuerpo.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.WhileStatementAst] } | Select-Object -First 1
    $texto = $cuerpo.Extent.Text
    $corte = $bucle.Extent.StartOffset - $cuerpo.Extent.StartOffset
    # Las llaves del bloque sobran al crearlo desde el texto.
    $dobles = @'
    function Write-SynthLog { param($Message) $sync.Log.Enqueue([string]$Message) }
    function Test-GpuBusyFile { param($BusyFile) [bool]$sync.Ocupada }
    function Get-NvidiaFreeGB { 7.0 }
    function Get-RamAvailableMiB { [double]$sync.Ram }
    function Get-FreeMiB { 90000 }
    function Restore-QwenProcess { }
    function Close-IdleKokoro { }
    function Test-QwenReady { $processes.ContainsKey('qwen') -and -not $processes['qwen'].Process.HasExited }
    function Close-QwenForTranslation { $processes.Remove('qwen') }
    function Get-PiperProcess { param($Lang, $Key) if ($Key -eq 'qwen') { $sync.Cargas++; $processes['qwen'] = @{ Process = @{ HasExited = $false; ExitCode = 0; StartTime = [DateTime]::Now } } }; $processes[$Key] }
    function Invoke-SynthBatch {
        param([string]$Key, $Batch, [switch]$Final, [hashtable]$Info = @{})
        $quedan = New-Object System.Collections.Generic.List[object]
        foreach ($b in $Batch.ToArray()) {
            if ($Key -eq 'qwen' -and $sync.FallaEn -contains [int]$b.Index) {
                $processes.Remove('qwen'); foreach ($q in $Batch.ToArray() | Where-Object { $_.Index -ge $b.Index }) { $quedan.Add($q) }
                return @{ Batch = $quedan; Error = 'se cerro'; Canceled = $false; Hung = $false }
            }
            $sync.Hecho.Enqueue(('{0}:{1}:{2}' -f $b.Generation, $b.Index, $Key))
        }
        Start-Sleep -Milliseconds 20
        return @{ Batch = $quedan; Error = ''; Canceled = $false; Hung = $false }
    }

'@
    $script:hilo = $texto.Substring(1, $corte - 1) + $dobles + $texto.Substring($corte, $texto.Length - $corte - 1)

    function Start-Hilo {
        $lib = Join-Path $raiz 'lib'
        $cfg = @{
            CoreLib = "$lib\ReadAloud.Core.ps1"; PlayerLib = "$lib\ReadAloud.Player.ps1"; TextLib = "$lib\ReadAloud.Text.ps1"; CacheLib = "$lib\ReadAloud.Cache.ps1"
            EventsLib = "$lib\ReadAloud.Events.ps1"; VoicesLib = "$lib\ReadAloud.Voices.ps1"; LogFile = "$TestDrive\x.log"; EventLog = $false
            Engines = [hashtable]::Synchronized(@{ es = 'qwen'; en = 'qwen' }); Kokoro = @{ Active = $false; Langs = @() }; AudioCache = @{ Dir = "$TestDrive"; Minutes = 0; MaxBytes = 1 }
            Qwen = @{ BusyFile = ''; WaitSeconds = 0; Blocks = $false; Batch = 4; BatchChars = 900; MinRamMB = 2400; ReopenFreeGB = 6; Reopen = $true; ReadyFile = ''; Dirs = @{} }
        }
        $script:sync = [hashtable]::Synchronized(@{
            Generation = 1; RouteVersion = 0; VoiceBasic = ''; VoiceWait = $null; VoiceRamWait = $false; OwnVoiceGen = -1; QwenHold = $false; QwenWake = $false
            Priority = -1; PriorityGen = 0; PriorityJump = $false; AheadFloor = 0; AheadLimit = 999; AheadAt = 0; DiskWait = ''; Stopping = $false; ReloadSynth = $null
            SampleJob = $null; SynthGroup = $null; Ocupada = $false; Ram = 8000; Cargas = 0; FallaEn = @()
            SynthJobs = (New-Object 'Collections.Concurrent.ConcurrentQueue[object]'); Events = (New-Object 'Collections.Concurrent.ConcurrentQueue[object]')
            Hecho = (New-Object 'Collections.Concurrent.ConcurrentQueue[string]'); Log = (New-Object 'Collections.Concurrent.ConcurrentQueue[string]')
            SynthSignal = (New-Object Threading.AutoResetEvent($false)); PiperProcesses = @{}
        })
        $script:cfgHilo = $cfg
        $script:espacio = [runspacefactory]::CreateRunspace()
        $espacio.ApartmentState = 'MTA'; $espacio.ThreadOptions = 'ReuseThread'; $espacio.Open()
        $script:ps = [powershell]::Create()
        $ps.Runspace = $espacio
        $ps.Runspace.SessionStateProxy.SetVariable('sync', $sync)
        $ps.Runspace.SessionStateProxy.SetVariable('cfg', $cfg)
        [void]$ps.AddScript($hilo)
        $script:marcha = $ps.BeginInvoke()
    }
    function Add-Trabajo { param([int[]]$Indices, [int]$Lectura = 1) foreach ($i in $Indices) { $sync.SynthJobs.Enqueue(@{ Generation = $Lectura; Index = $i; Lang = 'es'; Text = ('Frase {0} de la lectura.' -f $i); Paragraph = 0; Wav = 'x'; Start = $null }) }; [void]$sync.SynthSignal.Set() }
    function Wait-Que { param([scriptblock]$Que, [int]$Segundos = 15) $r = [Diagnostics.Stopwatch]::StartNew(); while (-not (& $Que) -and $r.Elapsed.TotalSeconds -lt $Segundos) { Start-Sleep -Milliseconds 25 }; (& $Que) | Should -BeTrue -Because ("no llego: $Que. Errores: {0}. Registro: {1}" -f (@($ps.Streams.Error.ReadAll()) -join '; '), ($sync.Log -join ' | ')) }
}

Describe 'El hilo de voz espera a la voz propia en vez de cambiar' {
    BeforeEach { Start-Hilo }
    AfterEach {
        $sync.Stopping = $true; [void]$sync.SynthSignal.Set()
        [void]$marcha.AsyncWaitHandle.WaitOne(8000)
        # Leer Streams.Error sin ReadAll espera a que el hilo termine.
        (@($ps.Streams.Error.ReadAll()) -join '; ') | Should -Be ''
        $ps.Dispose(); $espacio.Dispose()
    }

    It 'sin RAM al volver de una pausa: no suena la basica, y sigue en orden al haberla' {
        Add-Trabajo 0, 1
        Wait-Que { $sync.Hecho.Count -eq 2 }
        # La pausa larga cerro la voz.
        $sync.FallaEn = @(2); $sync.Ram = 1500
        Add-Trabajo (2..6)
        Wait-Que { $null -ne $sync.VoiceWait }
        $sync.FallaEn = @()
        Start-Sleep -Milliseconds 700
        $sync.Hecho.Count | Should -Be 2
        $sync.SynthJobs.Count | Should -Be 5
    }

    It 'la tarjeta ocupada a mitad: espera, y al quedar libre sigue con la misma voz sin saltarse nada' {
        Add-Trabajo 0, 1
        Wait-Que { $sync.Hecho.Count -eq 2 }
        $sync.Ocupada = $true
        Add-Trabajo (2..6)
        Wait-Que { $null -ne $sync.VoiceWait -and $sync.VoiceWait.Reason -eq 'tarjeta_ocupada' }
        Start-Sleep -Milliseconds 600
        $sync.Hecho.Count | Should -Be 2
        $sync.Ocupada = $false
        Wait-Que { $sync.Hecho.Count -eq 7 }
        ($sync.Hecho -join ' ') | Should -Be ((0..6 | ForEach-Object { "1:${_}:qwen" }) -join ' ')
        Wait-Que { $null -eq $sync.VoiceWait }
        @($sync.Log | Where-Object { $_ -like 'La lectura espera*' }).Count | Should -Be 1
    }

    It 'si la persona sigue con la basica, continua desde la frase que tocaba' {
        Add-Trabajo 0, 1
        Wait-Que { $sync.Hecho.Count -eq 2 }
        $sync.QwenHold = $true
        Add-Trabajo 2, 3
        Wait-Que { $null -ne $sync.VoiceWait }
        $sync.VoiceBasic = '1/0'; [void]$sync.SynthSignal.Set()
        Wait-Que { $sync.Hecho.Count -eq 4 }
        ($sync.Hecho -join ' ') | Should -Be '1:0:qwen 1:1:qwen 1:2:es 1:3:es'
        $sync.VoiceWait | Should -BeNullOrEmpty
    }

    It 'otra lectura no hereda la espera: empieza enseguida con la basica' {
        Add-Trabajo 0
        Wait-Que { $sync.Hecho.Count -eq 1 }
        $sync.QwenHold = $true
        Add-Trabajo 1, 2
        Wait-Que { $null -ne $sync.VoiceWait }
        $sync.Generation = 2
        Add-Trabajo -Indices 0, 1 -Lectura 2
        Wait-Que { $sync.Hecho.Count -eq 3 }
        ($sync.Hecho -join ' ') | Should -Be '1:0:qwen 2:0:es 2:1:es'
        $sync.VoiceWait | Should -BeNullOrEmpty
    }

    It 'si la voz falla a mitad del grupo, lo que falta espera y vuelve en su sitio' {
        $sync.FallaEn = @(3)
        Add-Trabajo (0..6)
        Wait-Que { $null -ne $sync.VoiceWait -and $sync.VoiceWait.Reason -eq 'qwen_fallo' }
        @($sync.Hecho | Where-Object { $_ -notlike '*:qwen' }).Count | Should -Be 0
        $cfgHilo.Engines['es'] | Should -Be 'qwen' -Because 'no se cambia la sesion entera a la basica'
        $sync.VoiceBasic = '1/0'; [void]$sync.SynthSignal.Set()
        Wait-Que { $sync.Hecho.Count -eq 7 }
        (@($sync.Hecho | ForEach-Object { [int]($_ -split ':')[1] }) -join ' ') | Should -Be '0 1 2 3 4 5 6'
    }

    It 'si falla antes de sonar nada, lee la basica como siempre' {
        $sync.FallaEn = @(0)
        Add-Trabajo 0, 1
        Wait-Que { $sync.Hecho.Count -eq 2 }
        ($sync.Hecho -join ' ') | Should -Be '1:0:es 1:1:es'
        $sync.VoiceWait | Should -BeNullOrEmpty
    }
}
