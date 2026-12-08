# adb falso para os testes: simula um aparelho Android TV.
#
# Os scripts chamam este arquivo no lugar do adb.exe (variavel ANDROID_TV_ADB).
# Estado do aparelho:   JSON em $env:ADB_FALSO_ESTADO (pacotes, configuracoes, modelo).
# Registro de chamadas: uma linha JSON por chamada em $env:ADB_FALSO_LOG, com
#   - linha:         os argumentos recebidos
#   - mutante:       se o comando altera o aparelho
#   - backupExistia: se ja havia um backup com 'configAntes' em $env:ANDROID_TV_BACKUPS
#
# Comportamentos reais reproduzidos (vistos nos aparelhos de verdade):
#   - pacote com 'reativaSozinho' volta a ficar ativo depois de desativado (Alexa nas TCL);
#   - 'pm uninstall <pacote de sistema atualizado>' remove so a atualizacao e REATIVA o app;
#   - o Home abre o primeiro launcher ativo; com 'falhaHome' o Projectivy nunca abre.
# Mantenha em ASCII (Windows PowerShell 5.1).

$ErrorActionPreference = 'Stop'
$a = @($args | ForEach-Object { "$_" })

function Read-Estado { Get-Content -Path $env:ADB_FALSO_ESTADO -Raw -Encoding UTF8 | ConvertFrom-Json }
function Save-Estado($e) { $e | ConvertTo-Json -Depth 6 | Set-Content -Path $env:ADB_FALSO_ESTADO -Encoding UTF8 }

function Test-BackupExiste {
    if (-not $env:ANDROID_TV_BACKUPS -or -not (Test-Path $env:ANDROID_TV_BACKUPS)) { return $false }
    foreach ($f in Get-ChildItem $env:ANDROID_TV_BACKUPS -Filter *.json -ErrorAction SilentlyContinue) {
        if ((Get-Content $f.FullName -Raw) -match '"configAntes"') { return $true }
    }
    return $false
}

function Write-Registro([string]$linha, [bool]$mutante, [bool]$naoSuportado = $false) {
    if (-not $env:ADB_FALSO_LOG) { return }
    $reg = [ordered]@{ linha = $linha; mutante = $mutante; naoSuportado = $naoSuportado
                       backupExistia = $(if ($mutante) { Test-BackupExiste } else { $null }) }
    Add-Content -Path $env:ADB_FALSO_LOG -Value ($reg | ConvertTo-Json -Compress) -Encoding UTF8
}

function Get-Pacote($e, [string]$nome) { $e.pacotes | Where-Object { $_.nome -eq $nome } | Select-Object -First 1 }

function Get-Launcher($e) {
    foreach ($nome in @($e.launcherOriginal, 'com.spocky.projengmenu')) {
        $p = Get-Pacote $e $nome
        if ($p -and $p.instalado -and $p.ativo) { return $nome }
    }
    return 'com.android.tv.settings'
}

# ---------------------------------------------------------------- comandos fora do shell
if ($a.Count -ge 2 -and $a[0] -eq '-s') { $a = @($a | Select-Object -Skip 2) }
$linha = $a -join ' '

switch ($a[0]) {
    'connect'     { Write-Registro $linha $false; "connected to $($a[1])"; return }
    'disconnect'  { Write-Registro $linha $false; "disconnected $($a[1])"; return }
    'kill-server' { Write-Registro $linha $false; return }
    'get-state'   { Write-Registro $linha $false; 'device'; return }
    'reboot'      { Write-Registro $linha $true; return }
    'shell'       { }
    default       { Write-Registro $linha $false $true; "adb falso: comando nao suportado: $linha"; return }
}

# ---------------------------------------------------------------- adb shell
$c = @($a | Select-Object -Skip 1)
$cmd = $c -join ' '
$e = Read-Estado

# Um pacote que 'reativa sozinho' volta a ficar ativo na primeira leitura depois de desativado.
if ($cmd -like 'pm list packages*') {
    $mudou = $false
    foreach ($p in $e.pacotes) { if ($p.reativarNaLeitura) { $p.ativo = $true; $p.reativarNaLeitura = $false; $mudou = $true } }
    if ($mudou) { Save-Estado $e }
}

switch -Regex ($cmd) {
    '^getprop (\S+)$' {
        Write-Registro $linha $false
        switch ($Matches[1]) {
            'ro.product.model'         { $e.modelo }
            'ro.product.manufacturer'  { $e.fabricante }
            'ro.build.version.release' { $e.android }
            'ro.build.version.sdk'     { "$($e.sdk)" }
            'ro.build.fingerprint'     { "Falso/teste/$($e.modelo):$($e.android)/user/release-keys" }
            default                    { '' }
        }
        return
    }
    '^cmd package resolve-activity' {
        Write-Registro $linha $false
        "priority=0 preferredOrder=0 match=0x108000"
        "$(Get-Launcher $e)/.MainActivity"
        return
    }
    '^cmd package install-existing (\S+)$' {
        Write-Registro $linha $true
        $p = Get-Pacote $e $Matches[1]
        if (-not $p) { "Error: package $($Matches[1]) not found"; return }
        $p.instalado = $true; Save-Estado $e
        "Package $($p.nome) installed for user: 0"
        return
    }
    '^pm list packages' {
        Write-Registro $linha $false
        $resto = @($c | Select-Object -Skip 3)
        $flags = @($resto | Where-Object { $_ -like '-*' })
        $filtro = @($resto | Where-Object { $_ -notlike '-*' }) | Select-Object -First 1
        foreach ($p in $e.pacotes) {
            if (-not $p.instalado) { continue }
            if ($flags -contains '-d' -and $p.ativo) { continue }
            if ($flags -contains '-s' -and -not $p.sistema) { continue }
            if ($flags -contains '-3' -and $p.sistema) { continue }
            if ($filtro -and $p.nome -notlike "*$filtro*") { continue }
            if ($flags -contains '-f') {
                $caminho = if ($p.atualizado -or -not $p.sistema) { "/data/app/~~falso==/$($p.nome)-1/base.apk" } else { "/system/app/$($p.nome)/$($p.nome).apk" }
                "package:$caminho=$($p.nome)"
            } else { "package:$($p.nome)" }
        }
        return
    }
    '^pm disable-user --user 0 (\S+)$' {
        Write-Registro $linha $true
        $p = Get-Pacote $e $Matches[1]
        if (-not $p -or -not $p.instalado) { "Exception occurred while executing 'disable-user': Unknown package: $($Matches[1])"; return }
        $p.ativo = $false
        if ($p.reativaSozinho) { $p.reativarNaLeitura = $true }
        Save-Estado $e
        "Package $($p.nome) new state: disabled-user"
        return
    }
    '^pm enable (\S+)$' {
        Write-Registro $linha $true
        $p = Get-Pacote $e $Matches[1]
        if (-not $p) { "Unknown package: $($Matches[1])"; return }
        $p.ativo = $true; $p.reativarNaLeitura = $false; Save-Estado $e
        "Package $($p.nome) new state: enabled"
        return
    }
    '^pm uninstall -k --user 0 (\S+)$' {
        Write-Registro $linha $true
        $p = Get-Pacote $e $Matches[1]
        if (-not $p -or -not $p.instalado) { "Failure [not installed for 0]"; return }
        $p.instalado = $false; $p.reativarNaLeitura = $false; Save-Estado $e
        "Success"
        return
    }
    '^pm uninstall (\S+)$' {
        Write-Registro $linha $true
        $p = Get-Pacote $e $Matches[1]
        if (-not $p) { "Failure [DELETE_FAILED_INTERNAL_ERROR]"; return }
        if ($p.sistema -and $p.atualizado) { $p.atualizado = $false; $p.ativo = $true }   # volta a versao de fabrica e reativa
        elseif (-not $p.sistema) { $p.instalado = $false }
        else { "Failure [DELETE_FAILED_INTERNAL_ERROR]"; return }
        Save-Estado $e
        "Success"
        return
    }
    '^pm clear (\S+)$' {
        Write-Registro $linha $true
        $p = Get-Pacote $e $Matches[1]
        if ($p) { $p | Add-Member -NotePropertyName dadosApagados -NotePropertyValue $true -Force; Save-Estado $e }
        "Success"
        return
    }
    '^settings get (\S+) (\S+)$' {
        Write-Registro $linha $false
        $item = $e.config | Where-Object { $_.tabela -eq $Matches[1] -and $_.chave -eq $Matches[2] } | Select-Object -First 1
        if ($item) { $item.valor } else { 'null' }
        return
    }
    '^settings put (\S+) (\S+) (\S+)$' {
        Write-Registro $linha $true
        $t = $Matches[1]; $k = $Matches[2]; $v = $Matches[3]
        $item = $e.config | Where-Object { $_.tabela -eq $t -and $_.chave -eq $k } | Select-Object -First 1
        if ($item) { $item.valor = $v } else { $e.config = @($e.config) + [pscustomobject]@{ tabela = $t; chave = $k; valor = $v } }
        Save-Estado $e
        return
    }
    '^settings delete (\S+) (\S+)$' {
        Write-Registro $linha $true
        $t = $Matches[1]; $k = $Matches[2]
        $e.config = @($e.config | Where-Object { -not ($_.tabela -eq $t -and $_.chave -eq $k) })
        Save-Estado $e
        "Deleted 1 rows"
        return
    }
    '^cat /proc/meminfo$' {
        Write-Registro $linha $false
        "MemTotal:        1000000 kB"
        "MemFree:           50000 kB"
        "MemAvailable:     $($e.memDisponivelKb) kB"
        return
    }
    '^input keyevent' { Write-Registro $linha $false; return }
    '^am start' { Write-Registro $linha $false; "Starting: Intent { act=android.intent.action.VIEW }"; return }
    '^dumpsys window$' {
        Write-Registro $linha $false
        $telaInicial = Get-Launcher $e
        if ($e.falhaHome -and $telaInicial -eq 'com.spocky.projengmenu') { $telaInicial = 'com.android.tv.settings' }
        "  mCurrentFocus=Window{1a2b3c u0 $telaInicial/$telaInicial.MainActivity}"
        return
    }
    '^dumpsys diskstats$' {
        Write-Registro $linha $false
        $nomes = @($e.pacotes | Where-Object { $_.instalado } | ForEach-Object { $_.nome })
        'Package Names: ' + (ConvertTo-Json -InputObject $nomes -Compress)
        'App Sizes: '      + (ConvertTo-Json -InputObject @($nomes | ForEach-Object { 10MB }) -Compress)
        'App Data Sizes: ' + (ConvertTo-Json -InputObject @($nomes | ForEach-Object { 5MB }) -Compress)
        'Cache Sizes: '    + (ConvertTo-Json -InputObject @($nomes | ForEach-Object { 1MB }) -Compress)
        return
    }
    '^df -h /data$' {
        Write-Registro $linha $false
        "Filesystem       Size  Used Avail Use% Mounted on"
        "/dev/block/data  4.8G  3.4G  1.3G  72% /data"
        return
    }
    '^ls -laR /sdcard/Download$' { Write-Registro $linha $false; return }
    default {
        Write-Registro $linha $false $true
        "adb falso: comando de shell nao suportado: $cmd"
        return
    }
}
