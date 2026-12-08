// Leisure spaces for the immersive page, served from public/exp/lazer (optimized webp made from the
// real renders: <slug>-800.webp for the grid, <slug>-1600.webp for the full-screen viewer).

// The server lets browsers keep /exp for 30 days: bump V whenever these images change.
const V = "?v=1";
// pos: where the phone's portrait crop of a wide render sits (CSS object-position), so the tile shows
// the person, the tub or the net instead of an empty wall.
const item = (name, slug, pos) => ({ name, slug, pos, src: `/exp/lazer/${slug}-800.webp${V}`, full: `/exp/lazer/${slug}-1600.webp${V}` });

export const LEISURE_SHOWCASE = [
  {
    id: "agua", title: "Piscinas e relax", moment: "Para desacelerar sem pegar a estrada.",
    items: [
      item("Piscina adulto e infantil", "piscina-01"),
      item("Piscina com deck", "piscina-02"),
      item("Piscina coberta", "piscina-coberta"),
      item("Bar da piscina", "bar-piscina"),
      item("Hidromassagem", "hidromassagem", "80% 50%"),
      item("Sauna", "sauna"),
      item("Spa e massagem", "massagem"),
    ],
  },
  {
    id: "esporte", title: "Fitness e esporte", moment: "O treino fica a um elevador de distância.",
    items: [
      item("Academia", "academia"),
      item("Beach tennis", "beach-tennis", "70% 50%"),
      item("Quadra poliesportiva", "quadra"),
      item("Crossfit", "cross-fit"),
      item("Pilates", "pilates", "75% 50%"),
    ],
  },
  {
    id: "convivencia", title: "Gastronomia e convivência", moment: "Lugar para receber quem você gosta.",
    items: [
      item("Churrasqueira gourmet", "churrasqueira-quadra"),
      item("Praça do fogo", "praca-fogo"),
      item("Espaço gourmet", "goumert"),
      item("Salão de festas", "salao-de-festas-2"),
      item("Pub", "pub"),
      item("Churrasqueiras", "churrasqueira"),
      item("Casa verão", "casa-verao-01"),
      item("Casa inverno", "casa-inverno"),
    ],
  },
  {
    id: "familia", title: "Família e kids", moment: "As crianças crescem com espaço para brincar.",
    items: [
      item("Playground", "playground"),
      item("Salão de festas infantil", "salao-festas-infantil", "75% 50%"),
      item("Brinquedoteca", "brinquedoteca"),
      item("Praça adolescente", "praca-adolescente", "15% 50%"),
      item("Praça zen", "praca-zen"),
      item("Redário", "redario"),
    ],
  },
  {
    id: "indoor", title: "Lazer indoor e trabalho", moment: "Trabalhar, jogar e se cuidar sem sair do condomínio.",
    items: [
      item("Cinema", "cinema"),
      item("Sala gamer", "sala-gamer"),
      item("Salão de jogos", "jogos-e-cinema-02"),
      item("Coworking", "coworking"),
      item("Espaço mulher", "salao-beleza-mulher"),
      item("Espaço homem", "espaco-homem"),
    ],
  },
];
