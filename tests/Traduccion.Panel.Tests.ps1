# Carga solo los consumidores de eventos. No ejecutar el daemon ni iniciar WPF.
BeforeAll {
    $root = (Resolve-Path "$PSScriptRoot/..").Path
    . "$root/lib/ReadAloud.Text.ps1"
    . "$root/lib/ReadAloud.Translate.ps1"
    . "$root/lib/ReadAloud.TranslationQueue.ps1"
    $errors = $null
    $tree = [Management.Automation.Language.Parser]::ParseFile(
        "$root/read_aloud_daemon.ps1",[ref]$null,[ref]$errors)
    if ($errors.Count) { throw $errors[0] }
    foreach ($name in 'Add-TranslationPart','Add-TranslationAlignment') {
        $fn = $tree.Find({param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
        },$true)
        . ([scriptblock]::Create($fn.Extent.Text))
    }
    function Set-PairTranslation {
        param($Index,$Text,$Closes)
        $state.Translation.Pairs[$Index].SecondText = $Text
    }
    function Join-PairTranslation {
        param($First,$Last,$Text,$Closes)
        $state.Translation.Pairs[$First].SecondText = $Text
        $state.Joined = @($First,$Last)
    }
    function Set-PairSecondary {
        param($Par,$Text,$Parts)
        $Par.Highlight = $Parts
    }
    function Update-Highlight { param([switch]$Force) }
    function Update-PairHighlight { param($Current) }
}

Describe 'Correspondencia de bloques en el panel' {
    BeforeEach {
        $pairs = @(foreach ($i in 0,0,2) { @{Block=$i;SecondRuns=@();SecondText='...'} })
        $t = @{Id=9;ByBlock=@{};FirstPair=@{0=0;2=2};Pairs=$pairs;ReadOriginal=$true}
        $state = @{Translation=$t;HighlightIndex=0}
        $part = @{Id=9;Block=0;SentenceFrom=0;SentenceTo=1;Text='First sentence. Second sentence.';Closes=$true}
        $mark = @{Source=@(@{Id=0;Text='uno'});Target=@(@{Id=0;Text='one'})}
    }
    It 'rechaza la parte que invade otro bloque antes de cambiar el texto copiable' {
        $part.SentenceTo = 2
        Add-TranslationPart $part
        $t.ByBlock.Count | Should -Be 0
        $state.Joined | Should -BeNullOrEmpty
    }
    It 'no usa un indice negativo para marcar la frase anterior' {
        Add-TranslationAlignment @{Id=9;Block=2;SentenceFrom=-1;SentenceTo=0;Pairs=@($mark)}
        $pairs[1].PrimaryParts | Should -BeNullOrEmpty
    }
    It 'no duplica las frases recibidas dos veces' {
        Add-TranslationPart $part
        Add-TranslationPart $part
        $t.ByBlock[0] | Should -BeExactly $part.Text
        $pairs[1].SecondText | Should -BeExactly 'Second sentence.'
    }
    It 'rechaza marcas sobrantes sin modificar siquiera la primera frase' {
        Add-TranslationPart $part
        $part.Pairs = @($mark,$mark,$mark)
        Add-TranslationAlignment $part
        $pairs[0].PrimaryParts | Should -BeNullOrEmpty
        $pairs[2].PrimaryParts | Should -BeNullOrEmpty
    }
    It 'conserva una traduccion unida sin apropiarse de la frase siguiente' {
        $part.Text = 'One merged sentence.'
        Add-TranslationPart $part
        $state.Joined | Should -Be @(0,1)
        $part.Pairs = @($mark)
        Add-TranslationAlignment $part
        $pairs[0].PrimaryParts[0].Text | Should -BeExactly 'uno'
        $pairs[2].SecondText | Should -BeExactly '...'
    }
    It 'mantiene juntas dos frases de destino para un solo original' {
        $part.Block = 2
        $part.SentenceTo = 0
        Add-TranslationPart $part
        $pairs[2].SecondText | Should -BeExactly $part.Text
    }
    It 'rechaza otra lectura, un rango parcial y una marca sin traduccion' {
        $part.Pairs = @($mark,$mark)
        Add-TranslationAlignment $part
        $pairs[0].PrimaryParts | Should -BeNullOrEmpty
        $part.Id = 8
        Add-TranslationPart $part
        $t.ByBlock.Count | Should -Be 0
        $part.Id = 9
        Add-TranslationPart $part
        $part.SentenceFrom = 1
        $part.Pairs = @($mark)
        Add-TranslationAlignment $part
        $pairs[1].PrimaryParts | Should -BeNullOrEmpty
    }
    It 'marca por fragmentos desde la cola y el troceador reales, original=<original>' -ForEach @(
        @{original=$true},@{original=$false}
    ) {
        $t.ReadOriginal = $original
        $source = 'When the meeting ends, we will send the report.'
        $target = 'Cuando termine la reunion, enviaremos el informe.'
        $plan = Split-TranslationParts -Text $source -Sentences
        $piece = $plan.Parts[0]
        $q = New-TranslationQueue -Subtitles:$original
        $profile = @{From='en';To='es';Engine='cpu';Revision='r1';Model='local';Normalizer='n1'}
        $ticket = Start-TranslationUnit $q 0 $piece.Text $profile -Stable
        Complete-TranslationUnit $q $ticket $target | Should -Be 'ready'
        if ($original) {
            $row = Get-TranslationSubtitle $q $q.Turn 0 $source
        } else { $row = Receive-TranslationUnit $q }
        $eventData = @{Id=$t.Id;Block=$piece.Block;SentenceFrom=$piece.SentenceFrom
            SentenceTo=$piece.SentenceTo;Text=$row.Text;Closes=$piece.Closes}
        Add-TranslationPart $eventData
        $alignment = Get-SentenceAlignment -Original $piece.Text -Translation $row.Text -Translate {
            param($data)
            '<span id="0">Cuando termine la reunion,</span> <span id="1">enviaremos el informe.</span>'
        }
        $eventData.Pairs = @($alignment)
        Add-TranslationAlignment $eventData
        $primary = $pairs[0].PrimaryParts
        $secondary = $pairs[0].Highlight
        $primary.Count | Should -Be 2
        $secondary.Count | Should -Be 2
        if ($original) { $primary[0].Text | Should -BeExactly 'When the meeting ends,' }
        else { $primary[0].Text | Should -BeExactly 'Cuando termine la reunion,' }
        foreach ($n in 0,1) {
            $id = Get-AlignedMark -Lengths @(24,24) -Current $n -Within 0.5 -Parts $primary
            $id | Should -Be $secondary[$n].Id
        }
    }
    It 'no convierte una marca ausente en el indice de la frase siguiente' {
        Add-TranslationPart $part
        $part.Pairs = @($null,$mark)
        Add-TranslationAlignment $part
        $pairs[0].PrimaryParts | Should -BeNullOrEmpty
        $pairs[1].PrimaryParts[0].Text | Should -BeExactly 'uno'
    }
}
