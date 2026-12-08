# Regras do PSScriptAnalyzer para a pasta tests\ (o resto do projeto usa ..\PSScriptAnalyzerSettings.psd1).
@{
    Severity     = @('Error', 'Warning')

    ExcludeRules = @(
        # Mesmas exclusoes do projeto (ver ..\PSScriptAnalyzerSettings.psd1).
        'PSAvoidUsingWriteHost',
        'PSUseSingularNouns',

        # Falsos positivos conhecidos com Pester 5: variaveis criadas em BeforeAll/BeforeDiscovery
        # sao usadas dentro dos blocos It, e o analisador nao enxerga esse escopo.
        'PSUseDeclaredVarsMoreThanAssignments',

        # Nos -TestCases, o parametro 'Nome' existe so para aparecer no titulo do teste (<Nome>).
        'PSReviewUnusedParameter',

        # Funcoes de apoio dos testes (New-AparelhoFalso, New-Pasta) so criam arquivos e pastas
        # temporarias no TestDrive; -WhatIf/-Confirm nao fazem sentido nelas.
        'PSUseShouldProcessForStateChangingFunctions'
    )
}
