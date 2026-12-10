# IA de leads — Fase 2a: conversa, RAG, prints e vigia no banco — Plano de implementação

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** deixar no banco tudo de que os fluxos do n8n (Fase 2b) precisam para conversar com o lead, buscar na base, guardar prints e ser vigiados. Tudo testado sem WhatsApp, sem n8n e sem chave de IA.

O que entra:
- agrupar mensagens picadas e montar o contexto;
- RAG com validade e lacunas;
- Storage privado de prints, com upload assinado e retenção;
- vigia;
- travas de gasto;
- menos ruído de eventos.

**Architecture:**
- Continua a abordagem A: prazos e decisões ficam no banco, e o n8n só chama funções `atend_*`.
- A mensagem do lead marca `responder_apos`. A varredura de 5 s avisa o n8n, e ele pega as conversas prontas com posse e prazo.
- A busca vetorial é uma função SQL que filtra pela validade do documento.
- O print sobe por uma Edge Function. A assinatura HMAC é conferida **dentro do banco**, então o segredo nunca sai do Vault.

**Tech Stack:**
- Postgres 17 (Supabase `cnsmmwbqfbaimwexmtkx`), pgvector, pg_cron, pg_net, Vault, pgTAP (runner com rollback, igual a `supabase/tests/14_atend_saida.test.sql`);
- Supabase Storage;
- Edge Function em Deno 2 (padrão `supabase/functions/submit-lead`: `handler.ts` puro + `index.ts` + `handler_test.ts` com `jsr:@std/assert@1`);
- MCP `apply_migration` / `execute_sql` / `deploy_edge_function`.

**Spec:**
- `docs/superpowers/specs/2026-12-08-ia-distribuicao-leads-design.md` (aprovado em 08/12; WhatsApp via 360dialog em 10/12);
- `docs/superpowers/specs/2026-12-10-ia-leads-fase2-cerebro.md` (regras do cérebro do dono). Este plano adota os conflitos 2 a 6 desse documento, do jeito que ele recomenda.

**Fora deste plano:**
- **2b:** fluxos do n8n (entrada 360dialog, conversa, clique, print, saída, erro, ingestão), prompts versionados, templates e alerta reserva por e-mail (depende de provedor e chave);
- **2c:** avaliação com cerca de 30 conversas reais e o portão de aceite do dono;
- **Fase 3:** painéis.

## Global Constraints

- Branch `ia-distribuicao-leads`. Nada vai para `master` nem para o site.
- Só objetos `atend_*` (e o bucket `atend-comprovacoes`). Nunca alterar dados nem objetos do Radar.
- Toda tabela nova fica em `public`, com prefixo `atend_` e RLS ligada. `anon` não tem nenhum privilégio.
- Funções:
  - `language plpgsql security definer set search_path = ''`, com nomes qualificados;
  - `revoke execute … from public, anon, authenticated`;
  - `grant` explícito por função.
- Fuso `America/Sao_Paulo`. Datas, horas e contas ficam em SQL, nunca na IA.
- **Nenhum segredo em migration, teste, log, evento ou resposta de função.** Segredos só no Vault: `atend_n8n_secret` (HMAC) e `atend_n8n_db_senha`. Nenhuma função devolve o valor de um segredo.
- **LGPD:**
  - eventos, erros e lacunas não levam telefone nem e-mail;
  - qualquer sequência de 8 ou mais dígitos é mascarada com `atend_mascarar(text)` (Tarefa 3);
  - o print nunca vai para eventos nem para logs.
- A base do RAG nunca recebe conversa bruta, dado pessoal, segredo nem preço.
- Toda migration é aplicada com `apply_migration` e salva em `supabase/migrations/<versão remota>_<nome>.sql`.
- Testes pgTAP em `supabase/tests/NN_*.test.sql`, autocontidos e terminando em `ROLLBACK_TESTS`. Contagens olham só os ids criados pelo teste.
- Commit ao fim de cada tarefa, só com os arquivos da tarefa, mensagem em pt-BR e o trailer `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. **Nunca** incluir `integrations/google-ads/radar-ads-sync.js` nem os `.mp4`/`.jpg` não rastreados de `docs/`.
- Valores novos em `atend_config`:

  | Coluna | Padrão | Uso |
  |---|---|---|
  | `agrupar_s` | 8 | espera depois da última mensagem |
  | `resposta_posse_s` | 60 | prazo de posse |
  | `resposta_max_tentativas` | 3 | |
  | `ia_max_chars` | 2000 | corte de cada mensagem no contexto |
  | `ia_max_respostas_dia_telefone` | 60 | |
  | `ia_max_respostas_dia` | 2000 | |
  | `rag_k` | 4 | |
  | `rag_nota_min` | 0.30 | |
  | `lacuna_mesma_min` | 0.85 | |

  Todas `not null`, com check `> 0`. As notas ficam com check entre 0 e 1.

## Review Focus

1. **O lead manda 5 mensagens picadas em 6 s.** Sai uma resposta só, 8 s depois da última mensagem, com as 5 no contexto. Testado na Tarefa 2.
2. **O n8n pega a conversa e cai antes de responder.** Depois de `resposta_posse_s` ela volta a ficar disponível. Na 3ª falha vai para uma pessoa (`atend_pedir_distribuicao`, motivo `ia_falhou`), sem laço. Testado na Tarefa 2.
3. **Busca sem nada acima da nota mínima, ou só em documento vencido.** Volta vazia. O n8n responde "não sei" e registra a lacuna. Testado na Tarefa 3.
4. **A mesma pergunta sem resposta chega 3 vezes, uma delas com telefone no texto.** Fica 1 lacuna aberta com contagem 3, e o telefone aparece mascarado. Testado na Tarefa 3.
5. **Upload com assinatura errada, assinatura com mais de 300 s, arquivo que não é imagem ou maior que 5 MB.** Respostas 401 / 401 / 415 / 413, e nada é gravado. Testado na Tarefa 4.

---

### Task 1: Menos ruído de eventos

**Files:**
- Create: `supabase/migrations/<v>_atend_eventos_ruido.sql`
- Test: `supabase/tests/16_atend_ruido.test.sql`

**Interfaces:**
- Produces:
  - `public.atend_evento_unico(p_atendimento uuid, p_tipo text, p_dados jsonb, p_janela interval) returns boolean`: só insere se não houver evento igual (mesmo atendimento, tipo e `dados->>'passo'`) dentro da janela; devolve se inseriu;
  - índice `atend_eventos_tipo_idx on atend_eventos (tipo, criado_em)`.

Como fazer:
- `atend_varrer_prazos()` passa a gravar `erro_varredura` com `atend_evento_unico(…, interval '15 minutes')`. A janela é fixa porque é "registrar mudança, não tick" (cérebro §1, Operação).
- O ponto que hoje devolve `aguardando_corretor` só grava o evento `aguardando_corretor` na transição (primeira vez desde a última mudança de status).
- Recriar a função da varredura a partir do corpo vivo atual (`pg_get_functiondef`), mudando só essas linhas.

- [ ] **Step 1: Testes que falham**
  - `16_atend_ruido`: forçar 3 rodadas da varredura com o mesmo erro no passo 1 (padrão do 13 para provocar erro) → `is(count erro_varredura do atendimento, 1)`;
  - 3 rodadas com todos os corretores ocupados → `is(count aguardando_corretor, 1)`;
  - `has_index('public','atend_eventos','atend_eventos_tipo_idx')`;
  - `atend_evento_unico` fora da janela insere de novo (avançar `criado_em` do evento existente 16 min para trás).
- [ ] **Step 2: Rodar.** Esperado: FAIL (função e índice não existem).
- [ ] **Step 3: Migration aplicada.**
- [ ] **Step 4: Rodar 16 e também 13 e 14** (varredura e saída). Esperado: todos `ok`.
- [ ] **Step 5: Commit** `fix(atend): eventos de erro e espera só na mudança de estado`.

### Task 2: Conversa — agrupar mensagens, contexto, posse e travas de gasto

**Files:**
- Create: `supabase/migrations/<v>_atend_conversa.sql`
- Test: `supabase/tests/17_atend_conversa.test.sql`

**Interfaces:**
- Consumes: `atend_registrar_mensagem(p jsonb)`, `atend_pedir_distribuicao(p_atendimento uuid, p_motivo text)`, `atend_enviar_aviso_n8n()`.
- Produces:
  - Colunas em `atend_atendimentos`:
    - `responder_apos timestamptz`;
    - `resposta_tentativas int not null default 0`;
    - `ia_pausada boolean not null default false` (o gestor pausa na Fase 3; aqui só a coluna e o respeito a ela).
  - Coluna `fontes bigint[]` em `atend_mensagens`: ids de `atend_trechos` usados na resposta da IA, só para auditoria interna (cérebro, conflito 5).
  - `atend_registrar_mensagem(p jsonb)`, com a mesma assinatura e duas mudanças:
    - mensagem `entrada`/`lead` numa conversa aberta faz `responder_apos = now() + agrupar_s` (empurra a cada nova);
    - mensagem `saida`/`ia` grava `p->'fontes'` em `fontes`, zera `resposta_tentativas` e põe `responder_apos = null` se não houver mensagem do lead posterior à posse.
  - `public.atend_conversa_pegar(p_limite int) returns jsonb`: lista de `{atendimento_id, token, contexto}`.
    - Pega com `for update skip locked` os atendimentos com `responder_apos <= now()`, `ia_pausada = false` e status em `('novo','em_conversa','distribuindo','prioritario','aceito','comprovado','cliente_respondeu')`.
    - Para cada um: `resposta_tentativas += 1`, `responder_apos = now() + resposta_posse_s`, e `token = resposta_tentativas`.
    - Na tentativa de número `resposta_max_tentativas + 1`, não entrega: zera `responder_apos`, grava o evento `ia_falhou` e chama `atend_pedir_distribuicao(id,'ia_falhou')` se ainda não tem dono.
  - `public.atend_contexto(p_atendimento uuid) returns jsonb`, com:
    - `mensagens`: as últimas 20, da mais antiga para a mais nova, `{autor, tipo, texto}`, com o texto cortado em `ia_max_chars`;
    - `interesse`, `resumo_ia`, `status`, `pediu_humano`;
    - `corretor_primeiro_nome` (se há dono);
    - `lead_primeiro_nome`;
    - `agora_local` (texto `dd/mm/aaaa HH24:MI`, fuso SP);
    - `em_horario` (boolean de `atend_em_horario`);
    - `proxima_abertura`.

    **Nunca** inclui telefone nem e-mail.
  - **Travas de gasto**, dentro de `atend_conversa_pegar`, contando respostas `saida`/`ia` das últimas 24 h:
    - acima de `ia_max_respostas_dia_telefone` para o lead: não entrega, grava o evento `limite_ia_lead` uma vez por dia e chama `atend_pedir_distribuicao(id,'limite_ia')`;
    - acima de `ia_max_respostas_dia` no total: não entrega nenhuma e enfileira um `alerta_gestor` com `tipo = 'limite_ia_total'`, uma vez por `alerta_repetido_s`.
  - `atend_varrer_prazos()` ganha um passo final: se existe atendimento com `responder_apos <= now()` e `ia_pausada = false`, chama `atend_enviar_aviso_n8n()` uma vez por rodada.
  - Grants a `n8n_atend`: `atend_conversa_pegar`, `atend_contexto`. `atend_registrar_mensagem` já tem.

- [ ] **Step 1: Testes que falham (`17_atend_conversa`)**
  - 5 entradas do lead com `criado_em` forçado em 0, 1, 2, 4 e 6 s → `responder_apos` = última + 8 s. `atend_conversa_pegar` antes desse instante → lista vazia; depois (mover `responder_apos` para o passado) → 1 item com as 5 mensagens no contexto.
  - Pegar duas vezes seguidas → a segunda volta vazia (posse).
  - Posse vencida → volta a ser entregue com `token` 2; na 4ª → evento `ia_falhou` e `status = 'distribuindo'`.
  - Resposta `saida/ia` com `fontes = [1,2]` → `responder_apos` nulo, `resposta_tentativas = 0` e `fontes` gravado.
  - Mensagem do lead que chega durante a posse → depois da resposta da IA, `responder_apos` continua marcado.
  - `ia_pausada = true` → nunca entregue.
  - `atend_contexto`: o texto de 3000 chars sai com 2000; o regex `\d{8,}|@` no JSON inteiro dá `false`; tem `agora_local` e `em_horario`.
  - Trava por telefone com o limite baixado para 2 no teste → evento `limite_ia_lead` e distribuição. Trava total com limite 1 → `alerta_gestor` com `limite_ia_total`, um só.
  - Permissões: `n8n_atend` executa as 2 funções novas; `anon` e `authenticated` não.
- [ ] **Step 2: Rodar.** Esperado: FAIL.
- [ ] **Step 3: Migration aplicada.**
- [ ] **Step 4: Rodar 09, 13, 14 e 17.** Esperado: todos `ok`.
- [ ] **Step 5: Commit** `feat(atend): conversa agrupada no banco, contexto sem PII e travas de gasto da IA`.

### Task 3: RAG — base com validade, busca e lacunas

**Files:**
- Create: `supabase/migrations/<v>_atend_rag.sql`
- Test: `supabase/tests/18_atend_rag.test.sql`

**Interfaces:**
- Produces:
  - `create extension if not exists vector with schema extensions`.
  - `atend_conhecimento`:
    - `id uuid pk`, `titulo text unique not null`, `fonte text not null`, `responsavel text not null`;
    - `valido_ate date not null`, `usar_quando text`, `nao_usar_para text`;
    - `atualizado_em timestamptz`.
  - `atend_trechos`:
    - `id bigserial pk`;
    - `conhecimento_id uuid not null references atend_conhecimento on delete cascade`;
    - `ordem int not null`, `conteudo text not null`;
    - `embedding extensions.vector(1536) not null`, `tokens int`;
    - índice HNSW `vector_cosine_ops`.
  - `atend_lacunas`:
    - `id bigserial pk`, `pergunta text not null` (já mascarada);
    - `embedding extensions.vector(1536) not null`;
    - `primeiro_atendimento_id uuid references atend_atendimentos`;
    - `ocorrencias int not null default 1`;
    - `estado text check in ('aberta','resolvida') default 'aberta'`, `resposta text`;
    - `criado_em`, `atualizado_em`.
  - RLS: gestor lê as três tabelas. Ninguém escreve direto.
  - `public.atend_mascarar(p text) returns text`: troca sequências de 8 ou mais dígitos (com espaços, pontos ou hífens entre eles) por `[número]`, e e-mails por `[e-mail]`. É `immutable`.
  - `public.atend_conhecimento_salvar(p_doc jsonb, p_trechos jsonb) returns uuid`:
    - faz upsert por `titulo`, apaga os trechos antigos e insere os novos (`[{ordem, conteudo, embedding:[…1536], tokens}]`);
    - recusa com `22023` se `valido_ate` estiver vazio ou no passado, ou se algum `conteudo` contiver `R$`, telefone ou e-mail (`atend_mascarar(conteudo) <> conteudo`).
  - `public.atend_buscar(p_embedding extensions.vector(1536)) returns jsonb`:
    - devolve até `rag_k` itens `{trecho_id, titulo, conteudo, nota, valido_ate}`, com `nota = 1 - distância cosseno` e `nota >= rag_nota_min`;
    - só usa documento com `valido_ate >= current_date` no fuso SP;
    - ordena pela nota, da maior para a menor;
    - lista vazia é um resultado válido.
  - `public.atend_lacuna_registrar(p_atendimento uuid, p_pergunta text, p_embedding extensions.vector(1536)) returns bigint`:
    - se existe lacuna `aberta` com similaridade `>= lacuna_mesma_min`, faz `ocorrencias += 1` e devolve o id dela;
    - senão, insere com a pergunta mascarada;
    - grava o evento `lacuna` com `{lacuna_id}`.
  - Grants a `n8n_atend`: `atend_buscar`, `atend_lacuna_registrar`, `atend_conhecimento_salvar` (a ingestão é um fluxo n8n manual, na 2b).

- [ ] **Step 1: Testes que falham (`18_atend_rag`)**
  - Os embeddings de teste são vetores sintéticos montados em SQL (por exemplo `array_fill(0,…)` com 1 numa posição), então não dependem de API.
  - Documento válido com 3 trechos → `atend_buscar` com o vetor do trecho 2 devolve o trecho 2 primeiro, com nota 1.
  - Vetor ortogonal → `[]`.
  - O mesmo documento com `valido_ate` vencido (forçado por update no teste) → `[]`.
  - Salvar outra vez com o mesmo título → o número de trechos é o da nova versão, não a soma.
  - `salvar` com `R$ 300 mil` ou `(11) 98765-4321` no conteúdo → `throws_ok '22023'`.
  - `atend_mascarar('me liga 11 98765-4321 ou a@b.com')` = `'me liga [número] ou [e-mail]'`.
  - Lacuna: 3 chamadas com vetores quase iguais (similaridade > 0,85), uma delas com telefone → 1 linha, `ocorrencias = 3`, a pergunta não casa com `\d{8,}`. Vetor diferente → segunda linha.
  - Permissões: `anon`/`authenticated` não executam nada disso; `n8n_atend` executa as 3; RLS ligada nas 3 tabelas.
- [ ] **Step 2: Rodar.** Esperado: FAIL.
- [ ] **Step 3: Migration aplicada.**
- [ ] **Step 4: Rodar 18.** Esperado: todos `ok`.
- [ ] **Step 5: Commit** `feat(atend): base de conhecimento com validade, busca com nota mínima e lacunas`.

### Task 4: Prints — bucket privado, upload assinado e retenção

**Files:**
- Create: `supabase/migrations/<v>_atend_prints.sql`
- Create: `supabase/functions/atend-prints/handler.ts`, `index.ts`, `handler_test.ts`
- Test: `supabase/tests/19_atend_prints.test.sql`

**Interfaces:**
- Consumes: Vault `atend_n8n_secret`; `atend_registrar_comprovacao(p_telefone_corretor text, p_arquivo text, p_descricao jsonb)` (o n8n chama depois, com o caminho devolvido).
- Produces:
  - Bucket `atend-comprovacoes`: privado, `file_size_limit` 5 MB, `allowed_mime_types` `{image/jpeg,image/png,image/webp}`. Nenhuma policy para `anon` ou `authenticated` (o acesso do painel é por link assinado na Fase 3).
  - `public.atend_assinatura_ok(p_ts text, p_hash text, p_sig text) returns boolean`:
    - recalcula `hex(hmac(p_ts || '.' || p_hash, segredo, 'sha256'))` dentro do banco;
    - compara em tempo constante (`extensions.hmac` + comparação de `digest`);
    - exige `|now() - p_ts| <= 300 s`;
    - só `service_role` executa. **Nunca devolve o segredo.**
  - Coluna `atend_comprovacoes.arquivo_apagado_em timestamptz`.
  - `public.atend_prints_vencidos(p_limite int) returns jsonb`: lista de `storage_path` com `recebida_em < now() - retencao_prints_dias` e `arquivo_apagado_em is null`. Só `service_role`.
  - `public.atend_prints_marcar_apagados(p_paths text[]) returns int`. Só `service_role`.
  - Edge Function `atend-prints` (`verify_jwt = false`; a autenticação é a assinatura):
    - `POST /atend-prints/upload`: cabeçalhos `x-atend-ts` e `x-atend-sig` = HMAC de `ts + "." + sha256hex(corpo)`; corpo = bytes da imagem; `content-type` em imagem.
      - **Ordem:** assinatura → tipo (415) → tamanho > 5 MB (413) → `upload` em `AAAA/MM/<uuid>.<ext>`.
      - Responde `{path}`.
      - O log nunca leva corpo, cabeçalho de assinatura nem telefone.
    - `POST /atend-prints/limpar`: assinatura sobre `sha256hex("")`. Pega até 200 vencidos, `storage.remove`, marca como apagados e responde `{apagados}`.
  - Job pg_cron `atend-limpar-prints` às 06:30 (03:30 em SP): `net.http_post` para `/functions/v1/atend-prints/limpar`, assinado no SQL com o mesmo esquema. A URL vem de um novo segredo do Vault, `atend_funcoes_url`, criado na migration com `https://cnsmmwbqfbaimwexmtkx.supabase.co/functions/v1`. Não é segredo, mas fica junto da configuração.

- [ ] **Step 1: Testes que falham.**
  - `19_atend_prints` (SQL):
    - o bucket existe, é privado e tem o limite de 5 MB;
    - `atend_assinatura_ok`:
      - com assinatura certa calculada no teste a partir do segredo de teste (o teste troca o segredo dentro da transação, como no 14) → `true`;
      - com 1 caractere trocado → `false`;
      - com `ts` de 301 s atrás → `false`;
    - `anon`, `authenticated` e `n8n_atend` não executam;
    - prints vencidos: comprovação de teste com `recebida_em` de 91 dias atrás aparece, uma de 89 dias não; depois de `marcar_apagados`, sai da lista;
    - o job `atend-limpar-prints` existe.
  - `handler_test.ts` (Deno, com dependências falsas):
    - sem assinatura → 401;
    - `verificar` falso → 401, e o upload não é chamado;
    - `text/plain` → 415;
    - 5 MB + 1 → 413;
    - válido → 200 `{path}` casando com `^\d{4}/\d{2}/[0-9a-f-]{36}\.(jpg|png|webp)$`;
    - `limpar` chama `remove` com os caminhos e marca;
    - nenhum `console.*` recebe o corpo (spy).
- [ ] **Step 2: Rodar.** Esperado: FAIL.
- [ ] **Step 3: Migration aplicada e função implementada.**
  - `handler.ts` recebe as dependências `{verificar(ts,hash,sig), upload(path,bytes,type), vencidos(n), remover(paths), marcar(paths)}`.
  - `index.ts` liga essas dependências ao `supabase-js` com a service role do ambiente, no mesmo padrão de `submit-lead/index.ts`.
- [ ] **Step 4: Rodar** `deno test supabase/functions/atend-prints/` e o teste 19. Esperado: tudo `ok`.
- [ ] **Step 5: Deploy e prova ao vivo.**
  - `deploy_edge_function` com `verify_jwt: false`.
  - `curl` sem assinatura → 401.
  - Para o caminho válido, gerar um `ts`/`sig` de teste **dentro do banco** com `execute_sql` (o valor do segredo nunca é impresso), mandar uma imagem PNG de 1×1 → 200. Depois apagar esse objeto pelo próprio `/limpar` com uma comprovação de teste, ou pela API do Storage, e conferir que nada sobrou.
- [ ] **Step 6: Commit** `feat(atend): bucket privado de prints, upload assinado e retenção de 90 dias`.

### Task 5: Vigia

**Files:**
- Create: `supabase/migrations/<v>_atend_vigia.sql`
- Test: `supabase/tests/20_atend_vigia.test.sql`

**Interfaces:**
- Consumes: a view `atend_auditoria_sem_dono` (só gestor) e `atend_saida`.
- Produces:
  - `public.atend_auditoria_linhas() returns table(atendimento_id uuid, status text, desde timestamptz)`, `security definer`, com o mesmo predicado da view, sem a cláusula do gestor. A view passa a ser `select * from atend_auditoria_linhas() where (select atend_is_gestor())`, e o teste 15 continua verde.
  - `public.atend_vigia() returns jsonb`: `{sem_dono, saida_parada, erros_15min, aviso_falhou_15min}`. Para cada sinal acima de zero, enfileira um `alerta_gestor` com `tipo = 'vigia_<sinal>'`, uma vez por `alerta_repetido_s`. Só leitura, além desses alertas.
  - Job pg_cron `atend-vigia`, a cada minuto (`* * * * *`). Grava `atend_eventos` tipo `vigia` só quando algum sinal muda de 0 para mais de 0, ou volta.

- [ ] **Step 1: Testes que falham (`20_atend_vigia`)**
  - Atendimento `distribuindo` há 11 min sem alerta → `sem_dono = 1` e 1 `alerta_gestor` com `vigia_sem_dono`; chamar de novo → continua 1 alerta.
  - Nada errado → todos os sinais 0 e nenhum alerta.
  - Como `postgres`, a view continua vazia (sem gestor), mas `atend_auditoria_linhas()` enxerga a linha.
  - O job existe.
- [ ] **Step 2: Rodar.** Esperado: FAIL.
- [ ] **Step 3: Migration aplicada.**
- [ ] **Step 4: Rodar 15 e 20.** Esperado: todos `ok`.
- [ ] **Step 5: Commit** `feat(atend): vigia a cada minuto com alerta ao gestor`.

### Task 6: Testes num banco local (Docker), sem tocar na produção

**Files:**
- Create: `supabase/config.toml` (gerado por `npx supabase init`, com `project_id = "espontone-local"`)
- Create: `scripts/testes-banco-local.ps1`
- Modify: `.gitignore` (`supabase/.temp/`, `supabase/.branches/`)

**Interfaces:**
- Produces: `scripts/testes-banco-local.ps1`, que:
  1. confere se o Docker está rodando e para com uma mensagem clara se não estiver;
  2. faz `npx supabase start`;
  3. faz `npx supabase db reset` (aplica todas as migrations de `supabase/migrations`);
  4. roda cada `supabase/tests/*.test.sql` com `psql` no banco local;
  5. imprime `NN: X/Y ok` por arquivo e sai com código diferente de 0 se houver `not ok`.

- [ ] **Step 1:** Ligar o Docker Desktop (`Start-Process` no executável instalado) e esperar `docker info` responder.
- [ ] **Step 2:** Rodar o script. Esperado: todos os arquivos 01–20 verdes no banco local. Se alguma migration antiga do Radar não aplicar localmente, por exemplo por depender de extensão ou segredo de produção, registrar e contornar **só no ambiente local** (seed em `supabase/seed.sql`), sem editar a migration.
- [ ] **Step 3: Commit** `chore(atend): bateria de testes em Supabase local no Docker`.

A partir daqui, o executor roda os testes novos primeiro no banco local e só depois em produção.

---

## Depois deste plano

- **2b (fluxos n8n, separado do Vitallmente):**
  - credenciais `Espontone | 360dialog`, `Espontone | OpenAI` e `Espontone | Banco (n8n_atend)`; o dono cola os valores;
  - ligar o LOGIN do `n8n_atend`;
  - fluxos de entrada, conversa (classificador antes do LLM, busca automática, prompt em 6 blocos versionado no repositório), clique, print (Storage primeiro e sem dados de execução), saída humanizada, erro central e ingestão;
  - criar o segredo `atend_n8n_url`.
- **2c:** critério de aceite aprovado pelo dono, cerca de 30 conversas, eval com juiz de outra família, planilha de evidência, `.drawio` e treino.
