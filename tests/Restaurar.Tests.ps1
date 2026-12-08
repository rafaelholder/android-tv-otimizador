# Restaurar-TV.ps1: o que o Otimizar faz, o Restaurar desfaz, no aparelho falso.

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'Ajuda.psm1') -Force
    function New-Pasta { Join-Path $TestDrive ([guid]::NewGuid().ToString('N')) }
    function Get-Retrato($ap) {
        # Estado comparavel do aparelho: pacote|instalado|ativo e tabela/chave=valor.
        $e = Get-EstadoFalso -Arquivo $ap.Estado
        @($e.pacotes | ForEach-Object { "$($_.nome)|$($_.instalado)|$($_.ativo)" } | Sort-Object) +
        @($e.config | ForEach-Object { "$($_.tabela)/$($_.chave)=$($_.valor)" } | Sort-Object)
    }
}

Describe 'Restaurar-TV.ps1' {

    Context 'ida e volta: Otimizar (com tudo ligado) e depois Restaurar' {
        BeforeAll {
            $base = New-AparelhoFalso -Pasta (New-Pasta)
            $reativa = @($base.Perfil.desativar)[0].pacote
            Remove-AparelhoFalso $base

            $ap = New-AparelhoFalso -Pasta (New-Pasta) -ComProjectivy -ReativaSozinho $reativa
            $antes = Get-Retrato $ap
            $r1 = Invoke-ScriptTv 'Otimizar-TV.ps1' @{ Endereco = $ap.Endereco; Sim = $true; TrocarLauncher = $true
                                                       IncluirMiracast = $true; IncluirStreaming = $true }
            $depoisOtimizar = Get-Retrato $ap
            $backup = Get-UltimoBackup $ap
            Set-Content -Path $ap.Log -Value $null   # separa as chamadas do Restaurar
            $r2 = Invoke-ScriptTv 'Restaurar-TV.ps1' @{ Endereco = $ap.Endereco; Sim = $true }
            $depoisRestaurar = Get-Retrato $ap
            $chamadas = @(Get-RegistroAdb $ap)
        }
        AfterAll { Remove-AparelhoFalso $ap }

        It 'os dois scripts terminam sem erro' {
            $r1.Codigo | Should -Be 0
            $r2.Codigo | Should -Be 0
        }

        It 'o Otimizar mudou o aparelho (senao o teste nao prova nada)' {
            Compare-Object $antes $depoisOtimizar | Should -Not -BeNullOrEmpty
        }

        It 'depois do Restaurar o aparelho fica exatamente como era antes' {
            Compare-Object $antes $depoisRestaurar | ForEach-Object { "$($_.SideIndicator) $($_.InputObject)" } | Should -BeNullOrEmpty
        }

        It 'cada acao do backup recebeu o seu comando de reversao' {
            foreach ($a in $backup.acoes) {
                $esperado = switch ($a.tipo) {
                    'desativar' { "shell pm enable $($a.pacote)" }
                    'launcher'  { "shell pm enable $($a.pacote)" }
                    'remover'   { "shell cmd package install-existing $($a.pacote)" }
                    default     { throw "tipo de acao sem reversao conhecida: $($a.tipo)" }
                }
                @($chamadas | Where-Object { $_.linha -eq $esperado }).Count | Should -Be 1 -Because "$($a.tipo) $($a.pacote)"
            }
        }

        It 'o backup tem os tres tipos de acao (desativar, remover, launcher)' {
            @($backup.acoes.tipo | Select-Object -Unique | Sort-Object) | Should -Be @('desativar', 'launcher', 'remover')
        }

        It 'configuracao que estava no padrao volta ao padrao com settings delete' {
            @($chamadas | Where-Object { $_.linha -eq 'shell settings delete global animator_duration_scale' }).Count | Should -Be 1
        }
    }

    Context 'sem backup deste aparelho' {
        It 'avisa, sai com erro e nao mexe em nada' {
            $ap = New-AparelhoFalso -Pasta (New-Pasta)
            $r = Invoke-ScriptTv 'Restaurar-TV.ps1' @{ Endereco = $ap.Endereco; Sim = $true }
            $mutantes = @(Get-RegistroAdb $ap | Where-Object { $_.mutante })
            Remove-AparelhoFalso $ap
            $r.Codigo | Should -Be 1
            $r.Saida | Should -Match 'Nenhum backup'
            $mutantes | Should -BeNullOrEmpty
        }
    }
}
