// Filtro final da resposta da IA, antes de partir e enviar: preço, telefone, link externo e o nome que não se usa.
// Barrou: a resposta inteira vira a frase fixa (Review Focus 5).
const FRASE_BARRADA = 'Essa informação o corretor passa para você. Quer que eu chame um corretor agora?';
const REGRAS = [
  // "2 mil m²" também cai aqui (falso positivo aceito: vira a frase fixa)
  ['preco', /R\$|reais|\bmil\b.*(entrada|parcela)|\d\s*(mil|k)\b/i],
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
