# Atajos de teclado globales dentro del proceso residente, sin AutoHotkey.
#
# La logica de texto (leer "Ctrl+Alt+V", validar una lista de atajos) no
# toca Windows y se prueba con Pester. Lo que si lo toca (registrar los
# atajos en una ventana, copiar la seleccion) vive en funciones aparte.
#
# Solo ASCII: el archivo se carga tambien desde Windows PowerShell 5.1.

# Todos los atajos de fabrica son Ctrl+Alt y una tecla, para que sean faciles
# de recordar. En los teclados en espanol Ctrl+Alt es AltGr, asi que se
# evitan las teclas que con AltGr escriben algo: Q (la @ del teclado
# latinoamericano), +, las cifras y la E (en el de Espana). Los corchetes
# piden Mayus en esos teclados, y Ctrl+Alt+Space y Ctrl+Alt+M suelen tenerlos
# otros programas. Por eso: X detener, P pausa, coma y punto para moverse, y
# R (rapido) y L (lento) para la velocidad. Ctrl+Alt+T queda para traducir.
$script:RA_HotkeyActions = [ordered]@{
    read    = @{ Setting = 'HotkeyRead';    Default = 'Ctrl+Alt+V'; Label = 'Leer lo seleccionado' }
    stop    = @{ Setting = 'HotkeyStop';    Default = 'Ctrl+Alt+X'; Label = 'Detener' }
    toggle  = @{ Setting = 'HotkeyToggle';  Default = 'Ctrl+Alt+P'; Label = 'Pausar o continuar' }
    back    = @{ Setting = 'HotkeyBack';    Default = 'Ctrl+Alt+,'; Label = 'Retroceder' }
    forward = @{ Setting = 'HotkeyForward'; Default = 'Ctrl+Alt+.'; Label = 'Avanzar' }
    faster  = @{ Setting = 'HotkeyFaster';  Default = 'Ctrl+Alt+R'; Label = 'Subir la velocidad' }
    slower  = @{ Setting = 'HotkeySlower';  Default = 'Ctrl+Alt+L'; Label = 'Bajar la velocidad' }
    translate = @{ Setting = 'HotkeyTranslate'; Default = 'Ctrl+Alt+T'; Label = 'Traducir lo seleccionado' }
}

# Combinaciones que Windows o casi todos los programas ya usan: registrarlas
# rompe algo ajeno. Ctrl+Shift+flechas es la seleccion por palabras.
$script:RA_ReservedHotkeys = @(
    'Ctrl+Shift+Left', 'Ctrl+Shift+Right', 'Ctrl+Shift+Up', 'Ctrl+Shift+Down',
    'Ctrl+Alt+Delete', 'Ctrl+Shift+Escape', 'Alt+F4', 'Alt+Tab', 'Win+L', 'Win+D'
)

function Get-HotkeyActions {
    return $script:RA_HotkeyActions
}

function Get-DefaultHotkeys {
    $map = [ordered]@{}
    foreach ($name in $script:RA_HotkeyActions.Keys) { $map[$name] = $script:RA_HotkeyActions[$name].Default }
    return $map
}

function Get-ConfiguredHotkeys {
    # Accion -> texto del atajo, segun los ajustes. Un ajuste vacio desactiva la
    # accion; uno que falta usa el valor por defecto.
    param($Settings)

    $map = [ordered]@{}
    foreach ($name in $script:RA_HotkeyActions.Keys) {
        $action = $script:RA_HotkeyActions[$name]
        $value = $action.Default
        if ($null -ne $Settings -and $Settings.ContainsKey($action.Setting) -and $null -ne $Settings[$action.Setting]) {
            $value = [string]$Settings[$action.Setting]
        }
        $map[$name] = $value.Trim()
    }
    return $map
}

# Nombre de la tecla -> codigo virtual. Los signos llevan tambien su caracter,
# para resolverlos con la distribucion del teclado al registrar.
function Get-HotkeyKeyTable {
    $t = @{}
    foreach ($c in 65..90) { $t[[string][char]$c] = @{ Vk = $c } }
    foreach ($c in 48..57) { $t[[string][char]$c] = @{ Vk = $c } }
    foreach ($n in 1..24) { $t["F$n"] = @{ Vk = 0x6F + $n } }
    $t['Space'] = @{ Vk = 0x20 }
    $t['Enter'] = @{ Vk = 0x0D }
    $t['Tab'] = @{ Vk = 0x09 }
    $t['Escape'] = @{ Vk = 0x1B }
    $t['Backspace'] = @{ Vk = 0x08 }
    $t['Insert'] = @{ Vk = 0x2D }
    $t['Delete'] = @{ Vk = 0x2E }
    $t['Home'] = @{ Vk = 0x24 }
    $t['End'] = @{ Vk = 0x23 }
    $t['PageUp'] = @{ Vk = 0x21 }
    $t['PageDown'] = @{ Vk = 0x22 }
    $t['Left'] = @{ Vk = 0x25 }
    $t['Up'] = @{ Vk = 0x26 }
    $t['Right'] = @{ Vk = 0x27 }
    $t['Down'] = @{ Vk = 0x28 }
    $t['MediaPlayPause'] = @{ Vk = 0xB3 }
    $t['MediaStop'] = @{ Vk = 0xB2 }
    $t['MediaNext'] = @{ Vk = 0xB0 }
    $t['MediaPrevious'] = @{ Vk = 0xB1 }
    $t[','] = @{ Vk = 0xBC; Char = ',' }
    $t['.'] = @{ Vk = 0xBE; Char = '.' }
    $t['['] = @{ Vk = 0xDB; Char = '[' }
    $t[']'] = @{ Vk = 0xDD; Char = ']' }
    $t['-'] = @{ Vk = 0xBD; Char = '-' }
    $t['='] = @{ Vk = 0xBB; Char = '=' }
    return $t
}

function ConvertFrom-HotkeySpec {
    # "Ctrl+Alt+V" -> @{ Modifiers; Vk; Char; Text }, o $null si no se entiende.
    # Modificadores de RegisterHotKey: Alt 1, Ctrl 2, Shift 4, Win 8.
    param([string]$Spec)

    if ([string]::IsNullOrWhiteSpace($Spec)) { return $null }

    $mods = 0
    $key = $null
    $tokens = @($Spec.Trim() -split '\s*\+\s*(?=.)')

    foreach ($raw in $tokens) {
        $token = $raw.Trim()
        if ($token -eq '') { return $null }
        switch -Regex ($token.ToLowerInvariant()) {
            '^(ctrl|control|ctl)$' { $mods = $mods -bor 2; continue }
            '^alt$'                { $mods = $mods -bor 1; continue }
            '^shift$'              { $mods = $mods -bor 4; continue }
            '^(win|windows|super)$'{ $mods = $mods -bor 8; continue }
            default {
                if ($null -ne $key) { return $null }
                $key = $token
            }
        }
    }

    if ($null -eq $key) { return $null }

    $table = Get-HotkeyKeyTable
    $match = $null
    foreach ($name in $table.Keys) {
        if ($name -ieq $key) { $match = $name; break }
    }
    if ($null -eq $match) { return $null }

    # Una letra o cifra sin modificador se comeria la tecla en todos los
    # programas; las teclas de funcion y multimedia pueden ir solas.
    $solaOk = ($match -match '^F\d+$') -or ($match -like 'Media*')
    if ($mods -eq 0 -and -not $solaOk) { return $null }

    $entry = $table[$match]
    $char = ''
    if ($entry.ContainsKey('Char')) { $char = $entry.Char }

    return @{
        Modifiers = $mods
        Vk        = [int]$entry.Vk
        Char      = $char
        Text      = (Format-HotkeySpec -Modifiers $mods -KeyName $match)
    }
}

function Get-HotkeyKeyNameFromVk {
    # Codigo virtual de una tecla pulsada (y, para los signos, el caracter que
    # escribe con el teclado actual) -> nombre de la tecla en un atajo, o ''.
    param([int]$Vk, [string]$Char = '')

    $table = Get-HotkeyKeyTable
    if ($Char -ne '' -and $table.ContainsKey($Char) -and $table[$Char].ContainsKey('Char')) { return $Char }
    foreach ($name in $table.Keys) {
        if ($table[$name].ContainsKey('Char')) { continue }
        if ([int]$table[$name].Vk -eq $Vk) { return $name }
    }
    return ''
}

function Format-HotkeySpec {
    # Forma canonica: Ctrl+Alt+Shift+Win+Tecla.
    param([int]$Modifiers, [string]$KeyName)

    $parts = New-Object System.Collections.Generic.List[string]
    if ($Modifiers -band 2) { $parts.Add('Ctrl') }
    if ($Modifiers -band 1) { $parts.Add('Alt') }
    if ($Modifiers -band 4) { $parts.Add('Shift') }
    if ($Modifiers -band 8) { $parts.Add('Win') }
    if ($KeyName.Length -eq 1) { $KeyName = $KeyName.ToUpperInvariant() }
    $parts.Add($KeyName)
    return ($parts -join '+')
}

function Test-HotkeySet {
    # Revisa un mapa accion -> texto. Devuelve un objeto por accion con sus
    # problemas: no se entiende, es una combinacion reservada o la repite otra
    # accion. Una accion con el texto vacio esta desactivada y no cuenta.
    param($Hotkeys)

    $reserved = @{}
    foreach ($r in $script:RA_ReservedHotkeys) {
        $p = ConvertFrom-HotkeySpec $r
        if ($p) { $reserved[$p.Text] = $true }
    }

    $seen = @{}
    $results = New-Object System.Collections.Generic.List[object]

    foreach ($name in $Hotkeys.Keys) {
        $text = [string]$Hotkeys[$name]
        $problem = ''
        $canon = ''

        if ($text.Trim() -ne '') {
            $parsed = ConvertFrom-HotkeySpec $text
            if ($null -eq $parsed) {
                $problem = 'invalid'
            } else {
                $canon = $parsed.Text
                if ($reserved.ContainsKey($canon)) {
                    $problem = 'reserved'
                } elseif ($seen.ContainsKey($canon)) {
                    $problem = 'duplicate'
                } else {
                    $seen[$canon] = $name
                }
            }
        }

        $results.Add([pscustomobject]@{ Action = $name; Text = $text; Canonical = $canon; Problem = $problem })
    }

    return ,$results.ToArray()
}

# ---------------------------------------------------------------------------
# Windows: registrar los atajos y copiar la seleccion.
# ---------------------------------------------------------------------------

function Initialize-HotkeyNative {
    if ('ReadAloud.NativeKeys' -as [type]) { return }

    Add-Type -Namespace ReadAloud -Name NativeKeys -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("user32.dll", SetLastError = true)]
public static extern bool RegisterHotKey(System.IntPtr hWnd, int id, uint fsModifiers, uint vk);
[System.Runtime.InteropServices.DllImport("user32.dll", SetLastError = true)]
public static extern bool UnregisterHotKey(System.IntPtr hWnd, int id);
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern short VkKeyScan(char ch);
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern short GetAsyncKeyState(int vKey);
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern uint MapVirtualKey(uint uCode, uint uMapType);
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, System.UIntPtr dwExtraInfo);
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern int GetKeyboardLayoutList(int nBuff, System.IntPtr[] lpList);
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern uint MapVirtualKeyEx(uint uCode, uint uMapType, System.IntPtr dwhkl);
[System.Runtime.InteropServices.DllImport("user32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)]
public static extern int ToUnicodeEx(uint wVirtKey, uint wScanCode, byte[] lpKeyState, System.Text.StringBuilder pwszBuff, int cchBuff, uint wFlags, System.IntPtr dwhkl);
'@
}

function Test-AltGrCombination {
    # Ctrl+Alt (con o sin Mayus, sin Win) es lo mismo que AltGr en los
    # teclados que lo tienen, como los de espanol.
    param([int]$Modifiers)
    return (($Modifiers -band 3) -eq 3) -and (($Modifiers -band 8) -eq 0)
}

function Get-KeyboardLayoutHandles {
    # Las distribuciones de teclado instaladas (HKL). La palabra alta es la
    # distribucion: 0x080A la latinoamericana, 0x040A la de Espana.
    Initialize-HotkeyNative
    $lista = New-Object System.IntPtr[] 32
    $n = [ReadAloud.NativeKeys]::GetKeyboardLayoutList(32, $lista)
    if ($n -le 0) { return @() }
    return $lista[0..($n - 1)]
}

function Get-AltGrCharacter {
    # Lo que escribe AltGr (Ctrl+Alt, y Mayus si se pide) con esa tecla en
    # alguna de las distribuciones de teclado instaladas, o '' si en ninguna
    # escribe nada. Un atajo Ctrl+Alt con esa tecla le quitaria ese caracter al
    # usuario en todos los programas: en el teclado latinoamericano,
    # Ctrl+Alt+Q dejaria sin la @. Una tecla muerta (un acento) tambien cuenta.
    param([int]$Vk, [bool]$Shift = $false)

    Initialize-HotkeyNative
    $estado = New-Object byte[] 256
    foreach ($k in 0x11, 0xA2, 0x12, 0xA5) { $estado[$k] = 0x80 }
    if ($Shift) { foreach ($k in 0x10, 0xA0) { $estado[$k] = 0x80 } }

    foreach ($hkl in (Get-KeyboardLayoutHandles)) {
        $buffer = New-Object Text.StringBuilder 8
        $scan = [ReadAloud.NativeKeys]::MapVirtualKeyEx([uint32]$Vk, 0, $hkl)
        # 4: no cambia el estado de las teclas muertas del teclado.
        $n = [ReadAloud.NativeKeys]::ToUnicodeEx([uint32]$Vk, $scan, $estado, $buffer, 8, 4, $hkl)
        if ($n -eq 0) { continue }
        $texto = $buffer.ToString()
        if ($n -gt 0 -and $texto.Length -ge $n) { $texto = $texto.Substring(0, $n) }
        # Los caracteres de control (Ctrl+letra en un teclado sin AltGr) no
        # se escriben.
        if ($texto -ne '' -and [int][char]$texto[0] -ge 0x20) { return $texto }
    }
    return ''
}

function ConvertFrom-VkKeyScan {
    # El resultado de VkKeyScan (tecla en el byte bajo; en el alto, los
    # modificadores que hacen falta para escribir ese caracter con el teclado
    # actual: 1 Mayus, 2 Ctrl, 4 Alt) -> @{ Vk; Modifiers } con los modificadores
    # de RegisterHotKey (Alt 1, Ctrl 2, Shift 4). En un teclado latinoamericano,
    # "[" se escribe con Mayus: el atajo Ctrl+Alt+[ es entonces Ctrl+Alt+Mayus+tecla.
    param([int]$Scan)

    $state = ($Scan -shr 8) -band 7
    $mods = 0
    if ($state -band 1) { $mods = $mods -bor 4 }
    if ($state -band 2) { $mods = $mods -bor 2 }
    if ($state -band 4) { $mods = $mods -bor 1 }
    return @{ Vk = ($Scan -band 0xFF); Modifiers = $mods }
}

function Register-ReadAloudHotkeys {
    # Registra cada atajo en la ventana. Devuelve, por accion, si quedo activo y
    # el motivo si no: 1409 es que otro programa ya lo tiene; 'altgr', que en
    # el teclado esa combinacion escribe un caracter (Writes).
    param([IntPtr]$Handle, $Hotkeys)

    Initialize-HotkeyNative
    $report = New-Object System.Collections.Generic.List[object]
    $checks = @{}
    foreach ($c in (Test-HotkeySet $Hotkeys)) { $checks[$c.Action] = $c }

    $id = 1
    foreach ($name in $Hotkeys.Keys) {
        $check = $checks[$name]
        $entry = [pscustomobject]@{ Action = $name; Text = $check.Text; Id = $id; Active = $false; Reason = ''; Writes = '' }

        if ($check.Text.Trim() -eq '') {
            $entry.Reason = 'disabled'
        } elseif ($check.Problem -ne '') {
            $entry.Reason = $check.Problem
        } else {
            $parsed = ConvertFrom-HotkeySpec $check.Text
            $vk = $parsed.Vk
            $mods = $parsed.Modifiers
            if ($parsed.Char -ne '') {
                $scan = [ReadAloud.NativeKeys]::VkKeyScan([char]$parsed.Char)
                if ($scan -ne -1) {
                    $layout = ConvertFrom-VkKeyScan -Scan $scan
                    $vk = $layout.Vk
                    $mods = $mods -bor $layout.Modifiers
                }
            }
            # Un Ctrl+Alt que con AltGr escribe un caracter no se registra:
            # el usuario dejaria de poder escribirlo en todos los programas.
            # 0x4000 es MOD_NOREPEAT, para que mantener pulsado no repita la
            # orden.
            $escribe = ''
            if (Test-AltGrCombination -Modifiers $mods) { $escribe = Get-AltGrCharacter -Vk $vk -Shift (($mods -band 4) -ne 0) }
            if ($escribe -ne '') {
                $entry.Reason = 'altgr'
                $entry.Writes = $escribe
            } elseif ([ReadAloud.NativeKeys]::RegisterHotKey($Handle, $id, ([uint32]($mods -bor 0x4000)), [uint32]$vk)) {
                $entry.Active = $true
            } else {
                $code = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
                if ($code -eq 1409) { $entry.Reason = 'in-use' } else { $entry.Reason = "error $code" }
            }
        }

        $report.Add($entry)
        $id++
    }

    return ,$report.ToArray()
}

function Unregister-ReadAloudHotkeys {
    param([IntPtr]$Handle, $Report)

    Initialize-HotkeyNative
    foreach ($e in $Report) {
        if ($e.Active) { [void][ReadAloud.NativeKeys]::UnregisterHotKey($Handle, $e.Id) }
    }
}

function Get-VisibleText {
    # El texto de un elemento sin lo que el navegador no copia (los titulos
    # accesibles y los estilos de un SVG).
    param($Node)
    $parts = foreach ($t in $Node.SelectNodes(".//text()[not(ancestor::*[local-name()='title' or local-name()='desc' or local-name()='style' or local-name()='metadata' or local-name()='defs'])]")) { $t.Value }
    return ((@($parts) -join '') -replace '\s+', ' ').Trim()
}

function Get-TableRows {
    # Las filas de una tabla. Una celda que ocupa varias filas se repite en
    # cada una: sin ella, la segunda fila no se entiende al oirla.
    param($Table, [Collections.Generic.List[string]]$Labels)
    $held = @{}
    foreach ($row in $Table.SelectNodes(".//*[local-name()='tr']")) {
        $cells = [Collections.Generic.List[string]]::new()
        $own = 0
        $column = 0
        $pending = @($row.SelectNodes("./*[local-name()='td' or local-name()='th']"))
        $k = 0
        while ($k -lt $pending.Count -or @($held.Keys | Where-Object { $_ -ge $column }).Count) {
            if ($held.ContainsKey($column)) {
                $cells.Add($held[$column].Text)
                if (--$held[$column].Rows -le 0) { $held.Remove($column) }
                $column++
                continue
            }
            if ($k -ge $pending.Count) { $column++; continue }
            $cell = $pending[$k++]
            $name = ($cell.InnerText -replace '\s+', ' ').Trim()
            if ($name) { $Labels.Add($name); $cells.Add($name); $own++ }
            $wide = $tall = 1
            if ($cell.GetAttribute('colspan') -match '^\d{1,2}$') { $wide = [Math]::Max(1, [int]$Matches[0]) }
            if ($cell.GetAttribute('rowspan') -match '^\d{1,3}$') { $tall = [Math]::Max(1, [int]$Matches[0]) }
            for ($c = 0; $c -lt $wide; $c++) {
                if ($tall -gt 1) { $held[$column + $c] = @{ Text = $(if ($c) { '' } else { $name }); Rows = $tall - 1 } }
            }
            $column += $wide
        }
        if ($own) { @($cells | Where-Object { $_ }) -join "`t" }
    }
}

function Get-SelectionRows {
    param([string]$Markup, [bool]$English)
    $settings = [Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $settings.MaxCharactersInDocument = 131072
    # Las etiquetas de HTML que no se cierran no son XML.
    $clean = $Markup -replace '&nbsp;', ' ' -replace '(?i)<(?:br|wbr)\b[^>]*>', ' ' -replace '(?i)<(?:col|img|hr)\b[^>]*>', ''
    $inputText = [IO.StringReader]::new($clean)
    $reader = [Xml.XmlReader]::Create($inputText, $settings)
    $doc = [Xml.XmlDocument]::new()
    $doc.XmlResolver = $null
    try {
        while ($reader.Read()) { if ($reader.Depth -gt 32) { return } }
        $reader.Dispose()
        $inputText.Dispose()
        $inputText = [IO.StringReader]::new($clean)
        $reader = [Xml.XmlReader]::Create($inputText, $settings)
        $doc.Load($reader)
    } finally { $reader.Dispose(); $inputText.Dispose() }

    $root = $doc.DocumentElement
    if ($root.SelectSingleNode(".//*[local-name()='script' or local-name()='table' or local-name()='svg' or @hidden or @aria-hidden='true']")) { return }
    $labels = [Collections.Generic.List[string]]::new()
    $rows = [Collections.Generic.List[string]]::new()
    if ($root.LocalName -eq 'table') {
        foreach ($line in (Get-TableRows $root $labels)) { $rows.Add($line) }
        $key = $labels -join ''
    } else {
        $class = "contains(concat(' ',normalize-space(@class),' '),' {0} ')"
        $nodes = @()
        $ids = @{}
        $positioned = $true
        foreach ($g in $root.SelectNodes(".//*[local-name()='g' and $($class -f 'node')]")) {
            if ($nodes.Count -ge 64) { return }
            $name = Get-VisibleText $g
            if (!$name) { return }
            $labels.Add($name)
            $x = $y = 0
            if ($g.GetAttribute('transform') -match '^translate\(\s*(-?\d+(?:\.\d+)?)[,\s]+(-?\d+(?:\.\d+)?)\s*\)$') {
                $x = [double]$Matches[1]
                $y = [double]$Matches[2]
            } else { $positioned = $false }
            if ($nodes.Count -and !$g.ParentNode.Equals($nodes[0].Parent)) { $positioned = $false }
            $id = $g.GetAttribute('id') -creplace '^(?:.*-)?flowchart-(.+)-\d+$','$1'
            $node = @{ Name=$name; X=$x; Y=$y; Parent=$g.ParentNode; Targets=@(); Labels=@{}; Index=$nodes.Count }
            if ($id) {
                if ($ids.ContainsKey($id)) { return }
                $ids[$id] = $node
            }
            $nodes += $node
        }
        # Los rotulos de las flechas y los titulos de los grupos tambien se
        # copian. Si hay otro texto, no se sabe donde va: no reordenar.
        $edgeText = @($root.SelectNodes(".//*[local-name()='g' and $($class -f 'edgeLabel')]"))
        $groups = @(foreach ($g in $root.SelectNodes(".//*[local-name()='g' and $($class -f 'cluster')]")) { $t = Get-VisibleText $g; if ($t) { $t } })
        $key = Get-VisibleText $root
        $known = (@($labels) + $groups + @($edgeText | ForEach-Object { Get-VisibleText $_ })) -join ''
        if (($known -replace '\s', '').Length -ne ($key -replace '\s', '').Length) { return }

        $edges = @(
            foreach ($edge in $root.SelectNodes(".//*[local-name()='path']")) {
                $src = $edge.GetAttribute('data-source')
                $dst = $edge.GetAttribute('data-target')
                $id = $edge.GetAttribute('id') -creplace '^.*-(?=L_)', ''
                if (!$src -and $id -cmatch '^L_(.+)_\d+$') {
                    # Los nombres pueden llevar guion bajo: vale el corte que
                    # da dos nodos conocidos.
                    $pieces = $Matches[1].Split('_')
                    for ($i = 1; $i -lt $pieces.Count; $i++) {
                        $one = $pieces[0..($i - 1)] -join '_'
                        $two = $pieces[$i..($pieces.Count - 1)] -join '_'
                        if ($ids.ContainsKey($one) -and $ids.ContainsKey($two)) { $src = $one; $dst = $two; break }
                    }
                }
                if ($src -and $ids.ContainsKey($src) -and $ids.ContainsKey($dst)) { @{ Id = $id; From = $ids[$src]; To = $ids[$dst]; Text = '' } }
            }
        )
        $byOrder = $edgeText.Count -eq $edges.Count
        for ($i = 0; $i -lt $edgeText.Count; $i++) {
            $text = Get-VisibleText $edgeText[$i]
            if (!$text) { continue }
            $mark = $edgeText[$i].SelectSingleNode('descendant-or-self::*[@data-id]')
            $edge = $null
            if ($mark) { $want = $mark.GetAttribute('data-id') -creplace '^.*-(?=L_)', ''; $edge = $edges | Where-Object { $_.Id -ceq $want } | Select-Object -First 1 }
            elseif ($byOrder) { $edge = $edges[$i] }
            # Un rotulo sin su flecha se perderia.
            if (!$edge) { return }
            $edge.Text = $text
        }

        if ($positioned) {
            # El sentido del diagrama es el de la mayoria de sus flechas: de
            # arriba abajo, de izquierda a derecha o al reves.
            $down = $up = $right = $left = 0
            foreach ($edge in $edges) {
                $dx = $edge.To.X - $edge.From.X
                $dy = $edge.To.Y - $edge.From.Y
                if ([Math]::Abs($dx) -gt [Math]::Abs($dy)) { if ($dx -gt 0) { $right++ } else { $left++ } }
                elseif ($dy) { if ($dy -gt 0) { $down++ } else { $up++ } }
            }
            $most = [Math]::Max([Math]::Max($down, $up), [Math]::Max($right, $left))
            if ($most -eq 0 -or $down -eq $most) { $nodes = @($nodes | Sort-Object { $_.Y }, { $_.X }, { $_.Index }) }
            elseif ($right -eq $most) { $nodes = @($nodes | Sort-Object { $_.X }, { $_.Y }, { $_.Index }) }
            elseif ($up -eq $most) { $nodes = @($nodes | Sort-Object { -$_.Y }, { $_.X }, { $_.Index }) }
            else { $nodes = @($nodes | Sort-Object { -$_.X }, { $_.Y }, { $_.Index }) }
        }
        for ($i=0; $i -lt $nodes.Count; $i++) { $nodes[$i].Index = $i }
        foreach ($edge in $edges) {
            $to = $edge.To.Index
            if ($edge.From.Targets -notcontains $to) {
                $edge.From.Targets += $to
                if ($edge.From.Targets.Count -gt 16) { return }
            }
            if ($edge.Text) {
                $old = $edge.From.Labels[$to]
                $edge.From.Labels[$to] = $(if ($old) { $old + ', ' + $edge.Text } else { $edge.Text })
            }
        }
        foreach ($name in $groups) { $rows.Add('- ' + $name) }
        foreach ($node in $nodes) {
            $line = '- ' + $node.Name
            $forward = @($node.Targets | Where-Object { $_ -gt $node.Index } | Sort-Object -Unique)
            if ($forward.Count -gt 1 -or ($forward.Count -and $node.Labels[$forward[0]])) {
                $joiner = if ($English) { ' or ' } else { ' o ' }
                $line += ' (' + (($forward | ForEach-Object { $(if ($node.Labels[$_]) { $node.Labels[$_] + ': ' } else { '' }) + $nodes[$_].Name }) -join $joiner) + ')'
            }
            foreach ($back in $node.Targets) {
                if ($back -gt $node.Index) { continue }
                $note = if ($node.Labels[$back]) { $node.Labels[$back] + ': ' } else { '' }
                $pending = [Collections.Generic.Queue[int]]::new()
                $pending.Enqueue($back)
                $seen = @{}
                $loop = $false
                while ($pending.Count) {
                    $next = $pending.Dequeue()
                    if ($next -eq $node.Index) { $loop = $true; break }
                    if ($seen[$next]) { continue }
                    $seen[$next] = $true
                    foreach ($target in $nodes[$next].Targets) { $pending.Enqueue($target) }
                }
                if ($loop) {
                    $verb = if ($English) { 'returns to ' } else { 'vuelve a ' }
                    $line += ', ' + $note + $verb + $nodes[$back].Name
                } elseif ($note) { $line += ' (' + $note + $nodes[$back].Name + ')' }
            }
            $rows.Add($line)
        }
    }
    if ($labels.Count -ge 2 -and $labels.Count -le 512) {
        return @{ Key=($key -replace '\s',''); Rows=($rows -join "`n") }
    }
}

function ConvertFrom-StructuredSelection {
    # El HTML aporta el orden, nunca texto que no estuviera en la seleccion.
    param([string]$Text, [string]$Html, [bool]$ReadTables = $false)
    if (!$Html -or $Html.Length -gt 524288 -or $Text.Length -gt 65536) { return $Text }
    # Sin coordenadas nunca reordenar. Solo considerar una seleccion breve,
    # con varias uniones y una etiqueta de varias palabras.
    $flatOnly = $Html -notmatch '<(svg|table)\b'
    if ($flatOnly -and ($Text.Length -gt 512 -or $Html.Length -gt 8192 -or
        $Text -cnotmatch '^\p{Lu}[\p{L}\d ,\u00B7-]+ [\p{L}\d ,\u00B7-]+\z' -or
        [regex]::Matches($Text,'\p{Ll}\p{Lu}').Count -lt 4)) { return $Text }
    try {
        $start = $Html.IndexOf('<!--StartFragment-->',[StringComparison]::Ordinal)
        if ($start -ge 0) {
            $start += '<!--StartFragment-->'.Length
            $end = $Html.IndexOf('<!--EndFragment-->',$start,[StringComparison]::Ordinal)
            if ($end -lt $start) { return $Text }
            $Html = $Html.Substring($start,$end-$start)
        } elseif ($Html -match '(?s)^Version:.*?StartFragment:\s*(\d+).*?EndFragment:\s*(\d+)') {
            $bytes = [Text.Encoding]::UTF8.GetBytes($Html)
            $Html = [Text.Encoding]::UTF8.GetString($bytes,[int]$Matches[1],([int]$Matches[2]-[int]$Matches[1]))
        } elseif ($Html -match '^Version:') { return $Text }
        if ($flatOnly) {
            # El HTML debe confirmar el texto. Nunca incorporar etiquetas ocultas.
            $visible = [regex]::Replace($Html,'(?i)</?(?:span|div|p|html|body|b|strong|em|i)\b[^>]*>', '')
            if ([Net.WebUtility]::HtmlDecode($visible).Trim() -cne $Text) { return $Text }
            $labels = Split-GluedLabels -Text $Text
            if ($labels.Count -lt 5 -or $labels.Count -gt 20 -or ($labels -join '') -cne $Text) { return $Text }
            if ($labels -cnotmatch '^\p{Lu}\p{Ll}{2,}(?: \p{Ll}+)*$') {
                # En diagramas tecnicos, exigir varias siglas junto a titulos
                # y al menos cuatro filas de varias palabras. No asumir aristas.
                if ($labels.Count -lt 8 -or @($labels -cmatch ' \p{Ll}+').Count -lt 4 -or
                    @($labels -cmatch '\p{Lu}{2,}$').Count -lt 2 -or
                    ($labels -cnotmatch '^\p{Lu}[\p{L}\d]*(?:-[\p{L}\d]+)*(?:(?:,? | \u00B7 )[\p{L}\d]+)*$')) {
                    return $Text
                }
            }
            return '- ' + ($labels -join ("`n- "))
        }
        $blocks = [regex]::Matches($Html,'(?is)<(svg|table)\b[^>]*>.*?</\1\s*>','None',[timespan]::FromMilliseconds(60))
        if (!$blocks.Count -or $blocks.Count -gt 8) { return $Text }
        $english = (Get-DocumentLanguage -Text (Remove-CopiedCode -Text $Text -KeepLabels $true) -Fallback 'es') -eq 'en'
        $flat = $Text -replace '\s',''
        $positions = [regex]::Matches($Text,'\S')
        $all = $prose = ''
        $cursor = 0
        foreach ($block in $blocks) {
            $data = Get-SelectionRows $block.Value $english
            if (!$data) { continue }
            $at = $flat.IndexOf($data.Key,[StringComparison]::Ordinal)
            if ($at -lt 0 -or $at -ne $flat.LastIndexOf($data.Key,[StringComparison]::Ordinal)) { continue }
            $left = $positions[$at].Index
            $right = $positions[$at+$data.Key.Length-1].Index + 1
            if (($left -gt 0 -and [char]::IsLetterOrDigit($Text[$left-1])) -or
                ($right -lt $Text.Length -and [char]::IsLetterOrDigit($Text[$right]))) { continue }
            if ($left -lt $cursor) { return $Text }
            $before = $Text.Substring($cursor,$left-$cursor) + "`n`n"
            $all += $before + $data.Rows + "`n`n"
            $prose += $before
            $cursor = $right
        }
        if (!$cursor) { return $Text }
        $prose += $Text.Substring($cursor)
        if (!$ReadTables -and [regex]::Matches((Remove-CopiedCode -Text $prose),'\p{L}+').Count -ge 8) { return $prose }
        return $all + $Text.Substring($cursor)
    } catch { return $Text }
}

function Get-SelectedText {
    # Copia lo seleccionado en la ventana que tiene el foco: espera a que se
    # suelten las teclas del atajo (con Alt pulsado, Ctrl+C no copiaria), manda
    # Ctrl+C y devuelve el texto, dejando el portapapeles como estaba.
    param([int]$TimeoutMs = 700, [bool]$ReadTables = $false)

    Initialize-HotkeyNative

    # Teclas del atajo: Ctrl 0x11, Alt 0x12, Shift 0x10, Win 0x5B y 0x5C.
    $limit = [DateTime]::Now.AddMilliseconds(600)
    while ([DateTime]::Now -lt $limit) {
        $down = $false
        foreach ($k in 0x10, 0x11, 0x12, 0x5B, 0x5C) {
            if (([ReadAloud.NativeKeys]::GetAsyncKeyState($k) -band 0x8000) -ne 0) { $down = $true }
        }
        if (-not $down) { break }
        Start-Sleep -Milliseconds 15
    }

    $saved = $null
    try {
        $current = [Windows.Clipboard]::GetDataObject()
        if ($null -ne $current) {
            $saved = New-Object Windows.DataObject
            foreach ($format in $current.GetFormats($false)) {
                try {
                    $data = $current.GetData($format, $false)
                    if ($null -ne $data) { $saved.SetData($format, $data, $false) }
                } catch { }
            }
        }
    } catch { }

    # Marca para saber si el portapapeles cambio: si no cambia, no habia seleccion.
    $marker = 'ReadAloud-' + [Guid]::NewGuid().ToString('N')
    try { [Windows.Clipboard]::SetText($marker) } catch { return '' }

    [ReadAloud.NativeKeys]::keybd_event(0x11, 0, 0, [UIntPtr]::Zero)
    [ReadAloud.NativeKeys]::keybd_event(0x43, 0, 0, [UIntPtr]::Zero)
    [ReadAloud.NativeKeys]::keybd_event(0x43, 0, 2, [UIntPtr]::Zero)
    [ReadAloud.NativeKeys]::keybd_event(0x11, 0, 2, [UIntPtr]::Zero)

    $html = ''
    $text = ''
    $limit = [DateTime]::Now.AddMilliseconds($TimeoutMs)
    while ([DateTime]::Now -lt $limit) {
        Start-Sleep -Milliseconds 20
        try {
            if ([Windows.Clipboard]::ContainsText()) {
                $copy = [Windows.Clipboard]::GetDataObject()
                $now = $copy.GetData([Windows.DataFormats]::UnicodeText,$true)
                if ($now -is [string] -and $now -ne $marker) {
                    $text = $now
                    try {
                        $hint = $copy.GetData([Windows.DataFormats]::Html,$false)
                        if ($hint -is [string]) { $html = $hint }
                    } catch { }
                    break
                }
            }
        } catch { }
    }

    try {
        if ($null -ne $saved) { [Windows.Clipboard]::SetDataObject($saved, $true) } else { [Windows.Clipboard]::Clear() }
    } catch { }

    return (ConvertFrom-StructuredSelection $text $html $ReadTables)
}

function ConvertTo-HotkeyText {
    # De una tecla pulsada en una ventana (codigo virtual + modificadores de
    # RegisterHotKey: Alt 1, Ctrl 2, Shift 4, Win 8) al texto del atajo. Devuelve
    # '' si la tecla no sirve para un atajo (un modificador solo, un signo raro).
    param([int]$Vk, [int]$Modifiers)

    Initialize-HotkeyNative
    $char = ''
    $code = [ReadAloud.NativeKeys]::MapVirtualKey([uint32]$Vk, 2)
    if ($code -gt 0 -and $code -lt 0xFFFF) { $char = [string][char]($code -band 0x7FFF) }

    $name = Get-HotkeyKeyNameFromVk -Vk $Vk -Char $char
    if ($name -eq '') { return '' }
    $parsed = ConvertFrom-HotkeySpec (Format-HotkeySpec -Modifiers $Modifiers -KeyName $name)
    if ($null -eq $parsed) { return '' }
    return $parsed.Text
}
