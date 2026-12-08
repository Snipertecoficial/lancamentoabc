// The immersive journey (/experiencia): each stop is a real render; the connectors are the camera
// flights between stops. Media lives in public/exp (img = stills, vid = scroll-scrubbed flights).
//
// Story: "a day in your life" in the condo, opening on the towers at dusk (the most cinematic render)
// so the very first scroll triggers a real flight down from the towers that dives into the leisure
// deck: the towers show once, and every stop after them is a leisure render from the gallery. The funnel says all leads with
// an intent chose "morar": the copy speaks to a family, in the second person, short and sensory.
// Buttons climb a commitment ladder: early stops offer looks (map, leisure), later stops ask for the
// decision (visit, floor plan, price table). No price on the page.

// Media version, on every journey file: the server lets browsers keep /exp for 30 days, so bump it
// whenever any still or clip changes (and phones never mix a cached old crop with a new one at a seam).
const VM = "?v=2";
const img = (n) => `/exp/img/${n}.webp${VM}`;
const imgM = (n) => `/exp/img/${n}-m.webp${VM}`;
// Stops are the real stills themselves (the engine breathes them on scroll); only the flights
// between stops are video. This keeps the phone download within the 15 MB budget.
const media = (n) => ({ still: img(n), stillMobile: imgM(n) });
// A living stop also has a short ambient loop (water, leaves, fire, light) that plays while the
// visitor rests there; it starts and ends on the same real still (ping-pong), so it never pops.
// copyMobile "top": on phones the copy sits at the top, because the stop's subject is low in the frame.
const living = (n) => ({ ...media(n), loop: `/exp/vid/loop_${n}.mp4${VM}`, loopMobile: `/exp/vid/loop_${n}-m.mp4${VM}` });

export const IMMERSIVE_NOTE = "Imagens meramente ilustrativas";

export const EXP_MESSAGES = {
  bar: "Oi! Quero receber as condições exclusivas do lançamento na divisa Santo André/SBC.", // = hero CTA
  apartamento: "Oi! Quero receber a planta e os valores do apartamento do lançamento na divisa Santo André/SBC.",
  planta: "Oi! Quero receber a tabela e as condições de lançamento dos apartamentos na divisa Santo André/SBC.",
};

export const IMMERSIVE_SCENES = [
  { id: "exp-chegada", label: "Boas-vindas", ...living("alta"), scroll: 1.2, linger: 0.35,
    eyebrow: "Lançamento · Divisa Santo André / São Bernardo",
    title: "Bem-vindo ao seu novo endereço.",
    body: "Apartamentos na planta na Av. Pereira Barreto, a 2 minutos do Shopping Metrópole. Role a tela para entrar." },
  { id: "exp-kids", label: "Playground", ...living("kids"), copyMobile: "top", linger: 0.4,
    eyebrow: "Sábado, 9h",
    title: "As crianças acordam querendo descer.",
    body: "Playground ao ar livre, brinquedoteca e salão de festas infantil no condomínio." },
  { id: "exp-coberta", label: "Piscina coberta", ...living("coberta"), copyMobile: "top", linger: 0.4,
    eyebrow: "Faça sol ou chuva",
    title: "Choveu? A piscina é coberta.",
    body: "Piscina coberta com vista para a cidade e espreguiçadeiras para relaxar." },
  { id: "exp-piscina", label: "Piscina", ...living("piscina"), copyMobile: "top", linger: 0.45,
    eyebrow: "Sábado, 10h",
    title: "Férias sem pegar estrada.",
    body: "Piscina com deck e palmeiras. E mais de 40 espaços de lazer no seu condomínio." },
  { id: "exp-bar", label: "Bar da piscina", ...living("bar"), copyMobile: "top", linger: 0.4,
    eyebrow: "Sexta, 18h",
    title: "O happy hour é descendo o elevador.",
    body: "Bar da piscina para fechar a semana com quem você gosta.",
    cta: { primary: { label: "Ver os 40 espaços de lazer", kind: "scroll", target: "lazer" } } },
  { id: "exp-gourmet", label: "Gourmet", ...living("churras"), copyMobile: "top", linger: 0.4,
    eyebrow: "Domingo, 13h",
    title: "O churrasco da família tem lugar marcado.",
    body: "Pergolado, churrasqueira e mesa para todo mundo." },
  { id: "exp-fogo", label: "Praça do fogo", ...living("fogo"), copyMobile: "top", linger: 0.4,
    eyebrow: "Domingo, 20h",
    title: "E o dia termina ao redor do fogo.",
    body: "Venha sentir de perto. Um corretor acompanha a sua visita ao decorado.",
    cta: { primary: { label: "Quero visitar o decorado", kind: "lead" } } },
  { id: "exp-apartamento", label: "Seu apartamento", ...living("apartamento"), copyMobile: "top", scroll: 1.1, linger: 0.45,
    eyebrow: "Agora, entre",
    title: "Este pode ser o seu.",
    body: "2 ou 3 dorms com suíte e varanda gourmet, de 60 a 75 m². Decorado de referência.",
    cta: { primary: { label: "Receber a planta no WhatsApp", kind: "whatsapp", message: "apartamento" } } },
  { id: "exp-planta", label: "Garanta a sua", ...media("planta"), scroll: 1.2, linger: 0.3,
    eyebrow: "Lançamento · unidades limitadas",
    title: "Garanta a sua nas condições de lançamento.",
    body: "Um corretor envia as plantas, a tabela e as condições para a sua família.",
    cta: { primary: { label: "Quero receber a tabela", kind: "lead" },
           secondary: { label: "Falar com um corretor", kind: "whatsapp", message: "planta" } } },
];

// Between stops, in order (length = scenes - 1). alta_kids is the AI flight down from the towers
// continued by a designed dive into the playground; kids→coberta, coberta→piscina, fogo→apartamento
// and apartamento→planta are designed transitions (zoom + dissolve between real images); the rest are
// AI flights anchored on both real images. Each flight carries a short narration shown mid-flight.
const LEGS = ["alta_kids", "kids_coberta", "coberta_piscina", "piscina_bar", "bar_churras", "churras_fogo", "fogo_apartamento", "apartamento_planta"];
export const IMMERSIVE_CONNECTORS = LEGS.map((l) => `/exp/vid/${l}.mp4${VM}`);
// Phone flights have their own version: re-encoded lighter (build_media.py lighten) without touching
// the stills, so the stills stay cached.
const VC = "?v=3";
export const IMMERSIVE_CONNECTORS_MOBILE = LEGS.map((l) => `/exp/vid/${l}-m.mp4${VC}`);
export const IMMERSIVE_CAPTIONS = [
  "Descendo para o lazer…",
  "Seguindo para a piscina coberta…",
  "Saindo para o deck…",
  "Atravessando o deck…",
  "A caminho do espaço gourmet…",
  "Seguindo para a praça do fogo…",
  "Hora de subir para casa…",
  "E agora, a sua planta.",
];
