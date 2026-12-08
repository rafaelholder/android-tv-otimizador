# Desligar-Depuracao.ps1 no aparelho falso.

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'Ajuda.psm1') -Force
    function New-Pasta { Join-Path $TestDrive ([guid]::NewGuid().ToString('N')) }
}

Describe 'Desligar-Depuracao.ps1' {
    It 'com a porta ja fechada, so confirma e nao chama o adb' {
        $ap = New-AparelhoFalso -Pasta (New-Pasta)
        $ap.Listener.Stop()
        $r = Invoke-ScriptTv 'Desligar-Depuracao.ps1' @{ Endereco = $ap.Endereco }
        $chamadas = @(Get-RegistroAdb $ap)
        Remove-AparelhoFalso $ap
        $r.Codigo | Should -Be 0
        $r.Saida | Should -Match 'ja esta fechada'
        $chamadas | Should -BeNullOrEmpty
    }

    It 'desliga a depuracao; se a porta continuar aberta, reinicia o aparelho e avisa' {
        # O listener do teste nunca fecha, como os firmwares que so fecham a porta depois de reiniciar.
        $ap = New-AparelhoFalso -Pasta (New-Pasta)
        $r = Invoke-ScriptTv 'Desligar-Depuracao.ps1' @{ Endereco = $ap.Endereco }
        $linhas = @(Get-RegistroAdb $ap).linha
        Remove-AparelhoFalso $ap
        $linhas | Should -Contain 'shell settings put global adb_enabled 0'
        $linhas | Should -Contain 'reboot'
        $r.Codigo | Should -Be 1
        $r.Saida | Should -Match 'continua aberta'
    }
}
