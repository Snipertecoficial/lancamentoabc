# Kit n8n da Espontone

Fluxos do n8n (IA de atendimento de leads) versionados como moldes, montados e testados sem tocar o n8n.

## Regra zero: Vitallmente intocável
O n8n do dono é compartilhado com a Vitallmente. Nenhum fluxo, credencial, pasta, tag ou execução da Vitallmente é lido, alterado, ativado, executado ou usado. Tudo da Espontone começa com `Espontone | `. O teste de estrutura barra qualquer texto com "vitall".

## Como montar
Da raiz do repositório:

    node scripts/n8n-montar.mjs

Lê `moldes/*.json`, troca nos nós Code `{{lib:<arquivo>}}` pelo conteúdo de `lib/<arquivo>.js` (sem a linha `module.exports`) e `{{prompt:<nome>}}` por uma string JS com `prompts/<nome>.md`, e grava `dist/`. Marcador sem arquivo: sai com código 1 e o nome do marcador.

## Como testar

    node scripts/n8n-montar.mjs && node --test "n8n/espontone/**/*.test.mjs"

Observação: no Node 24 `node --test <pasta>/` falha (trata a pasta como módulo); use o glob entre aspas. Sem dependência npm.

As regras ficam em `test/regras.mjs` (funções que devolvem problemas com arquivo + nó); `estrutura.test.mjs` as aplica a todo `dist/*.json` e `regras.test.mjs` prova com fixtures ruins que cada regra pega o caso certo. A lista de credenciais permitidas é a constante `CREDENCIAIS_PERMITIDAS` em `regras.mjs`. Convenção dos módulos `lib/`: terminam com UMA linha `module.exports = { a, b };`. `dist/` é versionado (exceção no `.gitignore`).

## Como importar (feito pelo dono)
1. No n8n, Workflows > Import from File, escolhendo `dist/<fluxo>.json`.
2. Em cada nó, escolher a credencial `Espontone | ...` (os moldes trazem só o nome, sem id).
3. No `Espontone | 00 Erro` nada a ligar além da credencial; nos demais fluxos, apontar Settings > Error workflow para ele.
4. Fluxos chegam inativos; ativar é decisão do dono, depois de colar as chaves.

## Fontes dos nós (código-fonte oficial do n8n, branch master)
- `n8n-nodes-base.errorTrigger`: typeVersion 1 (`ErrorTrigger.node.ts`, `version: 1`).
- `n8n-nodes-base.code`: typeVersion 2 (`Code.node.ts`, `version: [1, 2]`, `defaultVersion: 2`).
- `n8n-nodes-base.postgres`: typeVersion 2.8 (o máximo que o servidor aceita; a `defaultVersion` da fonte é 2.9, que o servidor não conhece); operação `executeQuery`, valores por `options.queryReplacement`.
Base: github.com/n8n-io/n8n, `packages/nodes-base/nodes/`. Não foi possível conferir página de docs.n8n.io com typeVersion; a fonte do código foi usada.

## Fluxo 01 Entrada: 360dialog (fontes oficiais)
- Mídia recebida: `GET https://waba-v2.360dialog.io/{media-id}` devolve `url` (host `lookaside.fbsbx.com`); para baixar, trocar esse host por `https://waba-v2.360dialog.io`, tirar as barras invertidas e fazer GET com o cabeçalho `D360-API-KEY`. O link vale 5 minutos. Fonte: https://docs.360dialog.com/docs/messaging/media/upload-retrieve-or-delete-media.md
- Webhook com cabeçalho próprio: a 360dialog aceita "header (optional)" ao cadastrar a URL do webhook no Hub, então o `x-espontone-token` pode ser configurado ali. Fonte: https://docs.360dialog.com/docs/hub/webhook-url.md (a página não mostra o formato exato via API).
- O nó "Chamar fluxo 03 Print" sai sem id de fluxo: depois de importar o 03 Print, escolher o fluxo no nó. O 03 Print precisa de Execute Workflow Trigger com os campos `telefone_e164`, `midia_id`, `mime`, `wa_message_id`.
- Regra R8: cada nó Code dos moldes recebe no máximo um `{{lib:...}}` (teste `moldes.test.mjs`).

## Fluxo 02 Conversa
- A cada 10 s pega 1 conversa (`atend_conversa_pegar(1)`; teto de 6 conversas por minuto; execuções que se sobrepõem não pegam a mesma conversa, porque o banco trava a posse). Pergunta vazia (figurinha, imagem sem legenda, tipo não suportado): `atend_conversa_soltar` e fim. As outras passam por um laço "Uma conversa por vez" (Loop Over Items, 1 por volta): cada HTTP recebe um item só, então o retry do n8n repete só aquela conversa, e todo caminho (inclusive erro da OpenAI ou da 360dialog, com "continuar em erro") volta ao laço.
- Dentro do laço os nós leem a conversa da volta com `$('Nó').first()` (o n8n devolve a última execução do nó) e só leem nós que rodaram na mesma volta.
- Envio em cadeia de nós de item único: "Enviar parte 1" → "Conferir parte 1" → IF (saiu com id e há parte 2) → espera 1 s → digitando (se houver `wa_message_id` do lead) → "Enviar parte 2" → … até 3 partes. Falha ou última parte: "Conferir envio"; registro da saída só depois de `respostaEnviada` (todas as partes com id). Cada envio tem retry próprio, então uma falha não reenvia as partes que já saíram.
- OpenAI por HTTP Request com a credencial OpenAI do n8n: embeddings `text-embedding-3-small`, conversa e extrator `gpt-4o-mini` (temperatura 0,2; o extrator em JSON mode); timeout explícito por chamada (ver conta abaixo). Prompts em `prompts/atendente.md` e `prompts/interesse.md`.
- Prazo da posse (I2): o banco dá 60 s (`resposta_posse_s`) a partir do `pegar`; passou disso, outra execução pega a mesma conversa e o lead recebe duas respostas. Por isso 1 conversa por execução, sem retry na OpenAI (se falhar, a posse vence e o banco reentrega) e timeouts curtos. Pior caso até o "Registrar resposta no banco", com tudo no limite e 3 partes (`conversa-fluxo.test.mjs` refaz a conta a partir do `dist` e exige no máximo 50 s, deixando 10 s para Postgres e Code):
  - embedding 5 s (1 tentativa) = 5 s
  - resposta 10 s (1 tentativa) = 10 s
  - 3 × digitando, 2 s cada (sem retry) = 6 s
  - 3 × envio, 4 s × 2 tentativas + 0,5 s de espera = 8,5 s cada = 25,5 s
  - 2 pausas de 1 s entre partes = 2 s
  - total = **48,5 s**. O extrator (1 retry, 20 s) roda depois do registro e fica fora da conta.
- Na importação não há nó a apontar além das credenciais.

## Fluxo 03 Print
- Chamado pelo 01 Entrada (Execute Workflow Trigger com `telefone_e164`, `midia_id`, `mime`, `wa_message_id`). Pode chegar mais de um print: o laço "Um print por vez" processa um de cada vez, e todo caminho (inclusive erro) termina em "Enviar resposta ao corretor" e volta ao laço.
- Baixa a mídia como o 01 (360dialog), confere mime (jpeg/png/webp) e tamanho (até 5 MB), calcula o sha256 e pede `atend_assinar(hash)`; o segredo nunca passa pelo n8n. O upload vai para `functions/v1/atend-prints/upload` (só HMAC, sem Authorization) com os bytes crus.
- O sha256 é calculado em `lib/visao.js` sem `require` (o Code do n8n pode não liberar `crypto`); o teste confere com o `crypto` do Node.
- O Postgres não devolve binário: "Preparar upload" religa a imagem do nó que a calculou, só até o upload. "Conferir upload" devolve só json (regra LGPD: a imagem não fica no n8n); depois da visão o base64 também sai do item.
- A visão (`gpt-4o`, JSON mode, `prompts/visao.md`) só descreve; quem decide válido/duvidoso/inválido é `atend_registrar_comprovacao`. Settings com `saveDataErrorExecution` e `saveDataSuccessExecution` em `none` (o log não pode guardar telefone nem imagem).
- Na importação: escolher as credenciais e, no 01 Entrada, apontar "Chamar fluxo 03 Print" para este fluxo.

## Fluxo 04 Saída
- Envia a fila `atend_saida` pela 360dialog (convites aos corretores, alertas ao gestor, avisos, abertura de lead de formulário). Dois gatilhos: Webhook `POST /espontone-saida` (aviso do banco) e Schedule de 1 minuto (rede de segurança). Ambos chamam `select * from public.atend_saida_pegar(4)` (nó com `executeOnce`); ao fim do lote, o nó "Drenar de novo?" devolve 1 item (e o fluxo pega a fila de novo) só se nenhuma linha do lote falhou; com falha ou lote vazio a execução termina e o Schedule de 1 min retoma (assim uma queda curta da 360dialog não gasta as 3 tentativas do banco). Pegar vazio não emite item e encerra.
- O webhook é a única exceção à regra "webhook com headerAuth" (`authentication: none`, só em `04-saida.json`, e só se o único nó seguinte é `atend_aviso_ok`): o banco assina o aviso (HMAC-SHA256 de `x-atend-ts || '.' || corpo`, segredo no Vault) e o primeiro nó confere com `select public.atend_aviso_ok($1,$2,$3)`. Falso: responde 401 e para. O corpo é sempre `{"evento": "saida"}` (jsonb::text, com o espaço); o fluxo confere a assinatura contra esse texto fixo, então qualquer outro corpo falha.
- Uma linha por vez (laço de 1 em 1): `montarSaida` (`lib/saida.js`) -> HTTP 360dialog (timeout de 10 s, sem retry no n8n: o banco reenfileira até 3 tentativas; continua em erro) -> `atend_saida_marcar(id, tentativas, ok, erro curto, wa_message_id)` -> espera 1 s -> próxima. Falha de uma linha não para as outras; template desconhecido é marcado como falha sem envio. O erro é um código curto (nunca texto da resposta, que poderia ter telefone).
- Lote de 4 × pior caso por linha (10 s de timeout + 1 s de pausa + 1 s de folga para o envio e o marcar no banco) fica abaixo de 60 s: a varredura (passo 8) devolve à fila a linha `enviando` há mais de 1 minuto, e lote maior duplicaria envios. A pausa de 1 s é por execução do fluxo, não global: webhook e Schedule simultâneos têm pausas independentes.
- `templates.json` mapeia cada template do banco para o nome na Meta, as chaves de `parametros` na ordem do corpo e os botões. O molde o embute no nó "Montar saída" com o marcador `{{json:templates}}` (injeta `<pasta base>/templates.json` em uma linha). Os textos para cadastrar na Meta estão em `docs/templates-meta-espontone.md`.
- `lib/saida.js` traz cópia de `corpoTexto`/`corpoTemplate` (um nó Code só recebe uma lib); `saida.test.mjs` confere que a cópia produz o mesmo corpo que `lib/whatsapp.js`.
- Antes de ativar: cadastrar e aprovar os 4 templates na Meta; o aviso do banco precisa apontar para a URL de produção do webhook (`atend_n8n_url` no Vault).

## Fluxo 05 Base de conhecimento
- Form Trigger (`typeVersion` 2.1: `responseMode: responseNode` só existe até a 2.1; autenticação básica, credencial `Espontone | Formulário base`) com Título, Fonte, Responsável, Válido até, Usar quando, Não usar para e Texto. Resposta do formulário: todo ramo termina no único nó Respond to Webhook (`Responder formulário`, `respondWith: json`, corpo `{ formSubmittedText }`); com `lastNode` o n8n mostraria só o texto fixo de sucesso. Recusas e falhas chegam a ele por "Mostrar mensagem", e o sucesso por "Conferir salvamento". O teste confere que não há caminho sem resposta.
- Ordem: "Conferir e cortar" (`lib/trechos.js`) -> IF "Documento aceito?" -> uma única chamada de embeddings em lote (`text-embedding-3-small`) -> "Juntar embeddings" -> IF "Embeddings ok?" -> `atend_conhecimento_salvar($1::jsonb, $2::jsonb)` -> "Conferir salvamento". Recusa e falha de embeddings passam por "Mostrar mensagem". Nada é salvo se a resposta não trouxer exatamente um embedding de 1536 números por trecho, na ordem.
- Recusas (antes de qualquer chamada externa, em todos os campos de texto): preço (`R$`, "reais", milhar como 450.000 ou 380 000, milhão/mil/mi, entrada, parcela e sinal com número; medida como 1.200 m² passa; mesma lista na guarda da resposta da IA e no descarte de resumo/região/prazo do extrator) e telefone (a mesma máscara do banco: 8+ dígitos, mesmo com espaço, ponto, parêntese ou hífen entre eles) -> "A base não aceita preço nem telefone."; e-mail; o nome proibido (sem diferenciar maiúsculas); campo obrigatório vazio; data inválida ou passada; texto acima de 60 000 caracteres (limite escolhido para a chamada única de embeddings: ≈15 mil tokens, ≈40 trechos; o dono divide o documento e usa um título por parte, pois título repetido substitui o documento).
- A descrição do formulário avisa que números de 8+ dígitos (CEP, CNPJ, processo, data 2026-12-12) são recusados e que datas devem ser escritas como 12/12/2026.
- `cortar`: trechos de até 2000 caracteres (nunca mais que 2400), quebrando em parágrafo; parágrafo maior que 900 é quebrado em frase/espaço; sobreposição de 1 parágrafo entre vizinhos; `tokens = ceil(chars/4)`.

## Fluxo 06 Manutenção
- Schedule diário às 03:30 (`America/Sao_Paulo`) -> `atend_assinar(sha256 de "")` (constante `e3b0c442…b855`, conferida contra o `crypto` do Node no teste) -> POST `atend-prints/limpar` com `x-atend-ts`/`x-atend-sig`, sem Authorization e sem corpo. A Edge Function apaga até 200 prints vencidos por chamada; sobra de um dia grande fica para a noite seguinte.
- Falha de assinatura ou do POST: `atend_erro_n8n('Espontone | 06 Manutenção', 'assinatura' | 'limpeza', <mensagem fixa>)`. `saveDataSuccessExecution: none`.
