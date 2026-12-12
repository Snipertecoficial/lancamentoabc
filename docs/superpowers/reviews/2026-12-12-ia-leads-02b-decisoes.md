# Fase 2b (fluxos n8n): decisões tomadas durante a execução

Extraído do registro de execução em 12/12/2026. Cada linha diz o que foi decidido, por quê e o custo se estiver errado.

- Ruling R1 |
- Ruling R2 |
- Ruling R3 |
- Ruling R1: a lista de credenciais permitidas do teste de estrutura inclui `Espontone | Formulário base` (T8 manda acrescentar) — custo se errado: um nome a mais na lista.
- Ruling R2: implementador nunca toca a produção; o controlador aplica a migration da T1 só antes da T9 (a T1 é testada no Docker local) — custo: nenhum.
- Ruling R3: a T9 é do controlador, pelo navegador do dono, só fluxos `Espontone | `, inativos; se o n8n pedir para sobrescrever algo existente, para e pergunta — custo: um passo manual.
- Ruling R4: credenciais nos moldes ficam só com `name` (sem `id`); o dono escolhe a credencial em cada nó ao colar as chaves — o n8n não casa id de outra instância — custo: o dono seleciona a credencial nos nós.
- Ruling R5: Minor da revisão da T1 corrigido pelo controlador (1 linha): mascarar antes de cortar em atend_erro_n8n — é mais estrito que o brief e protege número que cruze o corte — custo se errado: nenhum.
- Ruling R6: na rodada 1 da T2 entram também 6 Minors baratos que protegem as próximas tarefas (lista negra de nós, formTrigger com auth, telefone 10-11 dígitos, montador falha com export restante, máscara no Code do 00-erro, exceção do dist no .gitignore, errorWorkflow vazio) — custo se errado: rodada um pouco maior.
- Ruling R7: mensagem sem telefone (usuário com username, só from_user_id) ganha rota própria `sem_telefone` em vez de `lead_nao_suportado` (que tentaria registrar entrada com telefone nulo); a T4 só registra atend_erro_n8n sem dado pessoal e não responde; a pergunta "atender lead com username?" entra na lista para o dono/Bruno — custo se errado: esses leads ficam sem resposta até a decisão.
- Ruling R8: no máximo um {{lib:…}} por nó Code (libs juntas colidiriam em nomes de topo); a T4 adiciona essa regra ao teste de estrutura — custo se errado: um nó Code a mais por fluxo.
- Ruling R9: pediuPessoa — falso negativo é pior que positivo (lead preso na IA); negação só em janela curta; "pessoa" exige contexto de pedido; "tenho corretor"/"corretora de seguros" excluídos; "posso ligar aí?" e "tem corretores disponíveis?" contam como pedido — custo se errado: alguns leads vão à roleta um pouco antes.
- Ruling R10: Execute Workflow aponta para o subfluxo por resource locator com value vazio e cachedResultName "Espontone | 03 Print"; o controlador preenche o id no n8n depois da importação (como o errorWorkflow) — custo se errado: um campo a ajustar por fluxo na importação.
- Ruling R11: parâmetros de nó não validados ao vivo são conferidos na T9 importando cada fluxo inativo; o que o n8n rejeitar volta ao molde antes de seguir — custo: retrabalho na T9.
- Ruling R12: conflito do plano (saveDataErrorExecution "all" × "nada de telefone em Execution Data") — mantém "all" nos fluxos 01/02/04/05 (sem os dados da execução que falhou não dá para diagnosticar), "none" no 03 Print; o checklist do dono (T9) avisa que execuções com erro guardam dados do lead e devem ser apagadas depois de analisadas; a retenção da instância (compartilhada com a Vitallmente) não é tocada — custo se errado: dados pessoais em execuções de erro até serem apagados.
- Ruling R13: não existe forma de o n8n soltar a posse sem responder; sem ela, conversa sem pergunta (figurinha, imagem, 'outro') expira 3× e cai em ia_falhou + distribuição. A T5 acrescenta a migration `atend_conversa_soltar(p_atendimento uuid, p_token int) returns boolean` (token igual → responder_apos = null e tentativas = 0, salvo mensagem do lead depois de resposta_pega_em, que reagenda pelo agrupar_s), grant n8n_atend, teste pgTAP 28 e lista do teste 15; o controlador aplica junto com a da T1 — custo se errado: uma função a mais.
- Ruling R14: aceita a migration não pedida do pegar (sem telefone do lead não há para onde responder; o contexto segue mascarado) — revisão confere; controlador aplica as três (T1, soltar, pegar) — custo: uma migration a mais.
- Ruling R15: motivo 'interesse_claro' (o 'ia_qualificou' do plano não existe na lista branca) — custo: nenhum.
- Ruling R16: token em todas as partes (o registrar fecha a posse com qualquer saída) aceito; evento resposta_atrasada falso em respostas de 2+ partes vira minor — custo: ruído em eventos.
- Ruling R17: pegar(2) em vez de pegar(5) do plano e timeout de 20 s na OpenAI (posse de 60 s estourava com 5 conversas em série → resposta dupla no WhatsApp); resposta_posse_s na produção não é tocada — custo: vazão menor por execução (compensada pelo gatilho de 10 s).
- Ruling R18: importação real mostrou Postgres 2.9 'não instalado'; controlador baixou para 2.8 e criou a regra versaoDoServidor (versões lidas em /types/nodes.json do n8n do dono) — commit 416c1b0; 180/180
- Ruling R19: lote pegar(5) + laço de drenagem (done → pegar de novo até vazio) + timeout 10000 no HTTP + teste lote×pior caso < 60 s — mesmo motivo da R17 — se errado, só mais execuções curtas
- Ruling R20: convite abre com o texto exato do PDF; uma variável nova "observação" derivada de contato_anterior (um só template, não dois) — PDF exige aviso ao próximo corretor — texto final ainda vai ao dono antes da Meta
- Ruling R21: empreendimento sai da frase do convite (PDF: genérico antes do aceite; doc já diz isso); região escrita "região: X"; statusCode no resultado; nota adesiva operacional; README registra que a pausa de 1 s é por execução
- Ruling R22: executeOnce no Pegar + nó que reduz o done a 1 item e só drena se nenhum envio do lote falhou (provedor fora → espera o Schedule de 1 min); folga do marcar no teste de pior caso — evita multiplicação e queima de tentativas — se errado, fila funda drena mais devagar
- Ruling R23: formTrigger v2.1 + responseMode responseNode + um respondToWebhook (json {formSubmittedText}); aviso no formDescription sobre números 8+ dígitos e datas dd/mm/aaaa; 06 sem repetição (fica) — confirmado na fonte do n8n — se errado, conferir na importação
- Ruling R24: não publicar 00 Erro — publicar = ligar, dono decide. T9 step3/4: docs/n8n-espontone-ativacao.md commit aff0e80
- Ruling R25: M3 (dedup print reentregue) adiado — corretor reenviar o mesmo print só gera comprovação repetida, banco decide — custo se errado: comprovação duplicada no painel.
- Ruling R26: filtro de preço com falsos positivos (endereço "1.250", "1.024 unidades") e negativos ("20% na entrada", "120x") estacionado — guarda troca por frase fixa, base recusa; ajustar com exemplos reais no treinamento — custo se errado: resposta boa trocada por frase fixa ou documento recusado.
- Ruling R27: envio 360dialog 4 s + 1 retry pode duplicar mensagem lenta já aceita; mantido para caber na posse — custo se errado: lead recebe parte repetida (raro).
- Ruling R28: embedding sem retry mantido (429 custa 60 s e uma tentativa, banco reentrega) — custo se errado: respostas mais lentas em pico.

- Ruling R24: o 00 Erro não foi publicado (publicar = ligar; decisão do dono). Por isso o Error Workflow dos outros fluxos fica para o passo 8 do checklist — custo: um passo manual.
