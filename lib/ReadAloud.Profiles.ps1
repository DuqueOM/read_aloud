#
# ReadAloud.Profiles.ps1
# Cuanto del equipo puede usar Yomika-Voice (DeviceProfile, docs\adr\0022). Un
# perfil no cambia los ajustes guardados: mientras este elegido manda sobre
# unos cuantos, y al volver a Automatico valen los de siempre.
# Get-* y Limit-* solo deciden; Update-* se lo aplican al residente, con sus
# variables. No abre procesos ni mide nada. Todo el archivo es ASCII.
#

$script:RA_Profiles = @('auto', 'limited', 'balanced', 'maximum')

function Get-ProfilePolicy {
    # La politica de un perfil.
    #   Id            el elegido; uno desconocido es 'auto'
    #   Limited       si se aplica la politica de equipo limitado
    #   Overrides     los ajustes sobre los que manda, con su valor
    #   GpuAllowed    si se puede cargar algo en la tarjeta
    #   SingleOwner   un solo modelo pesado en la tarjeta: la voz propia o el
    #                 traductor, nunca los dos
    #   BestTranslator  el traductor de mas calidad que quepa, aunque la voz
    #                 propia tenga que cerrarse mientras traduce
    #   MaxThreads    tope de hilos del traductor (0, sin tope)
    #   LowPriority   el traductor, por debajo de los demas programas
    # Automatico se decide por lo que el equipo tiene, no por lo que queda
    # libre: asi no cambia de motor al rozar un limite. En uno pequeno solo
    # toca lo que tambien esta en automatico.
    param([string]$Name, [double]$RamTotalMiB = 0, [int]$Processors = 0, [hashtable]$Settings = @{})

    $id = ([string]$Name).ToLowerInvariant()
    if ($script:RA_Profiles -notcontains $id) { $id = 'auto' }
    $p = @{ Id = $id; Limited = $false; Overrides = @{}; GpuAllowed = $true; SingleOwner = $false; BestTranslator = $false; MaxThreads = 0; LowPriority = $false }
    $pequeno = ($RamTotalMiB -gt 0 -and $RamTotalMiB -le 4608) -or ($Processors -gt 0 -and $Processors -le 2)
    $hilos = [Math]::Max(1, [Math]::Min(2, $Processors - 1))
    switch ($id) {
        'auto' {
            if (-not $pequeno) { break }
            $p.Limited = $true; $p.MaxThreads = $hilos; $p.LowPriority = $true
            if ([string]$Settings.BasicVoice -eq 'auto') { $p.Overrides.BasicVoice = 'piper' }
            if ([string]$Settings.TranslateQuality -eq 'auto') { $p.Overrides.TranslateQuality = 'basic' }
        }
        'limited' {
            $p.Limited = $true; $p.GpuAllowed = $false; $p.MaxThreads = $hilos; $p.LowPriority = $true
            $p.Overrides = @{ BasicVoice = 'piper'; TranslateQuality = 'basic'; TranslateDevice = 'cpu' }
        }
        'balanced' {
            $p.SingleOwner = $true
            $p.Overrides = @{ TranslatePriority = 'voice'; TranslateDevice = 'auto' }
        }
        'maximum' {
            $p.BestTranslator = $true
            $p.Overrides = @{ Performance = 'rapido'; TranslateQuality = 'high'; TranslatePriority = 'auto'; TranslateDevice = 'auto' }
        }
    }
    return $p
}

function Get-ProfileValue {
    # El valor que vale ahora de un ajuste: el del perfil o, si no manda sobre
    # el, el guardado.
    param([hashtable]$Policy, [hashtable]$Settings, [string]$Name)
    if ($Policy -and $Policy.Overrides.ContainsKey($Name)) { return $Policy.Overrides[$Name] }
    return $Settings[$Name]
}

function Limit-VoiceToProfile {
    # Lo que dice Resolve-LanguageVoice, con el perfil encima: sin permiso para
    # usar la tarjeta, la voz de Qwen se queda guardada pero lee la basica.
    param([hashtable]$Policy, [hashtable]$Voice)
    if ($Policy -and -not $Policy.GpuAllowed -and $Voice.Engine -eq 'qwen') { return @{ Engine = 'piper'; VoiceId = ''; VoiceDir = ''; Reason = '' } }
    return $Voice
}

function Get-ProfileCost {
    # Lo mas que puede llegar a ocupar el perfil Maximo, en MiB, con lo que hay
    # instalado: la voz propia leyendo o el traductor mas grande, el mayor de
    # los dos (si no caben juntos se turnan) y, si caben, la suma. Y los
    # margenes, que no se tocan tampoco en Maximo.
    param([object[]]$Translators, [hashtable]$Voice, [double]$GpuTotalMiB)

    $voz = 0.0; $ramVoz = 0.0
    if ($Voice.QwenAvailable) { $voz = [double]$Voice.QwenResidentMiB + [double]$Voice.QwenReadingMiB; $ramVoz = [double]$Voice.QwenRamMiB }
    $grande = @($Translators | Where-Object { $null -ne $_ -and $_.Engine -eq 'llama' } | Sort-Object { [double]$_.FileMiB } -Descending) | Select-Object -First 1
    $traductor = $(if ($null -ne $grande) { [double]$grande.FileMiB + [double]$grande.CacheMiB + 400 } else { 0.0 })
    $juntos = $voz + $traductor + 600 -le $GpuTotalMiB
    $enTarjeta = $GpuTotalMiB -gt 0 -and $traductor + 600 -le $GpuTotalMiB
    if (-not $enTarjeta) { $gpu = $voz } elseif ($juntos) { $gpu = $voz + $traductor } else { $gpu = [Math]::Max($voz, $traductor) }
    return @{
        GpuMiB   = $gpu
        # Sin sitio en la tarjeta, el traductor va en la RAM.
        RamMiB   = $ramVoz + $(if ($traductor -gt 0 -and -not $enTarjeta) { [Math]::Ceiling(1.25 * [double]$grande.FileMiB) } else { 0.0 })
        # La voz propia se cierra mientras traduce el modelo grande.
        Suspends = ($voz -gt 0 -and $traductor -gt 0 -and $enTarjeta -and -not $juntos)
    }
}

function Update-ProfilePolicy {
    $script:perfil = Get-ProfilePolicy -Name ([string]$settings.DeviceProfile) -RamTotalMiB $ramTotalMiB -Processors $procesadores -Settings $settings
    Write-DaemonLog ('Perfil del equipo: {0}{1}.' -f $script:perfil.Id, $(if ($script:perfil.Id -eq 'auto' -and $script:perfil.Limited) { ', como equipo limitado' } else { '' }))
}

function Update-ProfileOptions {
    # Lo que el perfil le manda al hilo de traduccion, que lo lee en cada una.
    $translateConfig.Quality = [string](Get-ProfileValue $script:perfil $settings 'TranslateQuality')
    $translateConfig.Priority = [string](Get-ProfileValue $script:perfil $settings 'TranslatePriority')
    $translateConfig.Where = [string](Get-ProfileValue $script:perfil $settings 'TranslateDevice')
    foreach ($k in 'GpuAllowed', 'SingleOwner', 'BestTranslator', 'MaxThreads', 'LowPriority') { $translateConfig[$k] = $script:perfil[$k] }
    $translateConfig.Refresh = $true
}
