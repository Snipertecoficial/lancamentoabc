import { IMMERSIVE_SCENES, IMMERSIVE_CONNECTORS, IMMERSIVE_CONNECTORS_MOBILE, IMMERSIVE_CAPTIONS, IMMERSIVE_NOTE, EXP_MESSAGES } from "@/data/immersiveScenes";

test("cada cena para numa imagem real nos dois formatos (sem vídeo nas paradas)", () => {
  IMMERSIVE_SCENES.forEach((s) => {
    expect(s.id).toMatch(/^exp-[a-z]+$/);
    expect(s.still).toMatch(/^\/exp\/img\/[a-z]+\.webp(\?v=\d+)?$/);
    expect(s.stillMobile).toMatch(/^\/exp\/img\/[a-z]+-m\.webp(\?v=\d+)?$/);
    expect(s.clip).toBeUndefined();
    expect(s.title).toBeTruthy();
  });
  expect(new Set(IMMERSIVE_SCENES.map((s) => s.id)).size).toBe(IMMERSIVE_SCENES.length);
});

test("paradas vivas: todas menos a planta têm mini vídeo em loop nos dois formatos", () => {
  IMMERSIVE_SCENES.filter((s) => s.id !== "exp-planta").forEach((s) => {
    expect(s.loop).toMatch(/^\/exp\/vid\/loop_[a-z]+\.mp4(\?v=\d+)?$/);
    expect(s.loopMobile).toMatch(/^\/exp\/vid\/loop_[a-z]+-m\.mp4(\?v=\d+)?$/);
  });
  expect(IMMERSIVE_SCENES.find((s) => s.id === "exp-planta").loop).toBeUndefined();
});

test("um trecho de voo entre cada par de cenas, nos dois formatos", () => {
  expect(IMMERSIVE_CONNECTORS).toHaveLength(IMMERSIVE_SCENES.length - 1);
  expect(IMMERSIVE_CONNECTORS_MOBILE).toHaveLength(IMMERSIVE_SCENES.length - 1);
  IMMERSIVE_CONNECTORS_MOBILE.forEach((c) => expect(c).toMatch(/-m\.mp4(\?v=\d+)?$/));
});

test("todo botão de cena tem um destino válido e as mensagens de WhatsApp existem", () => {
  const buttons = IMMERSIVE_SCENES.flatMap((s) => (s.cta ? [s.cta.primary, s.cta.secondary].filter(Boolean) : []));
  expect(buttons.length).toBeGreaterThanOrEqual(5);
  buttons.forEach((b) => {
    expect(["whatsapp", "lead", "scroll"]).toContain(b.kind);
    if (b.kind === "whatsapp") expect(EXP_MESSAGES[b.message]).toBeTruthy();
    if (b.kind === "scroll") expect(b.target).toBeTruthy();
  });
});

test("aviso de imagens ilustrativas fica fixo e discreto; narração para cada voo; nome do projeto e preço não aparecem", () => {
  expect(IMMERSIVE_NOTE).toMatch(/meramente ilustrativas/i);
  expect(IMMERSIVE_CAPTIONS).toHaveLength(IMMERSIVE_CONNECTORS.length);
  expect(JSON.stringify({ IMMERSIVE_SCENES, EXP_MESSAGES })).not.toMatch(/R\$|parcelas? (desde|a partir)/i);
  expect(JSON.stringify({ IMMERSIVE_SCENES, EXP_MESSAGES })).not.toMatch(/landscape/i);
});
