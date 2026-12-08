# Regras do PSScriptAnalyzer para este projeto (usadas pelo tests\Invoke-Testes.ps1 e pelo CI).
@{
    # Avisos e erros reprovam o CI. Mensagens "Information" so aparecem no editor.
    Severity     = @('Error', 'Warning')

    ExcludeRules = @(
        # Os scripts sao ferramentas interativas de console: a saida colorida com Write-Host
        # e a propria interface com o usuario, nao dados para pipeline.
        'PSAvoidUsingWriteHost',

        # Os nomes estao em portugues (Get-TvPacotes, Get-Perfis). A regra so entende o
        # plural do ingles e marcaria todos eles.
        'PSUseSingularNouns'
    )
}
