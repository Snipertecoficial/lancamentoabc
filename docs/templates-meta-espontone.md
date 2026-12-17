# Templates do WhatsApp da IA de atendimento (Espontone)

Textos para cadastrar na Meta (Gerenciador do WhatsApp, pela 360dialog). O fluxo `Espontone | 04 Saída` envia estes nomes, em `pt_BR`, com as variáveis na ordem abaixo. Quem cadastra é o dono; este arquivo só traz o texto.

## Antes de cadastrar

- **Categoria: Utilidade (utility)** nos quatro. A Meta recategoriza para Marketing qualquer template de utilidade com tom promocional (convite, oferta, urgência de venda), e Marketing custa cerca de 9 vezes mais por mensagem. Por isso os textos são operacionais e secos: nada de preço, desconto, "aproveite" ou "garanta".
- **Aprovação** leva até 24 h. Cadastre tudo antes de ativar o fluxo 04; enquanto o template não estiver aprovado, a 360dialog recusa o envio e a linha da fila vai para falha depois de 3 tentativas.
- **Número novo** só alcança 250 pessoas por dia fora da janela de 24 h no início. O fluxo envia um template por vez, com 1 s de intervalo.
- **Variáveis:** o fluxo manda cada variável em uma linha só, sem tabulação, com até 200 caracteres, e usa "—" quando o banco não tem o dado. A Meta não aceita variável no começo nem no fim do corpo, e exige exemplo de preenchimento ao cadastrar (os exemplos abaixo).
- **Idioma:** Português (BR), código `pt_BR`.
- Nenhum texto cita preço nem o nome do empreendimento comercial; o convite ao corretor também não leva nome nem telefone do lead (isso só aparece depois do aceite).

## `convite_corretor_v1`

- **Para:** corretor da vez. **Categoria:** utility. **Banco:** `convite_corretor` com `convite_id`, `interesse`, `origem`, `prazo_s`, `botoes` e, em redistribuição, `contato_anterior`.
- **Corpo:**

> Você tem um novo lead! Um cliente demonstrou interesse em um empreendimento da Espontone. Interesse: {{1}}. Origem: {{2}}. Prazo para resposta: {{3}}. Observação: {{4}}. Toque em um dos botões abaixo para responder.

- **Variáveis e exemplos:** {{1}} interesse em uma frase (ex.: `Moradia, 2 dormitórios, região: ABC`, `Investimento`, ou `Interesse ainda não informado`); {{2}} origem (ex.: `formulário do site`; também `WhatsApp`, `anúncio da Meta`, `anúncio do Google`); {{3}} prazo sempre em segundos (ex.: `30 segundos`); {{4}} observação: `primeiro contato`, ou, quando o banco informa `contato_anterior`, `este cliente pode já ter sido contatado por outro corretor; confira antes de abordar` (o nome do outro corretor não vai no texto).
- **Botões (resposta rápida):** `ACEITAR LEAD` e `RECUSAR`, nessa ordem (como no escopo). O fluxo preenche o payload com `aceitar:<id do convite>` e `recusar:<id do convite>`; o fluxo 01 Entrada lê esse payload.
- **Por quê:** é o aviso operacional que abre a janela de aceite do corretor. Sem nome nem telefone do lead, nem nome do empreendimento, antes do aceite (LGPD e regra da distribuição).

## `alerta_gestor_v1`

- **Para:** gestor ou plantão. **Categoria:** utility. **Banco:** `alerta_gestor` com `tipo` e, conforme o tipo, `ciclo`, `limite`, `quantidade`, `corretor_id`, `saida_id`.
- **Corpo:**

> Alerta do atendimento de leads da Espontone: {{1}}. Detalhe: {{2}}. Confira o painel de atendimento.

- **Variáveis e exemplos:** {{1}} o tipo do alerta em uma frase (ex.: `nenhum corretor aceitou o lead mesmo depois de novos ciclos`, `a IA atingiu o limite diário de respostas`, `vigia: fila de envio parada`); {{2}} o detalhe (ex.: `ciclo 2`, `limite de 200 por dia`, `4 ocorrências`, ou `—`). Ids internos não vão no texto.
- **Por quê:** avisa a pessoa responsável que algo da operação precisa de ação humana. Sem link: o texto só manda abrir o painel.

## `aviso_corretor_v1`

- **Para:** corretor dono do cliente. **Categoria:** utility. **Banco:** `aviso_corretor` com `primeiro_nome`.
- **Corpo:**

> Aviso de atendimento: seu cliente {{1}} voltou a entrar em contato com a Espontone. Retome a conversa quando puder.

- **Variáveis e exemplos:** {{1}} primeiro nome do cliente (ex.: `Cliente Teste`).
- **Por quê:** o cliente de um corretor voltou a escrever ou entrou de novo; como o corretor pode estar fora da janela de 24 h, só um template chega. O primeiro nome aqui é permitido porque o corretor já é o dono do atendimento.

## `abertura_lead_form_v1`

- **Para:** lead que veio de formulário (primeiro contato fora da janela de 24 h). **Categoria:** utility. **Banco:** `abertura_lead_form` com `nome`.
- **Corpo:**

> Olá, {{1}}! Aqui é a assistente virtual da Espontone. Recebi o seu contato pelo formulário e posso ajudar por aqui. O que você procura em um imóvel?

- **Variáveis e exemplos:** {{1}} primeiro nome do lead (ex.: `Cliente Teste`).
- **Por quê:** é a resposta ao formulário que o próprio lead preencheu, e abre a conversa com uma pergunta aberta. A IA se apresenta como assistente virtual. Sem preço, condição, prazo ou unidade.

## Fora desta lista

- `limite_ia_lead` (do resumo da tarefa) não é um template: no banco é só um evento (`atend_evento_unico`) e nada entra na fila de saída com esse nome. Se um dia entrar, o fluxo marca a linha como falha `template_desconhecido`, sem enviar.
- `aviso_redistribuicao` (do desenho original) também não é enfileirado pelo banco hoje.
- Respostas ao lead dentro da janela de 24 h não usam template: saem como texto livre (linha da fila com `texto`).
