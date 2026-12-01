# Página imersiva do lançamento: desenho

Data: 01/12/2026. Situação: aguardando aprovação do dono.

## 1. O que é e por quê

Uma página nova do lançamento, rolável, em que a rolagem conduz uma câmera de cinema. Ela começa no céu da cidade, desce até o prédio, entra pela portaria, passa pelo lazer, entra no apartamento decorado e termina na planta, junto com o pedido de contato. A sensação é de "já estar lá dentro". Funciona no PC (roda do mouse) e no celular (dedo).

Por que agora: o funil real de 17/11 a 01/12 (871 visitas, 89% celular, 92% Google Ads) mostra o seguinte.
- Metade das visitas sai com cerca de 13 s (mediana).
- Só 29% chegam ao formulário e só 13% à galeria 3D.
- Os cliques mais comuns não são de intenção de compra: cookies, FAQ, som do vídeo, menu. O botão de WhatsApp do topo teve 25 sessões.
- 33 pessoas começaram o formulário e 11 viraram lead.
- O vídeo atual prende: 49% dão play.

A aposta é que uma experiência que prende nos primeiros segundos, e que pede o contato dentro da experiência, aumenta os leads por visita.

**Sucesso:** a página nova gera mais leads por visita do que a atual, num teste dividido de pelo menos 14 dias, medido no painel. Visual bonito não é sucesso se não converter.

## 2. Objetivos, não-objetivos e anti-objetivos

**Objetivos**
- Viagem contínua guiada pela rolagem, com 6 cenas e sem cortes visíveis, no PC e no celular.
- Pedido de contato em cada cena, ligado ao que se vê, mais uma barra de contato fixa.
- Primeira tela visível em menos de 2 s no celular em 4G.
- Medição por cena no painel: em qual cena a pessoa desiste e de qual cena vem o clique.

**Não-objetivos (agora)**
- Passeio livre 3D (andar para onde quiser). Precisaria do modelo 3D do prédio, que não temos.
- Substituir a página atual antes de o teste dividido provar o resultado.
- Novo sistema de leads: continua o mesmo envio para o painel e para a RD.

**Anti-objetivos (seria fracasso mesmo funcionando)**
- Mostrar algo que não existe no empreendimento: andar a mais, piscina com outro formato, vista inventada. Num lançamento imobiliário isso vira problema de confiança e de lei.
- Página que trava ou demora no Android simples.
- Rolagem "sequestrada", que prende a tela e irrita.
- Esconder o contato atrás da experiência: a pessoa precisa conseguir falar com o corretor a qualquer momento.

## 3. Restrições

- **Material:** 56 imagens 3D finais na pasta `Landscape Imagens`, o vídeo do tour atual e o logotipo. Não há modelo 3D.
  - Os formatos variam: fachadas quadradas (4000×4000), nível da rua 4000×3428, lazer 4000×2000 a 4000×2250, plantas humanizadas 4000×3600 vistas de cima, decorados 3500×1575 a 3500×1969.
  - `DECORADO_02_01` tem só 2000×800 e **não serve de âncora**.
  - `PADDAN_PEREIRABARRETO.jpg` é uma **foto aérea real** da cidade (10000×3720) **sem o prédio**.
- **Custo:** o dono pediu ferramentas gratuitas.
  - Higgsfield: conta grátis, 10 créditos (não paga nem 1 vídeo).
  - Monid: US$ 1 de saldo (1 teste barato).
  - Máquina local: RTX 5070 de 12 GB, 455 GB livres em disco.
- **Público:** celular em pé, Android médio, 4G, vindo de anúncio do Google. A nota de velocidade da página afeta o custo do clique.
- **Integrações que não podem quebrar:** envio de lead (`submit-lead` → painel + RD), Radar (eventos e consentimento de cookies), GTM (conversão do Google Ads em `generate_lead`), WhatsApp com mensagem pronta.
- **Regra de marca:** o nome do projeto não entra em anúncios, nomes de campanha nem UTMs.

## 4. Caminhos considerados

| Caminho | Como seria | Por que sim / por que não |
|---|---|---|
| Unreal Engine de verdade | Modelar o prédio e renderizar os voos no Unreal (grátis) | Sem modelo 3D do prédio não há o que renderizar. Remodelar a partir das imagens é trabalho de semanas e sairia diferente do projeto real. **Descartado agora.** Volta se a construtora fornecer o arquivo 3D (Revit/SketchUp/FBX). |
| Unreal por streaming (Pixel Streaming) | O visitante joga uma cena 3D rodando num servidor | Precisa do modelo 3D e de servidor com placa de vídeo pago por hora; no 4G trava. **Descartado.** |
| Profundidade nas imagens (2.5D) | Cada imagem ganha profundidade e a câmera avança um pouco | Grátis, fiel e leve, mas é "paralaxe", não voo. Halo nas bordas. **Fica como versão leve** para aparelho fraco. |
| Voo por IA pago (Higgsfield/Monid) | Seedance 2.0 gera os voos entre as imagens | Melhor qualidade conhecida e ferramenta pronta, mas custa cerca de US$ 25 a 60 para PC + celular. **Fica como melhoria opcional**, trecho a trecho, se o grátis não atingir a qualidade. |
| **Voo por IA local, grátis (escolhido)** | Modelo aberto Wan 2.2 I2V-A14B (único da família que aceita primeiro + último quadro) rodando na RTX 5070 via ComfyUI | Custo zero. Cada transição começa e termina numa imagem real, o que limita o que a IA pode inventar. Mas tem limites. Nos 12 GB da placa ele precisa da versão compactada (GGUF) com descarga para a memória do PC. Isso leva dezenas de minutos por trecho. A saída nativa é 720p a 16 quadros/s, e por isso usamos interpolação de quadros (RIFE) para 24–30 quadros/s e ampliação grátis para o PC. A RTX 5070 exige PyTorch com CUDA 12.8, que o ComfyUI Desktop já traz. Instalar o ComfyUI e baixar cerca de 30 GB de modelos. |

**Escolha:** voos locais grátis (Wan 2.2) ancorados nas imagens reais, tocados pela rolagem com o motor do `scroll-world`, com a versão 2.5D/imagens para aparelhos fracos. Se algum trecho não ficar à altura, esse trecho específico vai para o Seedance pago, com o OK do dono para o valor.

## 5. A viagem (cenas)

Cada cena fica "parada" numa imagem real enquanto o texto aparece. As transições entre cenas são os voos. Nomes de arquivo da pasta `Landscape Imagens`:

| # | Cena | Imagem real (âncora) | Mensagem | Botão da cena |
|---|---|---|---|---|
| 1 | Céu da cidade | `PADDAN_PEREIRABARRETO.jpg` (foto real) | Divisa Santo André/São Bernardo, a 2 min do Shopping Metrópole | Receber condições no WhatsApp |
| 2 | Chegada | `FACHADA PERSPECTIVA ALTA CONJUNTO ANOITECENDO.jpg` → `FACHADA_NIVEL_RUA.jpg` | Torres, portaria, o condomínio | Agendar visita ao decorado |
| 3 | Lazer de resort | `PISCINA_01.jpg` → `BAR_PISCINA.jpg` | Piscina com deck, bar da piscina | Ver todos os itens de lazer |
| 4 | Convivência | `CHURRASQUEIRA.jpg` → `PRACA_FOGO.jpg` | Gourmet, praça do fogo | Quero visitar |
| 5 | Seu apartamento | decorado do tipo escolhido (`DECORADO_01_01` ou `DECORADO_02_02`) | Sala integrada com varanda | Receber a planta no WhatsApp |
| 6 | Planta + fechamento | planta humanizada **do mesmo tipo** da cena 5 (`DECORADO_01_OP01_FINAL` ou `DECORADO_02_OP01_FINAL R01`) | Plantas, condições, formulário | Formulário completo |

**Tipos de transição.** Um voo de IA só acontece entre duas imagens que mostram espaços vizinhos com luz parecida. Nos demais casos usamos uma transição desenhada: mergulho com zoom e desfoque de movimento, depois dissolve para a próxima imagem real. Nada é inventado nela.

| Transição | Tipo | Motivo |
|---|---|---|
| 1 céu → 2 fachada | Desenhada | A foto aérea é real e não tem o prédio: um voo de IA colocaria torres na cidade |
| 2 fachada alta → rua | Voo de IA | Mesmo prédio e entardecer |
| 2 rua → 3 piscina | Voo de IA (risco alto; plano B: desenhada) | Atravessa a portaria até o lazer |
| 3 piscina → bar | Voo de IA | Espaços vizinhos, mesma luz |
| 3 bar → 4 churrasqueira | Voo de IA (confirmar vizinhança no `MASTERPLAN`) | Mesmo pavimento de lazer |
| 4 churrasqueira → praça do fogo | Voo de IA (confirmar no `MASTERPLAN`) | |
| 4 → 5 apartamento | Desenhada | Sai do lazer externo para dentro da unidade |
| 5 → 6 planta | Desenhada | A câmera "sobe" e a sala vira a planta vista de cima; uma IA derreteria a geometria |

São até **5 voos de IA** em cada formato, e cada um pode cair para transição desenhada se não passar no controle de qualidade.

Depois da cena 6 vem uma área comum (sem rolagem conduzida) com a grade dos ~30 itens de lazer, a localização, o FAQ, o formulário e o rodapé (privacidade). Reaproveita o que a página atual já tem.

**Câmera:** steadicam atravessando portas e subida suave em áreas abertas, sem nunca voltar para trás no meio de um voo. Cada voo tem **primeiro e último quadro fixos nas imagens reais**, e com isso toda parada é uma imagem real do projeto.

Consequência aceita: a câmera chega quase parada em cada âncora. Isso é proposital, porque a parada é onde o texto e o botão aparecem. A zona de respiro (linger) do motor esconde a desaceleração, e ao voltar a rolar a câmera arranca de novo. O risco de "recuo" que o scroll-world aponta para último quadro fixo é tratado no controle de qualidade: o voo que recuar é refeito.

## 6. Celular x PC

- **PC:** cadeia 16:9, gerada em 720p, interpolada para 24–30 quadros/s e ampliada para 1080p com ampliador grátis (Real-ESRGAN).
- **Celular:** cadeia própria em pé (9:16), não um corte do vídeo deitado.
  - Os quadros de partida e de chegada são **recortes em pé das imagens reais**, com pixels reais e centrados no ponto de interesse de cada cena.
  - Toda âncora tem pelo menos 1575 px de altura, o que dá um recorte de 886 px ou mais de largura, acima dos 720 necessários. Por isso `DECORADO_02_01` ficou de fora.
  - Nada é inventado nas bordas.
  - Vídeo em 720 de largura, quadros-chave curtos (GOP 4) para o dedo "voar" sem travar.
  - São duas gerações independentes, e o controle de qualidade é feito nas duas. A regra de rejeitar qualquer elemento inventado vale para cada uma.
- **Rolagem:** a câmera segue a rolagem com suavização. Cada cena tem uma zona de "respiro" (linger), onde a câmera desacelera enquanto o texto e o botão aparecem.
  - A rolagem nunca fica presa.
  - Um flick rápido no celular só adianta a viagem, sem borrão, porque o motor junta os pedidos de quadro.
- **Aparelho fraco, modo economia de dados ou "reduzir movimento":** a página troca sozinha para as imagens reais com leve movimento de câmera em CSS, com o mesmo texto e os mesmos botões. Critérios: `navigator.deviceMemory ≤ 2` (só existe no Chrome/Android), `saveData`, `prefers-reduced-motion`, primeiro quadro do vídeo demorando mais de 2 s para pintar, ou buscas de quadro demorando mais de 120 ms na média durante a rolagem. As duas últimas medições funcionam em qualquer navegador, inclusive no Safari do iPhone.

## 7. Conversão (sem perder os gatilhos)

- **Barra fixa embaixo**, sempre visível: "Receber condições no WhatsApp" e "Quero ser contatado" (abre o formulário em modal; reaproveita o `LeadCaptureProvider`).
- **Botão por cena**, com a mensagem de WhatsApp pré-preenchida com o contexto da cena (ex.: "Quero receber a planta do apartamento").
- **Formulário completo no fechamento:** nome, WhatsApp, e-mail e intenção. O e-mail fica com destaque, porque a RD só aceita lead com e-mail. Continua opcional para não derrubar a conversão.
- **Gatilhos atuais mantidos:** "parcelas desde…" só depois de o dono confirmar o valor, lançamento/condições de lançamento, prova (construtora, CRECI) e localização.
- **Sem pop-up de saída e sem cronômetro falso:** prejudicam a confiança.

## 8. Medição

- Cada cena dispara `section_view` com id próprio (`exp-ceu`, `exp-chegada`, `exp-lazer`, `exp-convivencia`, `exp-apartamento`, `exp-planta`). O Radar já agrega isso.
- Os cliques nos botões de cena e na barra viram `cta_click` / `whatsapp_click` com o id da cena.
- Novo indicador no painel: funil por cena (quantos chegaram em cada cena e de qual cena veio o lead).
- **Teste dividido no próprio site, sem mexer no Google Ads.** Quem chega em `/` pela primeira vez é sorteado: 50% veem a página atual e 50% a nova.
  - O sorteio fica guardado no navegador, e a pessoa volta sempre para a mesma versão.
  - As duas versões estão no mesmo app, e o sorteio acontece antes da primeira pintura, sem redirecionamento e sem custo de velocidade.
  - Isso funciona igual para Performance Max e para pesquisa, que não permitem dividir a URL final de forma limpa.
  - O painel marca cada sessão com a versão.
- **Como decidir.** Com cerca de 1 lead por dia, 14 dias dão uns 5 leads por versão, pouco para concluir. A decisão usa a **taxa de intenção por visita**: inícios de formulário + cliques de WhatsApp + leads, divididos pelas visitas. Com ~870 visitas a cada 2 semanas, já dá para ver diferença. O teste roda até 21 dias e os leads entram como confirmação.

## 9. Velocidade (limites)

- **Primeira tela no celular:** imagem da cena 1 em WebP (≤ 150 KB) mais texto e botão. Visível em menos de 2 s no 4G (LCP ≤ 2,5 s). O vídeo só começa a baixar depois.
- Cada trecho de vídeo baixa só quando a pessoa está a uma cena de distância.
- Total de vídeo baixado ao percorrer tudo: celular ≤ 15 MB, PC ≤ 40 MB.
- Página de comparação: Lighthouse mobile ≥ 80 em desempenho.

## 10. Verdade do produto (controle de qualidade da IA)

- Toda parada é uma imagem real.
- Cada voo é revisado quadro a quadro em velocidade reduzida, e é rejeitado se aparecer um elemento que não existe nas imagens (andar, torre, formato de piscina, vista).
- Trechos curtos (4 a 5 s) com o meio do voo em movimento rápido reduzem o espaço para invenção.
- Rodapé e cena 1 com "Imagens meramente ilustrativas", como já é praxe no lançamento.

## 11. Fases

0. **Teste de uma transição (prova):** instalar ComfyUI + Wan 2.2 I2V-A14B na máquina e gerar piscina → bar (o voo mais provável de dar certo) e rua → piscina (o mais difícil) em 16:9 e em 9:16. Montar uma página mínima e testar:
   - no PC;
   - no celular do dono;
   - num perfil de Android médio simulado, com processador 6× mais lento e rede 4G lenta.
   - O dono aprova ou não a qualidade.
   - Se não aprovar, comparar com 1 trecho Seedance de US$ 1 (Monid) antes de decidir.
1. **Cadeia completa:** 5 transições × 2 formatos, controle de qualidade, codificação.
2. **Página:** `/experiencia` no mesmo site React, com o motor de rolagem, os textos, a barra, os botões, o modo leve e os eventos.
3. **Teste dividido** no Google Ads e leitura no painel após 14 dias.

## 12. O que fica para quem constrói

- Ajuste fino de qual recorte em pé usar em cada imagem.
- Duração de cada trecho e quanto de rolagem cada cena ocupa.
- Textos finais de cada cena (o dono revisa antes de publicar).
- Configuração exata do fluxo no ComfyUI (nível de compactação GGUF do Wan 2.2 I2V-A14B, descarga para RAM, passos de amostragem).
- Desenho fino das transições desenhadas (duração, desfoque, curva do zoom).

## 13. Pendências do dono

- **Qual tipo de apartamento é o carro-chefe** (tipo 01, 02 ou 03) para as cenas 5 e 6. Decorado e planta precisam ser do mesmo tipo.

- Confirmar o valor "parcelas desde R$ 3.900" e qualquer condição de Black Friday antes de entrar na página.
- Se a construtora tiver o arquivo 3D do prédio, pedir: isso abre o caminho do Unreal de verdade no futuro.
- Autorizar a instalação do ComfyUI e o download dos modelos (cerca de 30 GB, gratuitos, de código aberto).
