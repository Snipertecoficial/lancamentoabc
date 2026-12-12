// Filtro final da resposta da IA, antes de partir e enviar: preço, telefone, link externo e o nome que não se usa.
// Barrou: a resposta inteira vira a frase fixa (Review Focus 5).
const FRASE_BARRADA = 'Essa informação o corretor passa para você. Quer que eu chame um corretor agora?';
// Preço sem "R$": milhar com ponto ou espaço (450.000, 380 000; medida como 1.200 m² não conta), milhão/mil/mi, entrada/parcela/sinal com número.
// Cópia nas libs guarda, trechos e interesse (um nó Code só recebe uma lib); os testes de cada uma cobrem os mesmos casos.
const RE_PRECO = [
  /R\$|\breais\b/i,
  /\b\d{1,3}(?:\.\d{3})+(?!\d)(?!\s*(?:m²|m2|metros))/i,
  /\b\d{1,3}(?: \d{3})+(?!\d)(?!\s*(?:m²|m2|metros))/i,
  /milh(?:ão|ao|ões|oes)(?![a-zà-ú])/i,
  /\d\s*(?:mil|k|mi)\b(?!\s*(?:m²|m2|metros|unidades|pessoas|habitantes))/i,
  /%\s*de\s+entrada|\bentrada(?:\s+(?:é\s+)?(?:de|a partir de|mínima de|minima de)|\s*:)\s*\d|\d\s*%\s*(?:de\s+)?(?:entrada|sinal|desconto|parcela)/i,
  /\bparcelas?(?:\s+(?:mensais\s+)?(?:de|a partir de)|\s*:)\s*\d|\b\d+\s*parcelas?\b|\bsinal(?:\s+de|\s*:)\s*\d/i,
];
const temPreco = (t) => RE_PRECO.some((re) => re.test(t));
const REGRAS = [
  // "2 mil m²" também cai aqui (falso positivo aceito: vira a frase fixa)
  ['preco', /R\$|reais|\bmil\b.*(entrada|parcela)|\d\s*(mil|k)\b/i],
  ['preco', { test: temPreco }],
  ['telefone', /\d{2}\s?\d{4,5}-?\d{4}|\(?\d{2}\)?\s?9?\d{4}-?\d{4}|\b\d{4,5}-\d{4}\b/],
  ['link', /https?:\/\/|www\.|wa\.me|\b[\w-]+\.(com|net|org|me|io)(\.br)?\b/i],
  ['nome_proibido', /landscape/i],
];

function guardar(texto) {
  const t = typeof texto === 'string' ? texto : '';
  for (const [motivo, re] of REGRAS) {
    if (re.test(t)) return { texto: FRASE_BARRADA, barrado: true, motivo };
  }
  return { texto: t, barrado: false };
}

module.exports = { guardar, FRASE_BARRADA };
