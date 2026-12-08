# Testes que leem os arquivos do repositorio, sem aparelho e sem adb.

BeforeDiscovery {
    $raiz = Split-Path -Parent $PSScriptRoot
    $script:Scripts = @(Get-ChildItem (Join-Path $raiz 'scripts'), (Join-Path $raiz 'tests') -Recurse -Include *.ps1, *.psm1 |
        ForEach-Object { @{ Nome = $_.Name; Caminho = $_.FullName } })
    $script:Executaveis = @(Get-ChildItem (Join-Path $raiz 'scripts') -Filter *.ps1 | ForEach-Object { @{ Nome = $_.Name; Caminho = $_.FullName } })
    $script:Perfis = @(Get-ChildItem (Join-Path $raiz 'perfis') -Filter *.json | Where-Object Name -ne 'protegidos.json' |
        ForEach-Object { @{ Nome = $_.BaseName; Caminho = $_.FullName } })
}

BeforeAll {
    $raiz = Split-Path -Parent $PSScriptRoot
    $protegidos = @((Get-Content (Join-Path $raiz 'perfis\protegidos.json') -Raw -Encoding UTF8 | ConvertFrom-Json).pacotes)

    # Todos os arquivos de texto que vao para o repositorio (fora .git, backups e resultados de teste).
    $ignorar = '\\(\.git|backups|resultados)(\\|$)'
    $arquivosTexto = @(Get-ChildItem $raiz -Recurse -File -Force |
        Where-Object { $_.FullName -notmatch $ignorar -and $_.Extension -in '.ps1', '.psm1', '.psd1', '.json', '.md', '.yml', '.yaml', '.txt', '' })
}

Describe 'Scripts PowerShell' {
    It '<Nome> nao tem erro de sintaxe' -TestCases $Scripts {
        param($Nome, $Caminho)
        $tokens = $null; $erros = $null
        [System.Management.Automation.Language.Parser]::ParseFile($Caminho, [ref]$tokens, [ref]$erros) | Out-Null
        $erros | Should -BeNullOrEmpty
    }

    It '<Nome> esta em ASCII (o PowerShell 5.1 le arquivo sem BOM como ANSI)' -TestCases $Scripts {
        param($Nome, $Caminho)
        $naoAscii = @([System.IO.File]::ReadAllBytes($Caminho) | Where-Object { $_ -gt 127 })
        $naoAscii.Count | Should -Be 0
    }

    It '<Nome> tem ajuda (.SYNOPSIS e .EXAMPLE)' -TestCases $Executaveis {
        param($Nome, $Caminho)
        $ajuda = Get-Help $Caminho -Full
        $ajuda.Synopsis | Should -Not -BeNullOrEmpty
        @($ajuda.examples.example).Count | Should -BeGreaterThan 0
    }
}

Describe 'Perfis' {
    It '<Nome> tem os campos obrigatorios' -TestCases $Perfis {
        param($Nome, $Caminho)
        $p = Get-Content $Caminho -Raw -Encoding UTF8 | ConvertFrom-Json
        $p.nome | Should -Not -BeNullOrEmpty
        @($p.modelos).Count | Should -BeGreaterThan 0
        $p.launcherOriginal | Should -Match '^[a-z][\w]*(\.[\w]+)+$'
        @($p.desativar).Count | Should -BeGreaterThan 0
    }

    It '<Nome> so tem nomes de pacote validos, com descricao, sem repeticao' -TestCases $Perfis {
        param($Nome, $Caminho)
        $p = Get-Content $Caminho -Raw -Encoding UTF8 | ConvertFrom-Json
        $itens = @($p.desativar) + @($p.remover) + @($p.opcionais.PSObject.Properties | ForEach-Object { @($_.Value) })
        foreach ($i in $itens) {
            $i.pacote | Should -Match '^[a-zA-Z][\w]*(\.[\w]+)+$'
            $i.descricao | Should -Not -BeNullOrEmpty
        }
        $repetidos = $itens | Group-Object pacote | Where-Object Count -gt 1 | ForEach-Object Name
        $repetidos | Should -BeNullOrEmpty
    }

    It '<Nome> nao mexe em nenhum pacote protegido' -TestCases $Perfis {
        param($Nome, $Caminho)
        $p = Get-Content $Caminho -Raw -Encoding UTF8 | ConvertFrom-Json
        $itens = @($p.desativar) + @($p.remover) + @($p.opcionais.PSObject.Properties | ForEach-Object { @($_.Value) })
        $conflitos = @($itens | Where-Object { $protegidos -contains $_.pacote } | ForEach-Object pacote)
        $conflitos | Should -BeNullOrEmpty
    }

    It 'os perfis nao repetem modelo (a escolha automatica precisa ser unica)' {
        $chaves = Get-ChildItem (Join-Path $raiz 'perfis') -Filter *.json | Where-Object Name -ne 'protegidos.json' | ForEach-Object {
            $p = Get-Content $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($m in @($p.modelos)) { "$m|$(@($p.fabricantes) -join ',')" }
        }
        ($chaves | Group-Object | Where-Object Count -gt 1 | ForEach-Object Name) | Should -BeNullOrEmpty
    }
}

Describe 'Sem dados pessoais (o repositorio e publico)' {
    It 'nenhum IP fora da lista de exemplos aparece no repositorio' {
        # Permitidos: o IP de exemplo da documentacao, o loopback dos testes e falsos positivos
        # revisados (2.8.5.201 e a versao minima do provedor NuGet no ci.yml).
        $permitidos = @('192.168.1.50', '127.0.0.1', '0.0.0.0', '2.8.5.201')
        $achados = foreach ($f in $arquivosTexto) {
            $texto = [System.IO.File]::ReadAllText($f.FullName)
            foreach ($m in [regex]::Matches($texto, '(?<![\d.])(\d{1,3}(\.\d{1,3}){3})(?![\d.])')) {
                $ip = $m.Groups[1].Value
                # So conta se todos os octetos forem <= 255. Uma versao de 4 partes que pareca IP tambem
                # reprova: e melhor revisar um falso positivo do que publicar o IP de alguem.
                if ($permitidos -notcontains $ip -and @($ip -split '\.' | Where-Object { [int]$_ -gt 255 }).Count -eq 0) {
                    "$($f.Name): $ip"
                }
            }
        }
        $achados | Should -BeNullOrEmpty
    }

    It 'nenhum endereco de e-mail aparece no repositorio' {
        $achados = foreach ($f in $arquivosTexto) {
            $texto = [System.IO.File]::ReadAllText($f.FullName)
            # Dominio terminando em letras: nao confunde 'acao@v4.2.2' (workflow) com e-mail.
            foreach ($m in [regex]::Matches($texto, '[\w.+-]+@[\w-]+(\.[\w-]+)*\.[a-zA-Z]{2,}\b')) { "$($f.Name): $($m.Value)" }
        }
        $achados | Should -BeNullOrEmpty
    }

    It 'a pasta de backups (com IP e modelo do aparelho) esta no .gitignore' {
        Get-Content (Join-Path $raiz '.gitignore') | Should -Contain 'backups/'
    }
}

Describe 'Reversao: tudo o que o Otimizar faz o Restaurar desfaz' {
    It 'cada tipo de acao gravado no backup pelo Otimizar-TV tem um caso no Restaurar-TV' {
        $otimizar = Get-Content (Join-Path $raiz 'scripts\Otimizar-TV.ps1') -Raw
        $restaurar = Get-Content (Join-Path $raiz 'scripts\Restaurar-TV.ps1') -Raw
        $tipos = @([regex]::Matches($otimizar, "tipo\s*=\s*'(\w+)'") | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
        $tipos | Should -Not -BeNullOrEmpty
        foreach ($t in $tipos) { $restaurar | Should -Match "'$t'\s*\{" -Because "a acao '$t' precisa de reversao" }
    }
}
