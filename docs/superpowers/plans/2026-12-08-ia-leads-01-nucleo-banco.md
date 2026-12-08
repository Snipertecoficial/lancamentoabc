# IA de leads — Fase 1: núcleo no banco — Plano de implementação

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Colocar no Supabase do Radar todo o estado e as regras da distribuição de leads:
- atendimentos;
- roleta com aceite atômico;
- prazos de 30/60 s varridos pelo `pg_cron`;
- comprovações;
- ocorrências;
- saída de mensagens.

Tudo testado sem WhatsApp e sem n8n.

**Architecture:** Funções SQL `security definer` e idempotentes são a única porta de escrita. O n8n (Fase 2) só chama essas funções através do papel `n8n_atend`. Um `pg_cron` a cada 5 s roda `atend_varrer_prazos()`. Mensagens a enviar viram linhas em `atend_saida`, e um gatilho avisa o n8n via `pg_net` (URL e segredo no Vault, colocados pelo dono).

**Tech Stack:** Postgres 17 (Supabase `cnsmmwbqfbaimwexmtkx`), pg_cron 1.6.4, pg_net, Supabase Vault, pgTAP (runner com rollback, padrão de `supabase/tests/07_ads.test.sql`), MCP `apply_migration` / `execute_sql`.

**Spec:** `docs/superpowers/specs/2026-12-08-ia-distribuicao-leads-design.md` (aprovado pelo dono em 08/12/2026).

**Fora deste plano (planos próprios depois):**
- Fase 2: n8n, WhatsApp, IA, RAG, Storage e Edge Function de upload, alerta reserva por e-mail.
- Fase 3: painéis.
- Fase 4: piloto e virada.
- Fase 5: formulários de anúncio.

## Global Constraints

- Branch `ia-distribuicao-leads`. Nada vai para `master` nem para produção do site neste plano.
- Toda tabela nova fica em `public`, com prefixo `atend_` e RLS ligada. `anon` não tem nenhum privilégio.
- Funções: `language plpgsql security definer set search_path = ''`, com nomes qualificados (`public.`, `extensions.`). `revoke execute … from public, anon, authenticated`. O `grant` é explícito, por função.
- Horários no fuso `America/Sao_Paulo`.
- Prazos padrão em `atend_config`: aceite 30 s, comprovação 60 s, varredura a cada 5 s, pausa entre ciclos 5 min, máximo 3 ciclos, alerta repetido a cada 15 min, silêncio do lead 10 min, form sem resposta 15 min, retorno ao mesmo corretor 30 dias, fechamento automático 30 dias sem atividade, saída parada 2 min, retenção de prints 90 dias.
- O convite ao corretor **nunca** leva nome nem telefone do lead. Esses dados só vão na entrega, depois do aceite.
- **Nenhum segredo em migration, teste ou log.** A URL do webhook do n8n e o segredo ficam no Vault (`atend_n8n_url`, `atend_n8n_secret`), e quem coloca é o dono. A senha de login do papel `n8n_atend` também é definida pelo dono.
- Toda migration é aplicada com `apply_migration` no projeto `cnsmmwbqfbaimwexmtkx` e salva em `supabase/migrations/<versão remota>_<nome>.sql`, com a versão que o Supabase devolver.
- Mensagens de teste e commits em pt-BR. Commit ao fim de cada tarefa, só com os arquivos da tarefa. **Nunca** incluir `integrations/google-ads/radar-ads-sync.js` nem `docs/teste-parada-viva-piscina.mp4`.

## Review Focus

1. **Corretor aperta ACEITAR duas vezes, ou o WhatsApp repete o webhook.** O segundo clique devolve `ja_respondido`, sem novo evento nem nova comprovação. Testado na Tarefa 4.
2. **Clique chega depois do vencimento, mas antes da varredura rodar.** Devolve `expirou` e o lead não ganha dono. Testado na Tarefa 4.
3. **Nenhum corretor elegível** (todos inativos, fora do horário ou ocupados). O atendimento vira `prioritario`, sai um alerta ao gestor e não há laço infinito de convites. Testado na Tarefa 3.
4. **Mesmo telefone entra duas vezes em segundos** (formulário e WhatsApp). Fica um único atendimento aberto e a segunda entrada só registra evento. Testado na Tarefa 2.
5. **n8n fora do ar.** Uma saída `pendente` há mais de 2 min gera um alerta registrado, e a varredura segue movendo convites. Testado na Tarefa 7.

---

### Task 1: Esquema, papéis e configuração

**Files:**
- Create: `supabase/migrations/<v>_atend_schema.sql`
- Test: `supabase/tests/08_atend_schema.test.sql`

**Interfaces:**
- Produces: as tabelas abaixo; `public.atend_is_gestor() returns boolean` (admin ou gestor); `public.atend_meu_corretor() returns uuid`; `public.atend_cfg() returns public.atend_config` (linha única).

O esquema segue a seção 6 do spec, com estes detalhes que o spec não fixa:

- `profiles.role`:
  - o check passa a aceitar `('admin','gestor','corretor')`;
  - nova coluna `corretor_id uuid references atend_corretores(id)`;
  - `is_admin()` não muda.
- **`atend_corretores`:**
  - `id`, `nome`, `whatsapp_e164` (único), `user_id` (nulo até ter login), `ativo` (padrão true), `ordem int`, `disponibilidade jsonb` (`{"seg":[["08:00","18:00"]],…}`; nulo = sempre), `plantao bool`.
- **`atend_config`:**
  - linha única (`id boolean primary key default true check (id)`);
  - uma coluna por prazo das Global Constraints;
  - `horario_operacao jsonb`, no mesmo formato da disponibilidade;
  - `gestores_whatsapp text[]`.
- **`atend_roleta`:** linha única, `ultimo_corretor_id`, `atualizado_em`.
- **`atend_atendimentos.status`:** check em `('novo','em_conversa','distribuindo','prioritario','aceito','comprovado','cliente_respondeu','concluido','encerrado_auto')`.
  - Outras colunas: `ciclo int default 0`, `proximo_ciclo_em timestamptz`, `distribuir_em timestamptz`, `ultima_atividade_em timestamptz`, `ultimo_alerta_em timestamptz`.
  - Índice único parcial: um atendimento aberto por `lead_id`, onde `status not in ('concluido','encerrado_auto')`.
- **`atend_convites.resultado`:** check `('aceitou','recusou','expirou')`, nulo enquanto aberto.
  - Índice único parcial: um convite aberto (`respondido_em is null`) por atendimento.
- **`atend_comprovacoes`:**
  - `resultado_auto` check `('valido','duvidoso','invalido')`;
  - `decisao` check `('aprovada','rejeitada')`.
- **`atend_ocorrencias`:**
  - `tipo` check `('nao_aceitou','recusou','nao_confirmou','comprovacao_invalida','falha_atendimento')`;
  - `status` check `('registrada','pendente_revisao','confirmada','descartada')`;
  - `fila_prioritaria bool default false`.
- **`atend_mensagens`:**
  - `wa_message_id` único quando não nulo;
  - `autor` check `('lead','ia','corretor','sistema','gestor')`.
- **`atend_saida`:** `estado` check `('pendente','enviando','enviada','falhou')`, `tentativas int`, `erro text`, `criado_em`, `enviado_em`.
- **`atend_eventos`:** `bigserial`; `atendimento_id`, `tipo`, `ator`, `dados jsonb`, `criado_em`.
- **`atend_conhecimento`, `atend_trechos`, `atend_lacunas`:** ficam para a Fase 2, porque precisam de `vector`.

**RLS (só `select` para `authenticated`; nenhuma política de escrita):**
- **Gestor** (`atend_is_gestor()`): vê tudo.
- **Corretor:**
  - em `atend_atendimentos`, as linhas com `corretor_id = atend_meu_corretor()` ou com convite dele;
  - em `atend_convites`, `atend_comprovacoes` e `atend_ocorrencias`, as linhas com o próprio `corretor_id`;
  - em `atend_mensagens`, as dos atendimentos que ele vê;
  - nunca vê `atend_saida`, `atend_config` nem `atend_eventos` de outros.

- [ ] **Step 1: Escrever `08_atend_schema.test.sql`** (runner com rollback). Asserções:
  - `is(n, 9, 'RLS ligada nas 9 tabelas atend_')`;
  - `anon` sem `select` em nenhuma tabela `atend_`;
  - perfil `gestor` vê 2 atendimentos semeados; perfil `corretor` A vê só o 1 dele; usuário autenticado sem perfil vê 0;
  - inserir 2º atendimento aberto para o mesmo lead → `throws_ok … '23505'`;
  - inserir 2º convite aberto para o mesmo atendimento → `throws_ok … '23505'`;
  - `atend_cfg()` → `prazo_aceite_s = 30` e `prazo_comprovacao_s = 60`;
  - `profiles` aceita `role = 'corretor'` e recusa `role = 'dono'`.
- [ ] **Step 2: Rodar com `execute_sql` → esperado: falha** (relation `atend_corretores` does not exist).
- [ ] **Step 3: Escrever a migration e aplicar com `apply_migration` (nome `atend_schema`).** Salvar o arquivo com a versão remota.
- [ ] **Step 4: Rodar o teste → todos `ok`. Rodar de novo `01`–`07` → continuam `ok`.**
- [ ] **Step 5: Commit** `git add supabase/migrations/*_atend_schema.sql supabase/tests/08_atend_schema.test.sql && git commit -m "feat(atend): esquema, papéis e config da distribuição de leads"`

### Task 2: Entrada, conversa e regra de "lead que volta"

**Files:**
- Create: `supabase/migrations/<v>_atend_entrada.sql`
- Test: `supabase/tests/09_atend_entrada.test.sql`

**Interfaces:**
- Consumes: `public.record_lead(...)` (já existe; deduplica por `(env, phone_e164)`).
- Produces:
  - `public.atend_registrar_entrada(p jsonb) returns jsonb`.
    - Chaves de entrada: `env`, `telefone_e164`, `nome`, `email`, `origem` (`whatsapp|form|meta|google`), `codigo_site`, `utm jsonb`, `gclid`, `empreendimento`.
    - Retorno: `{atendimento_id, lead_id, rota: 'nova'|'ja_aberto'|'mesmo_corretor', corretor_id}`.
  - `public.atend_registrar_mensagem(p jsonb) returns jsonb`.
    - Chaves de entrada: `atendimento_id`, `wa_message_id`, `direcao`, `autor`, `tipo`, `texto`.
    - Retorno: `{inserida: bool}`; a repetição pelo `wa_message_id` devolve `false`.
    - Efeitos: atualiza `ultima_atividade_em`; a primeira mensagem do lead muda `novo` para `em_conversa`.
  - `public.atend_atualizar_interesse(p_atendimento uuid, p_interesse jsonb, p_resumo text) returns void`, que faz merge no jsonb.
  - `public.atend_pedir_distribuicao(p_atendimento uuid, p_motivo text) returns jsonb`.
    - `p_motivo` ∈ `('pediu_humano','interesse_claro','silencio','form_sem_resposta')`.
    - Grava `distribuir_em = now()` (ou a próxima abertura do horário de operação) e devolve `{distribuir_em}`.

**Regras** (spec 8.1 item 4):
- Se existe atendimento aberto para o lead → `ja_aberto`: só grava o evento `entrada_repetida`.
- Se não existe aberto, mas existe um atendimento com `corretor_id` e `ultima_atividade_em >= now() - retorno_mesmo_corretor_dias` → `mesmo_corretor`:
  - cria atendimento já com o dono, status `aceito`;
  - grava evento `retorno_mesmo_corretor`;
  - põe na saída `aviso_corretor`.
- Caso contrário → `nova`, status `novo`.
- Origem `form` → põe na saída o template `abertura_lead_form`. O `distribuir_em` fica em `now() + form_sem_resposta_min`; quem confere é a varredura.

- [ ] **Step 1: Escrever `09_atend_entrada.test.sql`.** Asserções:
  - 1ª entrada → `rota = 'nova'`, `status = 'novo'`, 1 linha em `leads`;
  - mesma entrada de novo (telefone igual, outra origem) → `rota = 'ja_aberto'`, ainda 1 atendimento aberto, 1 evento `entrada_repetida`;
  - atendimento concluído com dono há 10 dias + nova entrada → `rota = 'mesmo_corretor'`, `corretor_id` igual, 1 linha `aviso_corretor` em `atend_saida`;
  - mesmo cenário com 40 dias → `rota = 'nova'`;
  - `atend_registrar_mensagem` com o mesmo `wa_message_id` 2× → `{inserida:false}` na segunda e 1 linha em `atend_mensagens`;
  - origem `form` → 1 linha `abertura_lead_form` pendente, com `distribuir_em` ≈ `now() + 15 min`;
  - `atend_pedir_distribuicao(id,'pediu_humano')` às 22:00 com operação até 20:00 → `distribuir_em` = 08:00 do dia seguinte (fixar `horario_operacao` no teste).
- [ ] **Step 2: Rodar → esperado: falha** (function does not exist).
- [ ] **Step 3: Escrever e aplicar a migration `atend_entrada`.** Funções auxiliares internas: `atend_proxima_abertura(p_ts timestamptz) returns timestamptz` e `atend_em_horario(p_disp jsonb, p_ts timestamptz) returns boolean` (nulo = sempre).
- [ ] **Step 4: Rodar `08` e `09` → `ok`.**
- [ ] **Step 5: Commit** `feat(atend): entrada de lead, mensagens e retorno ao mesmo corretor`

### Task 3: Roleta — iniciar distribuição e convidar o próximo

**Files:**
- Create: `supabase/migrations/<v>_atend_roleta.sql`
- Test: `supabase/tests/10_atend_roleta.test.sql`

**Interfaces:**
- Produces:
  - `public.atend_iniciar_distribuicao(p_atendimento uuid) returns jsonb`. Muda para `distribuindo` (aceita a partir de `novo` ou `em_conversa`), põe `ciclo = 1` e chama o convite.
  - `public.atend_convidar_proximo(p_atendimento uuid) returns jsonb`, com retorno `{convite_id, corretor_id}` ou `{sem_elegivel: true}`.

**Algoritmo de `atend_convidar_proximo`** (o spec não determina a ordem exata):
1. `select … from atend_roleta for update`.
2. Elegíveis são os corretores:
   - `ativo`;
   - em horário (`atend_em_horario(disponibilidade, now())`);
   - sem convite aberto em nenhum atendimento;
   - sem comprovação aberta (`recebida_em is null and vence_em > now()`);
   - ainda não convidados **neste ciclo** deste atendimento.
3. Ordena por `ordem`, começa pelo primeiro com `ordem` maior que a do `ultimo_corretor_id` e dá a volta.
4. Se achou:
   - insere o convite com `vence_em = now() + prazo_aceite_s`;
   - atualiza o ponteiro;
   - põe na saída `convite_corretor`. Parâmetros: interesse e origem, **sem** nome nem telefone. Botões com payload `aceitar:<convite_id>` / `recusar:<convite_id>`;
   - grava evento `convite_enviado`.
5. Se não achou e todos os elegíveis do ciclo já foram convidados (ou nenhum existe):
   - status `prioritario`;
   - `proximo_ciclo_em = now() + pausa_ciclo_min`;
   - põe na saída `alerta_gestor` para cada `gestores_whatsapp`;
   - grava `ultimo_alerta_em` e o evento `ciclo_sem_aceite`.

   **Não** chama a si mesmo de novo.

- [ ] **Step 1: Escrever `10_atend_roleta.test.sql`** com 3 corretores A(1), B(2), C(3) e ponteiro em B. Asserções:
  - `iniciar` → convite para **C**, `vence_em - enviado_em = 30 s`, ponteiro = C;
  - payload da saída `convite_corretor` sem o telefone nem o nome do lead (`position(telefone in parametros::text) = 0`);
  - corretor A fora do horário e B com convite aberto em outro atendimento → próximo convite (depois de C) não vai para A nem para B;
  - todos já convidados no ciclo → `{sem_elegivel:true}`, status `prioritario`, N linhas `alerta_gestor` (N = gestores), `proximo_ciclo_em` ≈ `now() + 5 min`;
  - nenhum corretor ativo → mesmo resultado em uma chamada, sem convite criado.
- [ ] **Step 2: Rodar → esperado: falha.**
- [ ] **Step 3: Escrever e aplicar a migration `atend_roleta`.**
- [ ] **Step 4: Rodar `08`–`10` → `ok`.**
- [ ] **Step 5: Commit** `feat(atend): roleta sequencial com ponteiro e elegibilidade`

### Task 4: Resposta ao convite (aceite atômico)

**Files:**
- Create: `supabase/migrations/<v>_atend_resposta.sql`
- Test: `supabase/tests/11_atend_resposta.test.sql`

**Interfaces:**
- Consumes: `atend_convidar_proximo` (Tarefa 3).
- Produces: `public.atend_responder_convite(p_convite uuid, p_telefone_corretor text, p_resposta text, p_wa_message_id text) returns jsonb`.
  - `p_resposta` ∈ `('aceitar','recusar')`.
  - Retorno: `{resultado: 'aceito'|'recusado'|'expirou'|'ja_respondido'|'nao_e_seu', atendimento_id, entrega?}`.
  - `entrega` é preenchido só em `aceito`: `{nome, telefone_e164, link_wa, resumo, interesse, prazo_comprovacao_s}`, que o n8n envia em texto livre.

**Regras:**
- **Aceite:** um único `update atend_convites … where id = p_convite and respondido_em is null and now() <= vence_em and corretor_id = <corretor do telefone> returning`. Depois, `update atend_atendimentos set corretor_id = …, status = 'aceito', aceito_em = now() where id = … and corretor_id is null`.
- **Comprovação:** o aceite cria a comprovação com `vence_em = now() + prazo_comprovacao_s`.
- **Recusa:** gera ocorrência `recusou` (`registrada`, `fila_prioritaria = ciclo > 1`) e chama `atend_convidar_proximo`.
- **Telefone que não é do convite:** devolve `nao_e_seu` e não altera nada.
- **Convite já vencido** (mesmo sem varredura): devolve `expirou` e não altera o convite. A ocorrência fica a cargo da varredura.
- **Convite já respondido:** devolve `ja_respondido`.

- [ ] **Step 1: Escrever `11_atend_resposta.test.sql`.** Asserções:
  - aceitar → `aceito`, atendimento `aceito` com dono, 1 comprovação com `vence_em - pedida_em = 60 s`, `entrega.telefone_e164` correto;
  - aceitar de novo (webhook repetido) → `ja_respondido`, ainda 1 comprovação, 1 evento `convite_aceito`;
  - outro corretor tenta o mesmo convite → `nao_e_seu`;
  - convite com `vence_em` forçado para `now() - 1 s` → `expirou`, atendimento sem dono, convite com `respondido_em` nulo;
  - recusar → `recusado`, 1 ocorrência `recusou` `registrada` e novo convite aberto para o próximo corretor.
- [ ] **Step 2: Rodar → esperado: falha.**
- [ ] **Step 3: Escrever e aplicar a migration `atend_resposta`.**
- [ ] **Step 4: Rodar `08`–`11` → `ok`.**
- [ ] **Step 5: Commit** `feat(atend): aceite atômico e recusa de convite`

### Task 5: Comprovação, revisão do gestor e marcações do corretor

**Files:**
- Create: `supabase/migrations/<v>_atend_comprovacao.sql`
- Test: `supabase/tests/12_atend_comprovacao.test.sql`

**Interfaces:**
- Produces:
  - `public.atend_registrar_comprovacao(p_telefone_corretor text, p_arquivo text, p_descricao jsonb) returns jsonb`.
    - Liga a imagem à comprovação aberta (`decisao is null`) mais recente desse corretor.
    - `p_descricao` tem as chaves `e_print_whatsapp bool`, `nome_visivel text`, `numero_visivel text`, `ultima_msg_enviada_pelo_dono bool`, `legivel bool`.
    - Retorno: `{resultado_auto, atendimento_id}` ou `{sem_comprovacao_aberta:true}`.
  - `public.atend_revisar_comprovacao(p_comprovacao uuid, p_decisao text, p_redistribuir boolean, p_obs text) returns jsonb`. Só para gestor: `atend_is_gestor()`, senão exceção `42501`.
  - `public.atend_revisar_ocorrencia(p_ocorrencia uuid, p_status text, p_obs text) returns void`. Gestor; `p_status` ∈ `('confirmada','descartada')`.
  - `public.atend_registrar_falha(p_atendimento uuid, p_obs text) returns uuid`. Gestor; cria a ocorrência `falha_atendimento` `confirmada`.
  - `public.atend_assumir(p_atendimento uuid, p_corretor uuid) returns void`. Gestor; atribui o dono e fecha os convites abertos (`resultado` nulo → `expirou` sem ocorrência).
  - `public.atend_marcar(p_atendimento uuid, p_marco text) returns void`. Corretor dono ou gestor; `p_marco` ∈ `('cliente_respondeu','concluido')`.
- Grants:
  - `authenticated` executa as quatro funções de gestor e `atend_marcar`, e cada uma confere o papel por dentro;
  - `n8n_atend` executa `atend_registrar_comprovacao` (Tarefa 8).

**Classificação** (spec 8.4):
- **`valido`** se:
  - `e_print_whatsapp`, `legivel` e `ultima_msg_enviada_pelo_dono` são verdadeiros; e
  - o nome visível contém o primeiro nome do lead (sem acento, sem diferenciar maiúsculas), **ou** os dígitos do número visível terminam com os 4 últimos do telefone do lead.
- **`invalido`** se `e_print_whatsapp = false`.
- **`duvidoso`** nos demais casos.

**Efeitos:**
- **`valido`:** status `comprovado`, `contato_comprovado_em`, `decisao = 'aprovada'` automática.
- **`invalido`:**
  - ocorrência `comprovacao_invalida` `pendente_revisao`;
  - a comprovação continua aberta até o prazo, para o corretor poder mandar outra imagem;
  - um envio válido depois substitui o resultado e **descarta** essa ocorrência.
- **`duvidoso`:** fica para revisão. O atendimento continua `aceito`.

- [ ] **Step 1: Escrever `12_atend_comprovacao.test.sql`.** Asserções:
  - descrição completa com nome "João" vs lead "Joao Silva" → `valido`, atendimento `comprovado`;
  - número visível terminando nos 4 dígitos certos, sem nome → `valido`;
  - `e_print_whatsapp=false` → `invalido` + 1 ocorrência `pendente_revisao`; envio válido em seguida → `valido` e a ocorrência fica `descartada`;
  - `legivel=false` → `duvidoso`, status segue `aceito`;
  - corretor sem comprovação aberta → `{sem_comprovacao_aberta:true}`;
  - `atend_revisar_comprovacao` chamado por corretor → `throws_ok '42501'`;
  - gestor rejeita com `p_redistribuir=true` → ocorrência `comprovacao_invalida` `confirmada`, atendimento `prioritario`, novo convite com aviso de contato anterior (parâmetro `contato_anterior` = nome do corretor anterior);
  - `atend_marcar('cliente_respondeu')` pelo dono → carimbo gravado; pelo corretor B → `throws_ok '42501'`.
- [ ] **Step 2: Rodar → esperado: falha.**
- [ ] **Step 3: Escrever e aplicar a migration `atend_comprovacao`.**
- [ ] **Step 4: Rodar `08`–`12` → `ok`.**
- [ ] **Step 5: Commit** `feat(atend): comprovação de contato, revisão do gestor e marcações`

### Task 6: Varredura de prazos (`pg_cron` a cada 5 s)

**Files:**
- Create: `supabase/migrations/<v>_atend_varredura.sql`
- Test: `supabase/tests/13_atend_varredura.test.sql`

**Interfaces:**
- Consumes: Tarefas 2–5.
- Produces:
  - `public.atend_varrer_prazos() returns jsonb`, que devolve as contagens por passo: `{convites_expirados, comprovacoes_vencidas, ciclos_reiniciados, alertas, distribuicoes_iniciadas, encerrados}`;
  - o job `atend-varrer-prazos`, agendado `'5 seconds'`.

**Passos**, nesta ordem e cada um com `for update skip locked`:
1. **Convites abertos com `vence_em < now()`:**
   - `resultado = 'expirou'`, `respondido_em = now()`;
   - ocorrência `nao_aceitou` `registrada` (`fila_prioritaria = ciclo > 1`, com `prazo_s` e `tempo_resposta_s` nulo);
   - chama `atend_convidar_proximo`.
2. **Comprovações abertas vencidas:**
   - **sem nenhum `arquivo`:** ocorrência `nao_confirmou` `registrada`; atendimento `prioritario` com o dono zerado; põe na saída `alerta_gestor`; chama `atend_convidar_proximo`, que leva o parâmetro `contato_anterior`;
   - **com arquivo `invalido`/`duvidoso`:** só o evento `comprovacao_em_revisao` (o lead fica com o corretor; spec 8.4 item 9).
3. **Atendimentos `prioritario` com `proximo_ciclo_em <= now()`:**
   - se `ciclo < max_ciclos`: `ciclo + 1`, status `distribuindo`, chama `atend_convidar_proximo`;
   - se não, e `ultimo_alerta_em < now() - alerta_repetir_min`: novo `alerta_gestor`.
4. **Atendimentos com `distribuir_em <= now()` em `novo`/`em_conversa`:** chama `atend_iniciar_distribuicao`.
5. **Regras de silêncio:**
   - `em_conversa`, com a última mensagem do lead há mais de `silencio_min` e a última mensagem da IA depois dela → `atend_pedir_distribuicao(id,'silencio')`;
   - origem `form`, sem nenhuma mensagem do lead e com `distribuir_em` vencido → já coberto pelo passo 4, com o motivo `form_sem_resposta` no evento.
6. **Abertos com `ultima_atividade_em < now() - encerrar_dias`:** viram `encerrado_auto`.
7. **Fora do horário de operação:** os passos 1–4 **não** criam convites nem ocorrências. Os convites que vencerem nesse período são fechados sem ocorrência, com o evento `fora_do_horario`, e o atendimento recebe `distribuir_em = atend_proxima_abertura(now())`.

- [ ] **Step 1: Escrever `13_atend_varredura.test.sql`** (os vencimentos são simulados com `update … set vence_em = now() - interval '1 second'`). Asserções:
  - convite vencido → `convites_expirados = 1`, 1 ocorrência `nao_aceitou`, novo convite para o próximo;
  - comprovação vencida sem arquivo → ocorrência `nao_confirmou`, atendimento `prioritario` com `corretor_id` nulo, convite novo com `contato_anterior`;
  - comprovação vencida com arquivo `duvidoso` → nenhuma ocorrência e o dono mantido;
  - prioritário no ciclo 1 com `proximo_ciclo_em` passado → `ciclo = 2`, novo convite; ocorrência do ciclo 2 com `fila_prioritaria = true`;
  - ciclo 3 esgotado → nenhum convite novo, um alerta repetido só depois de 15 min (`ultimo_alerta_em` simulado);
  - `distribuir_em` vencido em `em_conversa` → `distribuindo` com convite;
  - 31 dias sem atividade → `encerrado_auto`;
  - horário fixado para fechado: convite vencido → nenhuma ocorrência, `distribuir_em` = próxima abertura;
  - `select count(*) from cron.job where jobname = 'atend-varrer-prazos' and schedule = '5 seconds'` = 1;
  - **rodar a varredura 2× seguidas não duplica nada** (segunda chamada → todas as contagens 0).
- [ ] **Step 2: Rodar → esperado: falha.**
- [ ] **Step 3: Escrever e aplicar a migration `atend_varredura`** (cria a função e o job do `pg_cron`).
- [ ] **Step 4: Rodar `08`–`13` → `ok`.** Conferir em `cron.job_run_details` que o job roda sem erro por 1 minuto.
- [ ] **Step 5: Commit** `feat(atend): varredura de prazos a cada 5 s`

### Task 7: Saída de mensagens e aviso ao n8n

**Files:**
- Create: `supabase/migrations/<v>_atend_saida.sql`
- Test: `supabase/tests/14_atend_saida.test.sql`

**Interfaces:**
- Produces:
  - `public.atend_saida_pegar(p_limite int default 20) returns setof public.atend_saida`. Muda `pendente` → `enviando` com `for update skip locked` e soma 1 em `tentativas`.
  - `public.atend_saida_marcar(p_id bigint, p_ok boolean, p_erro text, p_wa_message_id text) returns void`.
    - Falha com `tentativas < 3` → volta a `pendente`.
    - Falha com `tentativas >= 3` → `falhou`, evento e `alerta_gestor`.
  - Gatilho `after insert` em `atend_saida` que chama `public.atend_avisar_n8n()`.
    - A função lê `atend_n8n_url` e `atend_n8n_secret` em `vault.decrypted_secrets`.
    - Se faltar algum dos dois, não faz nada.
    - Se os dois existirem: `net.http_post(url, body := '{"evento":"saida"}', headers := {'x-atend-secret': …})`. Só um aviso, sem conteúdo da mensagem.
  - **Passo 8 da varredura (Tarefa 6):**
    - linhas `pendente`/`enviando` com `criado_em < now() - saida_parada_min` → evento `saida_parada` (uma vez por linha) e novo aviso ao n8n;
    - `enviando` há mais de 1 min volta a `pendente`.

  O alerta reserva por e-mail fica no plano da Fase 2.

- [ ] **Step 1: Escrever `14_atend_saida.test.sql`.** Asserções:
  - `create extension if not exists pg_net` aplicado: `select count(*) from pg_extension where extname='pg_net'` = 1;
  - sem segredos no Vault (no teste, apagar dentro do rollback, se existirem) → insert em `atend_saida` não dá erro e não cria linha em `net.http_request_queue`;
  - com segredos de teste inseridos via `vault.create_secret` dentro do rollback → 1 linha em `net.http_request_queue` cujo corpo **não** contém o texto da mensagem;
  - `atend_saida_pegar(1)` 2× → a segunda não devolve a mesma linha;
  - marcar falha 3× → `falhou` + 1 `alerta_gestor`;
  - linha `pendente` com `criado_em` há 3 min → a varredura gera 1 evento `saida_parada`; segunda varredura → nenhum evento novo.
- [ ] **Step 2: Rodar → esperado: falha.**
- [ ] **Step 3: Escrever e aplicar a migration `atend_saida`.** Ela habilita o `pg_net` e altera `atend_varrer_prazos` para incluir o passo 8.
- [ ] **Step 4: Rodar `08`–`14` → `ok`.**
- [ ] **Step 5: Commit** `feat(atend): fila de saída e aviso ao n8n via pg_net`

### Task 8: Papel `n8n_atend`, auditoria e conferência final

**Files:**
- Create: `supabase/migrations/<v>_atend_acesso.sql`
- Test: `supabase/tests/15_atend_acesso.test.sql`

**Interfaces:**
- Produces:
  - Papel `n8n_atend`: `nologin`. O dono ativa o login com senha própria, no SQL Editor:

    ```sql
    alter role n8n_atend login password '<senha>';
    ```

    O papel tem `grant execute` **só** em:
    - `atend_registrar_entrada`;
    - `atend_registrar_mensagem`;
    - `atend_atualizar_interesse`;
    - `atend_pedir_distribuicao`;
    - `atend_responder_convite`;
    - `atend_registrar_comprovacao`;
    - `atend_saida_pegar`;
    - `atend_saida_marcar`.

    Mais `usage` no schema `public`, e nenhum `select` direto em tabela.
  - View `public.atend_auditoria_sem_dono` (`security_invoker`): atendimentos em `distribuindo`/`prioritario` há mais de 10 min sem `alerta_gestor` registrado desde a entrada nesse status. A meta é zero linhas (spec seção 13).

- [ ] **Step 1: Escrever `15_atend_acesso.test.sql`.** Asserções:
  - `has_function_privilege('n8n_atend', 'public.atend_responder_convite(uuid,text,text,text)', 'execute')` = true;
  - `has_function_privilege('n8n_atend', 'public.atend_revisar_comprovacao(uuid,text,boolean,text)', 'execute')` = false;
  - `has_table_privilege('n8n_atend', 'public.leads', 'select')` = false;
  - `has_table_privilege('n8n_atend', 'public.atend_atendimentos', 'select')` = false;
  - `anon` sem `execute` em nenhuma função `atend_%`;
  - todas as funções `atend_%` com `prosecdef` e `search_path=''`;
  - a view devolve 1 linha para um prioritário semeado há 11 min sem alerta e 0 quando o alerta existe.
- [ ] **Step 2: Rodar → esperado: falha.**
- [ ] **Step 3: Escrever e aplicar a migration `atend_acesso`.**
- [ ] **Step 4: Conferência final.**
  - Rodar `01`–`15` → todos `ok`.
  - Rodar `get_advisors` (security e performance) e corrigir os avisos novos sobre tabelas `atend_`.
  - Confirmar que o painel `/painel` atual continua abrindo para o admin (só leitura, sem mudança de front).
- [ ] **Step 5: Commit** `feat(atend): papel do n8n e auditoria de leads sem dono`

---

**Depois desta fase:**
- **Planos seguintes:**
  - Fase 2: n8n, WhatsApp, IA, RAG, Storage, alerta reserva. Precisa de acesso ao n8n, da conta Meta e das chaves de IA.
  - Fase 3: painéis.
  - Fase 4: piloto.
  - Fase 5: formulários de anúncio.
- **Para o dono:**
  - colocar `atend_n8n_url` e `atend_n8n_secret` no Vault;
  - ativar o login do `n8n_atend` com uma senha que ele mesmo escolhe.
