BeforeAll {
    $daemon = Get-Content (Join-Path $PSScriptRoot '../read_aloud_daemon.ps1') -Raw
    $fn = [scriptblock]::Create($daemon).Ast.Find({
        param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
            $node.Name -eq 'Reset-BergamotIfNeeded'
    }, $true)
    . ([scriptblock]::Create($fn.Extent.Text))
    function Stop-Bergamot { param($Why) $events.Add($Why); $t.Bergamot=$null }
    function Open-Bergamot { param($Translator) $events.Add($Translator.Path) }
}
Describe 'Presupuesto de memoria del traductor basico' {
    BeforeEach {
        $sync=@{Stopping=$false}
        $events=New-Object 'Collections.Generic.List[string]'
        $proc=[pscustomobject]@{HasExited=$false;PrivateMemorySize64=2GB}
        $proc | Add-Member ScriptMethod Refresh { }
        $t=@{Bergamot=@{Process=$proc;Threads=4}}
        $script:tope=4
        function Get-ThreadLimit { $script:tope }
        $model=@{Path='local'}
    }
    It 'cierra antes de volver a abrir y usa el mismo traductor' {
        Reset-BergamotIfNeeded $model
        $events.ToArray() | Should -Be @('limite de memoria privada','local')
    }
    It 'mantiene el proceso por debajo del limite' {
        $proc.PrivateMemorySize64=2GB-1
        Reset-BergamotIfNeeded $model
        $events.Count | Should -Be 0
    }
    It 'un perfil con otro tope de hilos lo vuelve a abrir' {
        $proc.PrivateMemorySize64=100MB
        $script:tope=2
        Reset-BergamotIfNeeded $model
        $events.ToArray() | Should -Be @('cambio el perfil del equipo','local')
    }
    It 'no reabre al salir ni si el proceso ha terminado' {
        $sync.Stopping=$true
        Reset-BergamotIfNeeded $model
        $sync.Stopping=$false
        $proc.HasExited=$true
        Reset-BergamotIfNeeded $model
        $events.Count | Should -Be 0
    }
    It 'la falta de contadores no impide traducir' {
        $proc | Add-Member ScriptMethod Refresh { throw 'no disponible' } -Force
        Reset-BergamotIfNeeded $model
        $events.Count | Should -Be 0
    }
}
