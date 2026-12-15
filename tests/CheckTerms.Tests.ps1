#
# CheckTerms.Tests.ps1
# tools\check_terms.ps1 -Historial, en repositorios de usar y tirar: mira lo que
# falta por subir a origin, y en una carpeta de trabajo usa la lista de la copia
# principal (1.6.1). El término de prueba es inventado.

BeforeAll {
    $script:guion = Join-Path (Split-Path -Parent $PSScriptRoot) 'tools\check_terms.ps1'
    $script:exe = (Get-Process -Id $PID).Path

    function Invoke-Git {
        param([string]$En, [Parameter(ValueFromRemainingArguments = $true)][string[]]$Resto)
        # En la 5.1, con Stop, un aviso de git por stderr corta la prueba.
        $ErrorActionPreference = 'Continue'
        $salida = & git -C $En -c core.autocrlf=false -c user.name=prueba -c user.email=prueba@example.com -c commit.gpgsign=false -c core.hooksPath=NUL -c init.defaultBranch=main @Resto 2>&1
        if ($LASTEXITCODE -ne 0) { throw "git $($Resto -join ' '): $salida" }
    }

    function Add-Commit {
        param([string]$En, [string]$Texto, [string]$Mensaje = 'cambio')
        [IO.File]::WriteAllText((Join-Path $En 'nota.txt'), $Texto)
        Invoke-Git $En add -A
        Invoke-Git $En commit -q -m $Mensaje
    }

    function Invoke-Control {
        param([string]$En, [string[]]$Mas = @())
        $ErrorActionPreference = 'Continue'
        $salida = & $script:exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $En 'tools\check_terms.ps1') @Mas
        return @{ Codigo = $LASTEXITCODE; Texto = ($salida -join "`n") }
    }
}

Describe 'check_terms -Historial' {
    BeforeEach {
        $script:dir = Join-Path ([IO.Path]::GetTempPath()) ('ra_terminos_' + [Guid]::NewGuid().ToString('N'))
        $script:repo = Join-Path $script:dir 'copia'
        $origen = Join-Path $script:dir 'origen.git'
        [void](New-Item -ItemType Directory -Force (Join-Path $script:repo 'tools'))
        [void](New-Item -ItemType Directory -Force $origen)
        Invoke-Git $origen init -q --bare
        Invoke-Git $script:repo init -q
        Copy-Item -LiteralPath $script:guion -Destination (Join-Path $script:repo 'tools')
        [IO.File]::WriteAllText((Join-Path $script:repo '.gitignore'), "tools/terminos.local.txt`n")
        [IO.File]::WriteAllText((Join-Path $script:repo 'tools\terminos.local.txt'), "zarpullo`n")
        # Un commit con el término que ya está publicado.
        Add-Commit $script:repo 'habla del zarpullo'
        Invoke-Git $script:repo remote add origin $origen
        Invoke-Git $script:repo push -q origin HEAD:main
        Invoke-Git $script:repo fetch -q origin
    }

    AfterEach { Remove-Item -LiteralPath $script:dir -Recurse -Force -ErrorAction SilentlyContinue }

    It 'lo que ya está en origin no frena una subida; con -Completo sí sale' {
        Add-Commit $script:repo 'texto limpio'
        (Invoke-Control $script:repo -Mas '-Historial').Codigo | Should -Be 0
        (Invoke-Control $script:repo -Mas '-Historial', '-Completo').Codigo | Should -Be 1
    }

    It 'un término en un commit sin subir la frena, aunque otro commit lo quite después' {
        Add-Commit $script:repo 'texto limpio'
        Add-Commit $script:repo 'otro zarpullo'
        Add-Commit $script:repo 'limpio otra vez'
        $r = Invoke-Control $script:repo -Mas '-Historial'
        $r.Codigo | Should -Be 1
        $r.Texto | Should -Match 'otro zarpullo'
    }

    It 'también en el mensaje del commit' {
        Add-Commit $script:repo 'texto limpio' -Mensaje 'quita el zarpullo'
        (Invoke-Control $script:repo -Mas '-Historial').Codigo | Should -Be 1
    }

    It 'en una carpeta de trabajo sin lista usa la de la copia principal' {
        $otra = Join-Path $script:dir 'trabajo'
        Invoke-Git $script:repo worktree add -q $otra -b rama
        Test-Path -LiteralPath (Join-Path $otra 'tools\terminos.local.txt') | Should -BeFalse
        Add-Commit $otra 'un zarpullo nuevo'
        (Invoke-Control $otra -Mas '-Historial').Codigo | Should -Be 1
    }

    It 'sin lista en ninguna parte avisa que no revisó nada' {
        Remove-Item -LiteralPath (Join-Path $script:repo 'tools\terminos.local.txt')
        $r = Invoke-Control $script:repo -Mas '-Historial'
        $r.Codigo | Should -Be 0
        $r.Texto | Should -Match 'NO SE REVISO NADA'
    }
}
