# Revisão final: plano 2a (conversa, RAG, prints, vigia), faixa 8818d7b..78f2a7b

**Revisor:** só leitura. Não alterei a árvore, o índice, o HEAD nem o branch. Não fiz commit nem apliquei migration. No banco `cnsmmwbqfbaimwexmtkx` rodei só SELECT de catálogo e contagens, sem ler nenhum valor pessoal.

**Como revisei:** em passadas, sem subagentes.
1. Li o ledger, as restrições globais, o plano, a spec do cérebro e as revisões das Tarefas 5 e 6.
2. Li as 7 migrations inteiras. Para a `atend_varrer_prazos`, comparei com `diff` as 3 versões, para isolar o que cada tarefa mudou.
3. Li inteiros a Edge Function (`handler.ts` e `index.ts`) e os testes 17, 18, 19 e 20. Do 16 e do `handler_test.ts`, conferi a lista de asserções. Os diffs dos testes 08 e 15 e o script `testes-banco-local.ps1` eu não li a fundo: eles já tinham revisão própria e limpa.
4. Conferi ao vivo, só com leitura:
   - o md5 das 7 migrations em `schema_migrations` é igual ao dos arquivos;
   - os grants de tabela e de função, as policies e os jobs do pg_cron;
   - o `n8n_atend` (NOLOGIN, sem pertencer a nenhum papel);
   - produção com 0 atendimentos e 0 de 25 leads com nome suspeito;
   - 1 objeto no bucket e pgvector 0.8.2.

## Strengths

- **Plano entregue por inteiro.** As 6 tarefas estão lá, e os desvios foram decididos e registrados (Rulings A a E, I2, I3, a correção do teste 15 e a retenção de órfãos). Entre eles:
  - `pedir_distribuicao` agenda e não muda o status (Ruling B);
  - `resposta_pega_em` (Ruling C);
  - o token conferido (I2);
  - a máscara no contexto (I3);
  - a retenção que cobre upload órfão.
- **Disciplina de segurança uniforme**, conferida ao vivo:
  - as 41 funções `atend_` são `security definer` com `search_path=''`;
  - nenhuma é executável por `anon` ou `PUBLIC`;
  - `authenticated` só tem SELECT nas tabelas, e nenhuma tabela `atend_` tem policy de escrita;
  - o `n8n_atend` executa exatamente as 13 funções previstas;
  - nenhum SQL dinâmico, então não há superfície de injeção.
- **O segredo HMAC nunca sai do banco.** A assinatura é conferida em `atend_assinatura_ok` com comparação de digests. A limpeza assina no SQL, e o teste 19 confere que o segredo não entra no pedido do pg_net. `atend_prints_pedir_limpeza` não é executável nem pela `service_role`.
- **Concorrência bem pensada:**
  - `for update skip locked` no `pegar`;
  - advisory lock na trava total e no vigia;
  - posse que nunca é encurtada (`greatest`);
  - resposta atrasada que não derruba a posse atual.
- **Menos ruído de verdade.** O `erro_varredura` deixou de levar `sqlerrm`, que podia ter PII, e leva só o `sqlstate`. O `aguardando_corretor` só é gravado na transição.
- **Edge Function sóbria:**
  - lê o corpo com teto;
  - logs com mensagem fixa;
  - dependências injetadas e 16 testes Deno, incluindo um spy de `console`;
  - o `remover` falho não marca o arquivo como apagado.
- **Prontidão:**
  - as 7 migrations aplicadas são byte a byte iguais aos arquivos;
  - os jobs `atend-vigia` e `atend-limpar-prints` estão únicos e idempotentes;
  - o bucket e o Vault são criados com guarda;
  - a bateria local 01–20 está verde e não toca a produção (o seed pausa o cron).
- **Testes de comportamento real** (posse, token, travas, validade, lacunas, gating por JWT), e não só de esquema.

## Issues

### Critical
Nenhum.

### Important

**I1. `lead_primeiro_nome` vai sem máscara para o contexto do LLM**
- **Onde:** `supabase/migrations/20261211022249_atend_rag.sql:197-198`, a versão viva de `atend_contexto`.
- **O que está errado:** o primeiro termo de `public.leads.name` entra cru no JSON que o n8n vai mandar ao provedor de IA. Esse campo é texto livre: vem do formulário público e do nome de perfil do WhatsApp.
  - Quem digita o e-mail ou o telefone no campo de nome, o que é comum em formulário, manda esse dado para o LLM.
  - Exemplos: `ana@gmail.com`, `11987654321` ou `(11)98765-4321`.
  - O teste 17:221 confere `\d{8,}|@` no JSON inteiro, mas usa o nome `Bia Souza Lima`, então não pega o caso.
- **Por que importa:**
  - fere um requisito explícito do plano: "**Nunca** inclui telefone nem e-mail" na Tarefa 2, e "qualquer sequência de 8 ou mais dígitos é mascarada" nas restrições globais;
  - fere a lei do dono, nada de PII fora do banco;
  - a 2b liga isso direto ao LLM.
  - Hoje há 0 casos em 25 leads, mas o filtro tem de valer antes da 2b.
- **Como corrigir:** uma migration nova que recria `atend_contexto` a partir do corpo vivo, mudando só esse campo. Se a máscara mudar o termo, vai nulo, para a IA não cumprimentar "Olá, [e-mail]":
  ```sql
  'lead_primeiro_nome', (select case when public.atend_mascarar(t.n) = t.n then t.n end
                         from (select nullif(split_part(btrim(coalesce(l.name, '')), ' ', 1), '') as n
                               from public.leads l where l.id = v_at.lead_id) t),
  ```
  Teste: nomes `ana@x.com Silva`, `11987654321` e `(11)98765-4321 Ana` dão `lead_primeiro_nome` nulo. `Ana Paula` continua `Ana`. Na mesma migration, vale fechar o Minor adiado da T3 sobre números no `interesse` (ver a Triagem).

### Minor

**M1. O token de posse não é único (ABA)**
- **Onde:** `20261210215450_atend_conversa.sql:243-249` e `20261211020506_atend_conversa_fix1.sql:18, 53-60`.
- **O problema:** o token é `resposta_tentativas`, e ela volta a 0 a cada resposta ou `ia_falhou`. Uma resposta de uma posse muito antiga, com token 1, pode coincidir com o token 1 de uma posse nova e liberar essa posse. Aí a resposta certa vira `resposta_atrasada`.
- **Efeito:** só na contabilidade da posse (o lead recebe o que já ia receber). É raro, porque exige um atraso maior que a posse mais um ciclo inteiro.
- **Como corrigir:** token monotônico, por exemplo `extract(epoch from resposta_pega_em)` ou um contador que nunca zera.
- **Quando:** antes de a 2b fixar o contrato com o n8n, porque depois mudar custa mais.

**M2. `supabase/config.toml` não diz `verify_jwt = false` para `atend-prints`**
- **O problema:** o deploy foi pelo MCP com `verify_jwt=false`, mas agora há um `config.toml` versionado sem o bloco `[functions.atend-prints]`. Um redeploy pela CLI liga o JWT. A partir daí, o gateway devolve 401 ao n8n e ao pg_cron:
  - os uploads quebram;
  - a retenção de 90 dias para **em silêncio**.
- **Como corrigir:** acrescentar `[functions.atend-prints]` com `verify_jwt = false`. São 2 linhas e nenhuma migration.

**M3. O vigia não enxerga falha HTTP do n8n nem da limpeza**
- **Onde:** `20261211143158_atend_vigia.sql:79-82`.
- **O problema:** o `aviso_n8n_falhou` só nasce de exceção local ao enfileirar no pg_net (`20261208213909_atend_saida_fix2.sql:33-36`), não de resposta 4xx/5xx nem de timeout. Por isso o sinal `aviso_falhou_15min` quase nunca dispara. Com o n8n fora ou a limpeza dos prints recusada, nenhum sinal acende enquanto não houver uma `atend_saida` parada.
- **Relacionado:** `ia_falhou` e `limite_ia_lead` também ficam de fora (Minor 3 da T5).
- **Sugestão para a 2b:** contar respostas com `status_code >= 400` ou `timed_out` em `net._http_response` dos avisos e da limpeza, e também os prints vencidos ainda não apagados há mais de 1 dia.

**M4. O lead pode ficar sem resposta sem ninguém saber**
- **Onde:** `20261210215450_atend_conversa.sql:224-240`.
- **O problema:** com `ia_falhou` num atendimento que já tem corretor, ou com `limite_ia_lead` num status como `aceito` (em que `pedir_distribuicao` não faz nada), o código zera `responder_apos` e grava só o evento. O lead fica sem resposta, e nem o corretor nem o gestor são avisados.
- **Por que importa:** uma pessoa razoável espera que alguém seja chamado.
- **Como corrigir:** na 2b, ou junto com o M3, mandar um `aviso_corretor`/`alerta_gestor` nesses dois ramos (com dedupe).

**M5. Edge Function: pedido forjado custa leitura e RPC**
- **Onde:** `supabase/functions/atend-prints/handler.ts:78-83`.
- **O problema:** um pedido com cabeçalhos bem formados mas falsos lê até 5 MB e faz uma RPC ao banco antes de ser recusado. Barato para quem ataca, caro para o banco.
- **Como corrigir:** recusar no próprio edge um `x-atend-ts` fora de ±300 s antes de ler o corpo. O banco continua sendo a autoridade.

**M6. A mesma credencial escreve na base do RAG e conversa**
- **Onde:** `20261211022249_atend_rag.sql:170-171`.
- **O problema:** o `n8n_atend` recebe `atend_conhecimento_salvar` junto com as funções da conversa, e o n8n é compartilhado com a Vitallmente. Uma credencial vazada permite reescrever o que a IA afirma ao lead. A única barreira de conteúdo é o `R$` literal.
- **Por que fica como Minor:** o plano manda conceder assim.
- **Recomendação:** um papel separado para a ingestão na 2b, como pede a spec em "acesso proporcional".

**M7. As migrations da T2 e da T3 não são reaplicáveis**
- **Onde:** `add column`, `create index` e `create table` sem `if not exists` (`20261210215450_atend_conversa.sql:6-30`, `20261211022249_atend_rag.sql:11-44`).
- **Por que fica como Minor:** com o versionamento do Supabase isso não é problema, porque cada versão é aplicada uma vez, e o `db reset` local já provou a cadeia inteira. A T4 e a T5 são reaplicáveis.
- **Ação:** só anotar. Não editar migration aplicada.

## Triagem dos Minor adiados

| # | Origem | Minor | Decisão | Motivo |
|---|---|---|---|---|
| 1 | T1 | A chave de dedupe é só o passo nos passos 2/8, e erros de saídas diferentes se fundem | pode esperar | Só perde detalhe por 15 min. O vigia conta o sinal do mesmo jeito. |
| 2 | T1 | `atend_evento_unico` faz check-then-insert sem lock | pode esperar | Agora é chamado também por `registrar_mensagem` e `pegar`, fora da varredura serializada. O pior caso é um evento duplicado. |
| 3 | T1 | O teste de transição usa `status_alterado` sintético | pode esperar | É só a forma do teste. O comportamento está coberto. |
| 4 | T1 | O 1º `aguardando_corretor` vem de `iniciar_distribuicao` | pode esperar | Correto pela regra "primeira desde a última mudança". |
| 5 | T2 | A corrida da decisão C usa timestamp | pode esperar | É rara. A rede do passo 5 (`ia_sem_resposta`) pega o lead esquecido. Ver o M1 para o token. |
| 6 | T2 | `fontes` malformado gera 22P02 e a resposta não é registrada | pode esperar | O n8n monta `fontes` com os ids de `atend_buscar` (inteiros). Na 2b, registrar antes de enviar ou validar no fluxo. |
| 7 | T2 | `fontes` fica visível a `authenticated` | pode esperar | São só ids de trechos, sem PII. |
| 8 | T2 | As travas são "macias" (contagem antes do loop) | pode esperar | O excesso é limitado a `p_limite` por chamada concorrente. |
| 9 | T2 | O `pegar` não isola erro por item | pode esperar | Não achei erro determinístico por linha que trave a fila. Vale fazer na 2b, antes do LOGIN. |
| 10 | T2 | Com `resposta_pega_em` nulo, uma `saida`/`ia` descarta as pendências | pode esperar | Só acontece se a 2b registrar mensagem da IA fora do `pegar`. A rede do passo 5 cobre. |
| 11 | T2 | Testes: agrupar não distingue primeira e última; varredura depende de prod quieta; casos sem cobertura | pode esperar | Depois do LOGIN da 2b, rodar 13, 17 e 20 só no Docker local. |
| 12 | T2 | O dedupe de `limite_ia_lead` é por atendimento | pode esperar | Há um atendimento aberto por lead (índice único). |
| 13 | T2 | Token não numérico gera 22P02 | pode esperar | O token vem do próprio `pegar`. |
| 14 | T2 | `for update` redundante | pode esperar | Inofensivo. |
| 15 | T3 | A máscara apaga data ISO, CEP e números longos, e a ingestão recusa esses documentos | pode esperar | Erra para o lado seguro. Documentar para quem montar a base. |
| 16 | T3 | Brechas da máscara (e-mail com espaço ou acento, telefone com `/`) | pode esperar | O que vaza é fragmento (DDD, parte do local-part), não identifica a pessoa. |
| 17 | T3 | Números (não string) no `interesse` não são mascarados | **corrigir antes do merge** | Custo zero na mesma migration do I1. Em `atend_mascarar_jsonb`, `when 'number'` com 8+ dígitos vira `"[número]"`. O `interesse` vem do extrator LLM da 2b, e um telefone numérico iria cru ao LLM. |
| 18 | T3 | `lead_primeiro_nome` fora da máscara | **corrigir antes do merge** | Promovido a Important (I1). |
| 19 | T3 | A checagem de preço é só o `R$` literal | pode esperar | É defesa em profundidade numa base curada pelo dono. A barreira principal da lei "IA nunca cita preço" é o validador da resposta na 2b. Sugestão barata: `~* 'r\s*\$'`. |
| 20 | T3 | HNSW com filtro pode devolver menos que `rag_k` | pode esperar | Com a base pequena o planner faz varredura sequencial. Rever com volume (`hnsw.iterative_scan`). |
| 21 | T3 | `lacuna_registrar` sem lock | pode esperar | Duplicata rara, que o gestor junta. |
| 22 | T3 | `atend_mascarar` em SQL sem definer | já fechado | A T5 recriou como definer. Conferido ao vivo. |
| 23 | T4 | Sem separação de domínio entre `/limpar` e `/upload` (corpo vazio aceito no upload) | pode esperar | Exige capturar um pedido assinado em TLS dentro de 300 s. O efeito é um objeto vazio, que a retenção remove. Sugestão: recusar corpo vazio no upload (1 linha) e, depois, prefixo de domínio na assinatura. |
| 24 | T4 | A ordem 401 antes de 415/413 não é testada diretamente | pode esperar | Lacuna de teste, sem defeito. |
| 25 | T4 | O teste 4 do bucket só procura policy com o nome do bucket | pode esperar | Conferido ao vivo: não há policy de escrita em `atend_`, e a única regra de acesso é a service role. |
| 26 | T4 | A janela de 300 s não é testada no limite exato; teste 9 com `or` | pode esperar | Lacuna de teste. |
| 27 | T4 | O tipo vem só do `content-type`, sem magic bytes | pode esperar | O único cliente é o n8n assinado, e o Storage serve com o tipo declarado. |
| 28 | T4 | A evidência RED/GREEN está resumida | pode esperar | É processo. |
| 29 | T4 | Um órfão cujo `remover` falha volta a cada lote | pode esperar | Benigno. |
| 30 | T5-1 | O gate olha o claim do JWT, não o papel efetivo | pode esperar | Só um superusuário forja. Por PostgREST não há caminho. |
| 31 | T5-2 | Condição e teste de `saida_parada` para um produtor que não existe | pode esperar | Inofensivo. Um comentário basta. |
| 32 | T5-3 | `erros_15min` não conta `ia_falhou` nem `saida_falhou` | pode esperar | Entra no M3 e no M4 da 2b. |
| 33 | T5-4 | O custo por minuto do vigia cresce com o histórico | pode esperar | Hoje são 0 linhas. Um `where a.status in (...)` explícito resolve quando houver volume. |
| 34 | T5-5 | O teste 20 depende do estado global | pode esperar | Mesma regra do item 11: só local depois da 2b. |
| 35 | T6-1 | Docker sem espera limitada | pode esperar | Ferramenta de desenvolvimento. |
| 36 | T6-2 | Plano `1..0` passa verde | pode esperar | Todos os arquivos declaram `plan(N)`. |
| 37 | T6-3 | Zero arquivos dão "todos passaram" | pode esperar | Idem. |
| 38 | T6-4 | Janela curta entre a migration e o seed | pode esperar | O job só dispara às 06:30 UTC. |
| 39 | T6-5 | A mensagem de `ERRO` pode enganar | pode esperar | Só afeta o diagnóstico. |

## Declined to judge

- **A IA continua respondendo ao lead depois do aceite do corretor** (`aceito`, `comprovado`, `cliente_respondeu` na lista do `pegar`). O plano manda assim, e "pausar a IA quando a pessoa assume" é a lacuna 7 da spec, que só o dono decide.
- **Prazo de retenção de conversas, lacunas, resumo e interesse.** É a lacuna 2 da spec, decisão do dono e jurídica.
- **Faixa de preço dita pelo lead indo ao LLM dentro do `interesse`.** A lei "IA nunca cita preço" se cumpre no prompt e no validador da 2b. Está fora desta faixa.
- **Classificador, prompt em 6 blocos, anti-injeção e envio humanizado.** São da 2b.
- **Alerta reserva por e-mail quando o n8n cai.** A 2b depende de provedor.
- **Renderização no n8n de `alerta_gestor` sem `atendimento_id`** (`vigia_*`, `limite_ia_total`). O template fica fora do repositório.
- **`atend_registrar_entrada` gravando em `public.leads`.** É da Fase 1, fora da faixa 8818d7b..78f2a7b.
- **Dimensão 1536 amarrada a um modelo de embedding.** A escolha do provedor é a lacuna 3 da spec.
- **Resolver lacuna, link assinado do print e botão de `ia_pausada`.** São da Fase 3.
- **Ajuste fino de desempenho com volume** (parâmetros do HNSW, índice em `parametros->>'tipo'`). Não há volume hoje, e o plano não pede.
- **Deploy vivo da Edge Function igual ao repositório.** Conferido pelo revisor da T4. Não repeti.

## Recommendations

1. **Antes do merge:** uma migration nova, por exemplo `atend_contexto_nome_mascarado`, que:
   - recria `atend_contexto` com o nome mascarado ou nulo (I1);
   - recria `atend_mascarar_jsonb` mascarando número com 8+ dígitos (item 17);
   - vem com asserções novas no teste 18 (ou num 21), rodadas primeiro no Docker local e depois na produção.
2. **Antes do merge (barato e recomendado):** acrescentar `[functions.atend-prints] verify_jwt = false` ao `supabase/config.toml` (M2).
3. **Antes de fechar o contrato da 2b:** decidir o token monotônico (M1). O n8n tem de repassar o token sempre, como já diz a nota do ledger.
4. **Na 2b:**
   - sinais de falha HTTP (n8n e limpeza), `ia_falhou` e `limite_ia_lead` no vigia, com aviso a quem tem o lead (M3 e M4);
   - checagem local de `ts` no edge (M5);
   - papel separado para a ingestão (M6);
   - validador de preço na resposta.
5. **Depois do LOGIN do `n8n_atend`:** os testes 13, 17 e 20 passam a rodar só na bateria local, porque supõem produção quieta.

## Assessment

**Ready to merge? With fixes.**

O plano 2a está completo e bem feito: grants, definer, RLS, HMAC dentro do banco, posse com token, travas de gasto, retenção com órfãos e uma bateria local verde. Não há nada Critical.

O único bloqueio é o I1. O contexto que a 2b vai mandar ao LLM ainda pode levar e-mail ou telefone pelo `lead_primeiro_nome`, e isso fere um requisito explícito do plano e a lei do dono sobre PII. A correção é uma migration pequena com teste, e junto dela vale mascarar os números do `interesse` (item 17). O M2 (2 linhas no `config.toml`) é recomendado no mesmo pacote. O resto pode esperar a 2b.

**Contagem:** Critical 0, Important 1, Minor 7.


---

# Re-revisão da onda de conserto (78f2a7b..d09c361)

# Re-revisão da onda de conserto da revisão final (plano 2a)

Base 78f2a7b, head d09c361. Revisão só de leitura. Conferi o diff, os corpos anteriores das funções nas migrations (`20261210215450`, `20261211020506`, `20261211022249`, `20261211143158`) e o catálogo da produção (`cnsmmwbqfbaimwexmtkx`, só SELECT). Não rodei a bateria. Os números de linha da migration são do arquivo `supabase/migrations/20261211170741_atend_revisao_final.sql`.

## Finding Verdicts

**1. I1, `lead_primeiro_nome` sem máscara: ADDRESSED.**
- `20261211170741_atend_revisao_final.sql:68-70`: o primeiro termo passa por `case when t.n !~ '[0-9@]' and public.atend_mascarar(t.n) = t.n then t.n end`.
- Nome sem termo (`null`), lead inexistente (subselect vazio) e nome com dígito ou `@` dão nulo. Um telefone com espaços (`11 98765-4321`) também sai nulo, porque o primeiro termo `11` tem dígito.
- Testes: `17_atend_conversa.test.sql:418-426` cobre `ana@x.com Silva`, `11987654321` e `(11)98765-4321 Ana`. Cada um confere nulo, termo cru ausente e JSON sem `\d{8,}|@`. O caso `Bia` continua coberto pela asserção antiga.
- O resto do corpo é idêntico ao de `20261211022249_atend_rag.sql:174-202`. Comparei linha a linha.

**2. Item 17 da T3, número JSON em `atend_mascarar_jsonb`: ADDRESSED.**
- `20261211170741_atend_revisao_final.sql:31-32`: novo ramo `when 'number'`. Conta os dígitos de `p #>> '{}'` depois de tirar sinal, ponto e expoente. Com 8 ou mais, devolve `"[número]"`.
- Mantém `immutable`, `security definer`, `search_path = ''`. Sem duplicar a versão de `20261211143158_atend_vigia.sql:142-155`.
- Vale em qualquer nível, porque a recursão passa pelo ramo novo.
- Teste: `18_atend_rag.test.sql:464-471` cobre 8 e 7 dígitos, decimal dentro de array, negativo e booleano.
- `atend_contexto` já aplica a função ao `interesse` (`:62`), então o conserto chega ao LLM.

**3. M2, `[functions.atend-prints]` no `config.toml`: ADDRESSED.**
- `supabase/config.toml:418-420`: bloco com `verify_jwt = false`.
- O nome bate com `supabase/functions/atend-prints`. Não há outro bloco `[functions.*]` duplicado.
- A tabela vem depois de `[experimental.pgdelta]`, e o TOML é válido.

**4. M1, token de posse que repete (ABA): ADDRESSED.**
- Coluna `resposta_token bigint not null default 0` (`:15`). Só o `pegar` a altera, e só soma 1 (`:157`). O `token` devolvido é `resposta_token + 1` (`:162`), igual ao valor gravado.
- O `registrar` compara com `resposta_token` (`:185` e `:222-231`) e lê a linha com `for update`, na mesma transação do `pegar`.
- Pergunta do enunciado, o token nunca se repete entre posses do mesmo atendimento? Sim:
  - Nenhum ramo zera `resposta_token`. O ramo `limite_ia_lead` e o ramo `ia_falhou` do `pegar` zeram só `resposta_tentativas`. O `registrar` também zera só `resposta_tentativas`.
  - Depois de `ia_falhou`, a nova pegada soma +1 e entrega `n+1`. O token `n` antigo, se chegar, cai em divergência ou em `tentativas = 0`, e vira `resposta_atrasada`.
  - A linha é travada por `for update of a skip locked` no `pegar`. Duas posses simultâneas da mesma linha não existem.
- Teste do cenário ABA em `17_atend_conversa.test.sql:370-395` (`at9`): token 2 na posse 2, token 1 antigo não libera, evento com `token_atual`, token 2 libera.

## New Breakage in the Fix Diff

**Nenhum Critical ou Important.**

- **Minor, `20261211170741_atend_revisao_final.sql:15-17`, janela de transição única.** O backfill só copia `resposta_tentativas` para linhas com posse aberta. Uma linha com posse já liberada antes da migration fica com `resposta_token = 0`. O próximo `pegar` entrega o token 1, que pode coincidir com um token 1 antigo ainda em voo, de antes da migration. Na produção há 0 atendimentos, então o efeito é nulo. Só valeria se a migration rodasse num banco com tráfego. Aceitável.
- **Minor, `17_atend_conversa.test.sql`, lacuna de teste.** Não há asserção de que o token continua crescendo depois de `ia_falhou` (nova pegada com token `n+1`). Pelo código está correto (ver o veredito 4), mas o caso que o enunciado destaca não tem teste próprio.

### Concerns do implementador
1. **Três asserções antigas ajustadas: aceitável.** Os três ajustes descrevem exatamente o que o M1 e o item 17 mandam trocar:
   - token da 3ª posse do `at2`, de 1 para 3 (`17:336`);
   - chave do evento do `at8` (`17:361`);
   - `n: 12345678901` cru para `"[número]"` (`18:464-468`).
   Nomes mantidos e descrições ajustadas. Nenhuma asserção foi enfraquecida, e os testes 15 e 20 seguem sem alteração.
2. **`resposta_atrasada` com `token_atual` no lugar de `tentativa_atual`: aceitável.** Nada no repositório lê a chave (grep em todo o projeto: só migrations e relatórios). O dedupe de 15 minutos de `atend_evento_unico` não muda. Fica a nota para a 2b: contrato novo, token = `resposta_token`. O plano ainda diz `resposta_tentativas`.
3. **Token só vale com a posse aberta (`resposta_tentativas > 0`): aceitável, e correto.** Reproduz o comportamento antigo. No esquema antigo, `token <> tentativas` já dava divergência quando `tentativas = 0`. Sem a condição, uma resposta repetida com o token atual, depois de `ia_falhou`, reabriria `responder_apos`. Um token atual com posse vencida, mas ainda não retomada (`tentativas > 0`), continua liberando. É o comportamento anterior e o desejado.
4. **A máscara anula nome com dígito: aceitável.** O custo é a IA não cumprimentar pelo nome (raro). Em troca, fecha o vazamento de telefone com espaços, que a máscara por si só não pegaria no primeiro termo.

### Migration
- Todas as 4 funções seguem `security definer` com `search_path = ''`. Os `revoke ... from public, anon, authenticated` e os `grant` foram reafirmados iguais aos de antes (`:50-51`, `:77-78`, `:164-165`, `:253-254`).
- Os corpos de `pegar` e `registrar` são idênticos aos anteriores (`20261210215450:170-250` e `20261211020506:8-72`), exceto pelas mudanças do M1: `int` para `bigint` no token, `resposta_token` na leitura e no `update`, e a chave do evento.
- Produção conferida por SELECT:
  - as 4 funções são `prosecdef = true` com `search_path=""`;
  - as ACLs são `postgres + service_role + n8n_atend` nas 3 do n8n e `postgres + service_role` em `atend_mascarar_jsonb`, sem `anon`, `authenticated` ou `PUBLIC`;
  - a coluna é `bigint NOT NULL default 0`;
  - a versão `20261211170741` está gravada em `schema_migrations`.
- Só objetos `atend_` (uma coluna em `atend_atendimentos` e 4 funções `atend_*`). Nada do Radar.
- Coluna nova segura: `add column if not exists ... not null default 0` é rápido (default constante). O `update` herda `resposta_tentativas` só onde há posse aberta, o que dá um valor coerente ao atendimento em andamento. Na produção são 0 linhas.

## Out-of-Scope Observations

- `atend_contexto` continua mandando `corretor_primeiro_nome` sem máscara (`:66`). A origem é `atend_corretores.nome`, cadastro interno do gestor, não texto livre do lead. Risco baixo. Só registro.
- Já registrado pelo implementador e confirmado: o plano (`docs/superpowers/plans/2026-12-10-ia-leads-02a-conversa-rag-banco.md:126`) ainda descreve `token = resposta_tentativas`. `atend_registrar_entrada` usa o primeiro nome cru em `atend_saida.parametros`, mas isso vai para o WhatsApp, não para o LLM.
- M3 e M4 da `final-review.md` seguem abertos, como previsto (fora desta onda).

## Verdict

**APPROVED.** Os 4 achados estão ADDRESSED, sem Critical nem Important novo. Só dois Minor, sem ação necessária antes do merge: a janela de transição única (sem efeito com 0 atendimentos) e a falta de um teste do token depois de `ia_falhou`. Os 4 concerns do implementador são aceitáveis. A migration mantém `security definer`, `search_path = ''` e os grants, é só `atend_`, e a coluna foi adicionada de forma segura.


---

# Rulings do controlador (ledger do plano 2a)

- Ruling A: cada tarefa cria as colunas de atend_config que usa — T2: agrupar_s, resposta_posse_s, resposta_max_tentativas, ia_max_chars, ia_max_respostas_dia_telefone, ia_max_respostas_dia; T3: rag_k, rag_nota_min, lacuna_mesma_min — evita migration órfã — custo se errado: nenhum.
- Ruling B: T2 recria atend_pedir_distribuicao a partir do corpo vivo mudando SÓ a lista branca (acrescenta 'ia_falhou','limite_ia'); o teste da T2 confere evento distribuicao_pedida com o motivo e distribuir_em não nulo (não o status) — a função da Fase 1 agenda e a varredura distribui — custo se errado: nenhum.
- Ruling C: T2 acrescenta atend_atendimentos.resposta_pega_em timestamptz (gravado no pegar). Mensagem do lead faz responder_apos = greatest(responder_apos, now()+agrupar_s) (não encurta a posse). Resposta saida/ia: se há mensagem do lead com criado_em > resposta_pega_em → responder_apos = max(criado_em dessas) + agrupar_s; senão null; em ambos zera resposta_tentativas — senão um 2º worker pegaria a conversa no meio de uma resposta — custo se errado: até agrupar_s de atraso extra.
- Ruling D: atend_auditoria_linhas() devolve conjunto vazio para JWT authenticated que não é gestor; conjunto completo para gestor, service_role e sessão sem JWT (pg_cron); grant a authenticated e service_role; teste cobre os 3 casos — mantém a regra "auditoria só gestor" da Fase 1 — custo se errado: nenhum.
- Ruling E: vigia conta saida_parada mas só enfileira vigia_saida_parada se não houver alerta_gestor de saida_parada (da varredura) dentro de alerta_repetido_s — sem alerta duplicado — custo se errado: nenhum.
- Task 2: Ruling I2 (token não conferido, plan-defect) — atend_registrar_mensagem aceita p->>'token' opcional (int); em saida/ia, se token presente e <> resposta_tentativas atual: grava a mensagem (já foi enviada) mas NÃO mexe em resposta_tentativas/responder_apos/resposta_pega_em e grava evento resposta_atrasada (via atend_evento_unico); token ausente = comportamento atual — evita que worker atrasado apague a posse de outro — custo se errado: nenhum (campo opcional).
- Task 2: Ruling I3 (contexto sem máscara no texto livre, plan-defect de sequência) — Tarefa 3 recria atend_contexto aplicando atend_mascarar a texto, resumo_ia e valores de interesse, com teste '11 98765-4321' e 'a@b.com' — mascarar só existe na T3 — custo se errado: nenhum.
- Ruling: o PNG de teste (atend-comprovacoes/2026/12/49d94757-….png, 67 bytes, em branco, sem dado pessoal) fica no bucket; o dono pode apagar pelo painel do Supabase. Nada de delete direto em storage.objects (deixaria órfão no S3) nem policy temporária — custo se errado: 67 bytes.
- Ruling: o teste 15 (Fase 1) quebrou com T2/T3 (lista de funções do n8n_atend cresceu; atend_mascarar/_jsonb não são security definer). A Tarefa 5 já mexe no 15 → ela recria atend_mascarar e atend_mascarar_jsonb como security definer set search_path='' (cumpre as Global Constraints, minor 8 da T3) e atualiza a lista branca do n8n_atend no 15 com as funções concedidas nas T2/T3 (atend_conversa_pegar, atend_contexto, atend_buscar, atend_lacuna_registrar, atend_conhecimento_salvar) — custo se errado: nenhum.
- Task 4: Ruling I2 — atend_prints_vencidos passa a incluir também objetos de storage.objects do bucket atend-comprovacoes com created_at < now() - retencao_prints_dias e sem linha em atend_comprovacoes (storage_path); marcar_apagados ignora caminhos sem linha — retenção LGPD tem de cobrir o print que nunca foi registrado (o PNG de teste some sozinho em 90 dias) — custo se errado: nenhum.
- Ruling: a varredura (passo 8) só grava evento de saida_parada, não manda alerta_gestor; então o vigia é o único que avisa o gestor de saída parada, e isso fica — o espírito do Ruling E (não avisar em dobro) se mantém — custo se errado: aviso duplicado se a varredura um dia passar a alertar também.
- Ruling: os testes 13 e 18 não rodaram em produção (a confirmação do execute_sql expirou duas vezes, dono ausente); passam a ser verificados na bateria local 01–20 da Tarefa 6, que não toca produção — custo se errado: uma regressão em 13/18 só aparece na Tarefa 6, antes da revisão final.
- Ruling: o teste 08 é consertado dentro da Tarefa 6, comparando com a lista explícita das 13 tabelas — a bateria local é entrega desta tarefa e precisa sair verde — custo se errado: um commit de teste a mais nesta tarefa.
- Ruling: aceitos o CLI fixado em supabase@2.122.1 (o 3.x gera config.jsonc), o seed que pausa todos os pg_cron locais (evita POST real para a produção) e o major_version 17 não conferido.
- Ruling: a onda única de conserto leva I1 + T3#17 + M2 (verify_jwt=false no config.toml) + M1 (token de posse monotônico) — o M1 entra agora porque o contrato do n8n na 2b depende do token e consertar depois mudaria esse contrato — custo se errado: uma migration a mais nesta onda.
- Ruling: os outros 36 Minor adiados e os Minor novos M3–M7 ficam para depois, conforme a triagem da final-review.md — custo se errado: retrabalho pequeno na 2b.
