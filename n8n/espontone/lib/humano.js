// Detecta pedido de falar com pessoa, antes de qualquer IA. Sem acento, sem caixa.
const PEDIDO = /\b(atendente|corretor(a|es)?|humano|pessoa|(falar|conversar|chamar)\s+(com\s+)?alguem|me\s+lig(a|ue)|lig(ar|acao)|telefonar)\b/;
const NEGACAO = /\b(nao|sem|nunca)\b/;

function pediuPessoa(texto) {
  if (typeof texto !== 'string') return false;
  const limpo = texto.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
  // cada frase é avaliada sozinha; frase negada ("não quero falar com corretor") não conta
  return limpo.split(/[.!?;,\n]+/).some((f) => PEDIDO.test(f) && !NEGACAO.test(f));
}

module.exports = { pediuPessoa };
