BeforeAll {
    . "$PSScriptRoot/../lib/ReadAloud.Core.ps1"
}
Describe 'Apertura del escritorio' {
    It 'requiere confirmacion aunque la tuberia acepte el mensaje' {
        Mock Send-ReadAloudCommand { 'ok' }
        Request-ReaderSettings -Paths @{PipeName='prueba'} -TimeoutMs 200 -Silent | Should -BeFalse
    }
    It 'acepta la confirmacion de la ventana' {
        Mock Send-ReadAloudCommand { Confirm-ReaderSettings $Command.confirm; 'ok' }
        Request-ReaderSettings -Paths @{PipeName='prueba'} -TimeoutMs 1500 -Silent | Should -BeTrue
    }
}

Describe 'Recuperacion de actualizaciones' {
    BeforeAll { . "$PSScriptRoot/../lib/ReadAloud.Update.ps1" }
    It 'no combina instaladores y sumas de versiones distintas' {
        $a='Yomika-Voice-Setup-1.10.2.exe'
        $b='Yomika-Voice-Setup-1.10.1.exe'
        $r=@{tag_name='v1.10.2';assets=@(@{name=$a},@{name="$b.sha256"})}
        Select-InstallerAsset $r | Should -BeNullOrEmpty
        $r.assets+=@(@{name="$a.sha256";browser_download_url='correcta'},@{name=$b})
        (Select-InstallerAsset $r).ShaUrl | Should -BeExactly 'correcta'
    }
    It 'ante un corte recupera el contador del respaldo y no pasa del tope de intentos' {
        $f=Join-Path $TestDrive 'actual.json'
        $s=Read-UpdateState $f
        1..2 | ForEach-Object { Add-AutoInstallAttempt $s 'v2'; Write-UpdateState $f $s -Required }
        [IO.File]::WriteAllText($f,'{')
        $r=Read-UpdateState $f
        # El respaldo es de antes del ultimo intento: se cuenta uno mas.
        $r.AutoAttempts | Should -Be 2
        Test-AutoInstallAllowed $r 'v2' | Should -BeFalse
        Write-UpdateState $f $r -Required
        Test-AutoInstallAllowed (Read-UpdateState $f) 'v2' | Should -BeFalse
        Test-AutoInstallAllowed (Read-UpdateState $f) 'v3' | Should -BeTrue
    }
}

Describe 'Anki y privacidad' {
    BeforeAll {
        . "$PSScriptRoot/../lib/ReadAloud.Dictionary.ps1"
        . "$PSScriptRoot/../lib/ReadAloud.Update.ps1"
    }
    It 'separa filas sin salto final y distingue la letra propia del espanol' {
        $p=Join-Path $TestDrive 'vacio.csv'
        [IO.File]::WriteAllText($p,'')
        Add-AnkiCard $p ('a'+[char]241+'o') 'frase' 'year' 'a' | Should -Be 'added'
        [IO.File]::WriteAllText($p,[IO.File]::ReadAllText($p).TrimEnd())
        Add-AnkiCard $p 'ano' 'frase' 'texto' 'b' | Should -Be 'added'
        [IO.File]::ReadAllLines($p).Count | Should -Be 5
    }
    It 'omite datos personales del registro' {
        Get-DiagnosticText -LogTail @('Traduccion: MARCADOR', 'error en D:/MARCADOR') | Should -Not -Match 'MARCADOR'
    }
}
