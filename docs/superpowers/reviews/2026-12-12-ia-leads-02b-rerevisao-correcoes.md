# Re-revisão da onda de correções (aff0e80..456f993)

Escopo: os achados C1, I1, I2, I3, M1, M2, M4, M5 e M6 da revisão final, mais o diff da correção. O M3 foi adiado de propósito e não foi avaliado. A revisão foi só de leitura: nenhum arquivo do repositório foi alterado, nada foi commitado e não houve acesso a rede.

Verificações que rodei:
- comparação nó a nó dos `dist` entre aff0e80 e 456f993, com `git show` e um script no scratchpad;
- conexões dos moldes 02, 04 e 01 lidas com `node -e`;
- um script com 55 frases contra `guardar`, `conferir` e `validarInteresse`;
- `montarSaida`/`resultadoEnvio`/`resultadoDaLinha` rodados com um item espúrio `{success:true}`;
- testes focados, sem remontar o dist (`node --test` em conversa-fluxo, saida-fluxo, guarda, trechos e interesse): 86 de 86 passaram e o `git status` continuou limpo.

## Veredito por achado

**C1: o laço do 04 não enviava o segundo lote.** CORRIGIDO.
- O nó "Uma linha por vez" ganhou `options.reset = ={{ $prevNode.name === 'Pegar fila no banco' }}` (`moldes/04-saida.json:155-163`; o `dist` é idêntico).
- As conexões confirmam o desenho. "Pegar fila no banco" vai **direto** para o laço, sem nó no meio, e só ele e "Esperar 1 s entre envios" entram no laço.
- Comportamento pela semântica do SplitInBatches v3, em que o ramo inicial roda quando `items === undefined || reset === true`:
  - na entrada vinda do Pegar (primeira vez e cada drenagem), o laço reinicia com as linhas novas;
  - na volta vinda do "Esperar 1 s", `$prevNode.name` é "Esperar 1 s entre envios", então o `reset` fica falso e o laço continua.
- Não há laço infinito:
  - cada drenagem exige o lote todo `ok` (`drenarDeNovo`);
  - cada `pegar` marca linhas novas como `enviando`;
  - com a fila vazia, o Pegar não emite item (`alwaysOutputData` ausente, teste em `saida-fluxo.test.mjs:196`).
- Mesmo que o Postgres 2.8 emita `{success:true}` com zero linhas, esse item vira `sem_conteudo`, depois `ok:false`, e `drenarDeNovo` devolve falso. Conferi rodando a lib, então no máximo uma volta espúria.
- Há teste de estrutura em `saida-fluxo.test.mjs` (final).

**I1: o checklist sugeria reimportar os fluxos.** CORRIGIDO.
- O passo 3 de `docs/n8n-espontone-ativacao.md` (linhas 39-43) agora manda ligar à mão, nó a nó, e explica por que **não reimportar**: perda de settings, do vínculo 01→03 e dos ids, e o risco de credencial da Vitallmente.
- Não sobra nenhuma sugestão de reimportação. O README, em "Como importar", descreve só a importação inicial, com a ligação nó a nó.

**I2: retry e timeout do 02 passavam da posse de 60 s.** CORRIGIDO, com ressalvas Minor (ver abaixo).
- O diff bate com o relatório:
  - `pegar(1)`;
  - embedding com 5 s e resposta com 10 s, as duas sem retry;
  - digitando com 2 s, sem retry;
  - envios com 4 s, 2 tentativas e espera de 500 ms;
  - extrator com 20 s, 2 tentativas e espera de 1 s.
- A conta de 48,5 s está certa: 5 + 10 + 3×2 + 3×(4×2 + 0,5) + 2×1. O teste (`conversa-fluxo.test.mjs`, final) refaz a conta a partir do JSON e cobre o que precisa:
  - exige que toda chamada HTTP fora do extrator esteja na conta;
  - confere que as esperas são 2×1 s (`unit: seconds`, conferido);
  - um timeout ausente vira NaN e derruba o teste.
- Falha não perde a mensagem:
  - "Embedding ok?" falso e "Resposta ok?" falso voltam ao laço **sem** soltar a posse (conexões conferidas);
  - a posse vence e o banco reentrega;
  - na terceira tentativa a conversa vai para `ia_falhou` e para a distribuição a um corretor.
- O timeout de 10 s no chat é realista para o `gpt-4o-mini` no caso normal: TTFT abaixo de 1 s e, com ~80–120 tok/s, 450 tokens levam ~4–6 s. Fica apertado em período degradado da OpenAI. O custo de estourar é 60 s de espera mais uma tentativa gasta, não uma resposta dupla. Aceitável para o piloto.

**I3: preço só com números passava pela guarda e pela base.** CORRIGIDO.
- O `RE_PRECO` entrou em `lib/guarda.js:4-15`, `lib/trechos.js:13-23` e `lib/interesse.js:12-21`. `conferir` usa `temPreco`. Em `validarInteresse`, `resumo`, `regiao` e `prazo_compra` são descartados quando citam preço.
- **Pegos** (guarda, base e extrator): 450.000, 380 000, 450 mil, 1,2 milhão, meio milhão, 20% de entrada, parcelas de 3.500/3500, 450k, R$ 450, 450 reais, IPTU 1.200, "valor: 450.000,00" e "mensais de 2.900".
- **Não barram**: dormitórios, suítes, "85 m² a 120 m²", vagas, "12º andar", "25 andares", "40 espaços de lazer", datas, anos, horários, "a 2 km", "5 min", "300 metros", "10.000 m²", "1.200m²", "1 000 m²", "entrada de pedestres" e "versão 2.0".
- Os falsos positivos e negativos que sobram estão listados abaixo como Minor.

**M1: o 03 não fixava `saveExecutionProgress: false`.** CORRIGIDO. O 03 traz `saveExecutionProgress: false` (`moldes/03-print.json:843`) e há teste. Não entrou regra em `regras.mjs` nem a configuração nos outros 6 fluxos, mas a revisão pedia "pelo menos no 03".

**M2: falha no áudio derrubava o webhook.** CORRIGIDO.
- `onError: continueRegularOutput` foi posto em "Buscar dados do áudio" e "Baixar áudio".
- "Nomear arquivo do áudio" devolve o item sem binário.
- "Transcrever áudio" já tinha `continueRegularOutput` e cai em "Texto da transcrição", que vira `[áudio não transcrito]`.
- Há teste em `entrada.test.mjs`.

**M4: `pedir_corretor` se perdia com `interesse` nulo.** CORRIGIDO. A linha é `interesse.js:47` e há teste com `interesse: null`, com o campo ausente e com a string `'true'`.

**M5: o passo 9 do checklist não conferia o "digitando" nem a drenagem.** CORRIGIDO. O passo 9 (linhas 76-77) agora pede para conferir o "digitando" e o segundo lote do 04, com 5 ou mais linhas pendentes.

**M6: README desatualizado.** CORRIGIDO. O README traz Postgres 2.8, e a seção "Como importar" está alinhada com o checklist. Há duas imprecisões novas no texto, listadas abaixo.

## Problemas novos introduzidos pela correção

Critical/Important: **nenhum**.

Minor:
1. **Falsos positivos do `RE_PRECO`** (`guarda.js:6`, `trechos.js:15`, `interesse.js:14`): "Rua 7 de Setembro, 1.250" (número de endereço com ponto de milhar), "torre com 1.024 unidades", "mais de 2.000 moradores" e "entrada de 2 torres".
   - O caso do endereço é o mais realista. A base recusa o documento com "A base não aceita preço nem telefone.", sem dizer o motivo. A guarda troca pela frase fixa a resposta da IA que traz o endereço do plantão.
   - O erro é para o lado seguro. Sugestão: na descrição do formulário 05, avisar para escrever números sem ponto (1250), ou excluir o padrão `, \d{1,3}\.\d{3}` depois de nome de logradouro.
2. **Falsos negativos que sobram** (condições de pagamento): "a entrada é 20%", "20% na entrada", "parcelado em 120x", "em 120 vezes", "financiamento de 80%" e "entrada facilitada em 60 meses". Barato de cobrir com `\d+\s*x\b|\d+\s*vezes`, `entrada\s+(é|fica em)\s*\d` e `\d+\s*%\s*(na|da)\s+entrada`.
3. **I2, retry da 360dialog depois de timeout curto** (`02-conversa.json`, "Enviar parte 1/2/3"):
   - antes não havia timeout explícito; agora um envio que leva mais de 4 s é repetido;
   - se a 360dialog aceitou o primeiro, o lead recebe a parte duplicada;
   - é raro (a latência típica fica abaixo de 1 s), mas o risco é maior que antes. É o minor adiado da T5;
   - sugestão: 6–8 s e 1 tentativa só, compensando no orçamento.
4. **I2, sem retry no embedding**: um 429 ou 5xx passageiro da OpenAI, comum em conta nova com tier baixo, custa 60 s mais uma tentativa; três seguidos levam a `ia_falhou`. O prazo por conversa sugerido na revisão (IF `Date.now() - pego_em < 40000` antes de enviar) permitiria 1 retry com segurança.
5. **README impreciso** (`n8n/espontone/README.md:42` e `:51`):
   - "a vazão não cai" está errado: com `pegar(1)` o teto cai de 12 para 6 conversas/min (1 a cada 10 s). Numa rajada de 20 leads, o último espera ~3 min;
   - "O extrator (1 retry, 10 s)" está errado: o timeout do extrator é 20 s (1 retry, espera de 1 s).
6. **O checklist do dono não menciona as 14 mudanças pendentes no n8n ao vivo.** A seção "Situação em 12/12/2026" dá a entender que os fluxos no n8n estão atualizados. Se ninguém aplicar a lista do fix-wave-report:
   - o C1, o I2 e o I3 continuam valendo no fluxo ao vivo;
   - o passo 9 detecta o C1, mas não o I2 nem o I3.
   Sugestão: aplicar as 14 mudanças antes do passo 3, ou registrá-las no checklist como pendência.

## A lista de 14 mudanças manuais

**Está completa e correta.** A comparação nó a nó dos `dist` (aff0e80 → 456f993) mostra exatamente:
- **01:** `onError` em "Buscar dados do áudio" e em "Baixar áudio", e o jsCode de "Nomear arquivo do áudio". São os itens 3, 4 e 5.
- **02:**
  - `queryReplacement` do Pegar (item 6);
  - embedding e resposta (itens 7 e 8);
  - os 3 digitando (item 9);
  - os 3 envios (item 10);
  - o extrator (item 11);
  - o jsCode de "Conferir e guardar resposta" (item 12);
  - o jsCode de "Montar mensagens do extrator" e de "Validar interesse" (item 13).
- **03:** settings `saveExecutionProgress` (item 2).
- **04:** `reset` (item 1).
- **05:** o jsCode de "Conferir e cortar" e de "Juntar embeddings" (item 14).

Nenhuma conexão mudou e nenhum nó entrou ou saiu. Nenhuma outra configuração mudou. Nada no `dist` ficou fora da lista. Os valores de cada item batem com o diff.

## Regras globais

- **"Landscape":** o diff não traz ocorrência nova. Só reaparece a regex de bloqueio `/landscape/i` que já existia, em linhas de jsCode reescritas.
- **Vitallmente:** só aparece em proibições e avisos (checklist, linhas 6, 36, 40 e 42).
- **PII:** nenhum log novo. Os itens de erro do M2 carregam só a mensagem da 360dialog.

## Observações fora do escopo

- A suposição de que o Postgres 2.8 não emite item quando `executeQuery` volta vazio só pode ser conferida ao vivo. Se ele emitir `{success:true}`, o resultado é uma volta espúria marcada `sem_conteudo` a cada minuto pelo Schedule, que já existia antes desta correção, sem laço infinito.

## Veredito

**Onda de correções:** os 9 achados foram corrigidos, sem problema novo Critical ou Important. Ficam 6 Minor, nenhum bloqueante. Antes de ligar os fluxos, as 14 mudanças precisam ser aplicadas no n8n ao vivo (Minor 6).
