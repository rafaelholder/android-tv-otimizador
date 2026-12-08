<#
.SYNOPSIS
  Roda o lint (PSScriptAnalyzer) e os testes (Pester 5) do projeto.

.DESCRIPTION
  E o mesmo comando usado pelo CI (.github/workflows/ci.yml).
  Os testes nao precisam de TV: os scripts rodam contra um adb falso (tests\AdbFalso\adb.ps1)
  que simula o aparelho. Sai com codigo 1 se houver aviso do lint ou teste falhando.

.PARAMETER SemLint
  Pula o PSScriptAnalyzer.
.PARAMETER Cobertura
  Mede a cobertura de codigo dos scripts (mais lento).

.EXAMPLE
  .\tests\Invoke-Testes.ps1
.EXAMPLE
  .\tests\Invoke-Testes.ps1 -Cobertura
#>
[CmdletBinding()]
param(
    [switch]$SemLint,
    [switch]$Cobertura
)

$ErrorActionPreference = 'Stop'
$raiz = Split-Path -Parent $PSScriptRoot
$resultados = Join-Path $PSScriptRoot 'resultados'
New-Item -ItemType Directory -Force -Path $resultados | Out-Null
$falhou = $false

Write-Host "PowerShell $($PSVersionTable.PSVersion) ($($PSVersionTable.PSEdition))"

# Carrega o Pester 5 ANTES do lint: ao analisar os testes, o PSScriptAnalyzer procura o comando
# 'Should' e o PowerShell importaria sozinho o Pester mais novo instalado (6.x, ou o 3.4 do Windows),
# o que impede o 5 de carregar depois.
$pester = Get-Module -ListAvailable Pester | Where-Object { $_.Version.Major -eq 5 } | Sort-Object Version -Descending | Select-Object -First 1
if (-not $pester) { throw "Pester 5 nao encontrado. Instale com: Install-Module Pester -RequiredVersion 5.9.2 -Scope CurrentUser -SkipPublisherCheck" }
Get-Module Pester | Remove-Module -Force
Import-Module $pester.Path -Force

# ---------------------------------------------------------------- lint
if (-not $SemLint) {
    Import-Module PSScriptAnalyzer -ErrorAction Stop
    Write-Host ""
    Write-Host "== PSScriptAnalyzer $((Get-Module PSScriptAnalyzer).Version)" -ForegroundColor Cyan
    $achados = @(
        Invoke-ScriptAnalyzer -Path (Join-Path $raiz 'scripts') -Recurse -Settings (Join-Path $raiz 'PSScriptAnalyzerSettings.psd1')
        Invoke-ScriptAnalyzer -Path (Join-Path $raiz 'tests') -Recurse -Settings (Join-Path $PSScriptRoot 'PSScriptAnalyzerSettings.psd1')
    )
    if ($achados) {
        $achados | Format-Table Severity, RuleName, ScriptName, Line, Message -AutoSize -Wrap | Out-String -Width 220 | Write-Host
        Write-Host "  $($achados.Count) aviso(s) do lint." -ForegroundColor Red
        $falhou = $true
    } else {
        Write-Host "  Nenhum aviso." -ForegroundColor Green
    }
}

# ---------------------------------------------------------------- testes
Write-Host ""
Write-Host "== Pester $($pester.Version)" -ForegroundColor Cyan

$cfg = New-PesterConfiguration
$cfg.Run.Path = $PSScriptRoot
$cfg.Run.PassThru = $true
$cfg.Output.Verbosity = 'Detailed'
$cfg.TestResult.Enabled = $true
$cfg.TestResult.OutputFormat = 'NUnitXml'
$cfg.TestResult.OutputPath = Join-Path $resultados ("testes-{0}.xml" -f $PSVersionTable.PSEdition)
if ($Cobertura) {
    $cfg.CodeCoverage.Enabled = $true
    $cfg.CodeCoverage.Path = @(Get-ChildItem (Join-Path $raiz 'scripts') -Recurse -Include *.ps1, *.psm1 | ForEach-Object FullName)
    $cfg.CodeCoverage.OutputPath = Join-Path $resultados 'cobertura.xml'
}

$r = Invoke-Pester -Configuration $cfg
if ($r.FailedCount -gt 0 -or $r.Result -ne 'Passed') { $falhou = $true }

Write-Host ""
if ($falhou) { Write-Host "FALHOU" -ForegroundColor Red; exit 1 }
Write-Host "OK: lint limpo e $($r.PassedCount) testes passando." -ForegroundColor Green
exit 0
