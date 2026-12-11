# Bateria de testes do banco num Supabase LOCAL (Docker). Nunca toca a produção.
#  1. confere se o Docker está rodando;
#  2. supabase start;
#  3. supabase db reset --local (aplica supabase/migrations e depois supabase/seed.sql);
#  4. roda cada supabase/tests/*.test.sql com psql dentro do container do banco local;
#  5. imprime "NN: X/Y ok" por arquivo e sai com código 1 se houver "not ok", erro ou plano incompleto.
# Uso (na raiz do repositório ou de qualquer lugar):  powershell -ExecutionPolicy Bypass -File scripts\testes-banco-local.ps1

$ErrorActionPreference = 'Continue'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false
$raiz = Split-Path -Parent $PSScriptRoot
Set-Location $raiz

# CLI fixado: a 2.x gera e lê supabase/config.toml; a 3.x troca para config.jsonc.
$cli = 'supabase@2.122.1'
$projeto = 'espontone-local'

# 1. Docker
docker info *> $null
if ($LASTEXITCODE -ne 0) {
  Write-Host 'Docker não está rodando. Abra o Docker Desktop, espere ele ficar pronto e rode de novo.' -ForegroundColor Red
  exit 2
}

# 2. Supabase local
npx --yes $cli start
if ($LASTEXITCODE -ne 0) { Write-Host 'supabase start falhou.' -ForegroundColor Red; exit 2 }

# 3. Banco do zero: migrations + seed
npx --yes $cli db reset --local
if ($LASTEXITCODE -ne 0) { Write-Host 'supabase db reset falhou (veja a migration acima).' -ForegroundColor Red; exit 2 }

$container = docker ps --filter "name=supabase_db_$projeto" --format '{{.Names}}' | Select-Object -First 1
if (-not $container) { Write-Host "Container supabase_db_$projeto não encontrado." -ForegroundColor Red; exit 2 }

# 4. Testes: copia a pasta para o container (evita problema de encoding do stdin no PowerShell 5.1)
docker exec $container rm -rf /tmp/testes | Out-Null
docker cp (Join-Path $raiz 'supabase\tests') "${container}:/tmp/testes" | Out-Null
if ($LASTEXITCODE -ne 0) { Write-Host 'Falha ao copiar os testes para o container.' -ForegroundColor Red; exit 2 }

$falhou = $false
$resumo = @()
foreach ($arq in Get-ChildItem (Join-Path $raiz 'supabase\tests') -Filter '*.test.sql' | Sort-Object Name) {
  $nn = $arq.Name.Split('_')[0]
  $saida = docker exec $container psql -U postgres -d postgres -X -q -t -A -v ON_ERROR_STOP=1 -f "/tmp/testes/$($arq.Name)" 2>&1 |
    ForEach-Object { "$_" }
  $codigo = $LASTEXITCODE

  $plano = $null
  $m = $saida | Select-String -Pattern '^1\.\.(\d+)$' | Select-Object -First 1
  if ($m) { $plano = [int]$m.Matches[0].Groups[1].Value }
  $oks = @($saida | Where-Object { $_ -match '^ok \d+' }).Count
  $nots = @($saida | Where-Object { $_ -match '^not ok \d+' })

  if ($codigo -ne 0 -or $null -eq $plano) {
    $linha = "${nn}: ERRO (psql saiu com $codigo)"
    Write-Host $linha -ForegroundColor Red
    $saida | Where-Object { $_ -match 'ERROR|ERRO|FATAL|psql:' } | ForEach-Object { Write-Host "    $_" }
    $falhou = $true
  } else {
    $linha = "${nn}: $oks/$plano ok"
    $ruim = ($nots.Count -gt 0) -or (($oks + $nots.Count) -ne $plano)
    if ($ruim) {
      if (($oks + $nots.Count) -ne $plano) { $linha += " (plano $plano, rodaram $($oks + $nots.Count))" }
      Write-Host $linha -ForegroundColor Red
      # cada "not ok" seguido dos comentários de diagnóstico do pgTAP
      $mostrar = $false
      foreach ($l in $saida) {
        if ($l -match '^not ok \d+') { $mostrar = $true; Write-Host "    $l"; continue }
        if ($l -match '^ok \d+') { $mostrar = $false; continue }
        if ($mostrar -and $l -match '^#') { Write-Host "    $l" }
      }
      $falhou = $true
    } else {
      Write-Host $linha -ForegroundColor Green
    }
  }
  $resumo += $linha
}

# 5. Resultado
Write-Host ''
Write-Host '===== resumo ====='
$resumo | ForEach-Object { Write-Host $_ }
if ($falhou) { Write-Host 'FALHOU: há testes com not ok, erro ou plano incompleto.' -ForegroundColor Red; exit 1 }
Write-Host 'Todos os testes passaram no banco local.' -ForegroundColor Green
exit 0
