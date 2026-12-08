# Apoio dos testes: monta um aparelho falso, roda os scripts contra ele e le o resultado.
# Mantenha em ASCII (Windows PowerShell 5.1).

$script:Raiz = Split-Path -Parent $PSScriptRoot

function Get-RaizRepo { $script:Raiz }

function New-AparelhoFalso {
    <#
      Cria um aparelho falso a partir de um perfil de perfis\ e prepara o ambiente
      para os scripts usarem o adb falso. Devolve um objeto com Endereco, caminhos e listener.
    #>
    param(
        [Parameter(Mandatory)][string]$Pasta,
        [string]$Perfil = 'xiaomi-mi-stick-gen1',
        [string[]]$ReativaSozinho = @(),   # o sistema reativa depois de desativado
        [string[]]$Atualizados = @(),      # apps de sistema com atualizacao da Play Store
        [string[]]$Desativados = @(),      # ja comecam desativados
        [string[]]$Ausentes = @(),         # nao existem neste aparelho
        [switch]$ComProjectivy,
        [switch]$FalhaHome
    )
    New-Item -ItemType Directory -Force -Path $Pasta | Out-Null
    $perfilObj = Get-Content (Join-Path $script:Raiz "perfis\$Perfil.json") -Raw -Encoding UTF8 | ConvertFrom-Json
    $protegidos = @((Get-Content (Join-Path $script:Raiz "perfis\protegidos.json") -Raw -Encoding UTF8 | ConvertFrom-Json).pacotes)

    $nomes = New-Object System.Collections.Generic.List[string]
    foreach ($i in @($perfilObj.desativar) + @($perfilObj.remover)) { $nomes.Add($i.pacote) }
    foreach ($grupo in @($perfilObj.opcionais.PSObject.Properties)) { foreach ($i in @($grupo.Value)) { $nomes.Add($i.pacote) } }
    foreach ($p in $protegidos) { $nomes.Add($p) }
    $nomes.Add($perfilObj.launcherOriginal)
    $nomes.Add('com.android.dreams.basic')

    $pacotes = New-Object System.Collections.Generic.List[object]
    foreach ($n in ($nomes | Select-Object -Unique)) {
        if ($Ausentes -contains $n) { continue }
        $pacotes.Add([ordered]@{
            nome = $n; instalado = $true; ativo = -not ($Desativados -contains $n); sistema = $true
            atualizado = ($Atualizados -contains $n); reativaSozinho = ($ReativaSozinho -contains $n)
            reativarNaLeitura = $false; dadosApagados = $false
        })
    }
    foreach ($n in @('com.exemplo.streaming', 'com.exemplo.jogo') + $(if ($ComProjectivy) { 'com.spocky.projengmenu' } else { @() })) {
        $pacotes.Add([ordered]@{ nome = $n; instalado = $true; ativo = $true; sistema = $false; atualizado = $false
                                 reativaSozinho = $false; reativarNaLeitura = $false; dadosApagados = $false })
    }

    $estado = [ordered]@{
        modelo = @($perfilObj.modelos)[0]
        fabricante = $(if ($perfilObj.fabricantes) { @($perfilObj.fabricantes)[0] } else { 'Xiaomi' })
        android = '10'; sdk = 29
        launcherOriginal = $perfilObj.launcherOriginal
        falhaHome = [bool]$FalhaHome
        memDisponivelKb = 250000
        pacotes = $pacotes.ToArray()
        config = @(
            [ordered]@{ tabela = 'global'; chave = 'window_animation_scale';     valor = '1.0' },
            [ordered]@{ tabela = 'global'; chave = 'transition_animation_scale'; valor = '1.0' },
            # animator_duration_scale fica sem valor (padrao), para testar a volta ao padrao
            [ordered]@{ tabela = 'secure'; chave = 'screensaver_components';     valor = 'com.google.android.backdrop/.Backdrop' }
        )
    }

    $arqEstado = Join-Path $Pasta 'aparelho.json'
    $arqLog = Join-Path $Pasta 'adb-chamadas.log'
    $pastaBackups = Join-Path $Pasta 'backups'
    $estado | ConvertTo-Json -Depth 6 | Set-Content -Path $arqEstado -Encoding UTF8
    Set-Content -Path $arqLog -Value $null -Encoding UTF8

    # Porta "aberta" para o teste de conexao do Connect-Tv: um listener local numa porta livre.
    $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $porta = ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port

    $env:ANDROID_TV_ADB = Join-Path $PSScriptRoot 'AdbFalso\adb.ps1'
    $env:ANDROID_TV_BACKUPS = $pastaBackups
    $env:ANDROID_TV_SEM_ESPERA = '1'
    $env:ADB_FALSO_ESTADO = $arqEstado
    $env:ADB_FALSO_LOG = $arqLog

    [pscustomobject]@{
        Endereco = "127.0.0.1:$porta"; Perfil = $perfilObj; Estado = $arqEstado; Log = $arqLog
        Backups = $pastaBackups; Listener = $listener; EstadoInicial = (Get-EstadoFalso -Arquivo $arqEstado)
    }
}

function Remove-AparelhoFalso {
    param($Aparelho)
    if ($Aparelho -and $Aparelho.Listener) { $Aparelho.Listener.Stop() }
    foreach ($v in 'ANDROID_TV_ADB', 'ANDROID_TV_BACKUPS', 'ANDROID_TV_SEM_ESPERA', 'ADB_FALSO_ESTADO', 'ADB_FALSO_LOG') {
        Remove-Item "env:$v" -ErrorAction SilentlyContinue
    }
}

function Get-EstadoFalso {
    param([Parameter(Mandatory)][string]$Arquivo)
    Get-Content -Path $Arquivo -Raw -Encoding UTF8 | ConvertFrom-Json
}

function Get-RegistroAdb {
    # Chamadas feitas ao adb falso, na ordem.
    param([Parameter(Mandatory)]$Aparelho)
    Get-Content -Path $Aparelho.Log -Encoding UTF8 | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json }
}

function Get-PacoteFalso {
    param([Parameter(Mandatory)]$Aparelho, [Parameter(Mandatory)][string]$Nome)
    (Get-EstadoFalso -Arquivo $Aparelho.Estado).pacotes | Where-Object { $_.nome -eq $Nome } | Select-Object -First 1
}

function Get-ConfigFalsa {
    param([Parameter(Mandatory)]$Aparelho, [string]$Tabela, [string]$Chave)
    $i = (Get-EstadoFalso -Arquivo $Aparelho.Estado).config | Where-Object { $_.tabela -eq $Tabela -and $_.chave -eq $Chave } | Select-Object -First 1
    if ($i) { $i.valor } else { $null }
}

function Get-UltimoBackup {
    param([Parameter(Mandatory)]$Aparelho)
    $f = Get-ChildItem $Aparelho.Backups -Filter *.json -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 1
    if ($f) { Get-Content $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json }
}

function Invoke-ScriptTv {
    <#
      Roda um script de scripts\ com os parametros dados. Devolve a saida (texto) e o codigo de saida.
    #>
    param([Parameter(Mandatory)][string]$Nome, [hashtable]$Parametros = @{})
    $caminho = Join-Path $script:Raiz "scripts\$Nome"
    $global:LASTEXITCODE = 0
    $saida = & $caminho @Parametros *>&1 | Out-String
    [pscustomobject]@{ Saida = $saida; Codigo = $global:LASTEXITCODE }
}

Export-ModuleMember -Function *
