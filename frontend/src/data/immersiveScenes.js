// The immersive journey (/experiencia): each stop is a real render; the connectors are the camera
// flights between stops. Media lives in public/exp (img = posters, vid = scroll-scrubbed clips).
// Unit type shown in the apartment + floor plan stops: type 02 until the owner picks the flagship.

const img = (n) => `/exp/img/${n}.webp`;
const imgM = (n) => `/exp/img/${n}-m.webp`;
// Stops are the real stills themselves (the engine breathes them on scroll); only the flights
// between stops are video. This keeps the phone download within the 15 MB budget.
const media = (n) => ({ still: img(n), stillMobile: imgM(n) });

// Copy follows the live landing (hero, FAQ, offer block) and the funnel: all leads with an intent
// chose "morar", so the journey sells family life. Sequence: hook (location) -> proof (product,
// mobility) -> desire (leisure, home) -> urgency (launch, limited units) -> action (price table).
// Buttons climb a commitment ladder: early stops offer looks (tour video, map, leisure), later
// stops ask for the decision (visit, floor plan, price table). No price on the page.
export const EXP_MESSAGES = {
  bar: "Oi! Quero receber as condições exclusivas do lançamento na divisa Santo André/SBC.", // = hero CTA
  apartamento: "Oi! Quero receber a planta e os valores do apartamento do lançamento na divisa Santo André/SBC.",
  planta: "Oi! Quero receber a tabela e as condições de lançamento dos apartamentos na divisa Santo André/SBC.",
};

export const IMMERSIVE_SCENES = [
  { id: "exp-ceu", label: "A região", ...media("ceu"), scroll: 1.1, linger: 0.35,
    eyebrow: "Lançamento · Divisa Santo André / São Bernardo",
    title: "Apartamentos na planta a 2 minutos do Shopping Metrópole.",
    body: "Av. Pereira Barreto. Role a tela e entre no seu futuro apartamento.",
    tags: ["Imagens meramente ilustrativas"] }, // the fixed bar already offers WhatsApp here
  { id: "exp-fachada", label: "As torres", ...media("alta"), linger: 0.4,
    eyebrow: "Lançamento · unidades limitadas",
    title: "Duas torres. Vida de clube.",
    body: "2 ou 3 dorms com suíte e varanda gourmet, de 60 a 75 m², com 1 ou 2 vagas.",
    tags: ["2 ou 3 dorms", "Suíte", "Varanda gourmet"],
    cta: { primary: { label: "Assistir ao tour em vídeo", kind: "scroll", target: "tour" } } },
  { id: "exp-rua", label: "Localização", ...media("rua"), linger: 0.4,
    eyebrow: "Localização",
    title: "Metrô Tamanduateí em 20 minutos.",
    body: "Pertinho do trólebus e da futura estação do BRT-ABC, na divisa com Santo André.",
    cta: { primary: { label: "Ver a localização no mapa", kind: "scroll", target: "localizacao" } } },
  { id: "exp-piscina", label: "Lazer", ...media("piscina"), linger: 0.45,
    eyebrow: "Lazer de resort",
    title: "Mais de 40 espaços de lazer.",
    body: "Piscina com deck e palmeiras, sem sair de casa.",
    tags: ["Piscina", "Deck", "Bar da piscina"] },
  { id: "exp-bar", label: "Bar da piscina", ...media("bar"), linger: 0.4,
    eyebrow: "Bar da piscina",
    title: "Fim de tarde de férias, todo dia.",
    body: "O fim de semana da família começa aqui, sem sair do condomínio.",
    cta: { primary: { label: "Ver os 40 espaços de lazer", kind: "scroll", target: "lazer" } } },
  { id: "exp-gourmet", label: "Gourmet", ...media("churras"), linger: 0.4,
    eyebrow: "Espaço gourmet",
    title: "Churrasco com a família toda.",
    body: "Pergolado, churrasqueira e mesa longa para receber os amigos." },
  { id: "exp-fogo", label: "Praça do fogo", ...media("fogo"), linger: 0.4,
    eyebrow: "Praça do fogo",
    title: "As noites também são suas.",
    body: "Venha ver de perto. Um corretor acompanha a sua visita ao decorado.",
    cta: { primary: { label: "Quero visitar o decorado", kind: "lead" } } },
  { id: "exp-apartamento", label: "Seu apartamento", ...media("apartamento"), scroll: 1.1, linger: 0.45,
    eyebrow: "Seu apartamento",
    title: "Espaço para a família toda.",
    body: "Cozinha integrada à mesa de jantar e varanda gourmet. Decorado de referência, imagem meramente ilustrativa.",
    cta: { primary: { label: "Receber a planta no WhatsApp", kind: "whatsapp", message: "apartamento" } } },
  { id: "exp-planta", label: "Garanta sua unidade", ...media("planta"), scroll: 1.2, linger: 0.3,
    eyebrow: "Oferta por tempo limitado",
    title: "Garanta sua unidade no lançamento.",
    body: "2 ou 3 dorms, de 60 a 75 m². Um corretor envia as plantas, a tabela e as condições de lançamento.",
    cta: { primary: { label: "Quero receber a tabela", kind: "lead" },
           secondary: { label: "Falar com um corretor", kind: "whatsapp", message: "planta" } } },
];

// Between stops, in order (length = scenes - 1). Stops 0→1, 7→8 and 6→7 are designed transitions
// (zoom + dissolve between real images); the rest are AI flights anchored on both real images.
const LEGS = ["ceu_alta", "alta_rua", "rua_piscina", "piscina_bar", "bar_churras", "churras_fogo", "fogo_apartamento", "apartamento_planta"];
export const IMMERSIVE_CONNECTORS = LEGS.map((l) => `/exp/vid/${l}.mp4`);
export const IMMERSIVE_CONNECTORS_MOBILE = LEGS.map((l) => `/exp/vid/${l}-m.mp4`);
