// The immersive journey (/experiencia): each stop is a real render; the connectors are the camera
// flights between stops. Media lives in public/exp (img = posters, vid = scroll-scrubbed clips).
// Unit type shown in the apartment + floor plan stops: type 02 until the owner picks the flagship.

const img = (n) => `/exp/img/${n}.webp`;
const imgM = (n) => `/exp/img/${n}-m.webp`;
// Stops are the real stills themselves (the engine breathes them on scroll); only the flights
// between stops are video. This keeps the phone download within the 15 MB budget.
const media = (n) => ({ still: img(n), stillMobile: imgM(n) });

export const EXP_MESSAGES = {
  ceu: "Oi! Vi a experiência do lançamento na divisa Santo André/SBC e quero receber as condições.",
  apartamento: "Oi! Quero receber a planta do apartamento do lançamento em SBC.",
  planta: "Oi! Quero falar com um corretor sobre as plantas e condições do lançamento em SBC.",
};

export const IMMERSIVE_SCENES = [
  { id: "exp-ceu", label: "A região", ...media("ceu"), scroll: 1.1, linger: 0.35,
    eyebrow: "Lançamento · Divisa Santo André / São Bernardo",
    title: "A 2 minutos do Shopping Metrópole.",
    body: "Av. Pereira Barreto. Role para chegar.",
    tags: ["Imagens meramente ilustrativas"] }, // the fixed bar already offers WhatsApp here
  { id: "exp-fachada", label: "As torres", ...media("alta"), linger: 0.4,
    eyebrow: "O condomínio",
    title: "Duas torres com lazer de clube.",
    body: "Plantas de 60 a 74 m², 2 ou 3 dormitórios, com varanda." },
  { id: "exp-rua", label: "Chegada", ...media("rua"), linger: 0.4,
    eyebrow: "Chegada",
    title: "Portaria, paisagismo e palmeiras.",
    body: "Conheça o decorado antes de todo mundo.",
    cta: { primary: { label: "Agendar visita ao decorado", kind: "lead" } } },
  { id: "exp-piscina", label: "Piscina", ...media("piscina"), linger: 0.45,
    eyebrow: "Lazer de resort",
    title: "Piscina com deck e palmeiras.",
    body: "Mais de 40 espaços de lazer no condomínio.",
    tags: ["Piscina", "Deck molhado", "Bar"] },
  { id: "exp-bar", label: "Bar da piscina", ...media("bar"), linger: 0.4,
    eyebrow: "Bar da piscina",
    title: "O fim de tarde é aqui.",
    body: "Sem sair de casa.",
    cta: { primary: { label: "Ver todos os itens de lazer", kind: "scroll", target: "lazer" } } },
  { id: "exp-gourmet", label: "Gourmet", ...media("churras"), linger: 0.4,
    eyebrow: "Espaço gourmet",
    title: "Churrasco com a família toda.",
    body: "Churrasqueira com pergolado e mesa para os amigos." },
  { id: "exp-fogo", label: "Praça do fogo", ...media("fogo"), linger: 0.4,
    eyebrow: "Praça do fogo",
    title: "A noite também tem lugar.",
    body: "Agende uma visita e veja de perto.",
    cta: { primary: { label: "Quero visitar", kind: "lead" } } },
  { id: "exp-apartamento", label: "Seu apartamento", ...media("apartamento"), scroll: 1.1, linger: 0.45,
    eyebrow: "Seu apartamento",
    title: "Espaço para a família toda.",
    body: "Cozinha integrada à mesa de jantar. Decorado de referência, imagem meramente ilustrativa.",
    cta: { primary: { label: "Receber a planta no WhatsApp", kind: "whatsapp", message: "apartamento" } } },
  { id: "exp-planta", label: "A planta", ...media("planta"), scroll: 1.2, linger: 0.3,
    eyebrow: "Condições de lançamento",
    title: "2 ou 3 dormitórios, de 60 a 74 m².",
    body: "Um corretor envia as plantas, os valores e as condições de lançamento para a sua família.",
    cta: { primary: { label: "Quero receber as plantas", kind: "lead" },
           secondary: { label: "Falar no WhatsApp", kind: "whatsapp", message: "planta" } } },
];

// Between stops, in order (length = scenes - 1). Stops 0→1, 7→8 and 6→7 are designed transitions
// (zoom + dissolve between real images); the rest are AI flights anchored on both real images.
const LEGS = ["ceu_alta", "alta_rua", "rua_piscina", "piscina_bar", "bar_churras", "churras_fogo", "fogo_apartamento", "apartamento_planta"];
export const IMMERSIVE_CONNECTORS = LEGS.map((l) => `/exp/vid/${l}.mp4`);
export const IMMERSIVE_CONNECTORS_MOBILE = LEGS.map((l) => `/exp/vid/${l}-m.mp4`);
