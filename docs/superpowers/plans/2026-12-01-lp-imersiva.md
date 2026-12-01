# Página imersiva (/experiencia): plano de implementação

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Publicar `/experiencia` no site atual: a rolagem conduz a câmera por 6 cenas reais com voos entre elas, com contato em toda cena, a página completa abaixo (lazer, localização, formulário, FAQ) e, depois da aprovação do dono, um teste A/B contra `/`.

**Architecture:**
- O motor vanilla do scroll-world vira um módulo (`src/lib/immersive/scrubEngine.js`) montado por um componente React. A configuração das cenas fica em `src/data/immersiveScenes.js`.
- Vídeos e pôsteres ficam em `public/exp/` (servidos pela Hostgator via FTP, como o resto).
- Formulário, modal, WhatsApp, Radar e GTM são **reutilizados**, sem cópia.

**Tech Stack:** React 18 (CRA/craco), Tailwind, Jest (craco test), ffmpeg + ComfyUI/Wan 2.2 local (só para gerar os vídeos).

**Spec:** `docs/superpowers/specs/2026-12-01-lp-imersiva-design.md`

## Global Constraints

- Lead continua saindo só por `LeadForm` → `submit-lead` (painel + RD). Nenhum envio novo de dados pessoais.
- Sem dados pessoais em URL, href ou evento (regra do Radar).
- O nome do projeto não entra em UTMs, nomes de campanha nem anúncios.
- Cores e tipografia do site atual: fundo `#0A1930`, texto `#F0F5FA`, verde WhatsApp `#25D366`, fontes já carregadas no site.
- Primeira tela no celular com LCP ≤ 2,5 s em 4G simulado; vídeo do celular ≤ 15 MB somando todos os trechos; PC ≤ 40 MB.
- Toda parada de cena é uma imagem real da pasta `Landscape Imagens`. Voo com elemento inventado e visível por mais de cerca de 0,5 s é refeito ou trocado por transição desenhada.
- "Imagens meramente ilustrativas" visível na primeira cena e no rodapé.
- `prefers-reduced-motion`, `saveData`, `deviceMemory ≤ 2` ou busca de quadro lenta (média > 120 ms) ativam o modo leve: imagens reais, sem vídeo, mesmos textos e botões.

## Review Focus

1. **Visitante que rola muito rápido no celular** (flick até o fim): espera-se que a página chegue ao formulário sem travar a tela nem deixar vídeo preto.
2. **Visitante que recusa cookies:** espera-se que os botões, o modal, o formulário e o WhatsApp funcionem igual. O Radar só registra de forma anônima.
3. **iPhone/Safari:** sem `deviceMemory`; a cena não pode aparecer em branco antes do primeiro toque.
4. **Formulário com falha de rede:** espera-se a mesma mensagem de "fale pelo WhatsApp" e a mesma nova tentativa de envio da página atual.
5. **Voltar (rolar para cima):** espera-se que os voos toquem ao contrário sem salto nas emendas.

---

### Task 1: Vídeos e pôsteres das 6 cenas

**Files:**
- Create: `tools/immersive/encode.sh` (codifica quadros do ComfyUI → mp4 de rolagem; cria clipes de "parada" a partir das imagens reais)
- Create: `frontend/public/exp/` com:
  - `img/<cena>.webp` e `img/<cena>-m.webp`;
  - `vid/hold_<cena>.mp4` e `-m`;
  - `vid/<de>_<para>.mp4` e `-m`.

**Interfaces:**
- Produces: nomes de arquivo usados pela Task 2. Cenas, em ordem: `ceu`, `chegada` (âncoras `alta`, `rua`), `piscina`, `bar`, `churrasqueira`, `fogo`, `apartamento`, `planta`.

- [ ] **Step 1:** `encode.sh <padrão_de_quadros> <saida> <crf> <gop>`, que interpola de 16 para 24 qps (`minterpolate`), aplica `unsharp`, `-an`, `+faststart`. Desktop: crf 22, GOP 8. Celular: crf 28, GOP 4.
- [ ] **Step 2:** `hold <ancora> <w> <h> <saida>`: 3 s a 24 qps com respiro de zoom `1+0.035·sin(π·n/71)`, começando e terminando no quadro real exato.
- [ ] **Step 3:** Transições desenhadas sem IA (`ceu→chegada`, `fogo→apartamento`, `apartamento→planta`): zoom de 1,0 para 1,6 no quadro de saída com desfoque de movimento crescente, dissolvendo no quadro real de entrada. Gerar com ffmpeg (`zoompan` + `xfade=fade`), 2 s.
- [ ] **Step 4:** Voos de IA prontos e aprovados no controle de qualidade:
  - `alta_rua`, `rua_piscina`, `piscina_bar`, `bar_churras`, `churras_fogo`, nos formatos 16:9 e 9:16;
  - voo reprovado é refeito com outra semente (até 3 tentativas) ou vira transição desenhada.
- [ ] **Step 5:** Conferir os orçamentos de tamanho com `du -c frontend/public/exp/vid/*-m.mp4` (≤ 15 MB) e com o total do desktop (≤ 40 MB). Se passar, subir o crf do maior arquivo e recodificar.
- [ ] **Step 6:** Commit: `feat(exp): immersive scene media`.

### Task 2: Motor de rolagem como módulo + configuração das cenas

**Files:**
- Create: `frontend/src/lib/immersive/scrubEngine.js` (porta de `scrub-engine.js` como `export function mountScrollWorld(container, config)`)
- Create: `frontend/src/data/immersiveScenes.js`
- Test: `frontend/src/lib/immersive/__tests__/immersiveScenes.test.js`

**Interfaces:**
- `mountScrollWorld(container, config) → { destroy(): void }`. `destroy` remove os ouvintes de scroll/resize/touch, revoga os blob URLs e esvazia o container.
- `config.onSection(index: number)`: chamado quando a cena ativa muda.
- `config.lite: boolean`: modo leve, sem vídeo.
- `IMMERSIVE_SCENES: Array<{ id, label, still, stillMobile, clip, clipMobile, eyebrow, title, body, tags, cta: { kind: "whatsapp"|"lead", label, message? } }>`.
- `IMMERSIVE_CONNECTORS: string[]` e `IMMERSIVE_CONNECTORS_MOBILE: string[]`, cada um com `length === IMMERSIVE_SCENES.length - 1`.

- [ ] **Step 1: Teste**
```js
test("cada cena tem id exp-*, imagens nos dois formatos e um botão", () => {
  IMMERSIVE_SCENES.forEach((s) => {
    expect(s.id).toMatch(/^exp-[a-z]+$/);
    expect(s.still).toMatch(/^\/exp\/img\/.+\.webp$/);
    expect(s.stillMobile).toMatch(/-m\.webp$/);
    expect(["whatsapp", "lead"]).toContain(s.cta.kind);
  });
  expect(IMMERSIVE_CONNECTORS).toHaveLength(IMMERSIVE_SCENES.length - 1);
  expect(IMMERSIVE_CONNECTORS_MOBILE).toHaveLength(IMMERSIVE_SCENES.length - 1);
});
test("nenhum texto ou mensagem de cena contém dados pessoais nem o nome do projeto", () => {
  const all = JSON.stringify(IMMERSIVE_SCENES);
  expect(all).not.toMatch(/landscape/i);
});
```
- [ ] **Step 2:** Rodar `CI=true npx craco test --watchAll=false immersiveScenes`. Espera-se FAIL.
- [ ] **Step 3:** Escrever os dois arquivos.
  - Os textos das cenas seguem a tabela da seção 5 do desenho.
  - Cenas 5 e 6 usam o tipo 02 (`DECORADO_02_02` + `DECORADO_02_OP01_FINAL R01`) até o dono escolher o carro-chefe.
  - O porte do motor também ganha `destroy`, `onSection` e `lite`.
- [ ] **Step 4:** O teste passa.
- [ ] **Step 5:** Commit.

### Task 3: Página /experiencia

**Files:**
- Create: `frontend/src/components/immersive/ImmersiveJourney.jsx`
- Create: `frontend/src/components/immersive/ExperienceCtaBar.jsx`
- Create: `frontend/src/components/ExperiencePage.jsx`
- Modify: `frontend/src/App.js`, adicionando `<Route path="/experiencia" element={<ExperiencePage />} />` (lazy)
- Modify: `frontend/src/lib/whatsapp.js`, adicionando uma entrada `WA_MESSAGES.exp_<cena>` por cena
- Test: `frontend/src/components/__tests__/ExperiencePage.test.jsx`

**Interfaces:**
- Consumes: `IMMERSIVE_SCENES`, `mountScrollWorld`, `useLeadCapture().open({ source })`, `openWhatsAppDirect(message, location)`, `track` do Radar.
- `ImmersiveJourney` monta o motor no `useEffect` e chama `destroy()` no cleanup. Em cada `onSection(i)` emite `track("section_view", { seconds }, { section: scene.id })` ao sair da cena (mesmo formato do coletor `sections.js`). Os botões de cena chamam o WhatsApp ou o modal com `source = scene.id`.
- `ExperiencePage`, em ordem:
  1. `LeadCaptureProvider` (com `floating={false}`; a barra substitui o botão flutuante);
  2. `ImmersiveJourney`;
  3. `<section id="lazer">` com `LeisureGallery`;
  4. `LocationSection`;
  5. `FinalForm`;
  6. `FAQ`;
  7. `Footer`;
  8. `CookieConsent`;
  9. `ExperienceCtaBar` fixa.

- [ ] **Step 1: Testes** (mock de `scrubEngine` e do Radar):
  - renderiza a barra com "Receber condições no WhatsApp" e "Quero ser contatado";
  - "Quero ser contatado" chama `open({ source: "exp-bar" })`;
  - renderiza o formulário (`#conversion-form-espontone`), o FAQ e a seção `#lazer`;
  - o desmontar chama `destroy` do motor;
  - em `prefers-reduced-motion`, `mountScrollWorld` recebe `lite: true`.
- [ ] **Step 2:** Os testes falham. **Step 3:** Implementar. **Step 4:** Passam com a suíte inteira (`CI=true npx craco test --watchAll=false`, mais de 459 testes).
- [ ] **Step 5:** Commit.

### Task 4: Modo leve automático

**Files:**
- Create: `frontend/src/lib/immersive/liteMode.js`
- Test: `frontend/src/lib/immersive/__tests__/liteMode.test.js`

**Interfaces:**
- `shouldStartLite(): boolean`: verdadeiro se houver reduced-motion, `navigator.connection.saveData` ou `navigator.deviceMemory <= 2`.
- `watchSeekHealth(video, onSlow)`: chama `onSlow` uma vez se a média de `seeking → seeked` das últimas 8 buscas passar de 120 ms, ou se o primeiro quadro demorar mais de 2 s.

- [ ] **Step 1:** Testes:
  - cada critério isolado liga o modo leve;
  - nenhum deles ligado: o modo leve não liga;
  - `watchSeekHealth` dispara com buscas falsas de 200 ms e não dispara com 50 ms.
- [ ] **Step 2–4:** Falha, implementação, passa. O `ImmersiveJourney` remonta o motor com `lite: true` quando `onSlow` dispara.
- [ ] **Step 5:** Commit.

### Task 5: Verificação no navegador e publicação para o dono

- [ ] **Step 1:** `CI=true npm run build` sem erro.
- [ ] **Step 2:** Abrir o build em `lp-build` e percorrer a página:
  - em 1440×900 e em 375×812;
  - com CPU 6× mais lenta e rede 4G lenta simuladas;
  - medindo LCP (`PerformanceObserver`, ≤ 2,5 s no celular) e o tamanho baixado;
  - confirmando que não há erro no console e que o vídeo usado é o 720×1280 no celular.
- [ ] **Step 3:** Enviar um lead de teste em `staging` pelo formulário da página e confirmar no painel que ele não vai para a RD (regra de produção).
- [ ] **Step 4:** Publicar para revisão do dono: link privado da página (artifact) ou deploy em `/experiencia` **somente com o OK dele** (push no master).

### Task 6 (só depois do OK do dono): teste A/B

**Files:** `frontend/src/lib/experiment.js`, `frontend/src/App.js` e o painel (funil por versão).
- Sorteio 50/50 guardado em `localStorage` (com try/catch e sorteio de novo se a leitura falhar), feito antes da primeira pintura.
- O evento `experiment` `{ variant: "classic"|"immersive" }` é enviado uma vez por sessão.
- No painel, a taxa de intenção por versão: `form_start` + `whatsapp_click` + `lead_submitted` por visita.
