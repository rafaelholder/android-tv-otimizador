# Limpar-Armazenamento.ps1: limpa so apps desativados e nunca toca nos preservados e protegidos.

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'Ajuda.psm1') -Force
    function New-Pasta { Join-Path $TestDrive ([guid]::NewGuid().ToString('N')) }
    function Get-MutantesDoPacote($ap, $pacote) {
        @(Get-RegistroAdb $ap | Where-Object { $_.mutante -and $_.linha -match "\s$([regex]::Escape($pacote))$" })
    }
}

Describe 'Limpar-Armazenamento.ps1' {
    BeforeAll {
        $base = New-AparelhoFalso -Pasta (New-Pasta)
        $lista = @($base.Perfil.desativar.pacote)
        Remove-AparelhoFalso $base

        $atualizado = $lista[0]            # desativado e com atualizacao da Play Store
        $simples = $lista[1]               # desativado, sem atualizacao
        $preservado = $lista[2]            # desativado, mas em -Preservar
        $ativoAtualizado = $lista[3]       # ativo e com atualizacao: nao e alvo
        $protegido = 'com.android.vending' # protegido, mesmo se estivesse desativado
        $desativados = @($atualizado, $simples, $preservado, $protegido)
        $atualizados = @($atualizado, $preservado, $ativoAtualizado)
    }

    Context 'com -Simular' {
        It 'nao altera nada' {
            $ap = New-AparelhoFalso -Pasta (New-Pasta) -Desativados $desativados -Atualizados $atualizados
            $r = Invoke-ScriptTv 'Limpar-Armazenamento.ps1' @{ Endereco = $ap.Endereco; Simular = $true }
            $mutantes = @(Get-RegistroAdb $ap | Where-Object { $_.mutante })
            Remove-AparelhoFalso $ap
            $r.Codigo | Should -Be 0
            $mutantes | Should -BeNullOrEmpty
        }
    }

    Context 'limpando' {
        BeforeAll {
            $ap = New-AparelhoFalso -Pasta (New-Pasta) -Desativados $desativados -Atualizados $atualizados
            $r = Invoke-ScriptTv 'Limpar-Armazenamento.ps1' @{ Endereco = $ap.Endereco; Sim = $true; Preservar = @($preservado) }
        }
        AfterAll { Remove-AparelhoFalso $ap }

        It 'termina sem erro' { $r.Codigo | Should -Be 0 }

        It 'app desativado com atualizacao volta a versao de fabrica, tem os dados apagados e CONTINUA desativado' {
            $p = Get-PacoteFalso $ap $atualizado
            $p.atualizado | Should -BeFalse
            $p.dadosApagados | Should -BeTrue
            $p.ativo | Should -BeFalse -Because 'remover a atualizacao reativa o app; o script precisa desativar de novo'
        }

        It 'app desativado sem atualizacao tem os dados apagados e continua desativado' {
            $p = Get-PacoteFalso $ap $simples
            $p.dadosApagados | Should -BeTrue
            $p.ativo | Should -BeFalse
        }

        It 'nao toca em app de -Preservar' {
            Get-MutantesDoPacote $ap $preservado | Should -BeNullOrEmpty
            (Get-PacoteFalso $ap $preservado).atualizado | Should -BeTrue
        }

        It 'nao toca em pacote protegido, mesmo desativado' { Get-MutantesDoPacote $ap $protegido | Should -BeNullOrEmpty }

        It 'nao toca em app ativo' {
            Get-MutantesDoPacote $ap $ativoAtualizado | Should -BeNullOrEmpty
            Get-MutantesDoPacote $ap 'com.exemplo.streaming' | Should -BeNullOrEmpty
        }
    }
}
