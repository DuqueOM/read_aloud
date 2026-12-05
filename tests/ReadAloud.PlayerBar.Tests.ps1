#
# ReadAloud.PlayerBar.Tests.ps1
# La barra del reproductor: que disposicion toca a cada ancho
# (lib\ReadAloud.PlayerBar.ps1) y que el XAML de read_aloud_daemon.ps1 tiene
# lo que la disposicion necesita. Las imagenes de cada ancho las hace
# tools\medir_barra.ps1 (necesita STA y no corre aqui).

BeforeAll {
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.Player.ps1')
    . (Join-Path $PSScriptRoot '..\lib\ReadAloud.PlayerBar.ps1')
    $script:daemonT = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\read_aloud_daemon.ps1') -Raw
}

Describe 'Get-BarLayoutFor: la disposicion segun el ancho de la barra' {
    It 'con sitio para la barra entera: una fila' {
        $r = Get-BarLayoutFor -Ancho 600
        $r.Filas | Should -Be 1
        $r.Menu | Should -BeFalse
    }

    It 'mas angosta que la barra entera: dos filas con todos los botones' {
        $r = Get-BarLayoutFor -Ancho 500
        $r.Filas | Should -Be 2
        $r.Menu | Should -BeFalse
    }

    It 'sin sitio para todos los botones: dos filas y el menu' {
        $r = Get-BarLayoutFor -Ancho 400
        $r.Filas | Should -Be 2
        $r.Menu | Should -BeTrue
    }

    It 'en el minimo de la ventana (385 px, barra de 363) cabe con el menu' {
        $r = Get-BarLayoutFor -Ancho ($script:RA_PlayerMinAncho - 22)
        $r.Menu | Should -BeTrue
        $script:RA_BarMenuAncho | Should -BeLessOrEqual ($script:RA_PlayerMinAncho - 22)
    }
}

Describe 'read_aloud_daemon.ps1: la barra y el ancho' {
    It 'la barra es un Grid de columnas (la posicion se estira), sin el ancho fijo de 170' {
        $script:daemonT | Should -Match '(?s)<Grid x:Name="Bar"'
        $script:daemonT | Should -Match '<ColumnDefinition Width="\*" MinWidth="60"/>'
        $script:daemonT | Should -Not -Match 'Grid Width="170"'
    }

    It 'tiene el menu, el borde para cambiar el ancho y su popup' {
        $script:daemonT | Should -Match 'x:Name="BtnMore"'
        $script:daemonT | Should -Match 'x:Name="MasPopup"'
        $script:daemonT | Should -Match 'x:Name="GripAncho"'
    }

    It 'el ancho elegido se guarda como PlayerWidth y se lee al arrancar' {
        $script:daemonT | Should -Match "\.PlayerWidth = \`$script:anchoJugador"
        $script:daemonT | Should -Match "'PlayerWidth'"
    }

    It 'el lector carga lib\ReadAloud.PlayerBar.ps1 y usa Set-BarLayout' {
        $script:daemonT | Should -Match "ReadAloud\.PlayerBar\.ps1"
        $script:daemonT | Should -Match 'Set-BarLayout -Bar'
    }
}
