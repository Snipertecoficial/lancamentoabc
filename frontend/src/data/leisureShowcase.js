// Leisure spaces for the immersive page, served from public/exp/lazer (optimized webp made from the
// real renders: <slug>-800.webp for the grid, <slug>-1600.webp for the full-screen viewer).

// The server lets browsers keep /exp for 30 days: bump V whenever these images change.
const V = "?v=1";
const item = (name, slug) => ({ name, slug, src: `/exp/lazer/${slug}-800.webp${V}`, full: `/exp/lazer/${slug}-1600.webp${V}` });

export const LEISURE_SHOWCASE = [
  {
    id: "agua", title: "Piscinas e relax", moment: "Para desacelerar sem pegar a estrada.",
    items: [
      item("Piscina adulto e infantil", "piscina-01"),
      item("Piscina coberta", "piscina-coberta"),
      item("Bar da piscina", "bar-piscina"),
      item("Hidromassagem", "hidromassagem"),
      item("Sauna", "sauna"),
      item("Spa e massagem", "massagem"),
    ],
  },
  {
    id: "esporte", title: "Fitness e esporte", moment: "O treino fica a um elevador de distância.",
    items: [
      item("Academia", "academia"),
      item("Beach tennis", "beach-tennis"),
      item("Quadra poliesportiva", "quadra"),
      item("Crossfit", "cross-fit"),
      item("Pilates", "pilates"),
    ],
  },
  {
    id: "convivencia", title: "Gastronomia e convivência", moment: "Lugar para receber quem você gosta.",
    items: [
      item("Espaço gourmet", "goumert"),
      item("Churrasqueiras", "churrasqueira"),
      item("Salão de festas", "salao-de-festas-1"),
      item("Pub", "pub"),
      item("Praça do fogo", "praca-fogo"),
      item("Casa verão", "casa-verao-01"),
      item("Casa inverno", "casa-inverno"),
    ],
  },
  {
    id: "familia", title: "Família e kids", moment: "As crianças crescem com espaço para brincar.",
    items: [
      item("Playground", "playground"),
      item("Brinquedoteca", "brinquedoteca"),
      item("Praça adolescente", "praca-adolescente"),
      item("Pet place", "espaco-pet"),
      item("Praça zen", "praca-zen"),
      item("Redário", "redario"),
    ],
  },
  {
    id: "indoor", title: "Lazer indoor e trabalho", moment: "Trabalhar, jogar e se cuidar sem sair do condomínio.",
    items: [
      item("Coworking", "coworking"),
      item("Cinema", "cinema"),
      item("Sala gamer", "sala-gamer"),
      item("Salão de jogos", "jogos-e-cinema-02"),
      item("Espaço mulher", "salao-beleza-mulher"),
      item("Espaço homem", "espaco-homem"),
      item("Espaço melhor idade", "espaco-melhor-idade"),
      item("Lavanderia", "lavanderia"),
    ],
  },
];
