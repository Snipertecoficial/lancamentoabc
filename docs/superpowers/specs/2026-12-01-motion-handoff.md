## Handoff Spec: movimento da /experiencia (paradas vivas + voos)

### Overview
A rolagem conduz a câmera entre 8 paradas reais. Feedback do dono (01/12):
- As **paradas parecem fotos mortas** e os voos estão abaixo do esperado.
- Ao parar numa área, a pessoa deve ver **um mini vídeo vivo** daquela área: água, folhas, fogo, luzes e uma câmera respirando.
- O voo para a próxima área só começa quando ela volta a rolar.

### Layout
Não muda. Estrutura: palco fixo em tela cheia (`.sw-stage`), cópia por cena (`.sw-copy`), barra de contato fixa e conteúdo da página deslizando por cima depois do último voo.

### Design Tokens Used
| Token | Value | Usage |
|-------|-------|-------|
| `--sw-bg` | #0A1930 | Fundo do palco e dos degradês do texto |
| `--sw-ink` | #F0F5FA | Títulos, legendas |
| `--sw-accent` | #25D366 | Botão principal, ponto ativo |
| `--sw-font-display` | Playfair Display 600 | Títulos e legendas de voo |
| `--sw-font-body` | Inter 400–600 | Corpo, rótulos, botões |
| `crossfade` | 0.06 × altura da tela | Dissolve nas emendas |

### Components
| Component | Variant | Props | Notes |
|-----------|---------|-------|-------|
| Parada (`dive`) | estática | `still`, `stillMobile` | Imagem real; zoom de respiração `1 + 0.035·sin(π·p)` (fallback) |
| Parada (`dive`) | **viva** | `+ loop`, `loopMobile` | Mini vídeo em loop, gerado com **primeiro e último quadro = a imagem real** |
| Voo (`conn`) | IA | `connectors[i]` | Controlado pela rolagem (scrub); começa e termina nas imagens reais |
| Voo (`conn`) | desenhado | idem | Zoom + dissolve entre imagens reais (sem IA) |
| Legenda de voo | — | `captions[i]` | Aparece no meio do voo (pico em 50%) |

### States and Interactions
| Element | State | Behavior |
|---------|-------|----------|
| Loop da parada | Fora de alcance (> 1,6 tela) | Não baixa |
| Loop da parada | Perto (≤ 1,6 tela) | Baixa como blob, pausado |
| Loop da parada | Parada ativa, entre 12% e 88% do trecho | `play()` em loop, mudo, fade-in de 400 ms sobre a imagem |
| Loop da parada | Bordas do trecho (< 12% ou > 88%) | Fade-out para a imagem real, para emendar com o voo sem salto |
| Loop da parada | Parada não visível | `pause()` (economia de bateria) |
| Voo | Rolando | Tempo do vídeo = progresso da rolagem, com suavização (lerp 0.18) |
| Qualquer vídeo | Falha / formato errado | A imagem real fica; nada quebra |

### Responsive Behavior
| Breakpoint | Changes |
|------------|---------|
| Desktop (> 860px) | Loops e voos 16:9, 1280×720, GOP 8 |
| Mobile (≤ 860px ou toque) | Loops e voos 9:16, 540×960, GOP 4 (busca de quadro mais barata) |
| Modo leve | Sem vídeo: só imagens reais com respiração |

### Edge Cases
- **Conexão lenta:** a imagem real aparece primeiro (LCP). O loop só entra quando já baixou, então nunca aparece tela preta.
- **iOS:** vídeo mudo, com `playsinline`, preparado no primeiro toque (o mecanismo já existe no motor).
- **Rolagem rápida:** o loop pausa nas bordas e o voo assume.
- **Orçamento de peso:** celular ≤ 15 MB somando voos e loops. Cada loop no celular tem no máximo 1 MB (5 s, crf 30). Se o total passar do limite, o loop do celular fica só nas paradas principais (chegada, piscina, praça do fogo).

### Animation / Motion
| Element | Trigger | Animation | Duration | Easing |
|---------|---------|-----------|----------|--------|
| Loop da parada | Entrar no miolo da parada | Opacidade 0 → 1 | 400 ms | ease-out |
| Loop da parada | Sair para a borda | Opacidade 1 → 0 | 300 ms | ease-in |
| Título da cena | Cena ativa (opacidade > 0.35) | Palavras sobem 0,55em e aparecem, 65 ms entre palavras | 750 ms | cubic-bezier(.2,.7,.2,1) |
| Legenda de voo | Progresso do voo | Opacidade com pico em 50% | ligada à rolagem | smoothstep |

### Geração (IA local, grátis)
- **Loops:** Wan 2.2 I2V-A14B, `start = end = imagem real`, 81 quadros a 16 qps, interpolados para 24 qps. Prompt de "cinemagraph": câmera quase parada, só elementos naturais se mexem, arquitetura idêntica.
- **Voos (melhoria):** subir de 4 para 8 passos, com LoRA Lightning a 0,6, e manter Q4 (limite de memória). Reprovar voo com deformação visível por mais de 0,5 s.

### Accessibility Notes
- `prefers-reduced-motion`: nenhum loop nem voo toca. Ficam as imagens reais sem movimento.
- Vídeos com `aria-hidden="true"`: são decoração. O conteúdo está nos títulos e textos.
- Botões das cenas recebem foco por teclado na ordem das cenas. Os pontos de navegação têm `aria-label` com o nome da cena.
