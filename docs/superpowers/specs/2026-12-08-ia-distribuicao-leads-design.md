# IA de atendimento e distribuição de leads — desenho

Data: 08/12/2026 · Fonte do escopo: `Escopo_IA_Sistema_Espontone.pdf` (Área de Trabalho do dono, 5 páginas) · Status: rascunho para aprovação.

Legenda: **[Dono]** = decidido pelo dono nesta conversa ou no PDF. **[Minha decisão]** = escolha minha, que o dono pode corrigir. **[Construtor]** = fica para quem implementar.

## 1. Intenção e porquê

A Espontone recebe leads de anúncios (Meta, Google), do site/LP e do WhatsApp. Hoje o lead do formulário vai para o painel Radar e o do botão de WhatsApp cai direto num número humano. Ninguém garante que alguém respondeu, quem respondeu ou em quanto tempo.

A regra central do PDF: **nenhum lead esquecido, sem dono ou sem tentativa efetiva de contato.** O princípio: "a IA recebe, organiza, distribui e cobra; o sistema registra; o gestor acompanha e atua nas exceções."

Dados do Radar (08/12, últimos 30 dias): 20 leads de formulário contra 216 cliques no botão de WhatsApp. O WhatsApp é a porta principal e hoje não deixa rastro.

## 2. Objetivos, não-objetivos e anti-objetivos

**Objetivos**
1. Todo lead que entra vira um **atendimento** registrado, com origem, campanha e data/hora.
2. A IA conversa de forma natural e coleta o que der: imóvel, região, dormitórios, faixa de investimento, objetivo (morar/investir). Nunca força resposta. Se o cliente pedir uma pessoa, a distribuição começa na hora.
3. A roleta oferece o lead a **um corretor por vez**:
   - 30 s para aceitar;
   - trava para que só um corretor pegue o lead;
   - a ordem continua de onde parou no ciclo anterior.
4. Quem aceita tem 60 s para mandar o print do primeiro contato pelo WhatsApp. A IA confere o print. Os casos duvidosos vão para o gestor.
5. Toda falha vira **ocorrência** registrada. Lead sem aceite ou sem comprovação volta para a fila prioritária, e o gestor/plantão recebe alerta.
6. Histórico único por lead e painéis de gestor e de corretor.

**Não-objetivos (agora)**
- A IA negociar preço, prazo ou condição. Isso é sempre humano.
- Follow-up automático com o lead (recontato depois de dias). O PDF não pede, e as regras da casa exigem aprovação para enviar mensagens a clientes.
- Integração com RD Station CRM: **[Dono]** o histórico fica só no Supabase.
- Lead scoring por comportamento.

**Anti-objetivos (falhou mesmo "funcionando")**
- Um lead ficar parado sem dono e sem alerta, por qualquer motivo, inclusive o n8n fora do ar.
- A IA informar preço, disponibilidade de unidade ou prazo sem documento oficial datado.
- Um corretor ser punido por erro da IA sem revisão humana.
- Prints com dados de clientes acessíveis a quem não deve, ou guardados para sempre.
- A IA dizer que transferiu, distribuiu ou registrou algo que o banco não registrou.
- O número novo ser bloqueado pela Meta por uso fora das regras.

## 3. Restrições

- **[Dono]** Usa n8n para a automação e RAG. Acesso ao n8n o dono passa depois do plano.
- **[Dono]** Mesmo projeto Supabase do painel Radar (`cnsmmwbqfbaimwexmtkx`, sa-east-1, Postgres 17).
- **[Dono]** Número de WhatsApp **novo e dedicado** na API oficial (WhatsApp Cloud API da Meta), **via 360dialog** (BSP já usado pelo dono no Vitallmente; decisão de 10/12). O número atual continua humano.
- **[Dono]** Histórico do lead **só no Supabase**. Desligar o envio do formulário para o RD Station CRM (`submit-lead`, secret `RD_CRM_TOKEN`) faz parte da entrega e passa pelo OK do dono.
- **Regra das 24 h da Meta.** Mensagem livre só até 24 h depois da última mensagem da pessoa. Fora disso, só **modelo aprovado** (template). Os convites aos corretores, a abertura para leads de formulário e os alertas ao gestor precisam de template aprovado. O clique num botão de resposta rápida abre a janela de 24 h com aquele corretor.
- **Regras da casa (Meu-Cerebro):**
  - sem fonte, a IA diz "não sei";
  - nada irreversível sem humano;
  - segredos fora de prompts, logs e prints;
  - mapa de dados pessoais e revisão LGPD antes de publicar;
  - começar em número de teste com revisão humana e medir erro e transferência antes de abrir;
  - teto de gasto;
  - nunca subir modelo pronto com dados ou credenciais da comunidade.
- **Regras do projeto:**
  - Produção (`master` → Hostgator) só com OK do dono para a mudança específica.
  - Sem preço no site.
  - Sem "Landscape" em anúncios, campanhas ou UTMs.
  - Sem dado pessoal em eventos ou URLs.
  - Senhas e tokens reais são digitados pelo dono. Eu faço a ligação.
- **Banco hoje:**
  - `pg_cron` 1.6.4 instalado; `vector`, `pg_net` e `pgmq` disponíveis, mas não instalados.
  - Storage vazio.
  - `profiles` só tem o papel `admin`.
  - `leads` tem chave única `(env, phone_e164)`.

## 4. Abordagens consideradas

| | Como | Troca | |
|---|---|---|---|
| **A. Banco controla prazos** | O n8n cuida da conversa (WhatsApp, IA, RAG, leitura de print, envios). O Supabase guarda o estado, faz o aceite atômico e varre os prazos vencidos com `pg_cron` a cada poucos segundos. Para mandar mensagens, chama o n8n via `pg_net`. | Nenhum prazo se perde se o n8n cair. Mais trabalho no banco. | **[Dono] escolhida** |
| B. Tudo no n8n | Espera de 30/60 s dentro do fluxo (nó Wait) e trava em Redis, como nos modelos `agente-vendas` do cérebro. | Mais rápido de montar. Reinício do n8n apaga a espera e o lead fica sem dono. Exige mais um Redis. | descartada |
| C. Só Supabase (Edge Functions) | O padrão dos cursos de vibecoding, sem n8n. | O dono pediu n8n, e n8n é mais fácil de ele mesmo ajustar. | descartada |

## 5. Arquitetura (abordagem A)

```
 Lead (WhatsApp)  ─┐                              ┌─> Corretores (WhatsApp, template c/ botões)
 Site/LP (form)   ─┼─> n8n (conversa, IA, RAG,  ──┤
 Meta/Google forms─┘    visão, envio WhatsApp)     └─> Gestor/plantão (alerta)
                          │   ▲
          RPCs do banco   │   │  pg_net → webhook "processar saída" (com segredo)
                          ▼   │
                 Supabase (cnsmmwbqfbaimwexmtkx)
                 - estado: atendimentos, convites, comprovações, ocorrências, mensagens
                 - regras: aceitar_convite (atômico), convidar_próximo, varrer_prazos (pg_cron)
                 - saída (outbox) de mensagens
                 - conhecimento (pgvector) · Storage privado de prints
                          │
                 Painel /painel (React, Hostgator): papéis admin · gestor · corretor
```

**Quem faz o quê**
- **Banco.** Única fonte da verdade sobre:
  - quem é dono do lead;
  - qual convite está aberto;
  - o que venceu;
  - quais ocorrências existem.

  Toda decisão de distribuição é uma função SQL `security definer`, idempotente. A IA nunca decide a distribuição; só aciona funções.
- **n8n.** Faz a entrada e a saída. Recebe o webhook do WhatsApp, normaliza e ignora repetidos (pelo `wa_message_id`). Roda a IA com o RAG, lê o print, chama as funções do banco e envia as mensagens da tabela de saída.
- **Varredura de prazos.** **[Minha decisão]** Um `pg_cron` a cada 5 s (`'5 seconds'`) roda `atend_varrer_prazos()`. O prazo vale no momento do clique: a função de aceite recusa o clique se `now() > vence_em`. A varredura só move o lead para o próximo, com no máximo cerca de 5 s de atraso.
- **Saída de mensagens (outbox).** Cada mensagem que o sistema precisa mandar vira uma linha em `atend_saida`. Um gatilho dispara `pg_net` para o webhook do n8n. O n8n envia e marca como enviada. Se o n8n estiver fora, as linhas ficam pendentes. A varredura reenvia o aviso e, depois de **[Minha decisão]** 2 minutos sem envio, gera um alerta ao gestor por um caminho que não depende do n8n (e-mail via Edge Function — **[Construtor]** escolhe o provedor).

## 6. Modelo de dados

**[Minha decisão]**
- Tabelas novas em `public`, com prefixo `atend_`, seguindo o padrão do Radar.
- RLS ligada em todas.
- O lead continua sendo `public.leads` (deduplicação por telefone). Um lead pode ter vários **atendimentos**, um por entrada.

| Tabela | Para quê | Campos principais |
|---|---|---|
| `atend_corretores` | equipe da roleta | nome, `whatsapp_e164` (único), `user_id` (login no painel), ativo, ordem, disponibilidade (dias/horários), plantão |
| `atend_config` | regras ajustáveis | prazo de aceite (30 s), prazo de comprovação (60 s), ciclos antes da fila prioritária (1), horário de operação, dias de retorno ao mesmo corretor (30), retenção de prints (90 dias) |
| `atend_roleta` | ponteiro da roleta | último corretor chamado (linha única, atualizada com trava). **[Dono]** Por enquanto, uma roleta só para todos os empreendimentos. Roleta por empreendimento fica para depois, sem preparar nada agora. |
| `atend_atendimentos` | um por entrada de lead | `lead_id`, env, origem (whatsapp/form/meta/google), campanha/UTM/gclid, código do site, empreendimento, interesse (jsonb: imóvel, região, dormitórios, faixa, objetivo), resumo da IA, pediu humano, **status**, prioritário, `corretor_id` dono, carimbos (entrada, distribuição iniciada, aceito, contato comprovado, cliente respondeu, atendimento concluído) |
| `atend_convites` | cada oferta a um corretor | atendimento, corretor, ciclo, enviado_em, `vence_em`, respondido_em, resultado (aceitou/recusou/expirou), id da mensagem. **Índice único parcial: só um convite aberto por atendimento.** |
| `atend_comprovacoes` | prints | atendimento, corretor, pedida_em, `vence_em`, recebida_em, caminho no Storage, descrição da IA (jsonb), resultado automático (válido/duvidoso/inválido), decisão humana, quem decidiu, quando |
| `atend_ocorrencias` | falhas | tipo (não aceitou / recusou / não confirmou / comprovação inválida / falha de atendimento), corretor, atendimento, quando, prazo, tempo de resposta, comprovação, **status** (registrada / pendente de revisão / confirmada / descartada), revisor, observação |
| `atend_mensagens` | histórico de conversa | atendimento/lead, direção, autor (lead/IA/corretor/sistema), tipo, texto, mídia, `wa_message_id` (único → descarta repetidos) |
| `atend_eventos` | linha do tempo e auditoria | atendimento, tipo do evento, ator, dados, quando. Escrito pelas funções, nunca pelo front. |
| `atend_saida` | mensagens a enviar | destino, template ou texto, parâmetros, estado (pendente/enviada/falhou), tentativas, erro |
| `atend_conhecimento` + `atend_trechos` | base do RAG | documento (título, fonte, data, validade, responsável), trechos com `vector(1536)` e metadados |
| `atend_lacunas` | perguntas sem resposta | pergunta, atendimento, contagem, estado (aberta/resolvida), resposta |

**Papéis:**
- `profiles.role` passa a aceitar `admin`, `gestor` e `corretor`, e ganha `corretor_id`.
- A RLS do corretor só mostra os atendimentos em que ele é dono ou foi convidado, e as próprias ocorrências.
- O gestor vê tudo da operação.
- O admin vê tudo, inclusive o Radar.

**Acesso do n8n:** **[Minha decisão]** o n8n conecta com um papel Postgres próprio (`n8n_atend`) que só pode executar as funções `atend_*` e ler o conhecimento. Ele não usa a `service_role` geral do projeto. O dono digita a senha na credencial do n8n.

O upload do print para o Storage passa por uma Edge Function `atend-upload`, protegida por segredo, porque o papel Postgres não grava no Storage.

## 7. Máquina de estados do atendimento

```
novo → em_conversa → distribuindo → aceito → comprovado → cliente_respondeu → concluido
                         │   ▲          │
                         ▼   │          └─(sem print/print inválido)→ prioritario
                     prioritario ───────────────(gestor/plantão assume ou volta à roleta)
```

**Status separados** **[Dono]** (o PDF pede):
- "tentativa comprovada" (`comprovado`);
- "cliente respondeu";
- "atendimento concluído".

Os dois últimos são marcados pelo corretor no painel.

## 8. Fluxos

### 8.1 Entrada
1. **WhatsApp no número novo.**
   - Os botões do site passam a abrir o número novo. Continuam mandando "Código do site: XXXXXX" (6 primeiros hex da sessão do Radar), o que liga a conversa à sessão, à campanha e ao gclid.
   - O n8n chama `atend_registrar_entrada` com telefone, origem e código. Isso deduplica pelo telefone em `leads` e cria o atendimento.
2. **Formulário do site.**
   - O `submit-lead` grava como hoje e também chama `atend_registrar_entrada` (origem `form`).
   - A IA abre a conversa com um **template aprovado** ("Oi {nome}, aqui é a assistente da Espontone…").
3. **Formulários do Meta Lead Ads e do Google Ads.** Webhooks no n8n, com o mesmo registro e a mesma abertura por template. **[Minha decisão]** fica para a fase 5.
4. **Lead que volta.** **[Minha decisão]**, prazos configuráveis:
   - **Nova entrada** = mensagem ou formulário de um telefone sem atendimento aberto.
   - **Fechamento automático:** um atendimento fecha sozinho (`encerrado_auto`) após 30 dias sem nenhuma atividade (mensagem, marcação do corretor ou ação do gestor).
   - **Volta ao mesmo corretor:** se o telefone teve um atendimento com dono cuja **última atividade** foi há 30 dias ou menos, a nova entrada não passa pela roleta. O mesmo corretor é avisado e o lead é informado de que ele vai falar com ele.
   - Passado esse prazo, entra na roleta normalmente, e o histórico anterior aparece no resumo.

### 8.2 Conversa com a IA (n8n)
- **Reaproveitado de `agente-vendas-v2.1/v3.1`:**
  - descarte de repetidos;
  - agrupamento de mensagens picadas (≈8 s);
  - indicador "digitando";
  - resposta em parágrafos;
  - transcrição de áudio;
  - memória em Postgres (últimas ~20 mensagens);
  - busca no RAG como ferramenta;
  - ferramenta de atualizar dados do lead.
- **Reescrito:**
  - o prompt de "Descoberta", que hoje força todas as perguntas, passa a coletar só o que surgir naturalmente;
  - **sem** Chatwoot;
  - **sem** Redis;
  - o envio é sempre pela Cloud API oficial, através da 360dialog (decisão do dono, 10/12).
- **Pedido de humano:** um classificador simples roda **antes** do agrupamento. Se a pessoa pede atendente ou corretor, a distribuição começa na hora, sem esperar a IA.
- **Quando distribuir.** **[Minha decisão]**, ajustável em `atend_config`:
  1. Pediu humano: na hora.
  2. A IA já tem pelo menos objetivo ou tipo de imóvel e a conversa chegou a um fim natural: na hora.
  3. O lead parou de responder há 10 min depois de ter respondido ao menos uma vez: distribui com o que tem.
  4. Lead de formulário que não respondeu à abertura em 15 min: distribui marcado como "não respondeu à IA".
- **Fora do horário de operação:** a IA segue conversando. A distribuição fica agendada para a abertura do plantão, e o lead é avisado do horário. **[Minha decisão]** O horário padrão vem do dono.
- **Regras da IA:**
  - toda informação sobre o empreendimento sai do RAG;
  - sem trecho encontrado, a IA diz que não sabe e registra uma lacuna;
  - nunca fala preço, disponibilidade de unidade, prazo ou condição: diz que o corretor informa;
  - não finge ser uma pessoa; se apresenta como assistente virtual da Espontone;
  - bloco anti-injeção no prompt.
- **Depois que o lead tem dono:** se o lead continuar escrevendo no número da IA, ela responde só dúvidas da base, lembra que o corretor {nome} vai falar com ele e repassa um resumo da nova mensagem ao corretor. **[Minha decisão]**

### 8.3 Distribuição (banco)
1. `atend_iniciar_distribuicao(atendimento)` muda o status para `distribuindo` e chama `atend_convidar_proximo`.
2. `atend_convidar_proximo` faz isto:
   - trava `atend_roleta`;
   - escolhe o próximo corretor ativo e disponível agora, depois do ponteiro, que ainda não foi convidado neste ciclo;
   - cria o convite com `vence_em = now() + 30 s`;
   - coloca na saída o template **convite_corretor**: região, tipo, objetivo e origem, **sem** nome nem telefone do lead, com os botões [ACEITAR LEAD] e [RECUSAR] (payload = id do convite).
3. **Clique** (n8n → `atend_aceitar_convite(convite, telefone do corretor, resposta, wa_message_id)`):
   - É um `UPDATE … WHERE id = $1 AND respondido_em IS NULL AND now() <= vence_em AND corretor = $2 RETURNING`, e o dono do atendimento só é gravado se ainda for nulo.
   - Retorna um de: `aceito`, `recusado`, `expirou`, `ja_respondido` ou `nao_e_seu`. O n8n responde ao corretor de acordo ("o prazo de 30 s passou, o lead seguiu para o próximo").
4. **Aceito:**
   - o corretor recebe na hora (a janela de 24 h foi aberta pelo clique) nome, telefone, link `wa.me` e resumo;
   - recebe também o pedido: "Mande em até 60 s o print do seu primeiro contato com o cliente";
   - é criada a comprovação com `vence_em = now() + 60 s`.
5. **Recusado:** ocorrência `recusou` (registrada) e convite ao próximo.
6. **Varredura:** convite vencido sem resposta gera a ocorrência `nao_aceitou` (registrada) e convite ao próximo.
7. **Ciclo completo sem aceite:**
   - o atendimento vira `prioritario`;
   - o gestor e o plantão recebem alerta (template **alerta_gestor**);
   - um novo ciclo começa depois do último chamado, até alguém aceitar ou o gestor assumir pelo painel.

   **Ciclos seguintes.** **[Minha decisão]**, tudo ajustável em `atend_config`:
   - pausa de 5 min entre ciclos;
   - no máximo 3 ciclos; depois disso, só o gestor resolve, com um alerta a cada 15 min enquanto ninguém agir;
   - a partir do ciclo 2, o convite não aceito gera `nao_aceitou` marcado `fila_prioritaria` (aparece no perfil do corretor, mas separado das ocorrências do 1º ciclo);
   - fora do horário de operação, não sai convite nem nasce ocorrência.
8. **Elegibilidade.** **[Minha decisão]** Fica fora da vez, sem gerar ocorrência, o corretor que:
   - já tem um convite aberto; ou
   - tem comprovação pendente de outro lead; ou
   - está fora do seu horário.
9. **Ponteiro:** avança a cada convite. O próximo lead começa depois do último corretor chamado. **[Dono]**

### 8.4 Comprovação (print)
1. O corretor manda uma imagem para o número da IA. O n8n reconhece o remetente como corretor (pelo telefone) e liga a imagem à comprovação aberta dele.
2. A imagem vai para o bucket **privado** `atend-comprovacoes`.
3. O modelo de visão recebe a imagem e os dados esperados (nome e últimos 4 dígitos do telefone do lead). Ele **descreve, não conclui**. Responde em JSON:
   - é print de conversa do WhatsApp?
   - nome ou número visível no topo;
   - última mensagem enviada pelo dono do aparelho (balão à direita), com hora;
   - texto legível?
4. **Regra no banco:**
   - **válido** se todos os itens batem e o nome ou número confere;
   - **inválido** se claramente não é print de conversa;
   - **duvidoso** em qualquer outro caso.
5. **Válido:** status `comprovado` e registro no histórico.
6. **Duvidoso:** vai para a fila de revisão do gestor no painel. O atendimento segue com o corretor enquanto isso.
7. **Inválido:** ocorrência `comprovacao_invalida` com status **pendente de revisão**. O corretor é avisado e pode mandar outro print dentro do prazo.
8. **Prazo de 60 s vencido sem NENHUMA imagem recebida:**
   - ocorrência `nao_confirmou` (registrada);
   - alerta ao gestor;
   - atendimento `prioritario` e redistribuição;
   - o próximo corretor recebe o aviso "este cliente pode já ter sido contatado por {corretor anterior}".
9. **Prazo vencido, mas chegou imagem que a IA julgou inválida ou duvidosa.** **[Minha decisão]**, para que erro da IA não tire o lead de quem já falou com o cliente:
   - o lead **fica** com o corretor;
   - nenhuma ocorrência por prazo é criada;
   - vai para a revisão do gestor.

   Se o gestor rejeitar o print, ele decide pelo painel se registra `comprovacao_invalida` e se redistribui (a redistribuição segue o passo 8).

**Regra de justiça. [Minha decisão]**
- Ocorrências **por prazo** (não aceitou, recusou, não confirmou) são fatos com carimbo de hora e valem na hora.
- Ocorrências **por julgamento da IA** (comprovação inválida) só valem depois que o gestor confirma.
- A "falha de atendimento" é registrada pelo gestor.

### 8.5 Gestor
- **KPIs:** recebidos, distribuídos, aceitos, sem aceite, comprovados, sem comprovação, redistribuídos; tempo médio de aceite e de primeiro contato.
- **Filtros:** corretor, período, empreendimento, origem, tipo e status de ocorrência.
- **Filas de ação:** prioritários, comprovações duvidosas, ocorrências pendentes de revisão, lacunas de conhecimento.
- **Ações:**
  - assumir ou atribuir um lead;
  - confirmar ou descartar uma ocorrência;
  - registrar falha de atendimento;
  - responder uma lacuna, o que vira documento na base;
  - editar config, ordem e plantão;
  - cadastrar corretor.
- **Perfil individual do corretor:** volumes, tempos e ocorrências.

### 8.6 Corretor
- Meus leads, em andamento, pendências de confirmação, histórico e minhas ocorrências (só leitura, com o motivo).
- Marca "cliente respondeu" e "atendimento concluído".
- Abre o print do próprio atendimento por link assinado de curta duração.

## 9. RAG

- **Base:** só documentos aprovados pelo dono, cada um com fonte, data, validade e responsável. Exemplos: FAQ do empreendimento, localização e distâncias, lazer, plantas e metragens, memorial, horário do decorado/plantão. **Preço e condições ficam fora.** **[Dono: sem preço no site; estendido à IA]**
- **Técnica.** **[Minha decisão]**
  - `vector` (pgvector) no mesmo projeto;
  - embeddings `text-embedding-3-small` (1536 dimensões);
  - trechos de cerca de 300–500 tokens com sobreposição;
  - busca top-k com limiar calibrado por teste (o cérebro registra similaridades reais de 0,34–0,41, então nada de limiar fixo alto).
  - A ingestão é um fluxo do n8n ou uma Edge Function (**[Construtor]**) que substitui o documento quando é reenviado com o mesmo título.
- **Lacunas:** pergunta sem trecho vai para `atend_lacunas`, sem duplicar. A resposta do gestor vira documento.
- **Modelos.** **[Construtor]**, por teste com casos reais antes de produção:
  - conversa: modelo rápido;
  - visão: modelo com boa leitura de imagem.

  Comparar pelo menos dois provedores com um juiz de outra família de modelo, como manda o cérebro (C71).

## 10. Mensagens que precisam de template aprovado pela Meta

| Template | Para | Conteúdo | Botões |
|---|---|---|---|
| `abertura_lead_form` | lead de formulário | apresentação da assistente + pergunta aberta | — |
| `convite_corretor` | corretor | resumo **sem dados pessoais** + "30 s para aceitar" | ACEITAR LEAD / RECUSAR |
| `alerta_gestor` | gestor/plantão | tipo do alerta + link do painel | — |
| `aviso_redistribuicao` | próximo corretor | aviso de possível contato anterior (usado se a janela estiver fechada) | ACEITAR / RECUSAR |
| `aviso_corretor` | corretor dono | "seu cliente {primeiro nome} voltou a escrever / entrou de novo"; uso fora da janela de 24 h | — |

O texto final de cada template é escrito na implementação e aprovado pelo dono antes de ir à Meta.

## 11. Segurança e LGPD

- **Prints:**
  - bucket privado;
  - acesso só por link assinado curto, para o dono do atendimento e para gestores;
  - apagados após **90 dias** por `pg_cron`, prazo a validar juridicamente **[Minha decisão]**;
  - o print **não** vai para logs nem para o histórico em texto, só a descrição.
- **n8n:**
  - guardar execuções só com erro;
  - apagar as execuções depois de 7 dias;
  - nenhum token em nó "Set": credenciais só no cofre do n8n;
  - webhooks com segredo no cabeçalho;
  - limite de taxa na entrada pública.
- **Privacidade:** a página `/privacidade` passa a listar a Meta (WhatsApp), o provedor de IA e a hospedagem do n8n, e a explicar a guarda de prints. Isso exige OK de publicação e revisão jurídica.
- **Dados mínimos:** sem CPF; o convite ao corretor não leva nome nem telefone antes do aceite.
- **Segredos:** o dono digita token da Meta, chaves de IA, senha do papel `n8n_atend` e segredo do webhook nos painéis do n8n e do Supabase. Eu faço a ligação.
- **Auditoria:** toda decisão automática e humana fica em `atend_eventos`.

## 12. Fases de entrega

A ordem segue o cérebro: primeiro a fila e os registros, depois os painéis.

1. **Fase 1 — Núcleo no banco.**
   - Tabelas, funções, varredura e saída.
   - Testes em SQL (pgTAP, já instalado) simulando cliques simultâneos, prazos vencidos, ciclo sem aceite e n8n fora do ar.
   - Sem WhatsApp ainda.
2. **Fase 2 — n8n + WhatsApp + IA + RAG.**
   - Fluxos de entrada, conversa, convite, clique, print e saída.
   - Base de conhecimento inicial.
   - Teste com o número novo **só com números da equipe**.
3. **Fase 3 — Painéis.** Gestor e corretor no `/painel`, papéis e RLS.
4. **Fase 4 — Piloto (virada no primeiro dia).** **[Dono]**
   - No início do piloto, com OK do dono para publicar, os botões do site passam a apontar para o número novo.
   - **Todas as outras portas de WhatsApp também vão para o número novo** **[Dono]**:
     - anúncios do Google e do Meta que abrem o WhatsApp direto (recurso/extensão de WhatsApp e "clique para o WhatsApp");
     - links das LPs;
     - Instagram (link da bio e botão de contato);
     - Google Meu Negócio.

     Quem troca o número nas contas do Meta, do Instagram e do Google Meu Negócio é o dono, porque são contas dele. Nos anúncios do Google, a troca pode ir pela fila de comandos do painel, com OK do dono por ser mudança em anúncio.
   - O Instagram **Direct** (mensagem dentro do Instagram) é outro canal da Meta e fica fora por enquanto: só o link para o WhatsApp muda. **[Minha decisão]**
   - A IA responde sozinha. O dono ou o gestor revisa as conversas todos os dias **[Dono]** e corrige o prompt e a base a cada achado.
   - Medir por duas semanas a taxa de erro da IA, a taxa de transferência e os tempos.
   - O número humano atual continua de reserva.
   - Com OK do dono:
     - ligar a abertura por template para leads de formulário;
     - desligar o envio ao RD: o envio do `submit-lead` e a função `rd-crm-sync`. O `rd-webhook` já está sem uso desde que o formulário do RD saiu do site, e nenhuma origem chega só por ele;
     - publicar a página de privacidade atualizada.
5. **Fase 5 — Meta e Google Lead Forms.**

## 13. Como saberemos que deu certo

- **Zero atendimento sem dono e sem alerta.** Uma consulta de auditoria diária deve retornar 0 linhas: `distribuindo/prioritario` há mais de X min sem alerta enviado.
- 100% dos convites com resultado (aceitou/recusou/expirou). Nenhum convite órfão.
- Tempo mediano de aceite e de primeiro contato comprovado, visíveis no painel.
- No piloto, taxa de erro da IA (resposta errada ou inventada) medida na revisão. Meta a combinar com o dono antes da virada.

## 14. Dependências do dono

1. Conta Meta Business verificada (CNPJ), chip do número novo, app e conta do WhatsApp Business. O token permanente é digitado pelo dono.
2. Instância do n8n: onde roda, versão, acesso.
3. Chaves dos provedores de IA, com teto de gasto mensal.
4. Lista de corretores (nome, WhatsApp, ordem, dias e horários), gestor(es) e plantão.
5. Horário de operação da distribuição.
6. Documentos aprovados para a base de conhecimento.
7. Revisão jurídica de retenção de prints e da página de privacidade.

## 15. O que fica para o construtor

- Provedor de e-mail do alerta reserva; nomes finais de funções e índices; layout dos painéis dentro do estilo atual do `/painel`.
- Modelos de IA, escolhidos por teste.
- Ingestão do RAG: fluxo n8n ou Edge Function.
- Texto dos prompts e dos templates (aprovados pelo dono).
- Detalhes do classificador de "pedido de humano".
