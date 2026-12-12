# Revisão final da branch: fase 2b, fluxos n8n (98e14c2..aff0e80)

Revisor: revisão final da branch inteira, somente leitura. Nenhum arquivo foi alterado, nada foi commitado e nada rodou contra a produção ou o n8n.
Método: `superpowers/7.0.2/skills/requesting-code-review/code-reviewer.md`.
Escopo lido: o pacote de revisão, a lista de commits e o stat; as 3 migrations; as 9 libs; os 7 moldes (os `dist` são gerados por `scripts/n8n-montar.mjs` e conferidos pelos testes, então foram lidos só por amostra); os 3 prompts; `templates.json`; `regras.mjs`; o montador; o README; o checklist do dono; o doc dos templates; o ledger; o plano e os specs (§5, §8–11 e o cérebro). A revisão foi feita em passes, por fluxo.

Verificações pontuais que rodei (só leitura, local):
- `node -e` sobre `guardar`/`conferir`, com frases de preço (resultado no I3);
- fonte oficial do `SplitInBatchesV3.node.ts` (GitHub n8n, master), para o C1.

---

## Pontos fortes

- **Segredo nunca sai do banco.** `atend_assinar` e `atend_aviso_ok` fazem o HMAC dentro do Postgres, e o n8n só recebe ts/sig. A comparação é em tempo constante (digest dos dois lados), e um ts inválido devolve `false` sem exceção (`20261212170147_atend_n8n_apoio.sql:39-79`). As permissões estão certas: `revoke` de public/anon/authenticated e `grant` só a n8n_atend/service_role.
- **`atend_conversa_soltar` resolve de verdade o caso "pergunta vazia"** (R13), com a mesma semântica de token do `registrar_mensagem`, incluindo reagendar quando o lead escreveu durante a posse. O `pegar` recriado lê `leads.phone_e164` só com SELECT e mantém o contexto mascarado.
- **`regras.mjs` é um portão forte e testado com casos negativos**:
  - Postgres só com `select public.atend_*` e uma chamada por query;
  - lista de credenciais permitidas;
  - "vitall" proibido no texto;
  - `VERSAO_MAXIMA` lida no servidor real;
  - webhook sem headerAuth só no 04, e só se o único nó seguinte for `atend_aviso_ok`;
  - sem marcador restante;
  - sem telefone ou chave literal.
- **02 Conversa:**
  - um item por volta do laço, então um erro numa conversa não contamina outra;
  - registro só depois de `respostaEnviada`, com o `wa_message_id` real de cada parte;
  - a guarda roda antes de `partir`;
  - o extrator fica em etapa separada (regra do cérebro);
  - o prompt tem os seis blocos, anti-injeção, pedido indireto, isca e primeiro contato controlado por marca.
- **03 Print:**
  - o binário sai do item logo depois do upload e o base64 sai depois da visão;
  - o sha256 é próprio e testado contra o `crypto`;
  - a visão só descreve e o banco decide;
  - `saveDataErrorExecution: none`.
- **04 Saída:** sem retry no n8n (o banco reenfileira), erro curto sem texto da resposta e lote dimensionado contra a varredura de 60 s, com teste de pior caso.
- **Disciplina de processo:** rulings registrados, nomes `Espontone | `, fluxos inativos, nenhuma referência à Vitallmente nos moldes e migrations renomeadas para a versão registrada.

---

## Problemas

### Critical (corrigir antes de ligar o 04)

**C1. O laço de drenagem do 04 Saída não envia o segundo lote. As linhas ficam presas em `enviando` e perdem uma tentativa.**
- Arquivo: `n8n/espontone/moldes/04-saida.json:155-161` (nó "Uma linha por vez", `splitInBatches` v3, `options: {}`). O mesmo vale para o `dist/04-saida.json`.
- O que acontece: o "Drenar de novo?" devolve um item ao "Pegar fila no banco", que faz `atend_saida_pegar(4)` e reentrega as linhas novas ao mesmo Loop Over Items. Na fonte oficial do `SplitInBatchesV3`, o ramo de "primeira vez" só roda se `nodeContext.items === undefined || options.reset === true`. Depois do primeiro "done", `nodeContext.items` é `[]`, não `undefined`. Por isso as linhas novas caem no `else`: vão para `processedItems`, `returnItems` fica vazio e o nó emite "done" na hora, sem passar pelo envio. O "Drenar de novo?" recebe essas linhas cruas, sem `ok`, e `drenarDeNovo` devolve `false`. A execução termina.
- Cenário de falha:
  1. 6 linhas pendentes (por exemplo, o segredo `atend_n8n_url` ainda não foi gravado, o que o checklist §6 admite, ou chegou uma rajada de alertas e convites).
  2. O Schedule pega 4 linhas, que saem certas.
  3. A drenagem pega as outras 2. O `pegar` já incrementou `tentativas` e marcou as linhas como `enviando`, mas nada é enviado.
  4. Elas só voltam à fila pela varredura depois de 1 min.
  5. Um `convite_corretor`, com prazo de cerca de 30 s, vence antes de sair e o `pegar` passa a pular a linha. O corretor nunca recebe o convite, e o lead segue para o próximo com uma ocorrência `nao_aceitou` injusta para quem não viu nada.
  6. Repetido 3 vezes, a linha vai para `falhou` e gera um alerta `saida_falhou`.
- Os testes não pegam o problema: `saida-fluxo.test.mjs:196-213` testa a lógica de `drenarDeNovo`, não a semântica do Loop Over Items ao ser realimentado.
- Correção, uma linha: em "Uma linha por vez", `options: { "reset": "={{ $prevNode.name === 'Pegar fila no banco' }}" }`. Esse é o padrão documentado para paginação, em que só a entrada vinda do Pegar reinicia o laço e a volta vinda do "Esperar 1 s" continua. Acrescentar um teste de estrutura que exija o `reset` nesse nó. Na ativação, conferir com 5 ou mais linhas pendentes que as 8 primeiras saem na mesma execução.

### Important (corrigir antes do merge / antes de ligar)

**I1. O "jeito mais fácil" do checklist (reimportar os fluxos) desfaz o que foi consertado à mão e repete o incidente da credencial da Vitallmente.**
- Arquivo: `docs/n8n-espontone-ativacao.md:38-47`, o trecho "Ele reimporta os fluxos e o n8n liga cada nó pelo nome da credencial."
- Pelo próprio ledger (T9, passo 2), a importação real:
  - **perdeu os settings de privacidade dos 7 fluxos**;
  - escolheu sozinha **"Vitallmente | 360dialog"** para o webhook do 01;
  - deixou o Execute Workflow sem o id do 03 (o `dist` traz `value: ""`).
- Uma reimportação traz de volta tudo isso:
  - o 03 Print volta a guardar execuções com imagem e telefone (`saveDataSuccessExecution` padrão da instância);
  - o "Chamar fluxo 03 Print" fica vazio;
  - basta um nome de credencial digitado errado para o n8n escolher outra do mesmo tipo, e as do mesmo tipo que existem são da Vitallmente. Isso viola a restrição global.
- A reimportação também cria fluxos com ids novos, e a tabela de ids do checklist (linhas 10-18) fica errada.
- Correção: tirar a opção de reimportar e deixar só a ligação manual nó a nó, como já diz o README em "Como importar", passo 2. Se a reimportação for mantida, listar logo depois os passos obrigatórios:
  1. reaplicar os settings;
  2. conferir em cada nó que nenhuma credencial "Vitallmente | …" foi escolhida;
  3. reapontar o 01 para o 03;
  4. apagar os fluxos antigos;
  5. atualizar a tabela de ids.

**I2. A soma de retry e timeout do 02 Conversa passa da posse de 60 s, e no caso lento o lead recebe duas respostas.**
- Arquivo: `n8n/espontone/moldes/02-conversa.json`. Os três nós da OpenAI ("Gerar embedding" :139/:155-156, "Gerar resposta" :322/:338-339, "Extrair interesse" :936/:952-953) têm `timeout 20000` com `retryOnFail`, `maxTries 3` e espera de 2 s. Os envios para a 360dialog (:474 em diante) não têm timeout explícito, então valem o padrão do nó e o retry 3×.
- O R17 baixou para `pegar(2)` e timeout de 20 s justamente para caber nos 60 s de `resposta_posse_s`. Mas o pior caso de **uma** chamada já é 3×20 + 2×2 = 64 s. Além disso, as duas conversas da execução são pegas juntas e processadas em série, e o extrator da primeira roda antes da segunda começar.
- Cenário: com a OpenAI lenta, a conversa A leva 15 s + 15 s + envio + 15 s (extrator). A conversa B só começa por volta de 50 s e envia por volta de 80 s. A posse de B venceu em 60 s, e a execução seguinte (Schedule de 10 s) já pegou B com o token +1 e também respondeu. O lead recebe duas respostas à mesma pergunta. O `registrar` com o token velho só grava `resposta_atrasada`. Além disso, cada nova pegada consome uma tentativa, e na terceira o atendimento cai em `ia_falhou` e vai para distribuição, embora uma resposta já tenha saído.
- Não há teste de pior caso para o 02. O 04 tem um, em `saida-fluxo.test.mjs:182`.
- Correção, a mais simples e robusta: um prazo por conversa. Em "Separar conversas", guardar `pego_em = Date.now()`. Num IF antes de "Enviar parte 1", só enviar se `Date.now() - pego_em < 40000`; se não, não enviar e voltar ao laço, deixando a posse vencer (o banco reentrega). Complementar com `maxTries: 2` e timeout de 15 s na OpenAI, timeout de 10 s nos envios para a 360dialog e um teste que some o pior caso até o envio da última parte.

**I3. Preço escrito só com números passa pela guarda e pela base. Os textos que a IA grava não passam por filtro de preço.**
- Arquivos: `n8n/espontone/lib/guarda.js:145` e `n8n/espontone/lib/trechos.js:240,303`.
- Conferido com `node -e`:
  - pela guarda passam, sem barrar: "O apartamento custa 450.000.", "Unidades a partir de 380 000", "O valor do m² é 9.800", "Fica em torno de 1,2 milhão." e "A entrada é de 20% e o resto em 120 parcelas.";
  - na base, `conferir` aceita "Valor a partir de 450.000, entrada de 20% e 120 parcelas de 2.900." (só recusa `R$` e 8 ou mais dígitos).
- Cenário: alguém cola na base uma tabela com "a partir de 450.000". O trecho volta no RAG, o `gpt-4o-mini` repete o número e a última barreira deixa passar. Isso viola a restrição "nunca fala preço" (spec §8.2 e §9; a camada determinística do validador do cérebro).
- No mesmo tema: o `resumo` do extrator (`interesse.js:196`, só `semContato`) e os textos livres `regiao`/`prazo_compra` são gravados no banco e vão ao corretor na entrega (`01-entrada.json`, "Texto do convite"). Nenhum deles passa por filtro de preço.
- Correção:
  - na guarda, barrar também valor monetário por forma: `\b\d{1,3}(\.\d{3})+\b`, `\b\d{3}\s\d{3}\b`, `\bmilh(ão|oes|ões)\b`, `\d+\s?%` junto de entrada/parcela/desconto, e `parcela(s)? de \d`, aceitando os falsos positivos como já se aceita "2 mil m²";
  - em `conferir`, recusar as mesmas formas e a palavra "reais";
  - aplicar o filtro de preço ao `resumo`, a `regiao` e a `prazo_compra` em `validarInteresse`: se casar, descartar o campo;
  - acrescentar esses casos aos testes de `guarda` e `trechos`.

### Minor

**M1. O 03 Print não fixa `saveExecutionProgress: false`.** Arquivo: `03-print.json:839-845`. O cérebro (conflito 6) diz textualmente que salvar o progresso guarda os dados de cada etapa, o que inclui o binário e o base64 do print. O padrão é da instância, que é compartilhada e cuja configuração não se conhece. Se ela salvar progresso, uma queda no meio do 03 deixa a imagem na execução "crashed". Correção: `saveExecutionProgress: false` nos 7 settings (pelo menos no 03), uma regra em `regras.mjs` e o item no checklist "Já feito". Estava adiado no ledger (T6).

**M2. Falha ao buscar ou baixar o áudio derruba o webhook inteiro.** Arquivo: `01-entrada.json:576` ("Buscar dados do áudio") e `:667` ("Baixar áudio"), sem `onError`. Com a 360dialog fora, o erro para a execução: a mensagem do lead não é registrada, não há resposta, e as outras mensagens do mesmo webhook também se perdem. Correção: `onError: continueRegularOutput` nos dois e o caminho cair em "[áudio não transcrito]", como já acontece com a transcrição.

**M3. O 03 não deduplica pelo `wa_message_id`.** Arquivo: `03-print.json` (entrada) e `01-entrada.json` ("Chamar fluxo 03 Print"). Se a Meta reentregar o webhook do print, o 03 faz upload, visão e registro de novo. O corretor recebe "Print recebido e validado" e, em seguida, "Não encontrei nenhum print pendente para você agora", que é contraditório. Além disso, o Storage ganha um arquivo órfão. O Review Focus 1 cobre só a mensagem e o convite. Correção: deduplicar no banco (o `registrar_comprovacao` aceitando `wa_message_id`) ou, sem migration, registrar uma `atend_mensagens` do corretor com o `wa_message_id` antes de chamar o 03 e só seguir se `inserida`. Pode esperar o piloto.

**M4. `validarInteresse` perde `pedir_corretor` quando `interesse` vem ausente ou nulo.** Arquivo: `interesse.js:189-190`. `if (!bruto) return vazio` zera `pedir_corretor`. Um lead irritado logo no começo da conversa, quando o extrator ainda pode devolver `interesse: null`, não é passado para um corretor, e reclamação e irritação só chegam pelo extrator. O R9 diz que o falso negativo é o pior lado. Correção, uma linha: devolver `{...vazio, pedir_corretor: json.pedir_corretor === true}`. Estava adiado no ledger (T5).

**M5. O checklist não pede para conferir os dois pontos ainda não validados ao vivo.** Arquivo: `docs/n8n-espontone-ativacao.md:75-82`. O passo 9 não pede conferir:
- o corpo do "digitando" na 360dialog (adiado da T3: `status: read` mais `typing_indicator`);
- a drenagem do 04 com 5 ou mais linhas pendentes (C1).

Correção: acrescentar os dois itens ao passo 9.

**M6. README desatualizado e em conflito com o checklist.** Arquivo: `n8n/espontone/README.md`, "Fontes dos nós": ainda diz Postgres 2.9, mas o R18 mudou para 2.8. A seção "Como importar" diz para escolher a credencial nó a nó, o que conflita com a reimportação sugerida no checklist (ver I1). Correção: atualizar a linha do Postgres e alinhar os dois documentos.

---

## Triagem dos minors adiados no ledger

| Origem | Minor adiado | Decisão | Por quê |
|---|---|---|---|
| T1 | hex em maiúsculas dá `false` em `aviso_ok` | Pode esperar | O banco sempre gera hex minúsculo; nada externo assina. |
| T1 | sem teste de ts futuro | Pode esperar | `abs()` já cobre os dois lados; só falta o teste. |
| T2 | `dist` obsoleto quando um molde é apagado | Pode esperar | Hoje nenhum molde é apagado; o risco é só de processo. |
| T2 | a regra de credencial não proíbe `id` | Pode esperar | O R4 foi cumprido nos moldes; vale virar regra depois. |
| T2 | regex de 10-13 dígitos pode casar com uuid só de dígitos | Pode esperar | Falso positivo no teste, não em produção. |
| T2 | comentário citando `module.exports` derruba a montagem | Pode esperar | Falha em voz alta e a convenção está documentada. |
| T3 | fixtures de reação e localização montadas do esqueleto da doc | Pode esperar | Conferir no primeiro teste real; o tipo cai em `outro` de qualquer jeito. |
| T3 | corpo do "digitando" não validado ao vivo | Pode esperar, **mas entrar no checklist** (M5) | Tem `onError` continuar, então não quebra o envio. |
| T3 | "nao quero bot quero atendente" dá falso negativo | Pode esperar | O extrator (`pedir_corretor`) cobre no 02, desde que M4 seja corrigido. |
| T4 | `entrada_repetida` a cada mensagem com atendimento aberto | Pode esperar | Ruído em eventos, sem efeito no lead. |
| T4 | aviso ao corretor repetido em webhook reentregue | Pode esperar | Mensagem duplicada só ao corretor e rara (`onReceived` responde na hora). |
| T4 | 03 precisa aceitar vários itens | **Já resolvido** | O 03 tem o laço "Um print por vez". |
| T4 | desalinhamento msgs×itens em "Decidir rota" dá TypeError opaco | Pode esperar | Só ocorreria se o Postgres mudasse a contagem; o erro vai ao 00. |
| T5 | `ehPergunta` aceita que/tem/pode no início | Pode esperar | Gera só lacunas a mais (ruído de curadoria). |
| T5 | `validarInteresse` perde `pedir_corretor` | **Corrigir antes do merge** (M4) | Uma linha; falso negativo num gatilho de passagem do spec. |
| T5 | erro de Postgres sem continuar-em-erro derruba o 02 | Pode esperar | A outra conversa espera a posse vencer e é reentregue. Se o erro cair em "Registrar resposta" depois do envio, há resposta dupla; tratar junto com o I2 se for barato. |
| T5 | timeout+retry na 360dialog pode duplicar parte | Pode esperar | Raro; parte do I2 (timeout explícito) reduz o risco. |
| T5 (R16) | `resposta_atrasada` falso em respostas de 2+ partes | Pode esperar | Ruído em eventos. |
| T6 | exceção num Code (`getBinaryDataBuffer`) derruba os prints seguintes | Pode esperar | Um print por vez é o caso normal. |
| T6 | falhas técnicas do 03 não chamam `atend_erro_n8n` | Pode esperar | O corretor recebe o texto "falha"; vale anotar para o vigia depois. |
| T6 | retry no POST /messages pode duplicar | Pode esperar | Só duplica a resposta ao corretor. |
| T6 | `saveExecutionProgress: false` explícito | **Corrigir antes do merge** (M1) | Uma linha por fluxo; protege imagem e telefone numa instância compartilhada. |

---

## Recusei julgar (fora do plano ou spec, para o executor decidir)

- Spec §8.2, "depois que o lead tem dono … repassa um resumo da nova mensagem ao corretor": não está no plano 2b nem implementado no 02.
- Spec §11, "limite de taxa na entrada pública": não está no plano; o webhook tem só Header Auth.
- Spec §11, "apagar execuções depois de 7 dias": o R12 deixou de propósito a retenção da instância compartilhada intocada.
- Spec §8.4.3, "visão recebe nome e 4 dígitos esperados": o plano escolheu mandar só a imagem e o banco comparar. É mais privado e não considero problema.
- Reação ou mensagem apagada do lead recebendo "Por enquanto eu entendo texto, áudio e imagem": é exigência do Review Focus 3 do plano, mas responder isso a um 👍 é estranho para o lead. Fica como decisão de produto.
- Retry no POST da 360dialog (01/02/03) contra a regra do cérebro "retry só sem efeito duplo": o plano (T4) manda `retryOnFail` 3×.
- Pausa fixa de 1 s entre partes contra os "35 ms por caractere" do cérebro: o plano fixou 1 s.
- Texto fixo "30 segundos" no `expirou` e "em até N segundos" no aceite: são textos exatos do plano. Ficam errados se o prazo configurado mudar.
- Parâmetros de nó não validados ao vivo (Switch, IF, Execute Workflow, Form 2.1): o R11 manda conferir na importação e na ativação.
- Estado real da produção (migrations, grants, settings no n8n): proibido conferir nesta revisão; confio no ledger (T9).

---

## Veredito

**Pronto para o merge: com correções.**

- **C1** (`reset` no Loop Over Items do 04) é obrigatório antes de ligar o 04. Sem ele, convites somem sempre que a fila passa de 4 linhas.
- **I1, I2 e I3** devem ser corrigidos antes do merge:
  - I1 é ajuste de checklist;
  - I2 é um IF de prazo e um teste;
  - I3 são regex e testes.
- **M1 e M4** custam uma linha cada e entram junto.
- Os demais itens podem esperar o piloto.

O banco (as 3 migrations já na produção) não tem problema que exija nova migration.
