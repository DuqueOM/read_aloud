#
# prueba_acotada.ps1
# Lanza una prueba pesada con un presupuesto: no puede agotar el equipo.
#
#   .\tools\prueba_acotada.ps1 -MaxCommitMB 3000 -Seconds 110 powershell.exe -NoProfile -File .\docs\auditoria\H5\anticipada-fisico.ps1 -App D:\copia
#
# La prueba y todo lo que ella abra van en un Job Object de Windows: al llegar al
# tope de memoria comprometida le falla la reserva a la prueba, no al equipo, y
# no puede abrir mas procesos que los previstos. Antes de empezar, y cada segundo,
# se mira lo que le queda libre al equipo. Si baja del minimo, se avisa a la
# prueba para que cierre bien y, si no lo hace, se cierra entera. Codigo 65: no
# empezo; 66: se corto. Si este guion muere, Windows cierra la prueba.
#
# Los programas de la tienda de Windows (WindowsApps, a veces tambien pwsh.exe) no
# sirven: lo que abren sale del Job Object. Por eso se usa powershell.exe.
#
# Con punto (. .\tools\prueba_acotada.ps1) solo carga las funciones. Los guiones
# fisicos llaman a Assert-BoundedTest y se niegan a correr sin presupuesto.
# Todo el archivo es ASCII.
#
[CmdletBinding(PositionalBinding = $false)]
param(
    [int]$MaxCommitMB = 3000, [int]$MaxProcesses = 24, [int]$Seconds = 110,
    [int]$MinFreeRamMB = 1000, [int]$MinFreeCommitMB = 3000, [int]$MinFreeDiskMB = 4000,
    # 0: la prueba no usa la tarjeta. NeedVramMB, lo que tiene que haber libre al empezar.
    [int]$MinFreeVramMB = 0, [int]$NeedVramMB = 0,
    [Parameter(Position = 0, ValueFromRemainingArguments)][string[]]$Command
)

if (-not ('ReadAloudJob' -as [type])) {
    Add-Type -TypeDefinition @'
using System; using System.ComponentModel; using System.Runtime.InteropServices;
public static class ReadAloudJob {
    [StructLayout(LayoutKind.Sequential)] struct Basic { public long ProcTime, JobTime; public uint Flags; public UIntPtr MinWs, MaxWs; public uint ActiveProcesses; public UIntPtr Affinity; public uint Priority, Scheduling; }
    [StructLayout(LayoutKind.Sequential)] struct Extended { public Basic Info; public ulong a, b, c, d, e, f; public UIntPtr ProcessMemory, JobMemory, PeakProcess, PeakJob; }
    [DllImport("kernel32", SetLastError = true, CharSet = CharSet.Unicode)] static extern IntPtr CreateJobObject(IntPtr sa, string name);
    [DllImport("kernel32", SetLastError = true)] static extern bool SetInformationJobObject(IntPtr job, int kind, ref Extended info, int size);
    [DllImport("kernel32", SetLastError = true)] static extern bool QueryInformationJobObject(IntPtr job, int kind, ref Extended info, int size, IntPtr got);
    [DllImport("kernel32", SetLastError = true)] static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
    [DllImport("kernel32", SetLastError = true)] static extern bool TerminateJobObject(IntPtr job, uint code);
    const uint Kill = 0x2000, Memory = 0x200, Active = 8;
    static readonly int Size = Marshal.SizeOf(typeof(Extended));
    public static IntPtr Create(long bytes, int processes) {
        IntPtr job = CreateJobObject(IntPtr.Zero, null); if (job == IntPtr.Zero) throw new Win32Exception();
        var x = new Extended(); x.Info.Flags = Kill | Memory | Active; x.Info.ActiveProcesses = (uint)processes; x.JobMemory = new UIntPtr((ulong)bytes);
        if (!SetInformationJobObject(job, 9, ref x, Size)) throw new Win32Exception(); return job; }
    public static void Add(IntPtr job, IntPtr process) { if (!AssignProcessToJobObject(job, process)) throw new Win32Exception(); }
    public static long Peak(IntPtr job) { var x = new Extended(); return QueryInformationJobObject(job, 9, ref x, Size, IntPtr.Zero) ? (long)x.PeakJob.ToUInt64() : -1; }
    public static void End(IntPtr job) { TerminateJobObject(job, 66); }
    // Si este proceso va dentro de un presupuesto con los dos topes.
    public static bool Bounded() { var x = new Extended(); return QueryInformationJobObject(IntPtr.Zero, 9, ref x, Size, IntPtr.Zero) && (x.Info.Flags & (Memory | Active)) == (Memory | Active); }
}
'@
}

function Get-TestResources {
    # Lo que le queda libre al equipo, en MB. VRAM: -1 si no se pide o no se sabe.
    param([switch]$Card, [string]$Folder = $env:TEMP)
    $os = Get-CimInstance Win32_OperatingSystem -Property FreePhysicalMemory, FreeVirtualMemory
    $vram = -1
    if ($Card) { try { $vram = [int](@(& nvidia-smi --query-gpu=memory.free --format=csv,noheader,nounits 2>$null)[0]) } catch { $vram = -1 } }
    return @{ RamMB = [int]($os.FreePhysicalMemory / 1KB); CommitMB = [int]($os.FreeVirtualMemory / 1KB)
              DiskMB = [long]((New-Object IO.DriveInfo([IO.Path]::GetPathRoot([IO.Path]::GetFullPath($Folder)))).AvailableFreeSpace / 1MB); VramMB = $vram }
}

function Get-BudgetGap {
    # Que falta para empezar o seguir; vacio, si hay de todo. Al empezar tiene que
    # caber ademas lo que la prueba puede llegar a comprometer.
    param([hashtable]$Free, [hashtable]$Budget, [switch]$Starting)
    $falta = New-Object System.Collections.Generic.List[string]
    $pide = $(if ($Starting) { [int]$Budget.MaxCommitMB } else { 0 })
    if ($Free.RamMB -lt $Budget.MinFreeRamMB) { $falta.Add("RAM: $($Free.RamMB) MB libres, minimo $($Budget.MinFreeRamMB)") }
    if ($Free.CommitMB -lt $Budget.MinFreeCommitMB + $pide) { $falta.Add("memoria comprometida: $($Free.CommitMB) MB libres, minimo $($Budget.MinFreeCommitMB + $pide)") }
    if ($Free.DiskMB -lt $Budget.MinFreeDiskMB) { $falta.Add("disco: $($Free.DiskMB) MB libres, minimo $($Budget.MinFreeDiskMB)") }
    $tarjeta = [Math]::Max([int]$Budget.MinFreeVramMB, $(if ($Starting) { [int]$Budget.NeedVramMB } else { 0 }))
    # Una lectura fallida de la tarjeta impide empezar, pero no corta lo empezado.
    if ($tarjeta -gt 0 -and $Free.VramMB -lt $tarjeta -and ($Starting -or $Free.VramMB -ge 0)) { $falta.Add("tarjeta: $($Free.VramMB) MB libres, minimo $tarjeta") }
    return , $falta.ToArray()
}

function Test-LeavesJob {
    # Si lo que abra este programa se saldria del presupuesto.
    param([string]$Program)
    $c = Get-Command $Program -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    return ($null -ne $c -and $c.Source -like '*\WindowsApps\*')
}

function Assert-BoundedTest {
    # Para los guiones fisicos: al empezar y en sus esperas.
    if (-not [ReadAloudJob]::Bounded()) { throw 'Prueba sin presupuesto de recursos: se lanza con tools\prueba_acotada.ps1' }
    if ((Get-Process -Id $PID).Path -like '*\WindowsApps\*') { throw 'Este PowerShell deja salir a sus procesos del presupuesto: usa powershell.exe' }
    if ($env:READ_ALOUD_PRUEBA_CORTE -and [IO.File]::Exists($env:READ_ALOUD_PRUEBA_CORTE)) { throw 'Prueba cortada: el equipo se quedaba sin recursos' }
}

function ConvertTo-TestArgument {
    param([string]$Value)
    if ($Value -ne '' -and $Value -notmatch '[\s"]') { return $Value }
    return '"' + ([regex]::Replace([regex]::Replace($Value, '(\\*)"', '$1$1\"'), '(\\+)$', '$1$1')) + '"'
}

function Invoke-BoundedTest {
    # Reader: de donde salen los recursos libres (las pruebas ponen numeros).
    param([Parameter(Mandatory)][string[]]$Command, [Parameter(Mandatory)][hashtable]$Budget, [int]$Seconds = 110, [scriptblock]$Reader = $null, [int]$GraceSeconds = 15)

    if (Test-LeavesJob $Command[0]) { throw "$($Command[0]) es de la tienda de Windows: lo que abre se sale del presupuesto. Usa powershell.exe" }
    $conTarjeta = ([int]$Budget.MinFreeVramMB + [int]$Budget.NeedVramMB) -gt 0
    if (-not $Reader) { $Reader = { Get-TestResources -Card:$conTarjeta } }
    $falta = Get-BudgetGap -Free (& $Reader) -Budget $Budget -Starting
    if ($falta.Count) { return @{ Code = 65; Reason = $falta -join '; '; PeakMB = 0; Seconds = 0.0 } }

    $corte = Join-Path $env:TEMP ('read_aloud_corte_{0}' -f [guid]::NewGuid().ToString('N'))
    $i = New-Object Diagnostics.ProcessStartInfo($Command[0], (@($Command | Select-Object -Skip 1 | ForEach-Object { ConvertTo-TestArgument $_ }) -join ' '))
    $i.UseShellExecute = $false
    $i.EnvironmentVariables['READ_ALOUD_PRUEBA_CORTE'] = $corte
    $job = [ReadAloudJob]::Create([long]$Budget.MaxCommitMB * 1MB, [int]$Budget.MaxProcesses)
    $reloj = [Diagnostics.Stopwatch]::StartNew(); $motivo = ''; $limite = [double]::MaxValue
    $p = [Diagnostics.Process]::Start($i)
    try {
        # Entra al presupuesto antes de que le de tiempo a abrir otro proceso.
        try { [ReadAloudJob]::Add($job, $p.Handle) } catch { if (-not $p.HasExited) { $p.Kill(); throw } }
        while (-not $p.WaitForExit(1000)) {
            if (-not $motivo) {
                if ($reloj.Elapsed.TotalSeconds -gt $Seconds) { $motivo = "tiempo: mas de $Seconds s" }
                else { $falta = Get-BudgetGap -Free (& $Reader) -Budget $Budget; if ($falta.Count) { $motivo = $falta -join '; ' } }
                if ($motivo) { [IO.File]::WriteAllText($corte, $motivo); $limite = $reloj.Elapsed.TotalSeconds + $GraceSeconds }
            } elseif ($reloj.Elapsed.TotalSeconds -gt $limite) { break }
        }
    } finally {
        $pico = [ReadAloudJob]::Peak($job)
        # Tambien si acabo bien: nada de lo que abrio la prueba se queda.
        [ReadAloudJob]::End($job); [void]$p.WaitForExit(5000)
        Remove-Item -LiteralPath $corte -Force -ErrorAction SilentlyContinue
    }
    return @{ Code = $(if ($motivo) { 66 } else { $p.ExitCode }); Reason = $motivo; PeakMB = [int]($pico / 1MB); Seconds = [Math]::Round($reloj.Elapsed.TotalSeconds, 1) }
}

if ($MyInvocation.InvocationName -ne '.') {
    if (-not $Command) { throw 'Falta el comando' }
    $r = Invoke-BoundedTest -Command $Command -Seconds $Seconds -Budget @{ MaxCommitMB = $MaxCommitMB; MaxProcesses = $MaxProcesses; MinFreeRamMB = $MinFreeRamMB
        MinFreeCommitMB = $MinFreeCommitMB; MinFreeDiskMB = $MinFreeDiskMB; MinFreeVramMB = $MinFreeVramMB; NeedVramMB = $NeedVramMB }
    if ($r.Reason) { [Console]::Error.WriteLine($(if ($r.Code -eq 65) { 'No empezo: ' } else { 'Cortada: ' }) + $r.Reason) }
    Write-Output ("presupuesto: pico pedido {0} MB, tope {1} MB, {2} s, codigo {3}" -f $r.PeakMB, $MaxCommitMB, $r.Seconds, $r.Code)
    exit $r.Code
}
