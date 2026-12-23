#
# ReadAloud.SettingsDownloads.ps1
# La pagina "Descargas y reparacion" de Ajustes: una fila por pieza, con su
# estado, y lo que se pide en ella. El trabajo lo hace setup.ps1 en segundo
# plano (-Component, -RemoveComponent, -Repair); aqui se lee su avance. La
# ventana la arma lib\ReadAloud.Settings.ps1, que llama a Initialize-Descargas.

$script:idsDePiezas = 'voices', 'kokoro', 'basic', 'high', '7b', 'dictionary'
$script:piezaEnMarcha = $null
$script:filasDePiezas = @{}
# Lo que permite el equipo (Get-ComponentLimits): se mira en otro hilo la
# primera vez que hace falta, porque nvidia-smi tarda.
$script:limitesEquipo = $null
$script:limitesPedido = $null

function Get-NombreDePieza {
    param([string]$Id)
    switch ($Id) {
        'voices'     { T 'Voces básicas (Piper)' }
        'kokoro'     { T 'Voz natural sin tarjeta gráfica (Kokoro)' }
        'basic'      { T 'Traducción básica (Bergamot)' }
        'high'       { T 'Traducción Alta (Hy-MT2 1.8B)' }
        '7b'         { T 'Traducción Alta, modelo grande (Hy-MT2 7B)' }
        'dictionary' { T 'Diccionario del panel' }
        'qwen'       { T 'Voces de alta calidad (Qwen3-TTS)' }
    }
}

function Get-EstadoDePieza {
    param([string]$Id)
    if ($null -eq $script:catalogoTraduccion) { $script:catalogoTraduccion = Read-PowerShellDataFile -Path (Join-Path $paths.ConfigDir 'traduccion.psd1') }
    $idiomas = [string[]]@(@(@('es') + @($settings.Languages)) | Where-Object { $_ } | ForEach-Object { ([string]$_).ToLowerInvariant() } | Select-Object -Unique)
    $voces = @{}
    foreach ($l in $idiomas) { $voces[$l] = Get-LanguageVoiceName -Settings $settings -Lang $l -Default (Get-LanguageDefaultVoice -Catalog $languageCatalog -Lang $l) }
    return Get-ComponentState -Id $Id -Paths $paths -Catalog $languageCatalog -TranslateCatalog $script:catalogoTraduccion -Langs $idiomas -Voices $voces
}

function Get-AvisoSinDiccionario {
    # Lo que dice la ventana del diccionario si no esta instalado.
    return (T 'El diccionario no está instalado. Son {0}.') -f (Format-ComponentSize (Get-EstadoDePieza 'dictionary').Missing)
}

function Get-ImpedimentoDePieza {
    # Por que este equipo no puede con esa pieza, o ''.
    param([string]$Id)
    switch (Get-ComponentBlock -Id $Id -Limits $script:limitesEquipo) {
        'avx2'  { return T 'El procesador de este equipo no tiene AVX2, que hace falta.' }
        'ram'   { return (T 'Este equipo tiene {0} GB de RAM y hacen falta 12.') -f [int][Math]::Round($script:limitesEquipo.RamGB) }
        'ram8'  { return (T 'Este equipo tiene {0} GB de RAM y hacen falta 8.') -f [int][Math]::Round($script:limitesEquipo.RamGB) }
        'vram'  { return T 'Pide una tarjeta NVIDIA de 8 GB.' }
    }
    return ''
}

function Request-LimitesEquipo {
    if ($null -ne $script:limitesEquipo -or $null -ne $script:limitesPedido) { return }
    $carpetas = [string[]]@()
    if (Test-QwenRuntime -QwenVoice $qwenVoice) { $carpetas = [string[]]@((Split-Path -Parent (Split-Path -Parent ([string]$qwenVoice.Python))), [string]$qwenVoice.HfHome) }
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript('param($lib, $carpetas) . (Join-Path $lib "ReadAloud.Core.ps1"); . (Join-Path $lib "ReadAloud.Components.ps1"); Get-ComponentLimits -Folders $carpetas').AddArgument($paths.LibDir).AddArgument($carpetas)
    $script:limitesPedido = @{ PS = $ps; Handle = $ps.BeginInvoke() }
    $script:limitesTimer.Start()
}

function Receive-LimitesEquipo {
    $p = $script:limitesPedido
    if ($null -eq $p) { $script:limitesTimer.Stop(); return }
    if (-not $p.Handle.IsCompleted) { return }
    $script:limitesTimer.Stop()
    $script:limitesPedido = $null
    try { $script:limitesEquipo = @($p.PS.EndInvoke($p.Handle))[0] } catch { Write-DaemonLog ('Descargas: no se pudo mirar el equipo ({0}).' -f $_.Exception.Message) }
    $p.PS.Dispose()
    # Sin el dato no se impide nada: setup.ps1 y el traductor deciden.
    if ($null -eq $script:limitesEquipo) { $script:limitesEquipo = @{ RamGB = 0.0; Avx2 = $true; VramGB = 0.0; FolderBytes = [long]0; Unknown = $true } }
    Update-Descargas
    Update-TraduccionPanel
}

function Set-BotonDePieza {
    param($Boton, [string]$Pieza, [string]$Texto, [bool]$Ver, [bool]$Activo, [string]$Ayuda)
    $Boton.Content = $Texto
    $Boton.Visibility = Get-Visibilidad $Ver
    $Boton.IsEnabled = $Activo
    [Windows.Automation.AutomationProperties]::SetName($Boton, ('{0}: {1}' -f $Pieza, $Texto))
    [Windows.Automation.AutomationProperties]::SetHelpText($Boton, $Ayuda)
}

function Initialize-Descargas {
    # Las filas y los relojes, una sola vez.
    foreach ($id in $script:idsDePiezas) {
        $bajar = New-AjusteBoton -Texto '' -Etiqueta $id -AlPulsar { param($x, $e) Start-Pieza -Id $x.Tag -Accion 'bajar' }
        $quitar = New-AjusteBoton -Texto '' -Etiqueta $id -AlPulsar { param($x, $e) Start-Pieza -Id $x.Tag -Accion 'quitar' }
        $quitar.Margin = New-Object Windows.Thickness(8, 0, 0, 0)
        $botones = New-Object Windows.Controls.StackPanel
        $botones.Orientation = 'Horizontal'
        [void]$botones.Children.Add($bajar)
        [void]$botones.Children.Add($quitar)
        $fila = New-AjusteFila -Nombre (Get-NombreDePieza $id) -Claves (T 'descargar bajar instalar quitar borrar espacio')
        $fila.Content = $botones
        [void]$aj.DescargasFilas.Children.Add($fila)
        $script:filasDePiezas[$id] = @{ Fila = $fila; Bajar = $bajar; Quitar = $quitar }
    }
    # Qwen3-TTS se prepara aparte (Python y un modelo de varios GB): aqui solo
    # se dice si esta, y la guia explica como.
    $guia = New-AjusteBoton -Texto (T 'Ver la guía') -Etiqueta $null -AlPulsar { try { Start-Process (Get-DocUrl -Name 'voz-personalizada.md') } catch { Write-DaemonLog ('No se pudo abrir la guia de la voz: {0}' -f $_.Exception.Message) } }
    $script:filasDePiezas.qwen = @{ Fila = (New-AjusteFila -Nombre (Get-NombreDePieza 'qwen') -Control $guia) }
    [void]$aj.DescargasFilas.Children.Add($script:filasDePiezas.qwen.Fila)

    $aj.BtnReparar.Add_Click({ Start-Pieza -Accion 'reparar' })
    $aj.BtnAvanceCancelar.Add_Click({ Stop-Pieza })
    $aj.BtnAgregarAlta.Add_Click({ Show-Pagina 'descargas'; Start-Pieza -Id 'high' -Accion 'bajar' })
    $script:limitesTimer = New-Object Windows.Threading.DispatcherTimer
    $script:limitesTimer.Interval = [timespan]::FromMilliseconds(100)
    $script:limitesTimer.Add_Tick({ Receive-LimitesEquipo })
    $script:piezaTimer = New-Object Windows.Threading.DispatcherTimer
    $script:piezaTimer.Interval = [timespan]::FromMilliseconds(500)
    $script:piezaTimer.Add_Tick({ Update-AvanceDePieza })
}

function Update-Descargas {
    # El estado de cada pieza, como esta en el disco.
    $libre = $null -eq $script:idiomaEnMarcha
    foreach ($id in $script:idsDePiezas) {
        $e = Get-EstadoDePieza $id
        $nombre = Get-NombreDePieza $id
        $impide = $(if ($e.State -eq 'installed') { '' } else { Get-ImpedimentoDePieza $id })
        $texto = switch ($e.State) {
            'installed' { (T 'En este equipo · {0}') -f (Format-ComponentSize $e.Disk) }
            'partial'   { (T 'A medias · faltan {0} de {1}') -f (Format-ComponentSize $e.Missing), ($e.Hosts -join (T ' y ')) }
            default     { (T 'Sin instalar · {0} de {1}') -f (Format-ComponentSize $e.Missing), ($e.Hosts -join (T ' y ')) }
        }
        if ($impide) { $texto += '. ' + $impide }
        $f = $script:filasDePiezas[$id]
        Set-FilaAyuda $f.Fila $texto
        # Las que piden un equipo grande esperan a saber si este puede.
        $sabe = $id -notin 'high', '7b', 'kokoro' -or $null -ne $script:limitesEquipo
        Set-BotonDePieza $f.Bajar $nombre $(if ($e.State -eq 'partial') { T 'Completar' } else { T 'Descargar' }) ($e.State -ne 'installed') ($libre -and $sabe -and -not $impide) $texto
        # Sin las voces no se lee nada: se quitan desde su idioma.
        Set-BotonDePieza $f.Quitar $nombre (T 'Quitar') ($id -ne 'voices' -and $e.State -ne 'missing') $libre $texto
    }
    $hayQwen = Test-QwenRuntime -QwenVoice $qwenVoice
    Set-FilaAyuda $script:filasDePiezas.qwen.Fila $(if (-not $hayQwen) { T 'Sin instalar. Se prepara aparte, con una tarjeta NVIDIA de 8 GB: la guía explica cómo.' }
        elseif ($null -ne $script:limitesEquipo -and $script:limitesEquipo.FolderBytes -gt 0) { (T 'En este equipo · {0}') -f (Format-ComponentSize $script:limitesEquipo.FolderBytes) }
        else { T 'En este equipo' })
    $aj.BtnReparar.IsEnabled = $libre
    Request-LimitesEquipo
    Update-Secciones
}

function Set-AvanceDePieza {
    # Lo que se ve arriba de la pagina. Porciento: -1, sin barra; -2, una barra
    # que solo dice que algo pasa.
    param([string]$Texto, [double]$Porciento = -1)
    $aj.AvanceTexto.Text = $Texto
    $aj.AvanceBloque.Visibility = Get-Visibilidad ($Texto -ne '')
    $aj.AvanceFila.Visibility = Get-Visibilidad ($Porciento -ne -1)
    $aj.AvanceBarra.IsIndeterminate = ($Porciento -eq -2)
    if ($Porciento -ge 0) { $aj.AvanceBarra.Value = $Porciento }
    $m = $script:piezaEnMarcha
    $aj.BtnAvanceCancelar.Visibility = Get-Visibilidad ($null -ne $m -and $m.Accion -ne 'quitar')
}

function Start-SetupDePieza {
    param([string[]]$Arguments, [string]$Avance, [string]$DownloadId)
    return Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -PassThru -ArgumentList (@(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $paths.Root 'setup.ps1') + '"'), '-NoStartupPrompt', '-DownloadId', $DownloadId, '-ProgressFile', ('"' + $Avance + '"')) + $Arguments)
}

function Start-Pieza {
    # Baja, quita o comprueba, despues de preguntar. Accion: bajar, quitar o
    # reparar. Los cambios de idiomas y de voces usan el mismo setup.ps1: se
    # hace una cosa a la vez ($script:idiomaEnMarcha).
    param([string]$Id = '', [string]$Accion)

    if ($null -ne $script:idiomaEnMarcha) { return }
    $nombre = $(if ($Id) { Get-NombreDePieza $Id } else { '' })
    $total = [long]0
    switch ($Accion) {
        'bajar' {
            $e = Get-EstadoDePieza $Id
            $total = $e.Missing
            $licencia = @{ voices = 'MIT'; basic = 'MPL 2.0'; high = 'Apache 2.0'; '7b' = 'Apache 2.0'; dictionary = 'CC BY 4.0, CC BY-SA 4.0'; kokoro = 'Apache 2.0' }[$Id]
            $pregunta = (T '¿Bajar {0}? Son {1} de {2}. Licencia: {3}.') -f $nombre, (Format-ComponentSize $total), ($e.Hosts -join (T ' y ')), $licencia
            $opciones = @('-Component', $Id)
        }
        'quitar' {
            $pregunta = (T '¿Quitar {0}? Va a la Papelera de reciclaje y se libera {1} al vaciarla. Se puede volver a bajar cuando quieras.') -f $nombre, (Format-ComponentSize (Get-EstadoDePieza $Id).Disk)
            $opciones = @('-RemoveComponent', $Id)
        }
        'reparar' {
            $pregunta = T '¿Comprobar lo instalado? Se revisa archivo por archivo, hasta un par de minutos, y solo se vuelve a bajar lo dañado, de su origen.'
            $opciones = @('-Repair')
        }
    }
    $respuesta = Invoke-SettingsDialog { [Windows.MessageBox]::Show($ajustesVentana, $pregunta, 'Yomika-Voice', 'YesNo', 'Question') }
    if ($respuesta -ne 'Yes') { return }

    # Los traductores abiertos tienen sus archivos en uso.
    if ($Accion -ne 'bajar' -and $Id -notin 'dictionary', 'kokoro') {
        $sync.TranslateJobs.Enqueue(@{ Kind = 'unload'; Id = 0 })
        [void]$sync.TranslateSignal.Set()
    }
    $avance = Join-Path $paths.RuntimeDir 'avance_pieza.txt'
    try {
        if (Test-Path -LiteralPath $avance) { Remove-Item -LiteralPath $avance -Force }
        $downloadId = [Guid]::NewGuid().ToString('N')
        $proceso = Start-SetupDePieza -Arguments $opciones -Avance $avance -DownloadId $downloadId
    } catch {
        Set-AvanceDePieza ((T 'No se pudo: {0}') -f $_.Exception.Message)
        return
    }
    $script:piezaEnMarcha = @{ DownloadId = $downloadId; Proceso = $proceso; Id = $Id; Accion = $Accion; Nombre = $nombre; Avance = $avance; TotalKB = $total / 1KB
        HechoKB = 0.0; Detalle = ''; UltimoKB = 0.0; Cancelada = $false }
    $script:idiomaEnMarcha = $script:piezaEnMarcha
    foreach ($b in $script:botonesDeIdioma) { $b.IsEnabled = $false }
    Write-DaemonLog ('Descargas: setup.ps1 {0}.' -f ($opciones -join ' '))
    Set-AvanceDePieza $(switch ($Accion) { 'bajar' { (T 'Bajando {0}...') -f $nombre } 'quitar' { (T 'Quitando {0}...') -f $nombre } 'reparar' { T 'Comprobando lo instalado...' } }) -2
    Update-Descargas
    $script:piezaTimer.Start()
}

function Stop-Pieza {
    # setup.ps1 y lo que tenga abierto (curl, la prueba). Lo ya instalado se
    # queda; lo que estaba a medias se borra al terminar.
    $m = $script:piezaEnMarcha
    if ($null -eq $m -or $m.Cancelada -or $m.Accion -eq 'quitar') { return }
    if ($m.Proceso.HasExited) { return }
    try {
        if ($PSVersionTable.PSVersion.Major -ge 7) {
            $m.Proceso.Kill($true)
        } else {
            & (Join-Path ([Environment]::SystemDirectory) 'taskkill.exe') /PID $m.Proceso.Id /T /F 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) { throw 'taskkill' }
        }
        $m.Cancelada = $true
    } catch {
        if (!$m.Proceso.HasExited) { Set-AvanceDePieza (T 'No se pudo cancelar. El proceso sigue activo.') }
    }
}

function Read-AvanceDePieza {
    param([string]$Path)
    $campos = @{}
    try { foreach ($l in [IO.File]::ReadAllLines($Path)) { $i = $l.IndexOf('='); if ($i -gt 0) { $campos[$l.Substring(0, $i)] = $l.Substring($i + 1) } } } catch { }
    return $campos
}

function Update-AvanceDePieza {
    $m = $script:piezaEnMarcha
    if ($null -eq $m) { $script:piezaTimer.Stop(); return }
    $c = Read-AvanceDePieza $m.Avance
    if ($m.Proceso.HasExited) { Complete-Pieza -Campos $c; return }
    if ($m.Cancelada -or $m.Accion -eq 'quitar') { return }

    # El archivo de avance cuenta cada descarga; la barra, la pieza entera.
    $bajadoKB = [double][string]$c.bajado_kb
    if ([string]$c.detalle -ne $m.Detalle) { $m.HechoKB += $m.UltimoKB; $m.Detalle = [string]$c.detalle }
    $m.UltimoKB = $bajadoKB
    $llevaKB = $m.HechoKB + $bajadoKB
    if ($m.Accion -eq 'reparar') {
        if ($bajadoKB -gt 0) { Set-AvanceDePieza ((T 'Bajando lo dañado: {0}') -f (Format-ComponentSize ($bajadoKB * 1KB))) -2 }
        else { Set-AvanceDePieza (T 'Comprobando lo instalado...') -2 }
    } elseif ($bajadoKB -gt 0 -and $m.TotalKB -gt 0) {
        Set-AvanceDePieza ((T 'Bajando {0}: {1} de {2}') -f $m.Nombre, (Format-ComponentSize ($llevaKB * 1KB)), (Format-ComponentSize ($m.TotalKB * 1KB))) ([Math]::Min(99.0, 100.0 * $llevaKB / $m.TotalKB))
    } elseif ($llevaKB -gt 0) {
        Set-AvanceDePieza ((T 'Instalando y probando {0}...') -f $m.Nombre) -2
    }
}

function Complete-Pieza {
    param([hashtable]$Campos)

    $m = $script:piezaEnMarcha
    $script:piezaTimer.Stop()
    $script:piezaEnMarcha = $null
    $script:idiomaEnMarcha = $null
    foreach ($b in $script:botonesDeIdioma) { $b.IsEnabled = $true }
    # Sin "fin" en el archivo, setup.ps1 no llego a terminar.
    $bien = $Campos.estado -eq 'fin' -and $Campos.codigo -eq '0'
    if ($m.Cancelada) { Remove-PartialDownloads -Paths $paths -DownloadId $m.DownloadId }
    $texto = $(if ($m.Cancelada) { T 'Cancelado. Lo que ya se había completado se queda.' }
        elseif (-not $bien) { (T 'No se pudo: {0}') -f $(if ($Campos.error) { $Campos.error } else { T 'el detalle queda en read_aloud_piper\runtime\setup.log.' }) }
        elseif ($m.Accion -eq 'quitar') { (T 'En la Papelera de reciclaje: {0}.') -f $m.Nombre }
        elseif ($m.Accion -eq 'bajar') { (T 'Listo: {0}.') -f $m.Nombre }
        elseif ([int]$Campos.reparados -gt 0) { (T 'Reparado. Descargas que se hicieron de nuevo: {0}.') -f $Campos.reparados }
        else { T 'Todo lo instalado está bien.' })
    Write-DaemonLog ('Descargas: {0} {1}: {2}' -f $m.Accion, $m.Id, $texto)
    Set-AvanceDePieza $texto

    # Lo que cambio se usa enseguida, sin reiniciar: el hilo de traduccion mira
    # otra vez que traductores hay y, si es el caso, abre el diccionario.
    $script:translatorsCheck = @{ At = [DateTime]::MinValue; Installed = $false }
    if ($null -ne $sync.TranslateStatus) { $sync.TranslateStatus.Installed = [string[]]@(Get-InstalledTranslators -TranslateDir $paths.TranslateDir | ForEach-Object { [string]$_.Id }) }
    $sync.TranslateJobs.Enqueue(@{ Kind = 'reload'; Id = 0; Dictionary = ($m.Id -in '', 'dictionary') })
    [void]$sync.TranslateSignal.Set()
    if ($m.Id -in '', 'kokoro') { Update-SynthSettings; Update-MotorNota; Update-VozAviso }
    Update-Descargas
    Update-TraduccionPanel
    Update-IdiomasVoces
    if (-not $ajustesVentana.IsVisible -and $null -ne $script:tray) { try { $script:tray.ShowBalloonTip(5000, 'Yomika-Voice', $texto, 'Info') } catch { } }
}
