# Las opciones de traduccion en Ajustes y las partes dudosas en el panel.
BeforeAll {
    Add-Type -AssemblyName PresentationFramework
    $root = (Resolve-Path "$PSScriptRoot/..").Path
    foreach ($lib in 'Strings','Theme','Text','Translate') { . "$root/lib/ReadAloud.$lib.ps1" }
    $source = Get-Content "$root/lib/ReadAloud.Settings.ps1" -Raw -Encoding UTF8
    $xaml = [regex]::Match($source,'(?s)<Window xmlns=.*?</Window>').Value
    $errors = $null
    $tree = [Management.Automation.Language.Parser]::ParseFile("$root/read_aloud_daemon.ps1",[ref]$null,[ref]$errors)
    if ($errors.Count) { throw $errors[0] }
    foreach ($name in 'Add-TranslationPart','Set-PairTranslation','Set-PairSecondary') {
        $fn = $tree.Find({param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
        },$true)
        . ([scriptblock]::Create($fn.Extent.Text))
    }
    function Add-TranslationChunks {
        param($Text,$Block,$Paragraph,$ClosesBlock)
        $spoken.Add($state.Translation.Requested + '|' + $Text)
        $Paragraph.Inlines.Add([Windows.Documents.Run]::new($Text))
    }
    function Update-Highlight { param([switch]$Force) }
}
Describe 'Ajustes y panel en memoria sin abrir el residente' {
    It 'carga las opciones A2, A1 y B en <lang>' -ForEach @(@{lang='es'},@{lang='en'}) {
        Set-UiLanguage $lang
        $markup = ConvertTo-DynamicXaml -Xaml (Add-AutomationNames (Convert-XamlLanguage $xaml))
        $window = [Windows.Markup.XamlReader]::Parse($markup)
        try {
            $window.FindName('TradGlosario').AcceptsReturn | Should -BeTrue
            if ($lang -eq 'en') { $window.FindName('TradGlosarioFila').Header | Should -BeExactly 'Names and corrections' }
            else { $window.FindName('TradGuardar').Content | Should -BeExactly 'Guardar' }
            $control = $window.FindName('TradRevisionFila').Content
            ($control.Items.Tag -join ',') | Should -Be 'A2,A1,B'
            $window.FindName('TradAvisoFila').Content.Tag | Should -Be 'TradAviso'
            if ($lang -eq 'en') { $control.Items[2].Content | Should -BeExactly 'Pause and ask' }
            else { $control.Items[2].Content | Should -BeExactly 'Pausar y preguntar' }
        } finally { $window.Close() }
    }
    It 'recupera el idioma tras el original y deja la advertencia fuera de la voz' {
        $spoken = [Collections.Generic.List[string]]::new()
        $pairs = @(foreach ($i in 0,1) {
            @{Block=$i; Main=[Windows.Documents.Paragraph]::new();Second=[Windows.Documents.Paragraph]::new()}
        })
        $t = @{Id=5;ReviewMode='A2';ReadOriginal=$false;Source='en';Requested='Spanish'
               StartAt=0;ByBlock=@{};Pairs=$pairs;Blocks=@(@{},@{});FirstPair=@{0=0;1=1}}
        $state = @{Translation=$t;Chunks=@()}
        $part = @{Id=5;Block=0;SentenceFrom=0;SentenceTo=0;Closes=$true;Review='unverified'
                  Action='original';Text='Pay 24 euros.';Original='Pay 24 euros.'}
        Add-TranslationPart $part
        Add-TranslationPart $part
        Add-TranslationPart @{Id=5;Block=1;SentenceFrom=0;SentenceTo=0;Closes=$true;Text='Gracias.'}
        ($spoken -join '/') | Should -BeExactly 'English|Pay 24 euros./Spanish|Gracias.'
        $pairs[0].Main.Inlines.FirstInline.ToolTip | Should -Not -BeNullOrEmpty
        $t.ByBlock[0] | Should -BeExactly 'Pay 24 euros.'
    }
}

Describe 'Regeneracion de un fragmento con el resto en cache' {
    BeforeAll {
        foreach ($name in 'Start-Speaking','Add-ReadingChunk') {
            $fn = $tree.Find({param($node)
                $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
            },$true)
            . ([scriptblock]::Create($fn.Extent.Text))
        }
        . "$root/lib/ReadAloud.Reading.ps1"
        function Get-FreeMiB { 100000 }
        function Update-ReadAheadPolicy { }
        function Get-AudioNeedMiB { 1 }
        function Test-AudioRoom { $true }
        function Register-SupportUse {}
        function Stop-Playback { param([switch]$KeepWindow,$Reason) $state.Chunks.Clear() }
        function Stop-UselessGroup {}
        function New-AudioWaitCounts {}
        function Get-ConfiguredPauses { Get-DefaultPauses }
        function Get-ReadingMs { 1 }
        function Get-EstimatedDuration { 1 }
        function Start-AudioWait {}
        function Update-Offsets {}
        function Build-TextPanel {}
        function Update-ModeBadge {}
        function Reset-ReadingBar {}
        function Update-TranslateButtons {}
        function Show-ReadingWindow {}
        function Write-DaemonLog {}
        function Write-ReadingEvent {}
        function Get-SynthAudioKey { 'dummy' }
        function Get-SynthAudioEngine { 'qwen' }
        function Copy-AudioFromCache { $true }
    }
    It 'solo vuelve a pedir la tercera pieza, aunque se repita el atajo' {
        $text = 'Primera frase con contenido suficiente. Segunda frase con contenido suficiente. Tercera frase con contenido suficiente. Cuarta frase con contenido suficiente.'
        $settings = @{MinChunkChars=25;FirstChunkChars=70;MaxChunkChars=180;FallbackLanguage='es'}
        $engines = @{es='qwen';en='qwen'}
        $paths = @{TmpDir=$root}
        $state = @{LastText=$text;LastTextAt=(Get-Date);Chunks=[Collections.Generic.List[object]]::new();Ahead=@{}}
        $synthConfig = @{AudioCache=@{Minutes=10}}
        $sync = @{Generation=1;SynthDone=[Collections.Queue]::new();SynthJobs=[Collections.Queue]::new()
                  SynthSignal=[Threading.AutoResetEvent]::new($false)}
        $target = @{Index=2;Lang='es';Text='Tercera frase con contenido suficiente.'}
        try {
            Start-Speaking -Text $text -Requested Spanish -RedoChunk $target
            $state.Chunks.Count | Should -Be 4
            $sync.SynthDone.Count | Should -Be 3
            $sync.SynthJobs.Count | Should -Be 1
            $sync.SynthJobs.Peek().Index | Should -Be 2
            $sync.SynthJobs.Peek().Text | Should -BeExactly $target.Text
        } finally { $sync.SynthSignal.Dispose() }
    }
}
