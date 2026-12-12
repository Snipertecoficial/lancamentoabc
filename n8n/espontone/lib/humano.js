// Detecta pedido de falar com pessoa, antes de qualquer IA. Sem acento, sem caixa.
const GATILHOS = [
  /\batendente\b/g,
  /\bhumano\b/g,
  /\b(?:falar|conversar|chamar)\s+(?:com\s+)?alguem\b/g,
  /\bme\s+lig(?:a|ue)\b/g,
  /\blig(?:ar|acao)\b/g,
  /\btelefonar\b/g,
  // "pessoa" só com contexto de pedido
  /\b(?:falar|conversar)\s+com\s+(?:uma|alguma|a)\s+pessoa\b/g,
  /\b(?:uma|alguma|outra)\s+pessoa\b/g,
  /\bpessoa\s+de\s+verdade\b/g,
  /\bcorretor(?:a|es)?\b/g,
];
// negação só vale perto do termo: "nao/nunca [x] quero|preciso... [até 3 palavras] TERMO" ou "sem [um] TERMO"
const NEGACAO_PEDIDO = /\b(?:nao|nunca)\s+(?:\w+\s+)?(?:quero|preciso|precisa|gostaria|vou\s+querer)\s+(?:\w+\s+){0,3}$/;
const NEGACAO_SEM = /\bsem\s+(?:(?:um|uma)\s+)?$/;
const JA_TEM = /\btenho\s+(?:(?:um|uma)\s+)?$/;

function pediuPessoa(texto) {
  if (typeof texto !== 'string') return false;
  const limpo = texto.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
  return limpo.split(/[.!?;,\n]+/).some((frase) => {
    for (const re of GATILHOS) {
      for (const m of frase.matchAll(re)) {
        const antes = frase.slice(0, m.index);
        const depois = frase.slice(m.index + m[0].length);
        if (NEGACAO_PEDIDO.test(antes) || NEGACAO_SEM.test(antes)) continue;
        if (/^corretor/.test(m[0]) && (JA_TEM.test(antes) || /^\s+de\s+seguro/.test(depois))) continue;
        return true;
      }
    }
    return false;
  });
}

module.exports = { pediuPessoa };
