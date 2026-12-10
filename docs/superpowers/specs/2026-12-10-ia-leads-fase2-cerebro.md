# IA de leads, Fase 2: o que o cérebro muda no plano

Data: 10/12/2026 · Base: desenho `2026-12-08-ia-distribuicao-leads-design.md` (seções 5, 8 a 12) e memória `ia-distribuicao-leads.md` · Fonte: cofre `C:\Users\Windows\Claude Code\Meu cerebro\`. Todos os caminhos abaixo são relativos a essa pasta. O cofre foi só lido.

Convenções: **[Inferência]** marca uma conclusão minha a partir de uma nota, e não algo que a nota diz com essas palavras. Números de cursos são alegações dos instrutores (`AGENTS.md`). Nenhuma chave, token ou ID de número foi copiado dos modelos.

## 1. Regras do cérebro que mudam ou completam a Fase 2

Só entram aqui as regras que mudam ou completam o desenho. O que o desenho já cobre não foi repetido: API oficial, "sem fonte, não sei", visão que descreve sem concluir, segredo no cofre e prazos no banco.

### Arquitetura n8n
- **Um fluxo por tarefa, com subfluxos.** Entrada, conversa, clique, print, saída, vigia e erro ficam separados. Um fluxo que faz tudo quebra. Fonte: `.claude/skills/entregar-automacao/SKILL.md` (Erros comuns); `documento/ensinamentos-aprimorados-v11.md`, cap. 6, item 1.
- **Separar quem decide de quem escreve.** Um classificador barato roda antes do LLM:
  - "ok" ou "obrigado" recebem resposta pronta por código;
  - pedido de atendente, reclamação ou irritação vão para uma pessoa;
  - certeza baixa sobre a intenção também vai para uma pessoa.

  O LLM só escreve quando é preciso texto novo. Fonte: `celulas/C123-jev-na-pratica.md` (cortes de 0,8 para pedido de atendente e de 0,6 para a certeza da intenção).
- **Dividir o agente em etapas.** A conversa, o extrator de interesse (saída JSON por parser) e a visão ficam em etapas diferentes. Um prompt que faz muitas tarefas alucina. Fonte: `celulas/C137-langchain.md` (Output Parsers, Chains); `celulas/C130-curadoria-de-imagem.md` (papéis com logs).
- **Error Workflow central.** Cada fluxo `atend` aponta, em Settings → Error Workflow, para um fluxo com Error Trigger, que registra e alerta. Use "Stop and Error" com Error Object para falha validada. Fonte: `cursos/ebooks-ibe-destilacao.md` (seção n8n, Tratamento de erros).
- **Retry On Fail só em chamada que pode repetir sem efeito duplo.** Vale para HTTP com 500 e para o LLM. No envio pela outbox, a repetição usa o id da linha de `atend_saida`. Fonte: `cursos/ebooks-ibe-destilacao.md` (Retry On Fail); os nós HTTP do modelo v2.1 usam retry. A amarração com o id da outbox é **[Inferência]**.
- **Always Output Data nas buscas**, para o fluxo não parar quando não acha o registro. Fonte: `celulas/C110-agente-vendedor-closer.md`; o nó "Get lead by phone" do modelo v2.1.
- **Fuso fixo de Brasília no workflow e na instância.** O horário de operação é calculado no banco. Fonte: `cursos/estudo-ibe-agentes-n8n.md` (Módulo 2, aula 27: "Sempre utilize o time zone do Brasil"); `cursos/ebooks-ibe-destilacao.md` (o n8n usa o fuso da instância).
- **Identificar a pessoa pelo telefone (wa_id), nunca pelo nome exibido.** O nome muda. Fonte: `celulas/C103-agente-sdr.md` (nó de pausa); `celulas/C105-agente-sdr-com-mcp-server.md` (não usar `pushName`).
- **Descartar o que não é mensagem do lead antes do agente.** Status de entrega e eco das mensagens do próprio número vão para um NoOp. Assim a IA não responde a si mesma. Fonte: `celulas/C129-n8n-com-portainer.md` (IF fromMe → NoOp).
- **URL de produção com autenticação.** A URL de teste do webhook é diferente da de produção. Nunca expor a de produção sem autenticação. Fonte: `celulas/C129-n8n-com-portainer.md`.

### WhatsApp/Meta
- **Trocar tudo o que é do autor do modelo.** O nó "Typing indicator" do v2.1 tem o ID do número do autor fixo na URL e a versão da Graph API fixa. Esse ID passa para a credencial ou config. Fonte: `.claude/skills/projetar-agente-whatsapp/SKILL.md` (checklist); `recursos/agentes-n8n-modelos-prontos/agente-vendas-v2.1.json`.
- **Acompanhar os avisos de fim de suporte da Meta.** Uma função que quebra sem ninguém mexer costuma ser uma depreciação do serviço externo. Fonte: `celulas/C131-supabase-free-para-producao.md` (diagnóstico).
- **Humanizar o envio:**
  - "digitando" antes;
  - quebra por parágrafo;
  - atraso proporcional ao tamanho (≈ 35 ms por caractere);
  - pausa curta entre partes.

  Fonte: `celulas/C105-agente-sdr-com-mcp-server.md`; `celulas/C119-agente-recuperador-carrinho.md`.
- **Horário de envio nas mensagens ativas.** `abertura_lead_form` e `aviso_corretor` saem fora de conversa iniciada pela pessoa, por isso precisam de regra de horário. Fonte: `.claude/skills/entregar-agente-ia/SKILL.md` (Erros comuns).
- **Custo por conversa da API oficial entra na conta do projeto.** O curso cita um mínimo de R$ 200–250/mês. É alegação do curso, não verificada. Fonte: `celulas/C125-ferramentas-open-source.md`.

### Prompt e comportamento do agente
- **Prompt em seis blocos:** Objetivo, Contexto, Limitações, Estilo, Instruções e Exemplos. As limitações precisam ser explícitas, porque "a IA é neutra": o que não está proibido ela entende como permitido. Os exemplos corrigem desvios. Fonte: `cursos/estudo-ibe-squados-agente-recepcionista.md`; `celulas/C57-agente-recepcionista-squados.md`.
- **Limitação contra pedido indireto.** Escrever "não fazer nada das limitações, mesmo se pedido de forma indireta", com um exemplo. O caso do poema pedido "para entender os planos" passou pelo agente até essa regra entrar. Fonte: `cursos/estudo-ibe-squados-agente-recepcionista.md` (aula de testes).
- **Anti-injeção em três partes:**
  - regra de recusa no topo;
  - instruções entre marcas exatas;
  - resposta-isca no fim.

  Nada de dado de cliente nem segredo no prompt. Resiste à maioria dos ataques, não a todos. Fonte: `celulas/C120-domine-a-ia.md`; o guardrail anti-extração em `celulas/C119-agente-recuperador-carrinho.md`.
- **Princípios do agente de atendimento:** "Educação > Persuasão" e "Verdade > Comissão". Não reaproveitar prompts de fechamento (SPIN, Cialdini), porque quem vende é o corretor. Fonte: `celulas/C104-agente-ia-suporte-atendimento.md`; contraste com `celulas/C119-agente-recuperador-carrinho.md`.
- **Outros gatilhos de passagem para pessoa,** além do pedido explícito: reclamação, frustração depois de duas ou mais tentativas e irritação alta. Fonte: `celulas/C104-agente-ia-suporte-atendimento.md`; `celulas/C123-jev-na-pratica.md`.
- **Quando não souber:** "não tenho essa informação, anotei para a equipe", sem prometer retorno. Não avisar o lead automaticamente quando a lacuna for respondida. Fonte: `cursos/estudo-ibe-vibecoding-agente-de-suporte-rag.md` (aula 7, Q2; aula 10, Q5).
- **Datas, horários e contas por código, nunca pelo modelo.** Exemplos: "hoje abre?", o prazo e a hora do print. Fonte: `celulas/C123-jev-na-pratica.md` (pontos fracos: contas e datas).
- **Temperatura baixa e memória curta.** Temperatura 0,2 e janela de 20–25 mensagens por telefone. Fonte: `celulas/C105-agente-sdr-com-mcp-server.md`; `celulas/C60-agentes-conversacionais-vibecoding.md`.
- **Prompt fixo em arquivo versionado no repositório, com testes.** Não só editado na tela do n8n. Fonte: `celulas/C131-supabase-free-para-producao.md`; `celulas/C120-domine-a-ia.md` (versionar no GitHub).

### RAG
- **Formato de cada documento-fonte:** curto, com "Válido até", dono e fonte, além de "Usar quando", "Não usar para" e uma seção "Conflitos conhecidos". Fonte: `documento/ensinamentos-aprimorados-v11.md`, cap. 38 (modelo de documento-fonte).
- **Documento vencido sai da busca.** A função de busca filtra pela validade. É melhor um "não sei" que um dado velho citado como atual. Fonte: `documento/ensinamentos-aprimorados-v11.md`, cap. 38 (ritual de validade).
- **Conflito conhecido da própria Espontone.** A LP diz "mais de 40 espaços de lazer" e o FAQ diz "mais de 30". O dono resolve antes da indexação, porque o agente não escolhe sozinho. Fonte: `documento/ensinamentos-aprimorados-v11.md`, caps. 34 e 38.
- **O que nunca entra na base:**
  - conversas brutas de WhatsApp;
  - segredos;
  - dados pessoais;
  - preço ou condição que o dono não publicaria.

  A resposta do gestor a uma lacuna entra como fato curado, sem dado do lead. Fonte: `documento/ensinamentos-aprimorados-v11.md`, cap. 38 ("o que NUNCA entra").
- **Busca:** cerca de 4 trechos de nota mais alta, desde que passem de uma nota mínima. A busca pode voltar vazia. O modelo v2.1 usa topK 10 sem mínimo. As notas reais vistas foram 0,34–0,41, e um limiar de 0,50 devolveu vazio. Fonte: `cursos/estudo-ibe-vibecoding-agente-de-suporte-rag.md` (aula 4, Q2); `cursos/estudo-ibe-agentes-ia-automacoes.md` (aulas 20–22 do RAG).
- **Lacunas.** Guardar o embedding de cada pergunta e anotar uma vez só enquanto a lacuna estiver aberta. O limiar de "mesma pergunta" sai dos testes. Um buraco que aparece três vezes vira prioridade de curadoria. Fonte: `cursos/estudo-ibe-vibecoding-agente-de-suporte-rag.md` (aula 7, Q4 e Q5); `documento/ensinamentos-aprimorados-v11.md`, cap. 38 (Rota A, item 3).
- **Custo de tokens desde o primeiro dia,** separando vetorização de busca. O painel da OpenAI não separa por aplicação. Fonte: `celulas/C79-rag-claude-code.md`; `cursos/estudo-ibe-agentes-ia-automacoes.md` (aulas 24–25).

### Visão/print
- **Pedido de visão no padrão do cérebro:**
  - listar o texto legível na ordem;
  - listar os elementos objetivos;
  - marcar trechos incertos por baixa resolução;
  - não identificar pessoas nem deduzir o que não está visível.

  Fonte: `cursos/ebooks-ibe-destilacao.md` ("Imagens — analisar").
- **Saída em JSON com campo de incerteza por item.** Avaliar com rúbricas separadas, nunca com uma nota única. Fonte: `celulas/C134-engenharia-de-harness.md` (validador em três camadas).
- **Hora e nome do print comparados no banco.** O modelo só transcreve. Fonte: `celulas/C123-jev-na-pratica.md` (contas e datas por código).
- **Modelo de imagem mais forte que o "mini" do texto.** Fonte: `celulas/C129-n8n-com-portainer.md` (Analyze Image com GPT-4o, não o mini).

### Testes e avaliação antes de produção
- **Critério de aceite escrito e aprovado pelo dono antes de construir.** Exemplo: "responde certo 27 de 30; passa para pessoa em reclamação". A prova é definida antes do teste, não depois. Fonte: `.claude/skills/entregar-agente-ia/SKILL.md` (fase 1); `celulas/C132-mcp-anuncios-evento.md`.
- **Cerca de 30 conversas reais, anonimizadas e em português,** incluindo os casos ruins. A planilha das conversas testadas é a evidência. Fonte: `.claude/skills/entregar-agente-ia/SKILL.md` (fase 4); `.claude/skills/entregar-automacao/SKILL.md` (fase 5); `celulas/C123-jev-na-pratica.md`.
- **Casos ruins do print:**
  - imagem ilegível;
  - de outro app;
  - cortada;
  - o mesmo arquivo reenviado;
  - mensagem sem imagem.

  Fonte: `.claude/skills/entregar-automacao/SKILL.md` (fase 5: "incluindo os ruins").
- **Testar todos os gatilhos de passagem para pessoa,** além de áudio, imagem e limites de custo. Fonte: `.claude/skills/entregar-agente-ia/SKILL.md` (fase 4).
- **Teste com leigo e teste adversarial,** com pedido direto e indireto. Repetir em conversa nova depois de cada correção. Fonte: `cursos/estudo-ibe-squados-agente-recepcionista.md`.
- **Eval com Promptfoo.** O juiz é de outra família de modelo, há limite de latência (15 s no chat) e casos duros: se todos passam com 100%, o teste não serve. O kit está em `recursos/fundamentos-analisar-modelos-ia/`. Fonte: `celulas/C71-fundamentos.md`.
- **Validador em três camadas:**
  - regra determinística (exemplo: a resposta contém "R$" → reprova);
  - juiz com rúbricas;
  - pessoa revendo uma amostra de pelo menos 10% por tipo.

  Quem avalia não é quem executou. Fonte: `celulas/C134-engenharia-de-harness.md`.
- **Fixar a versão do modelo depois de calibrar.** Fonte: `celulas/C123-jev-na-pratica.md`.
- **Reset da memória por telefone,** para refazer cada cenário do zero com os números da equipe. Fonte: `celulas/C105-agente-sdr-com-mcp-server.md` (Chat Memory Manager).
- **pinData só em desenvolvimento,** e apagado antes de ativar. Os dois modelos de vendas vêm com pinData. Fonte: `cursos/ebooks-ibe-destilacao.md`; `celulas/C119-agente-recuperador-carrinho.md`.

### Segurança/LGPD
- **Retenção definida para todo dado pessoal,** não só para os prints: conversas, transcrições de áudio, resumos e interesse. Cada um com base legal e finalidade. Fonte: `documento/ensinamentos-aprimorados-v11.md` (cap. 31, linha "LGPD em projetos de clientes").
- **Nada de dado pessoal nos metadados de execução do n8n.** O nó "Execution Data" do v2.1 grava telefone e nome. Usar o id do atendimento. Fonte: estrutura de `recursos/agentes-n8n-modelos-prontos/agente-vendas-v2.1.json`; a regra "sem dado pessoal em eventos" é do desenho.
- **Ler os termos de retenção e de treino do provedor de IA e de visão** antes de mandar conversas e prints. Fonte: `documento/ensinamentos-aprimorados-v11.md`, cap. 36 ("Grátis tem endereço").
- **Acesso proporcional.** Cada credencial tem só as ações necessárias e revogação rápida. Uma chave exposta está queimada: troca na hora. Cada ambiente e cada projeto têm a própria chave. Fonte: `celulas/C121-estruturar-projeto-claude-code.md`; `celulas/C131-supabase-free-para-producao.md`.
- **Auditoria LGPD antes de publicar,** com `/lgpd-audit` e decisão jurídica humana. Fonte: `documento/ensinamentos-aprimorados-v11.md`, cap. 3.
- **Toda conversa avisa que é IA e tem passagem para pessoa.** Fonte: `AGENTS.md` (Regras).

### Operação e monitoramento
- **Monitor mínimo em três camadas,** só com sinais que mudam uma decisão:
  - infraestrutura: CPU e memória do VPS compartilhado;
  - uso: entradas e convites;
  - experiência: a mensagem chega? há erros da Meta ou da IA?

  Fonte: `celulas/C132-mcp-anuncios-evento.md`.
- **Planilha de ação:** sinal, limite, responsável nomeado (nunca "a equipe") e primeira ação. Fonte: `celulas/C132-mcp-anuncios-evento.md`.
- **Triagem de alerta antes de agir:**
  1. algo essencial parou?
  2. o sistema fez o esperado?
  3. bateu no teto?
  4. falta evidência?

  Não reiniciar servidor saudável por causa de teto de provedor. Fonte: `celulas/C132-mcp-anuncios-evento.md`.
- **Contingência de provedor** de IA e de transcrição, testada e autorizada antes. A comunicação diz quem é afetado, o que foi feito e a hora da próxima atualização. Fonte: `celulas/C132-mcp-anuncios-evento.md`.
- **Registrar mudança de estado, não cada tick.** Os cerca de 17 mil eventos por dia de `aguardando_corretor` e `erro_varredura` (pendência da memória) são ruído. Fonte: `celulas/C132-mcp-anuncios-evento.md` (regra do painel); `celulas/C134-engenharia-de-harness.md` (freios).
- **Vigia como "smoke test" só de leitura,** com duas guardas e wakeups espaçados. O vigia cuida de ritmo, orçamento e parada, não de conteúdo. Fonte: `celulas/C134-engenharia-de-harness.md` (supervisor, heartbeat, smoke test).
- **Quatro travas de gasto:**
  - tamanho da entrada (texto e áudio);
  - quem usa (telefone);
  - quanto cada um pode gastar por dia;
  - teto total.

  Fonte: `celulas/C131-supabase-free-para-producao.md`.
- **Erros gravados em tabela própria.** Os logs do Supabase gratuito duram um dia. Diagnóstico em quatro passos: rodou? falhou? chegou a resposta? o que falta? Fonte: `celulas/C131-supabase-free-para-producao.md`.
- **Depois do piloto:**
  - revisão semanal por amostragem;
  - toda sexta, a lista dos documentos que vencem;
  - manutenção mensal.

  Fonte: `documento/ensinamentos-aprimorados-v11.md`, cap. 6 (item 6) e cap. 38 (ritual de validade); `.claude/skills/entregar-agente-ia/SKILL.md` (fase 6).

### Entrega ao dono
- **O mapa do fluxo em Draw.io (.drawio, XML no repositório) vira o manual.** A frase de uso: "quando entrar um corretor novo, mostra este arquivo". Fonte: `celulas/C133-diagramar-processo-draw-io.md`; `.claude/skills/entregar-automacao/SKILL.md` (fase 6).
- **Treinar quem opera.** Os corretores aprendem os botões, os 30 s, o print e o que gera ocorrência. O gestor aprende as filas e a revisão. Fonte: `.claude/skills/entregar-agente-ia/SKILL.md` (fase 5).
- **Documentação de passagem em HANDOFF e BUGLOG.** O status de cada item é "feito e verificado", "feito, não verificado" ou "não feito". Fonte: `celulas/C121-estruturar-projeto-claude-code.md`.
- **Aceite do dono com evidência** (planilha de testes) antes de avançar para a Fase 3/4. Fonte: `.claude/skills/entregar-agente-ia/SKILL.md` (portões).

## 2. Conflitos com o desenho aprovado

| # | O desenho diz | O cérebro diz | Recomendo |
|---|---|---|---|
| 1 | Fase 4 (§12), decisão do dono: virada no primeiro dia, todas as portas no número novo, IA responde sozinha com revisão diária. | Começar em número de teste, com as respostas da primeira semana revistas pelo dono, e só promover depois de medir erro e transferência (`documento/ensinamentos-aprimorados-v11.md`, cap. 6). Uma semana em paralelo com o processo manual (`.claude/skills/entregar-automacao/SKILL.md`, fase 5). Critério de aceite antes (`.claude/skills/entregar-agente-ia/SKILL.md`). | Manter a decisão do dono, mas pôr um **portão numérico** no fim da Fase 2: o critério aprovado por ele precisa ser atingido nos testes com a equipe antes da Fase 4. Ter também um plano escrito de volta ao número humano em minutos. É opcional virar primeiro só os botões do site e depois os anúncios. Motivo: a decisão é do dono, mas sem portão não há prova de que está pronto. |
| 2 | §8.2: reaproveitar o agrupamento de mensagens picadas (≈ 8 s) do modelo, que usa Redis + Wait dentro do n8n. | A fila fica numa tabela com "timeout", e um segundo fluxo lê a tabela e responde (`celulas/C103-agente-sdr.md`; `celulas/C105-agente-sdr-com-mcp-server.md`). | **Agrupar no banco.** A mensagem é gravada com `responder_apos`, e a varredura de 5 s (ou um fluxo leitor) dispara a resposta. É coerente com a abordagem A: nenhum prazo vive no n8n, e uma reinicialização não perde a mensagem. |
| 3 | §8.2: "busca no RAG como ferramenta", e o agente decide quando buscar. | O curso de RAG recomenda a busca automática para agente de dúvidas, "sem risco de esquecer de consultar". O modelo v2.1 manda usar a ferramenta antes de qualquer resposta (`cursos/estudo-ibe-vibecoding-agente-de-suporte-rag.md`, aula 3, Q2; `recursos/agentes-n8n-modelos-prontos/agente-vendas-v2.1.json`). | **Busca automática** em toda mensagem com conteúdo, depois que o classificador descartar "ok/obrigado". A regra máxima é "sem fonte, não sei", e o embedding custa US$ 0,02 por milhão de tokens (`celulas/C79-rag-claude-code.md`). |
| 4 | §8.2: "memória em Postgres (últimas ~20 mensagens)", herdada do nó Postgres Chat Memory do modelo (tabela própria do n8n). | O contexto vem da tabela de interações do próprio sistema (`cursos/estudo-ibe-agentes-n8n.md`, Módulo 2, aulas 19 e 28). O histórico é único por lead (objetivo 6 do desenho). | **Montar a janela de contexto a partir de `atend_mensagens`** por função `atend_*`, sem uma segunda cópia em `n8n_chat_histories`. **[Inferência]** Também evita dar ao papel `n8n_atend` escrita em tabela fora das funções. |
| 5 | Nada sobre citação de fonte. | Toda resposta sobre a empresa cita gaveta, documento e validade; sem a linha de fonte é rascunho (`documento/ensinamentos-aprimorados-v11.md`, cap. 38, regra de ouro). | **Citação interna, não para o lead.** Gravar os ids dos trechos usados e a validade em `atend_mensagens` ou `atend_eventos`. A revisão diária vê de onde veio cada frase. |
| 6 | §11: guardar no n8n só as execuções com erro, por 7 dias, e o print fora dos logs. | Salvar o progresso da execução guarda os dados de cada etapa (`cursos/ebooks-ibe-destilacao.md`, configurações do workflow). Uma execução com erro no fluxo do print guardaria o binário no n8n compartilhado. | No fluxo do print, **subir para o Storage no primeiro passo e descartar o binário**. Nesse fluxo, não salvar dados de execução, nem com erro. **[Inferência]** Sem isso, a regra "print fora dos logs" falha justamente quando há erro. |

## 3. Checklists de entrega aplicados

### `entregar-agente-ia` (`.claude/skills/entregar-agente-ia/SKILL.md`)

| Fase | Item | Estado no desenho |
|---|---|---|
| 1 | Objetivo e métricas | Coberto (§1, §2, §13). A meta de erro da IA está "a combinar". |
| 1 | Quem responde pelo cliente | Parcial: o dono. Gestor e plantão ainda sem nome (§14.4). |
| 1 | Base de conhecimento | Falta: documentos aprovados (§14.6). |
| 1 | ~30 conversas reais | Falta. |
| 1 | **Critério de aceite escrito e aprovado (portão)** | **Falta.** |
| 2 | Template, arquitetura, stack e riscos decididos | Coberto (abordagem A, v2.1/v3.1, §2 anti-objetivos). |
| 3 | Plano em etapas pequenas; adaptar sem subir cru | Coberto (SDD; "Reescrito" em §8.2). |
| 3 | Segredos fora | Coberto (§11). |
| 3 | Travas de gasto e cache | Parcial: só o teto mensal (§14.3). Faltam as travas por entrada e por telefone e o cache de resposta pronta. |
| 4 | Conversas reais rodadas, com planilha de evidência | Falta (§12 diz só "números da equipe"). |
| 4 | Todos os gatilhos de passagem para pessoa | Parcial: só o pedido explícito. |
| 4 | Áudio e imagem | Parcial: print sim; áudio do lead e casos ruins não. |
| 4 | Limites de custo testados; versão do modelo fixada | Falta. |
| 5 | Remover pinData; credenciais do dono | Credenciais cobertas. Remover pinData falta como passo explícito. |
| 5 | Treinar a equipe (corretores e gestor) | Falta. |
| 5 | Documentar (HANDOFF, mapa) e aceite assinado | Falta. |
| 6 | Monitor mínimo e triagem | Parcial: vigia e alerta reserva. Sem responsáveis nem planilha de ação. |
| 6 | Revisão por amostragem e manutenção mensal | Parcial: revisão diária só no piloto. |
| — | Aviso de IA, consentimento, horário de envio | Aviso coberto. Consentimento parcial (`/privacidade`). Horário dos templates ativos falta. |
| — | Lista "o que o cérebro não cobre" | Esta lista. Pesquisar na documentação oficial: verificação de assinatura dos webhooks da Meta; categorias, preço e aprovação de templates; limites de envio e qualidade do número; payload de botões de resposta rápida; isolamento de projetos num n8n compartilhado; índice do pgvector (HNSW/IVFFlat) para a base. |

### `entregar-automacao` (`.claude/skills/entregar-automacao/SKILL.md`)

| Fase | Item | Estado no desenho |
|---|---|---|
| 1 | Mapa do processo aprovado (Draw.io) | Parcial: diagrama em texto no §5 e no §7. Falta o `.drawio` que vira manual. |
| 1 | Perguntas de dados: origem, volume, destino, quem é avisado, o que fazer na falha | Coberto (§1, §5, §8; 20 formulários e 216 cliques em 30 dias). |
| 2 | Métrica antes e depois | Parcial: hoje o WhatsApp "não deixa rastro", então não há linha de base do tempo até o primeiro contato. Medir na primeira semana. |
| 3 | Ferramenta decidida | Coberto (n8n self-hosted, decisão do dono). |
| 4 | Versão mais simples primeiro | Parcial: Meta/Google ficaram para a Fase 5. A Fase 2 ainda é grande. Fatiar: entrada + registro, depois conversa, depois roleta, depois print. |
| 4 | Exceções para fila humana; registrar cada execução | Coberto (fila prioritária, revisão do gestor, `atend_eventos`). |
| 5 | 20–30 casos reais anonimizados, incluindo os ruins | Falta. |
| 5 | Comparar item a item com o processo manual; uma semana em paralelo | Falta (ver conflito 1). |
| 6 | Credenciais em nome do cliente | Coberto (o dono digita). |
| 6 | Treinar quem opera; mapa como manual; documentação de passagem | Falta. |
| 7 | Revisão semanal por amostragem; monitor e triagem; manutenção mensal | Parcial. |
| — | Erro comum: ação externa sem confirmação humana na primeira fase | Assumido pelo dono no piloto: a IA fala com o lead sozinha. Mitigado pela revisão diária e pelo portão do conflito 1. |

## 4. Modelos n8n reaproveitáveis

Estrutura vista em `recursos/agentes-n8n-modelos-prontos/agente-vendas-v2.1.json` (75 nós) e `v3.1.json` (87 nós), `recursos/academia-n8n-com-portainer/exemplo.json` (17 nós) e no guia `recursos/academia-jev-na-pratica/agente-whatsapp-jev/LEIA-ME-fluxo.md`. Nada foi copiado.

**Reaproveitar (padrão ou nó):**
- **Normalização e tipo de mensagem.** Um Set de normalização, depois um Switch por tipo (texto, áudio, imagem). Em seguida, Convert to File, transcrição e Merge, para tudo chegar ao agente num campo só. Fontes: v2.1 (`NORMALIZE`, `typeMessage`); `exemplo.json` (`Tipo da Mensagem`, `CONVERT TO MP3/JPG`).
- **Ramo de imagem** do `exemplo.json` como esqueleto do fluxo do print. Trocar o prompt pelo do §1 (visão) e salvar no Storage antes de analisar.
- **Envio picado:** `breakResponse` (Split Out) → Loop Over Items → Wait curto. Mais o "Typing indicator" pela Cloud API, com o ID do número vindo da credencial ou config.
- **Configurações de nó:** `retryOnFail` nos HTTP, `alwaysOutputData` nas buscas, `onError: continueRegularOutput` onde a falha é esperada.
- **Classificador antes do LLM**, do fluxo do Jev: Switch para resposta pronta, LLM, pessoa ou ignorar. Das três formas de envio do arquivo, ligar só a Cloud API e apagar as outras.
- **Reset de memória por Manual Trigger,** para os testes (`celulas/C105-agente-sdr-com-mcp-server.md`).
- **"Ferramenta de atualizar o lead"** (`update_lead_information`) como ideia, mas reescrita como chamada a uma função `atend_*`.

**Não reaproveitar:**
- **Chatwoot** (envio, nota, atribuir, "Stop AI"): o desenho decidiu sem Chatwoot.
- **Redis** (buffer e dedupe com TTL de 180 s): o dedupe vai pelo `wa_message_id` único e o buffer pelo banco (conflito 2).
- **Nó "Settings"**, que tem campos de token de acesso: segredo só no cofre de credenciais.
- **Nós Supabase / Supabase Vector Store / supabaseTool:** dependem da credencial da API do Supabase, e não do papel `n8n_atend`. Usar o nó Postgres chamando as funções. **[Inferência]** sobre o tipo de credencial desses nós.
- **Vector Store com topK 10, sem nota mínima, e descrição "use em qualquer mensagem; se não achar, 'Não sei responder'":** a busca e o limiar ficam numa função SQL que filtra pela validade.
- **Postgres Chat Memory** (conflito 4).
- **"Execution Data" com telefone e nome:** gravar só o id do atendimento.
- **ElevenLabs / resposta em áudio:** fora do escopo.
- **"Add to followup":** follow-up é não-objetivo (§2).
- **Switch DEF (Descoberta/Encantamento/Fechamento) do v3.1** por atribuição no CRM, e o prompt "Descoberta", que força perguntas.
- **Webhook sem autenticação, pinData e o ID do número do autor.**
- **Nós da Evolution API.**

## 5. Lacunas (só o dono responde)

1. **Critério de aceite antes da virada.** Qual número mínimo (por exemplo, X de 30 conversas certas, 0 respostas com preço, 100% dos pedidos de atendente transferidos) libera a Fase 4? A virada continua "tudo no primeiro dia" ou primeiro o site e depois os anúncios? (`.claude/skills/entregar-agente-ia/SKILL.md`; `documento/ensinamentos-aprimorados-v11.md`, cap. 6)
2. **Retenção do histórico.** Por quanto tempo ficam conversas, transcrições de áudio, resumo e interesse do lead, e com qual base legal? Só os prints têm prazo (90 dias). (`documento/ensinamentos-aprimorados-v11.md`, cap. 31)
3. **Provedor de IA e de visão.** Qual provedor recebe conversas e prints, e quais são os termos de retenção e treino? A chave e o teto de gasto ficam separados da conta OpenAI da Vitallmente? (`documento/ensinamentos-aprimorados-v11.md`, cap. 36, "Grátis tem endereço"; `celulas/C131-supabase-free-para-producao.md`)
4. **n8n compartilhado.** O dono aceita rodar no mesmo n8n da Vitallmente (credenciais, execuções e carga no mesmo lugar) ou prefere instância ou container separado? O cérebro não cobre isso. (`celulas/C121-estruturar-projeto-claude-code.md`, acesso proporcional)
5. **Dono de cada documento do RAG.** Quem é o dono, com que validade, e quem decide conflitos como "40 × 30 espaços de lazer"? (`documento/ensinamentos-aprimorados-v11.md`, caps. 34 e 38)
6. **Responsável por cada alerta.** Quem atende cada alerta (nome, não "a equipe") e qual contingência está autorizada se a IA ou a Meta cair? (`celulas/C132-mcp-anuncios-evento.md`)
7. **Pausar a IA no número dela.** Depois do aceite, o gestor ou o corretor podem silenciar a IA para um lead, como no padrão "pausa quando a pessoa assume"? (`celulas/C103-agente-sdr.md`; `celulas/C105-agente-sdr-com-mcp-server.md`)
8. **Texto da abertura e do aviso.** Qual o texto do aviso "sou uma assistente virtual", da saída para falar com uma pessoa e do opt-out? Em que horário as mensagens ativas (abertura de formulário, aviso ao corretor) podem sair? (`AGENTS.md`; `.claude/skills/entregar-agente-ia/SKILL.md`)
