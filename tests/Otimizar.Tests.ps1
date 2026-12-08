# Otimizar-TV.ps1 rodando de verdade contra o adb falso (tests\AdbFalso\adb.ps1).

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'Ajuda.psm1') -Force

    function Get-Mutantes($ap) { @(Get-RegistroAdb $ap | Where-Object { $_.mutante }) }
    function Get-MutantesDoPacote($ap, $pacote) {
        @(Get-Mutantes $ap | Where-Object { $_.linha -match "\s$([regex]::Escape($pacote))$" })
    }
    function New-Pasta { Join-Path $TestDrive ([guid]::NewGuid().ToString('N')) }
}

Describe 'Otimizar-TV.ps1' {

    Context 'com -Simular' {
        BeforeAll {
            $ap = New-AparelhoFalso -Pasta (New-Pasta)
            $r = Invoke-ScriptTv 'Otimizar-TV.ps1' @{ Endereco = $ap.Endereco; Simular = $true }
        }
        AfterAll { Remove-AparelhoFalso $ap }

        It 'termina sem erro' { $r.Codigo | Should -Be 0 }
        It 'nao manda nenhum comando que altere o aparelho' { Get-Mutantes $ap | Should -BeNullOrEmpty }
        It 'nao grava backup' { @(Get-ChildItem $ap.Backups -ErrorAction SilentlyContinue) | Should -BeNullOrEmpty }
        It 'mostra o plano com o perfil escolhido pelo modelo' { $r.Saida | Should -Match 'xiaomi-mi-stick-gen1' }
    }

    Context 'aplicando o perfil' {
        BeforeAll {
            $ap = New-AparelhoFalso -Pasta (New-Pasta)
            $r = Invoke-ScriptTv 'Otimizar-TV.ps1' @{ Endereco = $ap.Endereco; Sim = $true }
            $backup = Get-UltimoBackup $ap
            $protegidos = @((Get-Content (Join-Path (Get-RaizRepo) 'perfis\protegidos.json') -Raw | ConvertFrom-Json).pacotes)
        }
        AfterAll { Remove-AparelhoFalso $ap }

        It 'termina sem erro' { $r.Codigo | Should -Be 0 }

        It 'grava o backup ANTES de qualquer comando que altere o aparelho' {
            $mutantes = Get-Mutantes $ap
            $mutantes | Should -Not -BeNullOrEmpty
            @($mutantes | Where-Object { -not $_.backupExistia }).linha | Should -BeNullOrEmpty
        }

        It 'o backup guarda as configuracoes de antes, inclusive as que estavam no padrao' {
            $backup.configAntes.'global/window_animation_scale' | Should -Be '1.0'
            $backup.configAntes.'global/animator_duration_scale' | Should -BeNullOrEmpty
            $backup.configAntes.'secure/screensaver_components' | Should -Be 'com.google.android.backdrop/.Backdrop'
        }

        It 'desativa cada pacote da lista "desativar" do perfil' {
            foreach ($i in $ap.Perfil.desativar) {
                $p = Get-PacoteFalso $ap $i.pacote
                $p.instalado | Should -BeTrue -Because $i.pacote
                $p.ativo | Should -BeFalse -Because $i.pacote
            }
        }

        It 'remove do usuario cada pacote da lista "remover" do perfil' {
            foreach ($i in $ap.Perfil.remover) { (Get-PacoteFalso $ap $i.pacote).instalado | Should -BeFalse -Because $i.pacote }
        }

        It 'registra no backup exatamente o que fez' {
            $esperado = @($ap.Perfil.desativar.pacote) + @($ap.Perfil.remover.pacote) | Sort-Object
            @($backup.acoes.pacote | Sort-Object) | Should -Be $esperado
        }

        It 'nao mexe nos opcionais (Miracast, streaming) sem as opcoes -Incluir*' {
            foreach ($grupo in $ap.Perfil.opcionais.PSObject.Properties) {
                foreach ($i in @($grupo.Value)) { (Get-PacoteFalso $ap $i.pacote).ativo | Should -BeTrue -Because $i.pacote }
            }
        }

        It 'nunca manda comando que altere um pacote protegido' {
            foreach ($p in $protegidos) { Get-MutantesDoPacote $ap $p | Should -BeNullOrEmpty -Because $p }
        }

        It 'nao mexe nos apps do usuario' {
            Get-MutantesDoPacote $ap 'com.exemplo.streaming' | Should -BeNullOrEmpty
            Get-MutantesDoPacote $ap 'com.exemplo.jogo' | Should -BeNullOrEmpty
        }

        It 'coloca as animacoes em 0,5x e o protetor de tela em Cores' {
            foreach ($k in 'window_animation_scale', 'transition_animation_scale', 'animator_duration_scale') {
                Get-ConfigFalsa $ap 'global' $k | Should -Be '0.5'
            }
            Get-ConfigFalsa $ap 'secure' 'screensaver_components' | Should -Be 'com.android.dreams.basic/.Colors'
        }

        It 'so usa comandos adb que o simulador conhece' {
            @(Get-RegistroAdb $ap | Where-Object { $_.naoSuportado }).linha | Should -BeNullOrEmpty
        }
    }

    Context 'quando o sistema reativa um app sozinho (como a Alexa nas TCL)' {
        BeforeAll {
            $ap = New-AparelhoFalso -Pasta (New-Pasta)
            $alvo = @($ap.Perfil.desativar)[0].pacote
            Remove-AparelhoFalso $ap
            $ap = New-AparelhoFalso -Pasta (New-Pasta) -ReativaSozinho $alvo
            $r = Invoke-ScriptTv 'Otimizar-TV.ps1' @{ Endereco = $ap.Endereco; Sim = $true }
        }
        AfterAll { Remove-AparelhoFalso $ap }

        It 'percebe e remove o app do usuario' { (Get-PacoteFalso $ap $alvo).instalado | Should -BeFalse }
        It 'o backup passa a registrar a acao como "remover" (para o Restaurar usar install-existing)' {
            ((Get-UltimoBackup $ap).acoes | Where-Object { $_.pacote -eq $alvo }).tipo | Should -Be 'remover'
        }
        It 'avisa na saida' { $r.Saida | Should -Match 'reativado' }
    }

    Context 'com -Manter e com pacote que nao existe no aparelho' {
        BeforeAll {
            $base = New-AparelhoFalso -Pasta (New-Pasta)
            $mantido = @($base.Perfil.desativar)[1].pacote
            $ausente = @($base.Perfil.desativar)[2].pacote
            Remove-AparelhoFalso $base
            $ap = New-AparelhoFalso -Pasta (New-Pasta) -Ausentes $ausente
            $r = Invoke-ScriptTv 'Otimizar-TV.ps1' @{ Endereco = $ap.Endereco; Sim = $true; Manter = @($mantido) }
        }
        AfterAll { Remove-AparelhoFalso $ap }

        It 'termina sem erro' { $r.Codigo | Should -Be 0 }
        It 'nao toca no pacote de -Manter' {
            Get-MutantesDoPacote $ap $mantido | Should -BeNullOrEmpty
            (Get-PacoteFalso $ap $mantido).ativo | Should -BeTrue
        }
        It 'nao manda comando para pacote que nao existe' { Get-MutantesDoPacote $ap $ausente | Should -BeNullOrEmpty }
    }

    Context 'com -IncluirMiracast e -IncluirStreaming' {
        BeforeAll {
            $ap = New-AparelhoFalso -Pasta (New-Pasta)
            $r = Invoke-ScriptTv 'Otimizar-TV.ps1' @{ Endereco = $ap.Endereco; Sim = $true; IncluirMiracast = $true; IncluirStreaming = $true }
        }
        AfterAll { Remove-AparelhoFalso $ap }

        It 'desativa tambem os opcionais' {
            foreach ($grupo in $ap.Perfil.opcionais.PSObject.Properties) {
                foreach ($i in @($grupo.Value)) { (Get-PacoteFalso $ap $i.pacote).ativo | Should -BeFalse -Because $i.pacote }
            }
        }
    }

    Context 'com -TrocarLauncher' {
        AfterEach { Remove-AparelhoFalso $ap }

        It 'com o Projectivy instalado, desativa o launcher original e grava a acao' {
            $ap = New-AparelhoFalso -Pasta (New-Pasta) -ComProjectivy
            $r = Invoke-ScriptTv 'Otimizar-TV.ps1' @{ Endereco = $ap.Endereco; Sim = $true; TrocarLauncher = $true }
            $r.Codigo | Should -Be 0
            (Get-PacoteFalso $ap $ap.Perfil.launcherOriginal).ativo | Should -BeFalse
            ((Get-UltimoBackup $ap).acoes | Where-Object { $_.tipo -eq 'launcher' }).pacote | Should -Be $ap.Perfil.launcherOriginal
        }

        It 'se o Home nao abrir o Projectivy, reativa o launcher original na hora' {
            $ap = New-AparelhoFalso -Pasta (New-Pasta) -ComProjectivy -FalhaHome
            $r = Invoke-ScriptTv 'Otimizar-TV.ps1' @{ Endereco = $ap.Endereco; Sim = $true; TrocarLauncher = $true }
            (Get-PacoteFalso $ap $ap.Perfil.launcherOriginal).ativo | Should -BeTrue
            @((Get-UltimoBackup $ap).acoes | Where-Object { $_.tipo -eq 'launcher' }) | Should -BeNullOrEmpty
            $r.Saida | Should -Match 'reativado por seguranca'
        }

        It 'sem o Projectivy instalado, mantem o launcher original' {
            $ap = New-AparelhoFalso -Pasta (New-Pasta)
            $r = Invoke-ScriptTv 'Otimizar-TV.ps1' @{ Endereco = $ap.Endereco; Sim = $true; TrocarLauncher = $true }
            Get-MutantesDoPacote $ap $ap.Perfil.launcherOriginal | Should -BeNullOrEmpty
            $r.Saida | Should -Match 'Projectivy nao foi instalado'
        }
    }

    Context 'quando a porta 5555 esta fechada' {
        It 'sai com erro e uma mensagem clara, sem mexer em nada' {
            $ap = New-AparelhoFalso -Pasta (New-Pasta)
            $ap.Listener.Stop()
            $r = Invoke-ScriptTv 'Otimizar-TV.ps1' @{ Endereco = $ap.Endereco; Sim = $true }
            Remove-AparelhoFalso $ap
            $r.Codigo | Should -Be 1
            $r.Saida | Should -Match 'esta fechada'
            Get-RegistroAdb $ap | Should -BeNullOrEmpty
        }
    }
}
