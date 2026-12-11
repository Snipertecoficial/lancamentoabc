# IA de leads — Fase 3: painéis do gestor e do corretor no `/painel`

Data: 2026-12-11. Base: spec mãe `2026-12-08-ia-distribuicao-leads-design.md`, seções 6 (papéis), 8.4–8.6 e 11. Banco das fases 1 e 2a já em produção (`cnsmmwbqfbaimwexmtkx`).

Marcação: **[Dono]** = decidido pelo dono; **[Minha decisão]** = escolha minha, corrigível; **[Construtor]** = fica para quem implementa.

## 1. Intenção

A roleta roda no WhatsApp do corretor: convite com ACEITAR/RECUSAR em 30 s e print do primeiro contato em 60 s **[Dono, spec mãe]**. O painel não distribui lead. Ele é onde:
- o gestor enxerga a operação, age nas filas (prioritários, prints duvidosos, ocorrências, perguntas sem resposta) e cuida da equipe e das regras;
- o corretor acompanha os próprios leads, marca o andamento e vê as próprias ocorrências com o motivo.

O dono pediu para fazer o painel agora, antes da 2b (n8n + WhatsApp). Até a 2b ligar não entra lead real: o painel é construído e testado com dados simulados no Docker local e ganha vida quando a 2b ligar.

## 2. Objetivos, não objetivos e anti-objetivos

**Objetivos**
- Um painel só, em `lancamento.espontone.com.br/painel`, com um login e o menu mudando conforme o papel **[Dono]**:
  - **admin:** tudo, inclusive o marketing atual (Leads, Funil, Anúncios, Ao vivo);
  - **gestor:** só a operação;
  - **corretor:** só "Meus leads", pensado primeiro para o celular **[Minha decisão]**.
- Todo o conteúdo das seções 8.5 (gestor) e 8.6 (corretor) da spec mãe.
- Toda ação passa por função do banco que confere o papel. O front nunca grava direto em tabela.

**Não objetivos**
- Distribuir ou aceitar lead pelo painel. O aceite é só pelo botão do WhatsApp **[Dono, spec mãe]**.
- Gestor ou admin receber lead da roleta. **[Dono]** Só os corretores atendem. Cada conta tem um papel só, e o modelo atual de `profiles` (um `role` por conta) fica como está.
- Criar contas de login. **[Dono]** O dono cria a conta do corretor no Supabase (Authentication). O painel só **liga** essa conta ao cadastro do corretor.
- Ingestão do RAG (embeddings), templates da Meta, alerta por e-mail, formulários do Meta e do Google: ficam na 2b ou na fase 5.
- Roleta por empreendimento.

**Anti-objetivos (falha mesmo que "funcione")**
- O corretor ver lead de outro corretor, ou nome e telefone do lead antes de aceitar.
- O gestor ou o corretor chegarem aos dados de marketing do Radar.
- Dado pessoal em URL, evento ou log.
- Qualquer mudança no site público.
- Tela que mostra número inventado: sem dado, o painel diz "sem dados no período".

## 3. Restrições

- **Stack atual do painel:** React (CRA) em `frontend/src/painel`, Tailwind, react-router, React Query (o Ao vivo usa `refetchInterval`), lucide-react, Recharts no Funil, testes com Jest/RTL em `__tests__`. **[Minha decisão]** Manter tudo isso; nenhuma biblioteca nova.
- **Visual:** o estilo atual (fundo `#0A1930`/`#061224`, acento `#7DB4E8`, `font-display`) e as peças de `pages/parts.jsx`.
- **Ambiente dos dados:** o seletor Produção/Teste (`EnvContext`) vale também para as telas de operação, porque `atend_atendimentos` tem `env`.
- **Deploy:** push no `master` publica o site (GitHub Action → Hostgator). Trabalho em branch; merge só com OK do dono.
- **Banco:**
  - migration nova para cada mudança, nunca edição de migration já aplicada;
  - só objetos `atend_` (ou ajustes mínimos em `profiles`/`is_admin` já previstos na spec mãe);
  - `security definer set search_path = ''`, `revoke` de `public`/`anon`, grant explícito;
  - testes pgTAP primeiro no Docker local (`scripts/testes-banco-local.ps1`).
- **Leis do dono:** sem preço; sem PII em evento ou URL (URL leva só o `id` do atendimento); "descreve, não conclui" nas ocorrências que punem.

## 4. Abordagens consideradas

1. **Painel único com menu por papel** — escolhida **[Dono]**.
   - Um login.
   - Reaproveita layout e peças.
   - O banco já protege os dados do Radar (RLS só admin). Mesmo que um corretor digite o endereço de uma tela de marketing, não vem dado.
   - Custo: trocar a porta de entrada, que hoje só deixa admin passar. Isso se cobre com testes.
2. **Área separada `/corretor` e `/painel` para admin e gestor.** Separação mais fácil de explicar, mas dois logins, dois layouts e manutenção em dobro, sem ganho de segurança.

## 5. O que já existe no banco (fase 1)

- **Papéis:** `profiles.role` aceita `admin`, `gestor` e `corretor`. `profiles.corretor_id` liga a conta ao corretor. Funções: `atend_is_gestor()` (admin ou gestor) e `atend_meu_corretor()`.
- **Leitura (RLS):**
  - gestor lê tudo de `atend_*`;
  - corretor lê os atendimentos de que é dono ou para os quais foi convidado, e as próprias ocorrências, convites, comprovações, mensagens e eventos;
  - `atend_conhecimento`, `atend_trechos` e `atend_lacunas` só o gestor.
- **Ações já prontas, com grant para `authenticated`:**
  - `atend_assumir(atendimento, corretor)`: gestor assume ou atribui;
  - `atend_marcar(atendimento, 'cliente_respondeu'|'concluido')`: corretor dono;
  - `atend_registrar_falha(atendimento, observação)`: gestor;
  - `atend_revisar_comprovacao(comprovação, decisão, registrar_ocorrência, obs)`: gestor;
  - `atend_revisar_ocorrencia(ocorrência, decisão, obs)`: gestor;
  - `atend_cfg()`;
  - `atend_auditoria_linhas()`.

O construtor confirma assinatura e regras de cada uma lendo as migrations antes de usar.

## 6. O que falta no banco

Tudo vira função `atend_*` com teste pgTAP. **[Minha decisão]** Nomes finais ficam com o construtor.

1. **Papel de quem entrou:** uma função que devolve `admin | gestor | corretor | null`, para o login e o menu. O corretor só passa se tiver `corretor_id` ligado e o cadastro estiver ativo.
2. **Dados do cliente para o corretor dono:** nome, telefone e e-mail do lead (`public.leads`, hoje só admin) **só** quando ele é o dono aceito do atendimento. O gestor também pode ver. Nunca para quem só foi convidado.
3. **Cadastro de corretor (gestor):** criar e editar nome, WhatsApp (E.164, único), ordem, ativo, plantão e disponibilidade (dias e horários).
4. **Ligar conta (admin):** dado o e-mail de uma conta que o dono já criou, cria ou atualiza o `profiles` com o papel (`gestor` ou `corretor`) e o `corretor_id`. Também desliga: tira o papel sem apagar a conta.
5. **Configuração (gestor):**
   - prazos de aceite e comprovação;
   - ciclos antes da fila prioritária;
   - horário de operação (usar `atend_validar_horario`);
   - dias de retorno ao mesmo corretor;
   - `gestores_whatsapp`.

   O construtor define limites mínimo e máximo sensatos e grava evento de auditoria com o antes e o depois.
6. **Devolver à roleta (gestor):** tira o dono e volta a distribuir. Usa `atend_pedir_distribuicao` ou o fluxo da varredura. Grava evento.
7. **Responder lacuna (gestor):** grava a resposta em `atend_lacunas` e marca como respondida.
   - Virar documento da base exige embeddings, então depende da 2b.
   - O painel mostra "aguardando ingestão" até lá.
8. **Resumo do gestor:** uma função que agrega para um período, com filtros por `env`, corretor e origem:
   - recebidos, distribuídos, aceitos, sem aceite, comprovados, sem comprovação, redistribuídos;
   - tempo médio e mediano de aceite e de primeiro contato comprovado.

   Os números saem dos carimbos e dos convites, nunca de contagem no front.
9. **Perfil do corretor:** volumes, tempos e ocorrências por corretor, com a mesma base do item 8.
10. **Print:** link assinado de curta duração (60 s) para o print, só para o corretor dono do atendimento e para o gestor.
    - **[Construtor]** Escolhe entre uma policy de leitura em `storage.objects` para o bucket `atend-comprovacoes`, com `createSignedUrl` no front, e uma ação nova na Edge Function `atend-prints`.
    - Em qualquer caso, o print não aparece em log.

Cada ação de escrita grava em `atend_eventos` quem fez e quando, como as funções da fase 1.

### 6A. Regras que fixei (corrigíveis) **[Minha decisão]**

**Devolver à roleta (item 6.6).** É uma transição nova: `atend_pedir_distribuicao` só age em `novo` ou `em_conversa` e não tem grant para `authenticated`.
- Vale para atendimento com dono em `aceito`, `comprovado`, `cliente_respondeu` ou `prioritario`.
  - Não vale para `concluido` nem `encerrado_auto`.
  - Em `comprovado` e `cliente_respondeu`, a confirmação na tela avisa que o cliente já pode estar falando com o corretor.
- O lead volta como `prioritario`, sem esperar a pausa entre ciclos, porque é decisão do gestor e o cliente está esperando.
- O corretor anterior fica fora das próximas voltas da roleta **deste atendimento**, até que uma nova redistribuição troque o corretor anterior. Ele vira `contato_anterior_corretor_id`, e o próximo corretor recebe o aviso "pode já ter sido contatado".
  - A regra vale para toda redistribuição: devolver, print rejeitado e print não enviado.
  - Se só sobrar ele, o lead vai para prioritário com alerta ao gestor, que pode assumir ou atribuir.
- `comprovado_em` e `cliente_respondeu_em` voltam a ficar vazios, para que o novo dono não herde a comprovação do anterior. O histórico continua em `atend_eventos`.
- Convite e comprovação abertos são encerrados sem punição, como já faz `atend_assumir`.
- **Nenhuma ocorrência** para o corretor anterior. Se o gestor achar que houve falha, usa "registrar falha de atendimento", que é separado.
- Observação obrigatória, gravada no evento.

**KPIs (itens 6.8 e 6.9).** A base é a coorte de atendimentos que **entraram** no período (`entrada_em`), para que nenhuma etapa passe do total de recebidos.
- **Contagens:**
  - **recebidos:** todos da coorte;
  - **distribuídos:** os que tiveram `distribuicao_iniciada_em`;
  - **aceitos:** os que tiveram `aceito_em`;
  - **comprovados:** os que tiveram `comprovado_em`;
  - **sem aceite:** distribuídos que ainda não têm `aceito_em`;
  - **sem comprovação:** aceitos sem `comprovado_em` em que a comprovação do dono atual venceu sem print recebido. Print recebido que aguarda decisão do gestor não conta, nem comprovação antiga de outro corretor;
  - **redistribuídos:** os que tiveram convite para mais de um corretor ou voltaram à roleta.
- **Tempos (média e mediana):**
  - **velocidade do corretor:** do envio ao clique do convite aceito (`respondido_em − enviado_em`);
  - **espera do lead:** `aceito_em − distribuicao_iniciada_em`;
  - **primeiro contato comprovado:** `comprovado_em − aceito_em`.
- **No perfil do corretor:** a mesma base, mais o total de convites recebidos, aceitos, recusados e expirados, e as ocorrências por tipo e status.
- **Na tela:** cada número leva uma legenda curta dizendo o que conta.

**Desativar corretor (item 6.3).** Desativar tira o corretor da roleta (`ativo = false`), mas **não** tira o acesso ao painel enquanto ele tiver lead em andamento.
- A tela de corretores lista esses leads para o gestor reatribuir, se quiser.
- O acesso só sai quando o admin desliga a conta (item 6.4).
- A função de papel (6.1) aceita corretor inativo que ainda tenha lead em andamento.

**Resumo da IA como possível dado pessoal.** `resumo_ia` e `interesse` são tratados como se pudessem ter nome.
- O corretor só os vê como dono do atendimento.
- A lista e o detalhe do corretor saem de funções do banco, não de leitura direta da tabela. O convite que ele recebe no WhatsApp já é texto sem dado pessoal, montado na 2b.

## 7. Telas

### 7.1 Entrada e menu
- O login atual continua (e-mail e senha). Depois do login, a função do item 6.1 decide:
  - admin vê o menu de hoje mais "Operação";
  - gestor vê só "Operação";
  - corretor vê só "Meus leads";
  - sem papel cai em "Acesso não autorizado", como hoje.
- `RequireAdmin` vira uma porta por papel. Cada rota declara quais papéis entram. Rota proibida leva à tela inicial do papel.
- A página inicial depende do papel: admin continua em Leads, gestor vai para Operação, corretor vai para Meus leads.

### 7.2 Gestor (e admin) — "Operação"
- **Visão geral:** os KPIs do item 6.8 com o seletor de período do painel (`lib/period.js`) e as quatro filas de ação, cada uma com contagem e lista:
  - prioritários;
  - prints duvidosos;
  - ocorrências pendentes de revisão;
  - perguntas sem resposta.

  Atualiza sozinha como o Ao vivo (React Query com `refetchInterval`). **[Minha decisão]** A cada 20 s, só com a aba visível.
- **Atendimentos:** lista com filtros:
  - status;
  - corretor;
  - origem;
  - período;
  - só prioritários.
- **Detalhe do atendimento** (`/painel/operacao/:id`):
  - status e carimbos;
  - interesse e resumo da IA;
  - linha do tempo de `atend_eventos`, com rótulos legíveis no padrão de `lib/eventLabels.js`;
  - convites (quem, ciclo, resultado, tempo);
  - comprovações (resultado automático, descrição da IA, botão "ver print");
  - ocorrências;
  - conversa (`atend_mensagens`).

  Ações:
  - assumir;
  - atribuir a um corretor;
  - devolver à roleta;
  - registrar falha de atendimento;
  - revisar print;
  - revisar ocorrência.

  Toda ação pede confirmação na própria página (sem `confirm()`) e mostra o erro do banco em português.
- **Ocorrências:** lista com filtros por tipo, status e corretor. Confirmar ou descartar, com observação obrigatória ao descartar **[Minha decisão]**.
- **Corretores:**
  - lista com ativo, ordem e plantão;
  - cadastro e edição;
  - reordenar;
  - ligar conta (só admin);
  - perfil individual (item 6.9).
- **Conhecimento:**
  - perguntas sem resposta, com contagem; o gestor responde (item 6.7);
  - documentos da base, só leitura: título, fonte, data, validade, responsável.
- **Configuração:** o formulário do item 6.5, com explicação curta de cada campo e aviso claro quando o horário de operação está vazio ("a roleta não abre enquanto não houver horário").

### 7.3 Corretor — "Meus leads" (celular primeiro)
- **Em andamento:** os atendimentos de que é dono e que não estão concluídos. Cada um mostra:
  - status;
  - há quanto tempo foi aceito;
  - nome e telefone do cliente (item 6.2), com botão "abrir no WhatsApp" (`https://wa.me/<número>`, que é o link do próprio corretor, não do sistema);
  - resumo da IA e interesse.
- **Pendências:**
  - atendimento aceito sem print aprovado;
  - print em revisão.
- **Ações:** "Cliente respondeu" e "Atendimento concluído" (`atend_marcar`), com confirmação.
- **Histórico:** concluídos e encerrados.
- **Minhas ocorrências:** só leitura, com tipo, quando, prazo, tempo de resposta, status e a observação do gestor.
- **Ver print:** só o dos próprios atendimentos, por link assinado.
- O corretor **não** vê os convites que recusou ou deixou expirar como "leads", nem dados do cliente de atendimento que não aceitou. O convite aparece só como linha na própria ocorrência.

## 8. Testes e prova

- **Banco:** pgTAP para cada função nova, no Docker local. Cobre papel certo, papel errado, corretor dono e corretor só convidado (nome e telefone escondidos), auditoria gravada e limites da configuração.
- **Front:** testes Jest/RTL no padrão de `__tests__`, com Supabase simulado. Cobrem:
  - menu e porta por papel, incluindo o corretor tentando abrir `/painel/funil`;
  - KPIs vazios ("sem dados");
  - erro do banco exibido;
  - confirmação das ações.
- **Dados de demonstração:** um seed só do banco local com corretores, atendimentos em todos os status, convites, prints e ocorrências, para ver as telas cheias no preview local. Nunca vai para a produção.
- **Verificação visual:** preview local em 1280 px e 375 px antes de pedir OK de publicação.

## 9. Entrega

- Branch nova a partir de `ia-distribuicao-leads`, porque depende das migrations dela.
- As migrations das funções novas podem ser aplicadas na produção, como nas fases anteriores, porque não mudam nada visível ao público. O front só vai ao ar com OK do dono para o merge no `master`.
- Antes de ligar para um corretor de verdade, o dono:
  - cria as contas;
  - liga cada conta pelo painel;
  - preenche o horário de operação e os WhatsApps dos gestores.

## 10. O que fica para o construtor

- Nomes finais das funções e das rotas.
- Como gerar o link assinado do print (item 6.10).
- Limites da configuração.
- Divisão em componentes.
- Rótulos dos eventos.
- Layout de cada tela, dentro do estilo atual.
