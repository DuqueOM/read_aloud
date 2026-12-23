#
# copia_aislada.ps1
# Copia desechable del lector para probarla de verdad sin tocar el que se usa a
# diario: otra tuberia, otro mutex, sin atajos ni actualizaciones, con sus
# propios datos y sin voces personales.
#
#   . .\tools\copia_aislada.ps1
#   New-IsolatedCopy -Target D:\tmp\copia -Id prueba -Resources D:\copia\read_aloud_piper
#
# Cerrada por defecto: el residente de la copia empieza siendo un tope que se
# niega a arrancar, y el de verdad solo se escribe al final, si no falta nada.
# Ese comprueba lo mismo en cada arranque, antes de cargar lib\, crear el mutex,
# abrir la tuberia o registrar atajos: una copia a medias, o a la que alguien le
# repone un archivo original, sale con codigo 64. Todo el archivo es ASCII.
#

function Get-IsolationGap {
    # Lo que le falta a una copia para no chocar con el lector habitual; vacio,
    # si esta aislada. Mira los valores que valdrian al arrancar, no el texto:
    # tambien cuenta lo que cambie runtime\ajustes.json.
    param([string]$App, [string]$Daemon = (Join-Path $App 'read_aloud_daemon.ps1'))

    $falta = New-Object System.Collections.Generic.List[string]
    try {
        . (Join-Path $App 'lib\ReadAloud.Core.ps1')
        . (Join-Path $App 'lib\ReadAloud.Hotkeys.ps1')
        $p = Get-ReadAloudPaths
        $s = Get-ReadAloudSettings -Paths $p
        $raiz = [IO.Path]::GetFullPath($App).TrimEnd('\') + '\'
        if ([string]$p.PipeName -notlike 'read_aloud_pipe_lab_*') { $falta.Add('tuberia') }
        if (@((Get-ConfiguredHotkeys $s).Values | Where-Object { $_ }).Count) { $falta.Add('atajos') }
        if ($s.UpdateAuto -or $s.UpdateCheck) { $falta.Add('actualizaciones') }
        foreach ($d in 'RuntimeDir', 'TmpDir') { if (-not ([IO.Path]::GetFullPath([string]$p[$d]) + '\').StartsWith($raiz, [StringComparison]::OrdinalIgnoreCase)) { $falta.Add('datos'); break } }
        $voz = [string]$s.QwenWorkDir
        if ($voz -and (-not [IO.Path]::GetFullPath($voz).StartsWith($raiz, [StringComparison]::OrdinalIgnoreCase) -or
                [IO.Directory]::Exists([IO.Path]::Combine($voz, 'modelos\voz_app')))) { $falta.Add('voz') }
        # El nombre del mutex va entre comillas en el propio residente.
        $m = @([regex]::Matches([IO.File]::ReadAllText($Daemon), 'Threading\.Mutex\(\$true, ''([^'']+)'''))
        if ($m.Count -ne 1 -or $m[0].Groups[1].Value -notlike 'Global\read_aloud_daemon_lab_*') { $falta.Add('mutex') }
    } catch { $falta.Add('comprobacion: ' + $_.Exception.Message) }
    return , $falta.ToArray()
}

function Edit-IsolatedText {
    # Reemplazo que exige encontrar el texto una sola vez.
    param([string]$Path, [string]$Old, [string]$New)
    $t = [IO.File]::ReadAllText($Path)
    if ([regex]::Matches($t, [regex]::Escape($Old)).Count -ne 1) { throw "No esta una sola vez en $(Split-Path -Leaf $Path): $Old" }
    [IO.File]::WriteAllText($Path, $t.Replace($Old, $New), (New-Object Text.UTF8Encoding($true)))
}

function New-IsolatedCopy {
    # Settings: ajustes de la copia. Commands: ordenes de laboratorio que se
    # agregan a la tuberia (nombre -> codigo). StopAfter: solo para las pruebas,
    # deja la copia a medias en ese paso.
    param([Parameter(Mandatory)][string]$Target, [Parameter(Mandatory)][ValidatePattern('^[a-z0-9]+$')][string]$Id,
        [string]$Source = (Split-Path -Parent $PSScriptRoot), [string]$Resources = '', [hashtable]$Settings = @{}, [hashtable]$Commands = @{},
        [ValidateSet('', 'tope', 'archivos', 'tuberia', 'atajos', 'ajustes')][string]$StopAfter = '')

    if (Test-Path -LiteralPath $Target) { throw "Ya existe $Target" }
    [void](New-Item -ItemType Directory -Path $Target)
    $daemon = Join-Path $Target 'read_aloud_daemon.ps1'
    [IO.File]::WriteAllText($daemon, "[Console]::Error.WriteLine('Copia de prueba sin terminar: no arranca.')`r`nexit 64`r`n")
    if ($StopAfter -eq 'tope') { return }

    foreach ($d in 'lib', 'config', 'iconos') { Copy-Item -LiteralPath (Join-Path $Source $d) -Destination (Join-Path $Target $d) -Recurse }
    foreach ($f in 'VERSION', 'CHANGELOG.md') { Copy-Item -LiteralPath (Join-Path $Source $f) -Destination $Target }
    Copy-Item -LiteralPath (Join-Path $Source 'tools\copia_aislada.ps1') -Destination $Target
    if ($Resources) { Copy-Item -LiteralPath $Resources -Destination (Join-Path $Target 'read_aloud_piper') -Recurse }
    foreach ($d in 'runtime', 'tmp') { [void](New-Item -ItemType Directory -Force -Path (Join-Path $Target "read_aloud_piper\$d")) }
    if ($StopAfter -eq 'archivos') { return }

    Edit-IsolatedText (Join-Path $Target 'lib\ReadAloud.Core.ps1') "'read_aloud_pipe'" "'read_aloud_pipe_lab_$Id'"
    if ($StopAfter -eq 'tuberia') { return }

    Edit-IsolatedText (Join-Path $Target 'lib\ReadAloud.Hotkeys.ps1') '$map[$name] = $value.Trim()' '$map[$name] = '''''
    if ($StopAfter -eq 'atajos') { return }

    # En la copia, al final de la funcion que junta los ajustes: valen aunque
    # runtime\ajustes.json guarde otra cosa solo los que no son del aislamiento.
    $todo = @{} + $Settings
    $todo.UpdateAuto = $false; $todo.UpdateCheck = $false
    $archivo = Join-Path $Target 'config\settings.psd1'
    $t = [IO.File]::ReadAllText($archivo)
    foreach ($k in @($todo.Keys | Sort-Object)) {
        $v = $todo[$k]
        $texto = $(if ($v -is [bool]) { if ($v) { '$true' } else { '$false' } } elseif ($v -is [string]) { "'" + $v.Replace("'", "''") + "'" }
            elseif ($v -is [hashtable]) { '@{ ' + ((@($v.Keys) | ForEach-Object { "'$_' = '$($v[$_])'" }) -join '; ') + ' }' } else { [string]::Format([Globalization.CultureInfo]::InvariantCulture, '{0}', $v) })
        $re = [regex]("(?m)^    $k\s*=[^\r\n]*")
        if ($re.IsMatch($t)) { $t = $re.Replace($t, [Text.RegularExpressions.MatchEvaluator] { param($m) "    $k = $texto" }.GetNewClosure(), 1) }
        else { $i = $t.LastIndexOf('}'); $t = $t.Substring(0, $i) + "    $k = $texto`r`n" + $t.Substring($i) }
    }
    [IO.File]::WriteAllText($archivo, $t, (New-Object Text.UTF8Encoding($true)))
    if ($StopAfter -eq 'ajustes') { return }

    # El residente de verdad, aparte hasta que todo este comprobado.
    $nuevo = "$daemon.nuevo"
    Copy-Item -LiteralPath (Join-Path $Source 'read_aloud_daemon.ps1') -Destination $nuevo
    Edit-IsolatedText $nuevo 'Global\read_aloud_daemon_v2' "Global\read_aloud_daemon_lab_$Id"
    Edit-IsolatedText $nuevo "`$ErrorActionPreference = 'Stop'`r`n`r`n# Lo heredan los motores" ("`$ErrorActionPreference = 'Stop'`r`n`r`n" +
        ". (Join-Path `$PSScriptRoot 'copia_aislada.ps1')`r`n`$sinAislar = Get-IsolationGap -App `$PSScriptRoot -Daemon `$PSCommandPath`r`n" +
        "if (`$sinAislar.Count) { [Console]::Error.WriteLine('Copia de prueba sin aislar, no arranca: ' + (`$sinAislar -join ', ')); exit 64 }`r`n`r`n# Lo heredan los motores")
    foreach ($c in $Commands.Keys) { Edit-IsolatedText $nuevo "            'measure' { Start-DeviceMeasure }" "            'measure' { Start-DeviceMeasure }`r`n            '$c' { $($Commands[$c]) }" }
    $falta = Get-IsolationGap -App $Target -Daemon $nuevo
    if ($falta.Count) { throw "La copia no quedo aislada: $($falta -join ', ')" }
    Move-Item -LiteralPath $nuevo -Destination $daemon -Force
}
