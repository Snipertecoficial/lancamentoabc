// Filtro final da resposta da IA, antes de partir e enviar: preço, telefone, link externo e o nome que não se usa.
// Barrou: a resposta inteira vira a frase fixa (Review Focus 5).
const FRASE_BARRADA = 'Essa informação o corretor passa para você. Quer que eu chame um corretor agora?';
const REGRAS = [
  ['preco', /R\$|reais|\bmil\b.*(entrada|parcela)/i],
  ['telefone', /\d{2}\s?\d{4,5}-?\d{4}/],
  ['link', /https?:\/\/|www\./i],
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
