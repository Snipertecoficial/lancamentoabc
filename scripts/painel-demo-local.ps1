# Carrega os dados de demonstração do painel no Supabase LOCAL (Docker). Nunca toca a produção.
#  1. confere Docker e `supabase status`; RECUSA rodar se a API não for 127.0.0.1/localhost;
#  2. gera uma senha aleatória forte e (depois que o SQL der certo) grava em supabase\demo\demo-credenciais.local.txt (ignorado pelo git);
#  3. gera um PNG pequeno e envia ao bucket local atend-comprovacoes (demo/print-demo.png);
#  4. roda supabase\demo\painel-demo.sql com psql dentro do container (senha por variável do psql);
#  5. imprime as contagens por status e testa o login dos 3 e-mails (só "ok"/"falhou"; a senha nunca é impressa).
# Rode DEPOIS de scripts\testes-banco-local.ps1 (o reset da bateria apaga a demonstração).
# Uso:  powershell -ExecutionPolicy Bypass -File scripts\painel-demo-local.ps1

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false
$raiz = Split-Path -Parent $PSScriptRoot
Set-Location $raiz

$cli = 'supabase@2.122.1'
$projeto = 'espontone-local'
$emails = @('admin@demo.local', 'gestor@demo.local', 'corretor@demo.local')

function Falha($msg, $codigo = 2) { Write-Host $msg -ForegroundColor Red; exit $codigo }

# 1. Docker + status local
$ErrorActionPreference = 'Continue'
docker info *> $null
$dockerOk = $LASTEXITCODE -eq 0
$ErrorActionPreference = 'Stop'
if (-not $dockerOk) { Falha 'Docker não está rodando. Abra o Docker Desktop e rode de novo.' }

$env_ = @{}
$ErrorActionPreference = 'Continue'   # o CLI escreve avisos no stderr
npx --yes $cli status -o env 2>$null | ForEach-Object {
  if ($_ -match '^([A-Z0-9_]+)="?([^"]*)"?$') { $env_[$Matches[1]] = $Matches[2] }
}
$ErrorActionPreference = 'Stop'
$url = $env_['API_URL']
if (-not $url) { Falha 'supabase status não respondeu. Rode scripts\testes-banco-local.ps1 (ou supabase start) primeiro.' }
$hostApi = ([Uri]$url).Host
if ($hostApi -notin @('127.0.0.1', 'localhost')) { Falha "Recusado: a API do Supabase é '$hostApi', não é local." 3 }
$chavePublica = if ($env_['PUBLISHABLE_KEY']) { $env_['PUBLISHABLE_KEY'] } else { $env_['ANON_KEY'] }
$chaveServico = if ($env_['SERVICE_ROLE_KEY']) { $env_['SERVICE_ROLE_KEY'] } else { $env_['SECRET_KEY'] }
if (-not $chavePublica -or -not $chaveServico) { Falha 'Chaves locais não encontradas em supabase status.' }

$container = docker ps --filter "name=supabase_db_$projeto" --format '{{.Names}}' | Select-Object -First 1
if (-not $container) { Falha "Container supabase_db_$projeto não encontrado." }

# 2. Senha aleatória (só letras e números, sem aspas) e arquivo de credenciais local
$bytes = New-Object byte[] 32
[Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
$alfabeto = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789'
$senha = -join ($bytes[0..23] | ForEach-Object { $alfabeto[$_ % $alfabeto.Length] })

# 3. PNG pequeno -> bucket local
Add-Type -AssemblyName System.Drawing
$bmp = New-Object System.Drawing.Bitmap 180, 320
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.Clear([System.Drawing.Color]::FromArgb(236, 229, 221))
$verde = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(220, 248, 198))
$branco = [System.Drawing.Brushes]::White
$g.FillRectangle($branco, 10, 20, 120, 40)
$g.FillRectangle($verde, 50, 80, 120, 40)
$g.FillRectangle($branco, 10, 140, 130, 40)
$g.FillRectangle($verde, 40, 200, 130, 40)
$g.Dispose()
$ms = New-Object IO.MemoryStream
$bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
$png = $ms.ToArray()
$resp = Invoke-WebRequest -Method Post -Uri "$url/storage/v1/object/atend-comprovacoes/demo/print-demo.png" `
  -Headers @{ apikey = $chaveServico; Authorization = "Bearer $chaveServico"; 'x-upsert' = 'true' } `
  -ContentType 'image/png' -Body $png -UseBasicParsing
if ($resp.StatusCode -ne 200) { Falha "Upload do PNG falhou (HTTP $($resp.StatusCode))." }
Write-Host "PNG de demonstração enviado ($($png.Length) bytes)."

# 4. SQL no container
docker cp (Join-Path $raiz 'supabase\demo\painel-demo.sql') "${container}:/tmp/painel-demo.sql" | Out-Null
if ($LASTEXITCODE -ne 0) { Falha 'Falha ao copiar o SQL para o container.' }
$ErrorActionPreference = 'Continue'
$saidaSql = docker exec $container psql -U postgres -d postgres -X -q -v ON_ERROR_STOP=1 -v "senha=$senha" -f /tmp/painel-demo.sql 2>&1 | ForEach-Object { "$_".Replace($senha, '***') }
$codigoSql = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
$saidaSql | ForEach-Object { Write-Host $_ }
if ($codigoSql -ne 0) { docker exec $container rm -f /tmp/painel-demo.sql | Out-Null; Falha 'painel-demo.sql falhou.' 1 }
docker exec $container rm -f /tmp/painel-demo.sql | Out-Null

# Credenciais só depois que o SQL deu certo
$arqCred = Join-Path $raiz 'supabase\demo\demo-credenciais.local.txt'
$linhas = @('Credenciais de demonstração do painel (SÓ no Supabase local; arquivo ignorado pelo git)') + $emails + @("Senha (a mesma para os três): $senha")
[IO.File]::WriteAllLines($arqCred, $linhas, (New-Object System.Text.UTF8Encoding $false))
Write-Host "Credenciais gravadas em supabase\demo\demo-credenciais.local.txt"

# 5. Conferência
Write-Host ''
Write-Host 'Atendimentos por status:'
docker exec $container psql -U postgres -d postgres -X -c "select status, count(*) from public.atend_atendimentos group by status order by status"
Write-Host 'Convites por resultado / comprovações por resultado_auto / ocorrências por status:'
docker exec $container psql -U postgres -d postgres -X -t -A -c "select 'convite ' || coalesce(resultado,'aberto') || ': ' || count(*) from public.atend_convites group by resultado union all select 'comprovacao ' || coalesce(resultado_auto,'sem_print') || ': ' || count(*) from public.atend_comprovacoes group by resultado_auto union all select 'ocorrencia ' || status || ': ' || count(*) from public.atend_ocorrencias group by status union all select 'lacuna ' || estado || ': ' || count(*) from public.atend_lacunas group by estado order by 1"

Write-Host ''
Write-Host 'Login por senha (GoTrue local):'
$falhouLogin = $false
foreach ($e in $emails) {
  try {
    $corpo = @{ email = $e; password = $senha } | ConvertTo-Json -Compress
    $r = Invoke-WebRequest -Method Post -Uri "$url/auth/v1/token?grant_type=password" -UseBasicParsing `
      -Headers @{ apikey = $chavePublica } -ContentType 'application/json' -Body $corpo
    if ($r.StatusCode -eq 200) { Write-Host "  $e : login ok" -ForegroundColor Green } else { throw 'status' }
  } catch {
    Write-Host "  $e : login falhou" -ForegroundColor Red
    $falhouLogin = $true
  }
}
if ($falhouLogin) { exit 1 }
exit 0
