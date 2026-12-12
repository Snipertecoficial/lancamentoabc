# Painéis do gestor e do corretor (IA de leads, fase 3) — plano de implementação

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Gestor e corretor entram no `/painel` atual com o próprio papel. O gestor opera filas, atendimentos, corretores, conhecimento e regras. O corretor acompanha e marca os próprios leads.

**Architecture:**
- **Banco:** cada ação e cada leitura sensível é uma função `atend_*` `security definer` que confere o papel. As leituras simples do gestor usam a RLS que já existe.
- **Front:** a porta de entrada do painel passa a decidir pelo papel (`atend_painel_papel()`), e o menu e as rotas mudam conforme ele. As telas novas seguem o padrão das atuais: React Query, `supabase.from(...)`/`supabase.rpc(...)` e Tailwind no estilo do Radar.

**Tech Stack:**
- Banco: Postgres 17 (Supabase `cnsmmwbqfbaimwexmtkx`), pgTAP no Docker local (`scripts/testes-banco-local.ps1`).
- Front: React 19, react-router-dom 7.15, @tanstack/react-query 5.56, @supabase/supabase-js 2.119, Tailwind 3.4, CRA + craco (Jest 27).

**Spec:** `docs/superpowers/specs/2026-12-11-ia-leads-03-painel-design.md` (aprovada pelo dono em 11/12/2026). Spec mãe: `docs/superpowers/specs/2026-12-08-ia-distribuicao-leads-design.md`.

## Global Constraints

- **Branch e deploy:**
  - Branch `ia-leads-painel`. Push no `master` publica o site: sem push e sem merge sem OK do dono.
  - Nunca faça stage de `integrations/google-ads/radar-ads-sync.js` (tem chave real), `docs/teste-parada-viva-piscina.mp4`, `docs/previa-movimento-3d.mp4` nem `docs/jornada-nova-celular.jpg`.
  - Nada de `git add -A` ou `git add .`.
  - Todo commit termina com `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- **Banco:**
  - Migration nova em `supabase/migrations/<versão>_<nome>.sql`. Nunca edite uma migration já aplicada.
  - Só objetos `atend_`, mais as policies `atend_*` em `storage.objects`. `public.leads` é só leitura. Nada do Radar é alterado.
  - Toda função nova é `security definer set search_path = ''`, com nomes qualificados, `revoke execute ... from public, anon` (e de `authenticated` quando não for do painel), e grant explícito para `authenticated, service_role`.
  - Erros:
    - permissão: `raise exception ... using errcode = '42501'`;
    - entrada inválida: errcode `22023`, com mensagem curta em português sem dado pessoal.
  - Ação de escrita grava em `public.atend_eventos (atendimento_id, tipo, ator, dados)`, com `ator` em `'gestor' | 'corretor' | 'admin'`.
  - `dados` nunca leva nome, telefone, e-mail nem texto livre sem passar por `public.atend_mascarar(text)`.
- **Testes de banco:**
  - Arquivos `supabase/tests/NN_*.test.sql` no formato dos existentes: `pg_temp.run_tests()`, `plan(N)` e `raise exception 'ROLLBACK_TESTS'` no fim.
  - Rode **só no banco local**: `powershell -File scripts/testes-banco-local.ps1`, com os 20+ arquivos verdes e código de saída 0.
  - Depois aplique a migration na produção pelo MCP Supabase `apply_migration` (project_id `cnsmmwbqfbaimwexmtkx`). O nome registrado tem de casar com o do arquivo; se a versão registrada for outra, renomeie o arquivo.
  - Nunca rode arquivo de teste na produção.
- **Testes de front:**
  - `cd frontend && npx craco test --watchAll=false <arquivo>`.
  - Padrão dos atuais: `createRoot` + `act`, `react-router-dom` mockado com `{ virtual: true }`, e o Supabase falso com Proxy de `__tests__/LeadsPage.test.jsx:7-34`.
  - Quando a tela usa `rpc`, o falso ganha `rpc(name, args)`, que registra a chamada e responde por `mockRespond({ rpc: name, args })`.
- **Visual:**
  - Fundo `#0A1930`/`#061224`, acento `#7DB4E8`, texto `#F0F5FA`/`#B8BEC5`, `font-display` nos títulos.
  - Peças de `frontend/src/painel/pages/parts.jsx` (`Panel`, `LoadError`, `Empty`) e o anel de foco `focus-visible:ring-2 focus-visible:ring-[#7DB4E8]`.
  - Nenhuma biblioteca nova.
- **Dados pessoais:**
  - A URL leva só o `id` (uuid) do atendimento.
  - Nome, telefone e e-mail do cliente só para o gestor ou para o corretor dono aceito (`atend_cliente`).
  - O print abre por link assinado de 60 s.
  - Sem preço em lugar nenhum.
- **Tela sem dado:** mostra "Sem dados no período", nunca 0 inventado, `NaN` ou `undefined`. Tempo sem amostra aparece como "—".
- **Ações na tela:** confirmação na própria página (nunca `window.confirm`). O erro do banco aparece em português por `traduzirErro` (Tarefa 6).
- **Atualização automática do gestor:** React Query `refetchInterval: 20_000`, `refetchIntervalInBackground: false`.
- **Ambiente:** o seletor Produção/Teste (`useEnv()`) filtra as telas do gestor por `atend_atendimentos.env`. O corretor não vê o seletor e usa sempre `production`. **[Ruling do plano]**

## Review Focus

1. **O papel muda com a sessão aberta.** Exemplo: o admin desliga a conta de um corretor que está logado. No próximo `TOKEN_REFRESHED` ou na próxima ação, o painel nega ("Acesso não autorizado") em vez de seguir mostrando dados ou quebrar. O teste fica na Tarefa 6.
2. **Período sem atendimentos.** Os KPIs mostram "Sem dados no período" e os tempos "—", nunca `0 s` nem `NaN`. Testes nas Tarefas 5 (banco devolve `null` nas medianas) e 8 (tela).
3. **Dois gestores na mesma ação.** O segundo "devolver à roleta" no mesmo lead recebe um erro claro e não gera nova distribuição. O teste fica na Tarefa 3.
4. **Print que não existe mais**, apagado após 90 dias, ou link que falha. A tela diz "O print não está mais disponível" em vez de mostrar imagem quebrada. Testes nas Tarefas 7 e 9.
5. **Celular de 375 px:** nomes e resumos longos quebram linha e os botões de ação continuam alcançáveis, sem rolagem horizontal. A verificação visual fica na Tarefa 12.

---

### Task 1: Papel de quem entrou e ligação de contas (banco)

**Files:**
- Create: `supabase/migrations/<versão>_atend_painel_acesso.sql`
- Create: `supabase/tests/21_atend_painel_acesso.test.sql`

**Interfaces:**
- Consumes: `public.is_admin()`, `public.atend_is_gestor()`, `public.atend_meu_corretor()`, `public.profiles (user_id pk, role, corretor_id)`, `public.atend_corretores`.
- Produces:
  - `public.atend_painel_papel() returns text` (`'admin' | 'gestor' | 'corretor' | null`)
  - `public.atend_vincular_conta(p_email text, p_papel text, p_corretor uuid default null) returns uuid` (o `user_id`)
  - `public.atend_desvincular_conta(p_user uuid) returns void`
  - `public.atend_contas_painel() returns table(user_id uuid, email text, papel text, corretor_id uuid, corretor_nome text)`

- [ ] **Step 1: Escreva `21_atend_painel_acesso.test.sql`.**
  - Crie usuários de teste em `auth.users` dentro da transação e simule o JWT como fazem os testes da fase 1: `set local role authenticated` e `request.jwt.claims`.
  - Asserções de `atend_painel_papel()`:
    - admin → `'admin'`;
    - gestor → `'gestor'`;
    - corretor com `corretor_id` e cadastro ativo → `'corretor'`;
    - corretor inativo **com** atendimento em andamento (status fora de `concluido` e `encerrado_auto`) → `'corretor'`;
    - corretor inativo sem atendimento em andamento → `null`;
    - perfil `corretor` sem `corretor_id` → `null`;
    - usuário sem `profiles` → `null`.
  - Asserções de `atend_vincular_conta`:
    - chamada por gestor ou corretor → 42501;
    - admin vincula `('Corretor@X.com', 'corretor', <id>)` → cria `profiles` com `role = 'corretor'` e `corretor_id`, e grava `atend_corretores.user_id`; o e-mail é comparado sem diferença de maiúsculas;
    - e-mail inexistente → 22023 com mensagem contendo `crie a conta`;
    - papel `'corretor'` sem `p_corretor`, ou papel `'gestor'` com `p_corretor` → 22023;
    - papel fora de `('gestor','corretor')` → 22023;
    - conta que já é admin → 22023, e o perfil fica intacto;
    - vincular de novo troca papel e corretor;
    - grava evento `conta_vinculada` com `atendimento_id` nulo, `ator = 'admin'` e `dados` só com `papel` e `corretor_id`, sem e-mail.
  - Asserções de `atend_desvincular_conta`:
    - só admin (42501 para os outros);
    - apaga o `profiles` do usuário (nunca o de um admin, que dá 22023);
    - limpa `atend_corretores.user_id`;
    - grava evento `conta_desvinculada`.
  - Asserções de `atend_contas_painel()`:
    - só admin (42501);
    - lista gestores e corretores com o e-mail e o nome do corretor.
  - Asserção de grants: `anon` não executa nenhuma das quatro funções.
- [ ] **Step 2: Rode a bateria local.** Esperado: o 21 falha porque as funções não existem.
- [ ] **Step 3: Escreva a migration com as quatro funções** conforme as Interfaces e as regras do Step 1. O `email` vem de `auth.users`.
- [ ] **Step 4: Rode a bateria local.** Esperado: todos os arquivos verdes e saída 0. Depois aplique na produção com `apply_migration` e confira por SELECT que as funções existem.
- [ ] **Step 5: Commit** `feat(atend): papel do painel e ligação de contas de gestor e corretor`.

### Task 2: Dados do cliente, leads do corretor e acesso ao print (banco)

**Files:**
- Create: `supabase/migrations/<versão>_atend_painel_corretor.sql`
- Create: `supabase/tests/22_atend_painel_corretor.test.sql`

**Interfaces:**
- Consumes: `atend_meu_corretor()`, `atend_is_gestor()`, `public.leads` (colunas de nome, telefone e e-mail; confira os nomes reais em `20261116231516_radar_schema.sql`), `atend_comprovacoes.storage_path`, bucket `atend-comprovacoes`.
- Produces:
  - `public.atend_cliente(p_atendimento uuid) returns table(nome text, telefone text, email text)`
  - `public.atend_meus_atendimentos() returns table(id uuid, status text, origem text, entrada_em timestamptz, aceito_em timestamptz, comprovado_em timestamptz, cliente_respondeu_em timestamptz, concluido_em timestamptz, resumo_ia text, interesse jsonb, cliente_nome text, cliente_telefone text, cliente_email text, print_pendente boolean, print_em_revisao boolean, print_path text)`
  - policy `atend_prints_ler` em `storage.objects` (select, `authenticated`)

- [ ] **Step 1: Escreva `22_atend_painel_corretor.test.sql`.**
  - Asserções de `atend_cliente`:
    - gestor recebe nome, telefone e e-mail;
    - corretor dono recebe os dados;
    - corretor que só foi convidado (convite aberto ou expirado, sem ser dono) → 42501;
    - corretor de outro atendimento → 42501;
    - `anon` não executa.
  - Asserções de `atend_meus_atendimentos()`:
    - só o corretor (gestor → 42501);
    - devolve apenas atendimentos com `corretor_id = atend_meu_corretor()` e `env = 'production'`;
    - nunca devolve atendimento em que ele foi só convidado;
    - `print_pendente` é true quando existe comprovação dele com `decisao is null and decidido_em is null and recebida_em is null`;
    - `print_em_revisao` é true quando existe comprovação recebida com `resultado_auto in ('duvidoso','invalido') and decisao is null`;
    - `print_path` é o `storage_path` da comprovação recebida mais recente;
    - ordenação: em andamento primeiro, depois por `aceito_em desc`.
  - Asserções da policy de leitura em `storage.objects`, inserindo uma linha falsa no bucket `atend-comprovacoes` dentro da transação:
    - gestor lê;
    - corretor dono do atendimento da comprovação lê;
    - outro corretor não lê;
    - objeto de outro bucket não é afetado.
- [ ] **Step 2: Rode a bateria local.** Esperado: o 22 falha.
- [ ] **Step 3: Escreva a migration.**
  - Policy:
    ```sql
    create policy atend_prints_ler on storage.objects for select to authenticated using (
      bucket_id = 'atend-comprovacoes' and (
        (select public.atend_is_gestor())
        or exists (
          select 1
            from public.atend_comprovacoes c
            join public.atend_atendimentos a on a.id = c.atendimento_id
           where c.storage_path = storage.objects.name
             and a.corretor_id = (select public.atend_meu_corretor())
             and c.corretor_id = a.corretor_id
        )
      )
    );
    ```
  - Se o `create policy` em `storage.objects` falhar por falta de privilégio no `apply_migration`, PARE e relate BLOCKED. Não contorne.
  - **Anti-objetivo da spec ("nome antes de aceitar"):** a policy de select do corretor em `atend_atendimentos` deixa hoje o corretor só convidado ler a linha inteira, inclusive `resumo_ia`. Recrie essa policy só para o dono (`corretor_id = atend_meu_corretor()`). As policies de `atend_convites` e `atend_ocorrencias` do corretor continuam como estão. No Step 1, acrescente a asserção: um corretor só convidado lê 0 linhas de `atend_atendimentos`. Se um teste antigo (08, 17 ou outro) codificava a leitura pelo convidado, ajuste só essa asserção e registre no relatório.
- [ ] **Step 4: Rode a bateria local**, com os arquivos verdes e saída 0. Aplique na produção e confira a policy em `pg_policies`.
- [ ] **Step 5: Commit** `feat(atend): dados do cliente, leads do corretor e leitura do print no painel`.

### Task 3: Devolver à roleta e corretor anterior fora da próxima volta (banco)

**Files:**
- Create: `supabase/migrations/<versão>_atend_painel_roleta.sql`
- Create: `supabase/tests/23_atend_painel_roleta.test.sql`

**Interfaces:**
- Consumes: `atend_convidar_proximo(uuid) returns jsonb`. A versão vigente está em `20261210213022_atend_eventos_ruido.sql:29`; recrie a partir do corpo vivo (`pg_get_functiondef`), não do arquivo. Também `atend_mascarar(text)`.
- Produces: `public.atend_devolver_roleta(p_atendimento uuid, p_obs text) returns jsonb`, que devolve `{"distribuicao": <retorno de atend_convidar_proximo>}`.

**Regras:** spec, seção 6A. **[Ruling do plano]** A exclusão do corretor anterior fica em `atend_convidar_proximo`. Ela vale para toda redistribuição (devolver, print rejeitado com redistribuir, `nao_confirmou`), porque a spec mãe já manda avisar o próximo de que houve "contato anterior". Se só houver um corretor elegível, o fluxo cai no "ninguém elegível" que já existe (prioritário + alerta ao gestor).

- [ ] **Step 1: Escreva `23_atend_painel_roleta.test.sql`.**
  - Permissões e entrada:
    - só gestor (corretor → 42501);
    - `p_obs` vazio ou só espaços → 22023;
    - status `concluido`, `encerrado_auto`, `novo`, `em_conversa` ou `distribuindo`, ou atendimento sem dono → 22023.
  - Efeitos, partindo de `aceito` com convite aberto em outro atendimento do mesmo corretor e com comprovação aberta neste:
    - `corretor_id` fica nulo;
    - `contato_anterior_corretor_id` passa a ser o antigo dono;
    - status vira `prioritario` e `prioritario = true`;
    - `ciclo = ciclo + 1`;
    - a comprovação aberta fica com `decidido_em` preenchido, com evento `comprovacao_sem_efeito`;
    - **nenhuma** linha nova em `atend_ocorrencias`;
    - eventos `status_alterado` e `devolvido_roleta`, este com `dados` igual a `{corretor_anterior_id, obs}` e a `obs` mascarada (teste com `obs` contendo `11 98765-4321`, que não pode aparecer crua);
    - um convite novo é criado para **outro** corretor;
    - o convite nunca vai para o corretor anterior, mesmo que ele seja o próximo da ordem.
  - Mesma regra pelo caminho já existente: `atend_revisar_comprovacao(..., 'rejeitada', true, ...)` também não convida o corretor anterior.
  - Corrida: uma segunda chamada no mesmo atendimento, que já ficou sem dono, dá 22023 e não cria convite novo.
  - Com um único corretor ativo, que é o anterior, o resultado tem `sem_elegivel` e há `alerta_gestor` em `atend_saida`.
- [ ] **Step 2: Rode a bateria local.** Esperado: o 23 falha.
- [ ] **Step 3: Escreva a migration.**
  - `atend_convidar_proximo` recriada com a condição extra `and c.id is distinct from <atendimento>.contato_anterior_corretor_id` na escolha do corretor. Nada mais muda, e os grants seguem como estão.
  - `atend_devolver_roleta` conforme as regras do Step 1. Encerre convite e comprovação abertos do mesmo jeito que `atend_assumir` (`20261208223302_atend_revisao_final.sql:463`).
- [ ] **Step 4: Rode a bateria local.**
  - Se um teste antigo (13, 14 ou outro) codificava o reconvite do corretor anterior, ajuste a asserção para a regra nova, registre no relatório qual asserção mudou e por quê, e não mexa em nenhuma outra.
  - Esperado: tudo verde, saída 0. Aplique na produção.
- [ ] **Step 5: Commit** `feat(atend): devolver à roleta e corretor anterior fora da próxima volta`.

### Task 4: Cadastro de corretor, configuração e resposta de lacuna (banco)

**Files:**
- Create: `supabase/migrations/<versão>_atend_painel_cadastro.sql`
- Create: `supabase/tests/24_atend_painel_cadastro.test.sql`

**Interfaces:**
- Produces:
  - `public.atend_corretor_salvar(p jsonb) returns uuid`. Chaves: `id` (opcional; sem ele, cria), `nome`, `whatsapp_e164`, `ordem`, `ativo`, `plantao`, `disponibilidade`.
  - `public.atend_corretores_reordenar(p_ids uuid[]) returns void`
  - `public.atend_config_ler() returns jsonb`
  - `public.atend_config_salvar(p jsonb) returns void`
  - `public.atend_lacuna_responder(p_lacuna bigint, p_resposta text) returns void`
  - `public.atend_corretor_abertos(p_corretor uuid) returns table(id uuid, status text, aceito_em timestamptz)`: os atendimentos em andamento dele, para a tela reatribuir.

**Valores:**
- `nome`: sem espaços nas pontas, de 2 a 80 caracteres.
- `whatsapp_e164`: `^\+[1-9][0-9]{10,14}$`.
- `ordem`: `>= 0`.
- `disponibilidade`: validada pelo gatilho que já existe.
- Campos editáveis da configuração e limites **[Ruling do plano]**:

  | Campo | Mínimo | Máximo |
  |---|---|---|
  | `prazo_aceite_s` | 10 | 300 |
  | `prazo_comprovacao_s` | 30 | 600 |
  | `max_ciclos` | 1 | 10 |
  | `pausa_ciclo_s` | 60 | 3600 |
  | `retorno_mesmo_corretor_dias` | 1 | 90 |

  Também `horario_operacao` (gatilho `atend_validar_horario_trg`) e `gestores_whatsapp` (cada item no mesmo formato E.164).
- `atend_config_ler()` devolve **só** esses sete campos.
- Resposta da lacuna: sem espaços nas pontas, de 3 a 4000 caracteres.

- [ ] **Step 1: Escreva `24_atend_painel_cadastro.test.sql`.**
  - Todas as funções: corretor → 42501; gestor executa.
  - `atend_corretor_salvar`:
    - cria e edita;
    - WhatsApp repetido → erro com SQLSTATE 23505 (o front traduz);
    - nome curto, WhatsApp fora do formato ou ordem negativa → 22023;
    - grava evento `corretor_salvo` (`dados`: `corretor_id` e as chaves alteradas, sem o WhatsApp).
  - `atend_corretores_reordenar`: grava `ordem` = posição × 10 na ordem do array; id inexistente → 22023.
  - `atend_config_salvar`:
    - cada limite fora da faixa → 22023;
    - chave fora da lista → 22023;
    - grava só as chaves enviadas;
    - evento `config_alterada` com `dados = {antes, depois}` só das chaves alteradas, sem `gestores_whatsapp` em claro (use a contagem de números).
  - `atend_config_ler`: devolve exatamente as sete chaves.
  - `atend_lacuna_responder`:
    - grava `resposta`, `estado = 'resolvida'` e `atualizado_em`;
    - pode responder de novo;
    - lacuna inexistente ou resposta fora da faixa → 22023;
    - evento `lacuna_respondida` com `{lacuna_id}`.
  - `atend_corretor_abertos`: lista só status fora de `concluido` e `encerrado_auto`.
- [ ] **Step 2: Rode a bateria local.** Esperado: o 24 falha.
- [ ] **Step 3: Escreva a migration.**
- [ ] **Step 4: Rode a bateria local**, com tudo verde e saída 0. Aplique na produção.
- [ ] **Step 5: Commit** `feat(atend): cadastro de corretor, configuração e resposta de lacuna pelo painel`.

### Task 5: Resumo do gestor e perfil do corretor (banco)

**Files:**
- Create: `supabase/migrations/<versão>_atend_painel_resumo.sql`
- Create: `supabase/tests/25_atend_painel_resumo.test.sql`

**Interfaces:**
- Produces:
  - `public.atend_resumo(p_env text, p_de timestamptz, p_ate timestamptz, p_corretor uuid default null, p_origem text default null) returns jsonb`, no formato:
    ```json
    {"recebidos": 0, "distribuidos": 0, "aceitos": 0, "comprovados": 0,
     "sem_aceite": 0, "sem_comprovacao": 0, "redistribuidos": 0,
     "velocidade_corretor_s": {"media": null, "mediana": null},
     "espera_lead_s": {"media": null, "mediana": null},
     "primeiro_contato_s": {"media": null, "mediana": null}}
    ```
  - `public.atend_perfil_corretor(p_corretor uuid, p_env text, p_de timestamptz, p_ate timestamptz) returns jsonb`, no formato:
    ```json
    {"convites": {"recebidos": 0, "aceitos": 0, "recusados": 0, "expirados": 0},
     "ocorrencias": [{"tipo": "...", "status": "...", "n": 0}]}
    ```

**Definições:** spec, seção 6A, ao pé da letra.
- A coorte é `entrada_em >= p_de and entrada_em < p_ate`, mais `env` e os filtros.
- **sem_comprovacao:** aceitos sem `comprovado_em` que têm comprovação com `vence_em < now()`.
- **redistribuidos:** atendimentos com convites para dois ou mais corretores distintos, ou com evento `devolvido_roleta` ou `redistribuido`.
- **velocidade do corretor:** `respondido_em − enviado_em` do convite com `resultado = 'aceitou'`.
- **mediana:** `percentile_cont(0.5)`.
- Médias e medianas em segundos inteiros (`round`). Sem amostra, o valor é `null`.
- Os convites e as ocorrências do perfil seguem o mesmo período, por `enviado_em` e por `ocorrida_em`.

- [ ] **Step 1: Escreva `25_atend_painel_resumo.test.sql`.**
  - Permissões: só gestor (corretor → 42501).
  - Período vazio: todas as contagens 0 e todos os tempos `null`.
  - Cenário montado com carimbos conhecidos (ex.: 4 atendimentos, sendo 3 distribuídos, 2 aceitos e 1 comprovado; um convite aceito em 12 s e outro em 20 s):
    - cada contagem bate;
    - `velocidade_corretor_s.media = 16`;
    - `mediana = 16`.
  - Atendimento fora do período não conta.
  - `env = 'staging'` não aparece em `production`.
  - Os filtros `p_corretor` e `p_origem` restringem.
  - Perfil: convites contados por resultado; ocorrências agrupadas por tipo e status.
- [ ] **Step 2: Rode a bateria local.** Esperado: o 25 falha.
- [ ] **Step 3: Escreva a migration.**
- [ ] **Step 4: Rode a bateria local**, com tudo verde e saída 0. Aplique na produção.
- [ ] **Step 5: Commit** `feat(atend): resumo da operação e perfil do corretor`.

### Task 6: Porta por papel, menu e rotas (front)

**Files:**
- Modify: `frontend/src/painel/auth.js`
- Rename/Modify: `frontend/src/painel/RequireAdmin.jsx` → `frontend/src/painel/RequirePapel.jsx`
- Modify: `frontend/src/painel/PainelApp.jsx`
- Modify: `frontend/src/painel/Layout.jsx`
- Create: `frontend/src/painel/lib/atend.js`
- Create: `frontend/src/painel/ConfirmAction.jsx`
- Test: `__tests__/auth.test.jsx`, `__tests__/RequirePapel.test.jsx` (substitui `RequireAdmin.test.jsx`), `__tests__/Layout.test.jsx`, `__tests__/atend.test.js`, `__tests__/ConfirmAction.test.jsx`

**Interfaces:**
- Consumes: `atend_painel_papel()` (Tarefa 1).
- Produces:
  - `auth.js`:
    - `usePainelSession() → { status: "loading"|"anon"|"denied"|"ok", user, papel }`, com o mesmo ciclo de vida de `useAdminSession` (recheck em `SIGNED_IN`/`TOKEN_REFRESHED`/`USER_UPDATED`; só um `null` explícito nega);
    - `signIn` aceita quem tem papel não nulo;
    - `checkPapel()` chama `supabase.rpc("atend_painel_papel")`.
  - `RequirePapel.jsx`:
    - `<RequirePapel>{children}</RequirePapel>`;
    - `usePainelUser() → { user, papel }`;
    - `<SoPapel papeis={["admin","gestor"]}>…</SoPapel>`, que redireciona para `inicioDoPapel(papel)` quando o papel não está na lista;
    - `inicioDoPapel(papel)`: `admin → "/painel"`, `gestor → "/painel/operacao"`, `corretor → "/painel/meus-leads"`.
  - Rotas novas em `PainelApp.jsx`:

    | Rota | Papéis |
    |---|---|
    | `operacao` | admin, gestor |
    | `operacao/atendimentos` | admin, gestor |
    | `operacao/atendimentos/:id` | admin, gestor |
    | `operacao/ocorrencias` | admin, gestor |
    | `operacao/corretores` | admin, gestor |
    | `operacao/corretores/:id` | admin, gestor |
    | `operacao/conhecimento` | admin, gestor |
    | `operacao/config` | admin, gestor |
    | `meus-leads` | corretor |
    | índice, `leads/:id`, `funil`, `anuncios`, `ao-vivo` | só admin |

    Até as Tarefas 7 a 11 existirem, cada rota nova aponta para um `Empty` "Em construção".
  - Menu (`Layout.jsx`) por papel:
    - admin: os 4 itens atuais + "Operação";
    - gestor: "Visão geral", "Atendimentos", "Ocorrências", "Corretores", "Conhecimento", "Configuração";
    - corretor: "Meus leads".
  - O seletor Produção/Teste fica escondido para o corretor.
  - `lib/atend.js` exporta:
    - `STATUS_LABEL`: os 9 status de `atend_atendimentos`, com rótulos em português ("Novo", "Em conversa", "Distribuindo", "Prioritário", "Aceito", "Contato comprovado", "Cliente respondeu", "Concluído", "Encerrado (sem atividade)");
    - `OCORRENCIA_LABEL`: "Não aceitou", "Recusou", "Não mandou o print", "Print inválido", "Falha de atendimento";
    - `OCORRENCIA_STATUS_LABEL`: "Registrada", "Pendente de revisão", "Confirmada", "Descartada";
    - `formatDuracao(s)`: `null`/`undefined` → "—"; abaixo de 60 → "45 s"; abaixo de 3600 → "3 min 05 s"; acima disso → "1 h 12 min";
    - `traduzirErro(error)`: 42501 → "Você não tem permissão para esta ação."; 23505 → "Já existe um corretor com esse WhatsApp."; 22023 → a mensagem do banco com a primeira letra maiúscula; sem `code` → "Sem conexão com o servidor. Tente de novo."; outros → "Não foi possível concluir. Tente de novo.".
  - `ConfirmAction.jsx`: `<ConfirmAction label confirmLabel aviso pedeObs obsLabel onConfirm(obs) />`.
    - O botão abre a confirmação na própria linha, com o texto de `aviso`.
    - Com `pedeObs`, mostra um campo obrigatório: Confirmar fica desabilitado enquanto ele estiver vazio.
    - "Cancelar" fecha.
    - Enquanto `onConfirm` roda, mostra "Enviando…".
    - Se der erro, mostra `traduzirErro(e)` em `role="alert"` e mantém aberto.

- [ ] **Step 1: Escreva os testes que falham.**
  - `auth.test.jsx`:
    - `signIn` de um gestor (rpc `atend_painel_papel` devolve `"gestor"`) → `{ok:true}`;
    - papel `null` → `{ok:false}` com a mensagem `denied` e `signOut` local;
    - erro da rpc → falha fechada.
  - `RequirePapel.test.jsx`:
    - loading, anon (→ `/login`), denied;
    - gestor em rota só de admin (`/painel/funil`) → `Navigate` para `/painel/operacao`;
    - corretor → `/painel/meus-leads`;
    - **Review Focus 1:** a sessão estava `ok` como corretor, e no `TOKEN_REFRESHED` a rpc devolve `null` → mostra "Acesso não autorizado".
  - `Layout.test.jsx`: os itens do menu para cada papel; o seletor de ambiente ausente para o corretor.
  - `atend.test.js`: todos os casos de `formatDuracao` e `traduzirErro` acima.
  - `ConfirmAction.test.jsx`: abrir, cancelar, observação obrigatória, erro exibido, "Enviando…".
- [ ] **Step 2: Rode os testes.** Esperado: falham.
- [ ] **Step 3: Implemente.**
  - Mantenha `useAdminSession`/`useAdminUser` só se algum arquivo ainda os importar; senão, remova.
  - O texto de "Acesso não autorizado" continua o atual.
- [ ] **Step 4: Rode `cd frontend && npx craco test --watchAll=false src/painel`.** Esperado: todos os testes do painel verdes, os antigos e os novos.
- [ ] **Step 5: Commit** `feat(painel): porta e menu por papel (admin, gestor, corretor)`.

### Task 7: "Meus leads" do corretor (front)

**Files:**
- Create: `frontend/src/painel/pages/MeusLeadsPage.jsx`
- Create: `frontend/src/painel/lib/print.js`
- Modify: `frontend/src/painel/PainelApp.jsx` (rota `meus-leads`)
- Test: `__tests__/MeusLeadsPage.test.jsx`, `__tests__/print.test.js`

**Interfaces:**
- Consumes:
  - `atend_meus_atendimentos()` (Tarefa 2);
  - `atend_marcar(p_atendimento uuid, p_marco text)` com `'cliente_respondeu'|'concluido'`;
  - tabela `atend_ocorrencias` pela RLS do corretor;
  - `ConfirmAction`, `traduzirErro`, `STATUS_LABEL`, `OCORRENCIA_LABEL`, `formatDuracao` (Tarefa 6).
- Produces: `lib/print.js` → `abrirPrint(path) → Promise<{url} | {erro: "indisponivel" | "falha"}>`.
  - Usa `supabase.storage.from("atend-comprovacoes").createSignedUrl(path, 60)`.
  - Objeto inexistente (`statusCode` 400/404 ou mensagem "Object not found") → `indisponivel`.
  - Outros erros → `falha`.
  - Path nulo → `indisponivel`.

**Tela** (celular primeiro, uma coluna):
- Abas "Em andamento", "Pendências", "Histórico" e "Minhas ocorrências".
- Cada lead mostra:
  - status (`STATUS_LABEL`);
  - "Aceito há …" (`formatDuracao`);
  - nome e telefone do cliente;
  - botão "Abrir no WhatsApp" (`https://wa.me/<telefone só dígitos>`, `target="_blank" rel="noopener noreferrer"`);
  - resumo da IA;
  - interesse em pares rótulo/valor.
- Ações "Cliente respondeu" e "Atendimento concluído" via `ConfirmAction`. Elas só aparecem quando cabem: a primeira em `aceito`/`comprovado`, a segunda em `aceito`, `comprovado` e `cliente_respondeu`.
- "Ver print" abre o link numa aba nova. Se não der, mostra "O print não está mais disponível." ou "Não foi possível abrir o print." (**Review Focus 4**).
- **Pendências:** `print_pendente` ("Mande o print do primeiro contato no WhatsApp da Espontone") e `print_em_revisao` ("Seu print está em revisão pelo gestor").
- **Minhas ocorrências:** tipo, data e hora, prazo, tempo de resposta, status e observação do gestor; só leitura.
- Estados vazios: "Nenhum lead em andamento." e assim por diante.

- [ ] **Step 1: Escreva os testes que falham.**
  - A rpc certa é chamada.
  - Cada aba filtra.
  - O link `wa.me` sai só com dígitos.
  - "Cliente respondeu" chama `atend_marcar` com `'cliente_respondeu'` depois da confirmação e invalida a consulta.
  - Erro 22023 "comprovacao pendente" aparece traduzido.
  - Ver print: sucesso chama `window.open` com a URL; `indisponivel` mostra o texto.
  - Ocorrências: só leitura, sem botões.
  - `print.test.js` cobre os três retornos.
- [ ] **Step 2: Rode.** Esperado: falham.
- [ ] **Step 3: Implemente.**
- [ ] **Step 4: Rode a suíte do painel.** Esperado: verde.
- [ ] **Step 5: Commit** `feat(painel): meus leads do corretor`.

### Task 8: Visão geral e lista de atendimentos do gestor (front)

**Files:**
- Create: `frontend/src/painel/pages/OperacaoPage.jsx` (rota `operacao`)
- Create: `frontend/src/painel/pages/AtendimentosPage.jsx` (rota `operacao/atendimentos`)
- Modify: `frontend/src/painel/PainelApp.jsx`
- Test: `__tests__/OperacaoPage.test.jsx`, `__tests__/AtendimentosPage.test.jsx`

**Interfaces:**
- Consumes:
  - `atend_resumo(p_env, p_de, p_ate, p_corretor, p_origem)` (Tarefa 5);
  - `periodRange` e `PERIODS` de `lib/period.js`; `useEnv()`;
  - tabelas pela RLS do gestor: `atend_atendimentos`, `atend_comprovacoes` (com `atend_atendimentos!inner(env)`), `atend_ocorrencias`, `atend_lacunas`, `atend_corretores`.
- Produces: nada consumido por outras tarefas além das rotas.

**Visão geral:**
- Seletor de período (mesmos `PERIODS` do Leads), com KPIs de `atend_resumo` em cartões. Cada cartão tem uma legenda curta do que conta (spec 6A), e os tempos usam `formatDuracao`.
- Quatro filas, cada uma com contagem e até 5 itens com link para o detalhe:
  - **Prioritários:** `status = 'prioritario'`, mais antigos primeiro;
  - **Prints em revisão:** `recebida_em not null and resultado_auto in ('duvidoso','invalido') and decisao is null`;
  - **Ocorrências pendentes:** `status = 'pendente_revisao'`;
  - **Perguntas sem resposta:** `estado = 'aberta'`, por `ocorrencias desc`.
- Tudo com `refetchInterval: 20_000` e `refetchIntervalInBackground: false`.

**Atendimentos:**
- Lista paginada (50 por página, como o Leads) com filtros: status, corretor, origem, período por `entrada_em` e "só prioritários".
- Colunas: entrada, status, origem, corretor, "aceito em" e "comprovado em".
- O clique abre `/painel/operacao/atendimentos/:id`.
- A lista não mostra dados do cliente.

- [ ] **Step 1: Escreva os testes que falham.**
  - A rpc `atend_resumo` recebe `env`, `fromIso` e `toIso` do período.
  - **Review Focus 2:** resposta com contagens 0 e tempos `null` → "Sem dados no período" e "—", sem `0 s`.
  - As quatro filas fazem as consultas com os filtros acima.
  - `refetchInterval: 20000` aparece nas opções (como em `AoVivoPage.test.jsx:14`).
  - A lista aplica `eq("env", env)`, os filtros e `range(0, 49)`.
  - Erro de carga → `LoadError`.
- [ ] **Step 2: Rode.** Esperado: falham.
- [ ] **Step 3: Implemente.**
- [ ] **Step 4: Rode a suíte do painel.** Esperado: verde.
- [ ] **Step 5: Commit** `feat(painel): visão geral e lista de atendimentos do gestor`.

### Task 9: Detalhe do atendimento e ações do gestor (front)

**Files:**
- Create: `frontend/src/painel/pages/AtendimentoPage.jsx` (rota `operacao/atendimentos/:id`)
- Create: `frontend/src/painel/lib/atendEventos.js` (rótulos dos eventos `atend_*`, no padrão de `lib/eventLabels.js`)
- Test: `__tests__/AtendimentoPage.test.jsx`, `__tests__/atendEventos.test.js`

**Interfaces:**
- Consumes:
  - `atend_cliente(uuid)` (Tarefa 2);
  - `atend_devolver_roleta(uuid, text)` (Tarefa 3);
  - `atend_assumir(uuid, uuid)`;
  - `atend_registrar_falha(uuid, text)`;
  - `atend_revisar_comprovacao(uuid, text, boolean, text)`;
  - `atend_revisar_ocorrencia(uuid, text, text)`;
  - `abrirPrint` (Tarefa 7);
  - `ConfirmAction` e `traduzirErro` (Tarefa 6).
  - Tabelas pela RLS: `atend_atendimentos`, `atend_eventos`, `atend_convites`, `atend_comprovacoes`, `atend_ocorrencias`, `atend_mensagens` e `atend_corretores`.
- Produces: `atendEventos.js` → `rotuloEvento(tipo, dados) → string`, que cobre os tipos gravados pelas funções atuais e pelas das Tarefas 1 a 4. Tipo desconhecido mostra o próprio `tipo`.

**Tela:**
- **Cabeçalho:** status, origem, corretor dono, carimbos e o bloco "Cliente" de `atend_cliente`.
- **Interesse e resumo da IA.**
- **Linha do tempo:** `atend_eventos` em ordem, com `rotuloEvento`.
- **Convites:** corretor, ciclo, resultado e tempo de resposta.
- **Comprovações:** resultado automático, descrição da IA em pares rótulo/valor, "Ver print" e, se não houver decisão, "Aprovar" / "Rejeitar" / "Rejeitar e redistribuir".
- **Ocorrências**, cada uma com "Confirmar" / "Descartar"; ao descartar, a observação é obrigatória.
- **Conversa:** `atend_mensagens`, com autor e hora.
- **Ações do atendimento:**
  - "Assumir/atribuir": escolhe um corretor ativo e chama `atend_assumir`;
  - "Devolver à roleta": observação obrigatória. Em `comprovado`/`cliente_respondeu`, o aviso diz "O cliente pode já estar conversando com este corretor."
  - "Registrar falha de atendimento": observação obrigatória.

  Cada ação, ao terminar, invalida as consultas da página.

- [ ] **Step 1: Escreva os testes que falham.**
  - Cada ação chama a rpc certa com os argumentos certos, depois da confirmação.
  - O aviso extra aparece em `comprovado`.
  - Erro 22023 de corrida (**Review Focus 3**) aparece traduzido e a página recarrega.
  - `atend_cliente` com 42501 mostra "Você não tem permissão para esta ação." no bloco Cliente, sem quebrar a página.
  - **Review Focus 4:** print indisponível mostra o texto.
  - `rotuloEvento` cobre `devolvido_roleta`, `conta_vinculada`, `status_alterado` e um tipo desconhecido.
- [ ] **Step 2: Rode.** Esperado: falham.
- [ ] **Step 3: Implemente.**
- [ ] **Step 4: Rode a suíte do painel.** Esperado: verde.
- [ ] **Step 5: Commit** `feat(painel): detalhe do atendimento e ações do gestor`.

### Task 10: Ocorrências e corretores (front)

**Files:**
- Create: `frontend/src/painel/pages/OcorrenciasPage.jsx` (rota `operacao/ocorrencias`)
- Create: `frontend/src/painel/pages/CorretoresPage.jsx` (rota `operacao/corretores`)
- Create: `frontend/src/painel/pages/CorretorPage.jsx` (rota `operacao/corretores/:id`)
- Test: `__tests__/OcorrenciasPage.test.jsx`, `__tests__/CorretoresPage.test.jsx`, `__tests__/CorretorPage.test.jsx`

**Interfaces:**
- Consumes:
  - `atend_revisar_ocorrencia` (fase 1);
  - `atend_corretor_salvar(jsonb)`, `atend_corretores_reordenar(uuid[])` e `atend_corretor_abertos(uuid)` (Tarefa 4);
  - `atend_vincular_conta`, `atend_desvincular_conta` e `atend_contas_painel` (Tarefa 1; só para admin, conforme `usePainelUser().papel === "admin"`);
  - `atend_resumo` (com `p_corretor`) e `atend_perfil_corretor` (Tarefa 5).

**Telas:**
- **Ocorrências:** lista com filtros (tipo, status, corretor, período por `ocorrida_em`). "Confirmar" / "Descartar" com `ConfirmAction`; descartar pede observação. Link para o atendimento.
- **Corretores:**
  - lista com nome, WhatsApp, ativo, plantão e ordem;
  - botões "subir" e "descer" que chamam `atend_corretores_reordenar` com a ordem nova;
  - formulário de criar e editar (nome, WhatsApp, ativo, plantão, disponibilidade por dia com faixas `HH:MM–HH:MM`), que gera o jsonb `{"seg":[["08:00","18:00"]],...}`;
  - ao marcar `ativo = false` em quem tem lead aberto (`atend_corretor_abertos`), a tela lista esses leads com link e o aviso "Ele sai da roleta, mas continua vendo estes leads até concluir ou até você reatribuir".
  - **Bloco "Contas de acesso" (só admin):** lista de `atend_contas_painel`; vincular por e-mail, com papel e corretor; desligar com confirmação. O texto de ajuda explica que a conta é criada antes no Supabase (Authentication → Add user).
- **Perfil do corretor:** período, KPIs de `atend_resumo` filtrados pelo corretor, convites e ocorrências de `atend_perfil_corretor`.

- [ ] **Step 1: Escreva os testes que falham.**
  - Filtros e ações das ocorrências.
  - Salvar corretor envia o jsonb certo, inclusive a disponibilidade.
  - 23505 → "Já existe um corretor com esse WhatsApp.".
  - Reordenar envia o array na ordem nova.
  - O aviso de desativação com leads abertos aparece.
  - O bloco de contas fica ausente para o gestor e presente para o admin; vincular chama a rpc com e-mail, papel e corretor.
  - O perfil chama as duas rpcs com `p_corretor`.
- [ ] **Step 2: Rode.** Esperado: falham.
- [ ] **Step 3: Implemente.**
- [ ] **Step 4: Rode a suíte do painel.** Esperado: verde.
- [ ] **Step 5: Commit** `feat(painel): ocorrências, cadastro de corretores e contas de acesso`.

### Task 11: Conhecimento e configuração (front)

**Files:**
- Create: `frontend/src/painel/pages/ConhecimentoPage.jsx` (rota `operacao/conhecimento`)
- Create: `frontend/src/painel/pages/ConfigPage.jsx` (rota `operacao/config`)
- Test: `__tests__/ConhecimentoPage.test.jsx`, `__tests__/ConfigPage.test.jsx`

**Interfaces:**
- Consumes:
  - `atend_lacuna_responder(bigint, text)`, `atend_config_ler()` e `atend_config_salvar(jsonb)` (Tarefa 4);
  - tabelas `atend_lacunas` e `atend_conhecimento` pela RLS do gestor.

**Telas:**
- **Conhecimento:**
  - **Perguntas sem resposta** (`estado = 'aberta'`, por `ocorrencias desc`), com campo de resposta e "Salvar resposta".
  - **Respondidas:** `estado = 'resolvida'`, com o selo "Aguardando ingestão" quando não houver documento em `atend_conhecimento` com título `Lacuna <id>`. **[Ruling do plano]** A ingestão da 2b usa esse título.
  - **Documentos da base**, só leitura: título, fonte, responsável, `valido_ate` (vencido em destaque) e `atualizado_em`.
- **Configuração:**
  - formulário com os sete campos de `atend_config_ler`, cada um com a explicação curta e os limites da Tarefa 4 como `min`/`max`;
  - editor do horário de operação no mesmo formato do editor de disponibilidade da Tarefa 10 (reaproveite o componente extraindo-o para `frontend/src/painel/HorarioEditor.jsx`);
  - lista de WhatsApps dos gestores;
  - "Salvar" envia só os campos alterados.
  - Quando `horario_operacao` está vazio, mostra o aviso conforme o comportamento real do banco. Confira em `atend_em_horario`/`atend_proxima_abertura` o que o nulo significa: se nulo bloqueia a roleta, o aviso é "A roleta não abre enquanto não houver horário de operação"; se nulo significa "sempre aberta", o aviso é "Sem horário definido: a roleta funciona 24 h". Registre no relatório qual foi.
  - Quando `gestores_whatsapp` está vazio: "Nenhum gestor vai receber os alertas do vigia."

- [ ] **Step 1: Escreva os testes que falham.**
  - Responder chama a rpc e a lacuna sai da lista de abertas.
  - O selo "Aguardando ingestão" aparece.
  - Documento vencido fica destacado.
  - A configuração carrega os sete campos.
  - Valor fora do limite bloqueia o salvar com mensagem.
  - Só os campos alterados vão no jsonb.
  - Os dois avisos de vazio aparecem.
  - 22023 do banco aparece traduzido.
- [ ] **Step 2: Rode.** Esperado: falham.
- [ ] **Step 3: Implemente.** Atualize o import na `CorretoresPage` para o `HorarioEditor` extraído.
- [ ] **Step 4: Rode a suíte do painel.** Esperado: verde.
- [ ] **Step 5: Commit** `feat(painel): conhecimento e configuração da operação`.

### Task 12: Dados de demonstração e verificação no navegador (local)

**Files:**
- Create: `supabase/demo/painel-demo.sql`
- Create: `scripts/painel-demo-local.ps1`
- Modify: `.gitignore`, se precisar

**Interfaces:**
- Consumes: todas as funções e telas anteriores. Stack local do Supabase (Tarefa 6 do plano 2a).
- Produces: um script que carrega a demonstração **só no banco local**, depois da bateria de testes, porque os testes 13, 17 e 20 supõem o banco vazio.

**Demonstração:**
- Três usuários locais em `auth.users`: admin, gestor e corretor.
  - E-mails `admin@demo.local`, `gestor@demo.local` e `corretor@demo.local`.
  - Senha de teste gerada pelo script e escrita **só** no próprio `painel-demo.sql`, que é local.
  - Os perfis são ligados.
- Quatro corretores.
- Uns 15 atendimentos em todos os status, com convites aceitos, recusados e expirados, comprovações válidas, duvidosas e inválidas (com `storage_path` apontando para um PNG pequeno enviado ao bucket local), ocorrências em todos os status, lacunas abertas e resolvidas e um documento vencido.
- Tudo em `env = 'production'` do banco **local**.
- O script recusa rodar se a URL não for `127.0.0.1`/`localhost`.

- [ ] **Step 1:** Escreva o SQL e o script. Rode e confira por `psql` local as contagens por status.
- [ ] **Step 2:** Suba o front apontando para o Supabase local. Confira em `frontend/src/painel/supabase.js` quais variáveis de ambiente ele lê e use o `anon key` local impresso por `supabase status`. Crie a entrada em `.claude/launch.json` se ainda não existir.
- [ ] **Step 3:** Verifique no navegador, entrando com cada usuário de demonstração:
  - admin: menu completo, Operação e marketing;
  - gestor: só Operação, e `/painel/funil` redireciona;
  - corretor: só Meus leads, e `/painel/operacao` redireciona.
  - Em cada tela, sem erro no console.
  - **Review Focus 5:** a 1280 px e a 375 px, sem rolagem horizontal, botões alcançáveis, nomes e resumos longos quebrando linha.
  - Tire screenshots das telas principais nos dois tamanhos.
- [ ] **Step 4:** Rode as duas suítes: o banco local (`scripts/testes-banco-local.ps1`, sem a demonstração carregada, que é recriada pelo reset) e o front (`npx craco test --watchAll=false src/painel`). Também `npx craco build`, sem erro.
- [ ] **Step 5: Commit** `chore(painel): dados de demonstração locais e verificação das telas`.
  - Os screenshots ficam fora do git: guarde-os na pasta de rascunho e cite os caminhos no relatório.

---

## Execução (2026-12-11/12): rulings e Minor adiados

Executado por subagentes com revisão por tarefa e revisão final da branch (12 tarefas + onda de correções). Migrations aplicadas na produção pelo controlador após revisão, com o nome do arquivo igual à versão registrada. Última: `20261212114926_atend_painel_ajustes_finais.sql`.

**Rulings**
- R1: só o controlador aplica migration na produção, depois da revisão limpa, e confere por SELECT (md5, grants, versão).
- R2: horário de operação nulo = roleta 24 h (comportamento real do banco), e a tela avisa.
- R3/R5/R6: o corretor anterior fica fora de toda redistribuição deste atendimento, inclusive no ramo aguardando_corretor e nas voltas seguintes. O gestor ainda pode atribuir.
- R4: corretor já ligado a outra conta → 22023 ao vincular.
- R7: devolver à roleta zera comprovado_em e cliente_respondeu_em. Os ajustes finais fazem o mesmo em atend_assumir quando o corretor muda.
- R8: "sem comprovação" = aceitos cujo prazo do print do corretor atual venceu sem print.
- R9: erros internos traduzidos para pt-BR, sem o prefixo atend_*.
- R10: print aberto com window.open + opener=null, com link de reserva se o pop-up for bloqueado.
- R11: senha da demo só em `supabase/demo/*.local.*` (ignorado). A verificação no navegador foi feita pelo controlador.
- R12: rejeitar print tem observação opcional, que o corretor lê.
- R13: plantão é só marcação, e os alertas vão para os WhatsApp de gestores da Configuração (uso real na 2b).
- R14: "Minhas ocorrências" lê atend_ocorrencias direto. O filtro de produção por embed passava pela RLS do dono atual e escondia ocorrências. Ocorrência de staging de corretor real pode aparecer (raro).

**Minor adiados (pontas soltas)**
- Banco: o "último vence" em revisar_ocorrencia e assumir; comprovação sem efeito "ocupa" o corretor até vence_em; devolver no último ciclo só repete alertas; config_alterada e corretor_salvo listam chaves enviadas; reordenar por subconjunto pode duplicar a ordem; velocidade no perfil soma convites de outros corretores; teste 25 usa vence_em 2031; fronteira de período sem teste.
- Front: rótulos de interesse sem acento (depende das chaves da 2b); "Aceito há" não atualiza sozinho; Segmented importado de LeadsPage e ORIGEM_LABEL duplicado; filtro de corretores com erro silencioso; `{}` ao desmarcar "Sempre disponível" (há aviso); gestores duplicados não detectados; salto extra no login.
- Demo local: prefixos de telefone amplos na limpeza; senha no argv do docker exec; Invoke-WebRequest sem mensagem amigável.
- Desvincular conta sem aviso sobre leads abertos; auditoria sem user_id.
