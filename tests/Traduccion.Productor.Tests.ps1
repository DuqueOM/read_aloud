# El productor de traducciones del residente, con un traductor simulado.
BeforeAll {
    $root = (Resolve-Path "$PSScriptRoot/..").Path
    . "$root/lib/ReadAloud.Text.ps1"
    . "$root/lib/ReadAloud.Translate.ps1"
    . "$root/lib/ReadAloud.Cache.ps1"
    . "$root/lib/ReadAloud.Translators.ps1"
    . "$root/lib/ReadAloud.TranslationQueue.ps1"
    $errors = $null
    $tree = [Management.Automation.Language.Parser]::ParseFile("$root/read_aloud_daemon.ps1",[ref]$null,[ref]$errors)
    if ($errors.Count) { throw $errors[0] }
    foreach ($name in 'Get-CachedParts','Complete-WorkerPart','Invoke-PartRetry','Invoke-TranslateJob','Step-TranslationDelivery','Test-TranslationBoundary') {
        $fn = $tree.Find({param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
        },$true)
        . ([scriptblock]::Create($fn.Extent.Text))
    }
    function Get-TranslationDirection { @{Source='en';Target='es'} }
    function Get-TranslateOptions { @{} }
    function Get-InstalledTranslators { $translator }
    function Select-Combo { @{Selection=@{Combo=$combo};Device=@{};Voice=@{}} }
    function Use-Combo { param($Combo) $Combo }
    function New-BasicCombo { @{Id='basic';Translator=@{Id='basic';Engine='bergamot'}} }
    function Write-TranslateLog {}
    function Send-TranslateEvent { param($Evento) $events.Add($Evento) }
    function Invoke-PartTranslation {
        param($Combo,$Text,$Source,$Target,$TimeoutSeconds,$Terms,$Attempt)
        $calls.Add($TimeoutSeconds)
        $requests.Add(@{Text=$Text;Attempt=[int]$Attempt;Terms=@($Terms)})
        if (!$answers.Count) { throw 'Unexpected call' }
        $answer = $answers.Dequeue()
        if ($answer -eq 'FAIL') { throw 'simulado' }
        return $answer
    }
}
Describe 'Productor real con traductor sintetico' {
    BeforeEach {
        $translator = @{Id='demo';Engine='llama'}
        $combo = @{Id='demo';Translator=$translator}
        $sync = @{TranslateWanted=42}
        $t = @{}
        $tcfg = @{Enabled=$true;CacheMinutes=10}
        $memoria = @{}
        $events = [Collections.Generic.List[object]]::new()
        $calls = [Collections.Generic.List[object]]::new()
        $requests = [Collections.Generic.List[object]]::new()
        $answers = [Collections.Generic.Queue[string]]::new()
        $job = @{Id=42;Text='Pay 24 euros.';ReviewMode='A2';Mark='never'}
    }
    It 'repite si cambia un nombre protegido y conserva la forma literal' {
        $job.Glossary = @('Read Aloud')
        $job.Text = 'Open Read Aloud.'
        $answers.Enqueue('Abra Leer en voz alta.')
        $answers.Enqueue('Abra Read Aloud.')
        Invoke-TranslateJob $job
        $events[1].Text | Should -BeExactly 'Abra Read Aloud.'
        $calls.Count | Should -Be 2
        $memoria.Count | Should -Be 1
    }
    It 'no acepta una sustitucion repetida de un nombre' {
        $job.Glossary = @('A+B')
        $job.Text = 'Load A+B.'
        $answers.Enqueue('Cargue AAB.')
        $answers.Enqueue('Cargue a+b.')
        Invoke-TranslateJob $job
        $events[1].Action | Should -Be 'original'
        $memoria.Count | Should -Be 0
    }
    It 'cambiar el glosario invalida incluso una traduccion correcta' {
        $job.Text = 'Open Qwen.'
        $answers.Enqueue('Abra Qwen.')
        Invoke-TranslateJob $job
        $job.Glossary = @('Qwen')
        $answers.Enqueue('Abre Qwen.')
        Invoke-TranslateJob $job
        $calls.Count | Should -Be 2
        $events[4].Text | Should -BeExactly 'Abre Qwen.'
    }
    It 'valida el glosario antes de usar el motor' {
        $job.Glossary = @('A') * 33
        { Invoke-TranslateJob $job } | Should -Throw
        $calls.Count | Should -Be 0
        @(Get-TranslationGlossary @(' Git ', 'Git', 'git')).Count | Should -Be 2
        { Get-TranslationGlossary @("a`nb") } | Should -Throw
    }
    It 'recalcula la cache si se cae el primer motor a mitad de lectura' {
        $job.Text = "Pay 24 euros.`n`nWelcome."
        $key = Get-TranslationCacheKey 'Welcome.' 'en' 'es' 'demo'
        Set-CachedTranslation $memoria $key 'Anterior.'
        $answers.Enqueue('FAIL')
        $answers.Enqueue('Pague 24 euros.')
        $answers.Enqueue('Bienvenido.')
        Invoke-TranslateJob $job
        $events[2].Text | Should -BeExactly 'Bienvenido.'
        $events[2].Cached | Should -BeFalse
        $calls.Count | Should -Be 3
        $calls[1] | Should -BeGreaterThan 0
        $calls[1] | Should -BeLessOrEqual 300
    }
    It 'conserva solo la recuperacion correcta y reutiliza la cache' {
        $answers.Enqueue('Pague 42 euros.')
        $answers.Enqueue('Pague 24 euros.')
        Invoke-TranslateJob $job
        $events[1].Text | Should -BeExactly 'Pague 24 euros.'
        $events[1].Review | Should -BeNullOrEmpty
        $events[2].Kind | Should -Be 'done'
        $memoria.Count | Should -Be 1
        Invoke-TranslateJob $job
        $calls.Count | Should -Be 2
        $events[4].Cached | Should -BeTrue
    }
    It 'rechaza dos cantidades incorrectas sin contaminar el bloque siguiente' {
        $job.Text = "Pay 24 euros.`n`nWelcome."
        $answers.Enqueue('Pague 42 euros.')
        $answers.Enqueue('Pague 99 euros.')
        $answers.Enqueue('Bienvenido.')
        Invoke-TranslateJob $job
        $events[1].Action | Should -Be 'original'
        $events[1].Text | Should -Be 'Pay 24 euros.'
        $events[2].Text | Should -Be 'Bienvenido.'
        $memoria.Count | Should -Be 1
    }
    It 'no sustituye una duda leve por una cifra inventada' {
        $job.Text = 'Ready?'
        $answers.Enqueue('Listo?')
        $answers.Enqueue('42?')
        Invoke-TranslateJob $job
        $events[1].Review | Should -Be 'style'
        $events[1].Text | Should -Be 'Listo?'
        $memoria.Count | Should -Be 0
    }
    It 'un vencimiento no da un nuevo plazo ni permite cache' {
        $q = New-TranslationQueue -ReviewMode A2
        $profile = @{From='en';To='es';Engine='cpu';Revision='r1';Model='local';Normalizer='n1'}
        $ticket = Start-TranslationUnit $q 0 $job.Text $profile -Stable -TimeoutMs 1000
        $clock = @{ElapsedMilliseconds=1000}
        $result = Complete-WorkerPart $q $ticket $job $combo $profile $job $clock 'Pague 42 euros.' $false
        $result.Action | Should -Be 'original'
        $calls.Count | Should -Be 0
        $q.Cache.Count | Should -Be 0
    }
}

Describe 'Traduccion incremental en memoria' {
    It 'conserva el token final de ambos protocolos' {
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $stream = [IO.StringReader]::new('data: {"stop":true,"content":"Hola"}')
        (Read-TranslationStream $stream tgemma $clock 5000).Text | Should -BeExactly 'Hola'
        $stream = [IO.StringReader]::new('data: {"choices":[{"delta":{"content":"Uno"}}]}' + "`n" + 'data: [DONE]')
        (Read-TranslationStream $stream hymt2 $clock 5000).Text | Should -BeExactly 'Uno'
    }
    It 'descarta un flujo incompleto en <case>' -ForEach @(
        @{case='cierre';line='data: {"content":"texto"}';family='tgemma'}
        @{case='limite';line='data: {"stop":true,"stopped_limit":true}';family='tgemma'}
        @{case='truncado';line='data: {"stop":true,"truncated":true}';family='tgemma'}
        @{case='json';line='data: {xx';family='hymt2'}
        @{case='longitud';line='data: {"choices":[{"finish_reason":"length"}]}';family='hymt2'}
        @{case='error';line='data: {"error":{"message":"error"}}';family='hymt2'}
    ) {
        $stream = [IO.StringReader]::new($line)
        { Read-TranslationStream $stream $family ([Diagnostics.Stopwatch]::StartNew()) 5000 } | Should -Throw
    }
    It 'no renueva el plazo al llegar otro trozo' {
        Get-TranslationTimeLeft @{ElapsedMilliseconds=90} 100 | Should -Be 10
        { Get-TranslationTimeLeft @{ElapsedMilliseconds=100} 100 } | Should -Throw
        { Read-TranslationStream ([IO.StringReader]::new('data: [DONE]')) hymt2 @{ElapsedMilliseconds=100} 100 } | Should -Throw
    }
}

Describe 'Dialogo al terminar la frase anterior' {
    BeforeEach {
        $script:translationPromptOpen = $false
        $sync = @{TranslateDone=[Collections.Concurrent.ConcurrentQueue[object]]::new()}
        $panel = @{Id=42;ReviewMode='B';Deferred=[Collections.Generic.Queue[object]]::new()}
        $state = @{Chunks=@('audio');Translation=$panel;PlayIndex=0;IsPlaying=$true;WaitingForNext=$false}
        $seen = [Collections.Generic.List[string]]::new()
        $sync.TranslateDone.Enqueue(@{Id=42;Kind='part';Review='style'})
        $sync.TranslateDone.Enqueue(@{Id=42;Kind='done'})
        function Receive-TranslateEvent { param($Evento) $seen.Add($Evento.Kind) }
    }
    It 'mantiene orden sin bloquear el diccionario' {
        $sync.TranslateDone.Enqueue(@{Id=0;Kind='dictionary'})
        Step-TranslationDelivery
        ($seen -join ',') | Should -BeExactly 'dictionary'
        $state.WaitingForNext = $true
        Step-TranslationDelivery
        ($seen -join ',') | Should -BeExactly 'dictionary,part,done'
    }
    It 'cede al pulso del reproductor cuando llegan muchas respuestas juntas' {
        $panel.ReviewMode = 'A2'
        foreach ($i in 1..30) { $sync.TranslateDone.Enqueue(@{Id=42;Kind='align'}) }
        Step-TranslationDelivery
        $seen.Count | Should -Be 16
        $sync.TranslateDone.Count | Should -Be 16
        Step-TranslationDelivery
        $seen.Count | Should -Be 32
    }
    It 'una pausa manual no dispara la pregunta' {
        $state.WaitingForNext = $true
        $state.IsPlaying = $false
        Step-TranslationDelivery
        $seen.Count | Should -Be 0
        $state.IsPlaying = $true
        Step-TranslationDelivery
        $seen.Count | Should -Be 2
    }
    It 'descarta la cola antigua al sustituir el panel' {
        Step-TranslationDelivery
        $state.Translation = $null
        Step-TranslationDelivery
        $seen.Count | Should -Be 0
    }
    It 'la primera duda no necesita audio previo' {
        $state.Chunks = @()
        Step-TranslationDelivery
        ($seen -join ',') | Should -BeExactly 'part,done'
    }
    It 'ni A2 ni los subtitulos esperan al final' -ForEach @(
        @{mode='A2';sub=$false},@{mode='B';sub=$true}
    ) {
        $panel.ReviewMode = $mode
        $panel.ReadOriginal = $sub
        Step-TranslationDelivery
        $seen.Count | Should -Be 2
    }
}

Describe 'Reintento distinto del primero' {
    BeforeEach {
        $translator = @{Id='demo';Engine='llama'}
        $combo = @{Id='demo';Translator=$translator}
        $sync = @{TranslateWanted=42}
        $t = @{}
        $tcfg = @{Enabled=$true;CacheMinutes=10;Main='es'}
        $memoria = @{}
        $events = [Collections.Generic.List[object]]::new()
        $calls = [Collections.Generic.List[object]]::new()
        $requests = [Collections.Generic.List[object]]::new()
        $answers = [Collections.Generic.Queue[string]]::new()
        $job = @{Id=42;Text='Hello. Ana needs 5 mL. Bob needs 10 mL.';ReviewMode='A2';Mark='never'}
    }
    It 'va frase por frase y con otra semilla' {
        $answers.Enqueue('Hola.')
        $answers.Enqueue('Ana necesita 5 mL. Bob necesita 10 L.')
        $answers.Enqueue('Ana necesita 5 mL.')
        $answers.Enqueue('Bob necesita 10 mL.')
        Invoke-TranslateJob $job
        ($requests.Text -join '|') | Should -BeExactly 'Hello.|Ana needs 5 mL. Bob needs 10 mL.|Ana needs 5 mL.|Bob needs 10 mL.'
        ($requests.Attempt -join ',') | Should -Be '0,0,1,1'
        $events[2].Text | Should -BeExactly 'Ana necesita 5 mL. Bob necesita 10 mL.'
        $events[2].Review | Should -BeNullOrEmpty
    }
    It 'da los terminos al motor y avisa si no los usa' {
        $job.Text = 'Open a branch.'
        $job.Glossary = @('branch = rama')
        $answers.Enqueue('Abre una sucursal.')
        $answers.Enqueue('Abre otra sucursal.')
        Invoke-TranslateJob $job
        $requests[0].Terms[0].Target | Should -BeExactly 'rama'
        $events[1].Review | Should -Be 'ambiguity'
        $events[1].Action | Should -Be 'translation'
        $memoria.Count | Should -Be 0
    }
    It 'deja en el registro cuantas partes salieron con aviso, sin su texto' {
        $script:lineas = @()
        function Write-TranslateLog { param($Text) $script:lineas += $Text }
        $job.Text = 'Pay 24 euros.'
        $answers.Enqueue('Pague 42 euros.')
        $answers.Enqueue('Pague 43 euros.')
        Invoke-TranslateJob $job
        @($script:lineas -match 'con aviso, 1 unverified').Count | Should -Be 1
        ($script:lineas -join ' ') | Should -Not -Match 'Pay|Pague'
    }
}
