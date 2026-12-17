# Ativação dos fluxos Espontone no n8n (checklist do dono)

Situação em 12/12/2026:
- Os 7 fluxos `Espontone | 00…06` estão no n8n, **desligados** e sem nenhuma credencial.
- As funções do banco que os fluxos chamam já estão na produção.
- Nada da Vitallmente foi aberto, alterado ou usado. A credencial "Vitallmente | 360dialog", que o n8n escolheu sozinho para o webhook da Entrada ao importar, foi retirada.

Faça os passos na ordem. Senhas e chaves são suas: cole-as direto no n8n ou no Supabase, nunca no chat.

| Fluxo | Id no n8n |
|---|---|
| Espontone \| 00 Erro | VVDcc8jZnlncCjps |
| Espontone \| 01 Entrada | Y2ruVD7wrGeZpv21 |
| Espontone \| 02 Conversa | tsnXZXiBmzzFb8AZ |
| Espontone \| 03 Print | SJXgEutAFdnCbq8I |
| Espontone \| 04 Saída | 4Myo6c3ZeEMzYSQt |
| Espontone \| 05 Base de conhecimento | 0PkR93vr9uNMqDJJ |
| Espontone \| 06 Manutenção | hvO9XO0EJPJjFFqL |

## 1. Liberar o login do banco para o n8n
O papel `n8n_atend` tem senha (gerada dentro do banco e guardada no Vault como `atend_n8n_db_senha`).
- **Feito em 12/12/2026:** login ligado com `alter role n8n_atend login;`. Conferido depois: sem superusuário, sem bypass de RLS, nenhum acesso direto a tabela, só as 18 funções permitidas.
- O papel só executa as funções `atend_*`. Não lê nem altera tabela nenhuma diretamente.

## 2. Criar as 5 credenciais no n8n (nomes exatos)
No n8n: Credentials > Add credential. O nome precisa ser exatamente este:

| Nome | Tipo | O que colar |
|---|---|---|
| `Espontone \| Banco (n8n_atend)` | Postgres | Host: o do **Session pooler** (Supabase > Connect, região sa-east-1). Porta 5432. Database `postgres`. User `n8n_atend.cnsmmwbqfbaimwexmtkx`. Senha: valor de `atend_n8n_db_senha` (Supabase > Vault). SSL: require. |
| `Espontone \| 360dialog` | Header Auth | Name `D360-API-KEY`; Value: a chave da API do número novo da Espontone. |
| `Espontone \| OpenAI` | OpenAI | Uma chave **só para a Espontone**, com limite de gasto definido na OpenAI. |
| `Espontone \| Webhook 360dialog` | Header Auth | Name `x-espontone-token`; Value: um token longo e aleatório, inventado por você. O mesmo valor vai no passo 4. |
| `Espontone \| Formulário base` | Basic Auth | Usuário e senha de quem vai alimentar a base de conhecimento. |

Nenhuma credencial "Vitallmente | …" pode ser escolhida em fluxo da Espontone.

## 3. Ligar as credenciais aos fluxos
Faça à mão, nó a nó: abra cada nó com aviso vermelho e escolha a credencial `Espontone | …`.
**Não reimporte os fluxos para ligar as credenciais.** Uma reimportação desfaz o que já foi acertado (configurações de privacidade dos 7 fluxos e o vínculo do 01 com o 03), cria fluxos com ids novos (a tabela acima fica errada) e, se um nome de credencial não bater, o n8n escolhe sozinho outra do mesmo tipo, que pode ser uma da Vitallmente. Confira nó por nó que nenhuma credencial "Vitallmente | …" ficou escolhida.
Os pontos que merecem atenção:
- **01 Entrada:** no nó "Receber webhook da 360dialog", volte Authentication para **Header Auth** e escolha `Espontone | Webhook 360dialog`. Hoje ele está em None, porque foi assim que a credencial da Vitallmente saiu.
- **04 Saída:** o webhook "Receber aviso do banco" fica **sem** autenticação. É de propósito: o primeiro nó confere a assinatura do banco.

Já feito:
- O nó "Chamar fluxo 03 Print" (01 Entrada) aponta para o 03 Print.
- Nos 7 fluxos: não guardar execuções bem-sucedidas nem testes manuais.
- No 03 Print: não guardar nem execuções com erro, porque elas teriam imagem e telefone.

## 4. Webhook na 360dialog
No Hub da 360dialog, no número novo:
- URL do webhook: `https://n8n.srv951814.hstgr.cloud/webhook/espontone-whatsapp` (URL de produção; ela só responde com o 01 ligado).
- Header: `x-espontone-token` com o mesmo valor do passo 2.

## 5. Templates na Meta
Cadastre os 4 templates de `docs/templates-meta-espontone.md` e espere a aprovação.
- Os textos precisam do seu OK antes de ir para a Meta.
- A Meta pode recategorizar um template (por exemplo, de utilidade para marketing). Se isso acontecer, confira o custo antes de ligar.

## 6. Aviso do banco para o 04 Saída
O banco avisa o n8n quando há mensagem na fila. Para isso falta o segredo `atend_n8n_url` = `https://n8n.srv951814.hstgr.cloud/webhook/espontone-saida`.
- Quem grava é o Claude, com o seu OK.
- Sem o segredo, o 04 ainda funciona pelo relógio de 1 minuto, só que mais devagar.

## 7. Painel
Em `lancamento.espontone.com.br/painel`, cadastre:
- os corretores (com WhatsApp);
- o horário de atendimento;
- os WhatsApp dos gestores, que recebem os alertas.

## 8. Publicar o 00 Erro e apontar os outros para ele
O n8n só deixa escolher um fluxo de erro depois que ele está publicado. Por isso este passo ficou para você.
1. Publique o `Espontone | 00 Erro`.
2. Nos outros 6 fluxos, abra Settings > Error Workflow, escolha `Espontone | 00 Erro` e salve.

## 9. Testar e ligar, nesta ordem
**00 → 04 → 03 → 01 → 02 → 06 → 05**

Teste só com números da equipe e, quando possível, primeiro pela Test URL ("Listen for test event") antes de publicar. Confira na primeira execução real:
- **04 Saída:** depois de um lote, "Drenar de novo?" volta a pegar a fila só quando todos os envios deram certo. "Pegar" roda uma vez por lote, não uma vez por linha.
- **01 → 03:** um print enviado por um corretor chega ao 03 com os campos `telefone_e164`, `midia_id`, `mime` e `wa_message_id`, e o 03 consegue ler a imagem baixada.
- **05 Base:** ao enviar o formulário, a página mostra a mensagem do fluxo (recusa ou "salvo"), não um texto genérico de sucesso.
- **02 Conversa:** a IA responde em até 3 partes e nunca fala preço, inclusive valores só com números (por exemplo "450.000" ou "entrada de 20%"). O indicador "digitando" aparece no WhatsApp do lead antes de cada parte; se o corpo do pedido não for aceito pela 360dialog, o envio continua, só sem o indicador (ajustar o corpo do nó "Mostrar digitando").
- **04 Saída, segundo lote:** deixe 5 ou mais linhas pendentes na fila e confira, numa única execução, que as 8 primeiras saem (o laço "Uma linha por vez" recebe o segundo lote). Se só 4 saírem e o resto ficar parado em `enviando`, o reset do laço não está valendo.

## 10. Formulário do site entrando na roleta
O formulário do site já sabe entrar na roleta (origem "form": o banco cria o atendimento e enfileira o template `abertura_lead_form`), mas fica **desligado** até a virada. Se ligasse antes, cada lead de agora enfileiraria uma abertura que sairia dias depois, quando o 04 fosse ligado.
1. O Claude publica a nova versão da Edge Function `submit-lead`, com o seu OK. Desligada, ela se comporta como hoje.
2. Quando o 04 Saída estiver ligado e o template `abertura_lead_form_v1` aprovado, crie no Supabase (Edge Functions > Secrets) o segredo `ATEND_FORM_ATIVO` = `1`.
3. Teste com um número da equipe pelo formulário do site: o lead aparece em Atendimentos no painel e a abertura chega no WhatsApp.
Só leads de produção entram; staging não. Se a entrada falhar, o lead continua salvo e o visitante vê sucesso normalmente.

## 11. Cuidados depois de ligar
- **Template pausado pela Meta:** a 360dialog devolve id, mas a mensagem não sai. O 04 trata como falha (`template_pausado`), tenta 3 vezes e avisa os gestores. Confira a qualidade do template no Hub.
- **Limite do número novo:** no começo, a Meta deixa falar com 250 pessoas por dia fora da janela de 24 h. Convites aos corretores e alertas aos gestores entram nessa conta.
- **Execuções com erro guardam dados de lead** (exceto no 03). Depois de olhar um erro, apague a execução em Executions.
- **Não ligue** nenhum fluxo antes de as credenciais estarem ligadas: ele falharia em todo disparo.
