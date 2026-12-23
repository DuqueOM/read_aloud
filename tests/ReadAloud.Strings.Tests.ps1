#
# ReadAloud.Strings.Tests.ps1
# Interfaz en ingles y espanol (lib\ReadAloud.Strings.ps1): resolver el idioma,
# traducir un XAML, los nombres para lectores de pantalla y que todo texto de
# las ventanas tenga su traduccion.

BeforeAll {
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Strings.ps1')
    $script:raiz = Split-Path -Parent $PSScriptRoot
}

Describe 'Resolve-UiLanguage' {
    It '"<Ajuste>" con Windows en "<Cultura>" da <Esperado>' -ForEach @(
        @{ Ajuste = 'es'; Cultura = 'en'; Esperado = 'es' }
        @{ Ajuste = 'en'; Cultura = 'es'; Esperado = 'en' }
        @{ Ajuste = 'auto'; Cultura = 'es'; Esperado = 'es' }
        @{ Ajuste = 'auto'; Cultura = 'fr'; Esperado = 'en' }
        @{ Ajuste = 'Auto'; Cultura = 'en'; Esperado = 'en' }
    ) {
        Resolve-UiLanguage -Setting $Ajuste -UiCulture $Cultura | Should -BeExactly $Esperado
    }
}

Describe 'T y Convert-XamlLanguage' {
    AfterEach { Set-UiLanguage 'es' }

    It 'en espanol devuelve el original' {
        Set-UiLanguage 'es'
        T 'Guardar' | Should -BeExactly 'Guardar'
        Convert-XamlLanguage '<Button Content="Guardar"/>' | Should -BeExactly '<Button Content="Guardar"/>'
    }

    It 'en espanol pone las tildes de los textos que el residente guarda en ASCII' {
        Set-UiLanguage 'es'
        $a = [string][char]0xE1; $o = [string][char]0xF3
        T 'Mostrar el texto que se esta leyendo' | Should -BeExactly ('Mostrar el texto que se est' + $a + ' leyendo')
        Convert-XamlLanguage '<Slider AutomationProperties.Name="Posicion de la lectura"/>' | Should -BeExactly ('<Slider AutomationProperties.Name="Posici' + $o + 'n de la lectura"/>')
    }

    It 'cada texto con tildes tiene tambien su traduccion' {
        $sin = @((Get-SpanishTable).Keys | Where-Object { -not (Get-EnglishTable).ContainsKey($_) })
        $sin | Should -BeNullOrEmpty
    }

    It 'en ingles traduce, y lo que no tiene traduccion queda como esta' {
        Set-UiLanguage 'en'
        T 'Guardar' | Should -BeExactly 'Save'
        T 'Texto que no existe' | Should -BeExactly 'Texto que no existe'
        Convert-XamlLanguage '<Button Content="Guardar" ToolTip="Texto nuevo"/>' | Should -BeExactly '<Button Content="Save" ToolTip="Texto nuevo"/>'
    }

    It 'traduce tambien los acentos escritos como entidad (el residente es ASCII)' {
        Set-UiLanguage 'en'
        Convert-XamlLanguage '<TextBlock Text="Se est&#225; usando otra voz"/>' | Should -BeExactly '<TextBlock Text="Using a different voice"/>'
        Convert-XamlLanguage '<Button Content="&#xE769;"/>' | Should -BeExactly '<Button Content="&#xE769;"/>'
    }

    It 'no toca las expresiones de enlace ni los textos sin traduccion' {
        Set-UiLanguage 'en'
        $x = '<TextBlock Text="{Binding Foo}"/><TextBlock Text="Yomika-Voice"/>'
        Convert-XamlLanguage $x | Should -BeExactly $x
    }

    It 'una traduccion con comillas no rompe el XAML: va escapada' {
        Set-UiLanguage 'en'
        $clave = @((Get-EnglishTable).Keys | Where-Object { (Get-EnglishTable)[$_] -match '"' })[0]
        $clave | Should -Not -BeNullOrEmpty -Because 'hay traducciones con comillas, como "Look up"'
        $x = Convert-XamlLanguage ('<TextBlock xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" Text="' + $clave + '"/>')
        $x | Should -Match '&quot;'
        ([xml]$x).TextBlock.Text | Should -BeExactly ((Get-EnglishTable)[$clave])
    }

    It 'todo el XAML del reproductor y de los ajustes sigue siendo XML valido en ingles' {
        Set-UiLanguage 'en'
        foreach ($f in @(@('read_aloud_daemon.ps1', '\$xaml = @'''), @('lib\ReadAloud.Settings.ps1', '\$xamlAjustes = @'''))) {
            $t = [IO.File]::ReadAllText((Join-Path $script:raiz $f[0]), [Text.Encoding]::UTF8)
            $m = [regex]::Match($t, '(?s)' + $f[1] + '\r?\n(.*?)\r?\n''@')
            $m.Success | Should -BeTrue -Because $f[0]
            { [void]([xml](Add-AutomationNames (Convert-XamlLanguage $m.Groups[1].Value))) } | Should -Not -Throw -Because $f[0]
        }
    }
}

Describe 'Add-AutomationNames' {
    It 'un boton con solo ToolTip recibe ese texto como nombre' {
        Add-AutomationNames '<Button x:Name="B" ToolTip="Pausar" Width="3"/>' | Should -BeExactly '<Button x:Name="B" ToolTip="Pausar" AutomationProperties.Name="Pausar" Width="3"/>'
    }

    It 'un boton con palabras se llama como ellas; uno con un icono, como su ToolTip' {
        $x = '<Button Content="Medir" ToolTip="Prueba de uno o dos minutos"/>'
        Add-AutomationNames $x | Should -BeExactly $x
        Add-AutomationNames '<Button Content="&#xE713;" ToolTip="Ajustes"/>' | Should -Match 'AutomationProperties.Name="Ajustes"'
    }

    It 'no repite un nombre que ya existe' {
        $x = '<Button AutomationProperties.Name="X" ToolTip="Y"/>'
        Add-AutomationNames $x | Should -BeExactly $x
    }
}

Describe 'Botones cuya descripcion cambia' {
    It 'ninguno cambia el ToolTip sin cambiar su nombre ni se salta la traduccion' {
        $t = [IO.File]::ReadAllText((Join-Path $script:raiz 'read_aloud_daemon.ps1'), [Text.Encoding]::UTF8)
        [regex]::Matches($t, '\$ui\.Btn\w+\.ToolTip\s*=').Count | Should -Be 0 -Because 'se usa Set-ButtonHint'
        [regex]::Matches($t, "Set-ButtonHint \$ui\.\w+ '").Count | Should -Be 0 -Because 'el texto pasa por T'
    }
}

Describe 'Cobertura de la traduccion' {
    BeforeAll {
        $fuentes = @('read_aloud_daemon.ps1', 'lib\ReadAloud.Settings.ps1', 'lib\ReadAloud.Hotkeys.ps1')
        $script:textos = New-Object System.Collections.Generic.List[string]
        # Estos no se traducen: nombres propios, numeros y los nombres de idioma.
        $iguales = @('Yomika-Voice', 'Yomika', 'by DuqueOM', 'Piper', 'No', 'ES', 'English (EN)')
        foreach ($f in $fuentes) {
            $t = [IO.File]::ReadAllText((Join-Path $script:raiz $f), [Text.Encoding]::UTF8)
            foreach ($m in [regex]::Matches($t, '\b(?:Text|Content|ToolTip|Header|Title|AutomationProperties\.Name|AutomationProperties\.HelpText)="([^"{][^"]*)"')) {
                if ($m.Groups[1].Value -match '^&#') { continue }
                $v = [Net.WebUtility]::HtmlDecode($m.Groups[1].Value)
                if ($v -notmatch '\p{L}{2}' -or $v -match '^&#' -or $v -match '^\d+ (min|s|%)$' -or $v -match '^[+\-]?\d+$') { continue }
                if (($iguales -contains $v) -or $v -like '*(ES)') { continue }
                [void]$script:textos.Add($v)
            }
            foreach ($m in [regex]::Matches($t, "(?<![\w-])T '((?:[^']|'')+)'")) {
                [void]$script:textos.Add($m.Groups[1].Value.Replace("''", "'"))
            }
        }
        $script:textos = @($script:textos | Select-Object -Unique)
    }

    It 'hay textos que revisar' {
        $script:textos.Count | Should -BeGreaterThan 100
    }

    It 'cada texto de las ventanas y del codigo tiene su traduccion al ingles' {
        $tabla = Get-EnglishTable
        $sin = @($script:textos | Where-Object { -not $tabla.ContainsKey($_) })
        $sin | Should -BeNullOrEmpty -Because ("faltan en lib\ReadAloud.Strings.ps1: " + ($sin -join ' | '))
    }

    It 'las traducciones no estan vacias' {
        foreach ($k in (Get-EnglishTable).Keys) { (Get-EnglishTable)[$k] | Should -Not -BeNullOrEmpty }
    }
}
