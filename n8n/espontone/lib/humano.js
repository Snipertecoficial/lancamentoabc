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
  /\bcorretor(?:a|as|es)?\b/g,
];
// negação só vale perto do termo: "nao/nunca [x] quero|preciso... [até 3 palavras] TERMO" ou "sem [um] TERMO"
const NEGACAO_PEDIDO = /\b(?:nao|nunca)\s+(?:\w+\s+)?(?:quero|preciso|precisa|gostaria|vou\s+querer)\s+(?:\w+\s+){0,3}$/;
const NEGACAO_SEM = /\bsem\s+(?:(?:um|uma)\s+)?$/;
const JA_TEM = /\btenho\s+(?:(?:um|uma)\s+)?$/;
// "meu marido é um corretor", "sou corretor", "comprei com um corretor": fala de alguém, não pede atendimento
// (sem acento "é um" vira "e um": exige quem é, para não confundir com "o apartamento e um corretor")
const E_PROFISSAO = /\b(?:(?:marido|esposa|mulher|namorad[oa]|pai|mae|irma[o]?|filh[oa]|amig[oa]|prim[oa]|tio|tia|cunhad[oa]|ele|ela)\s+(?:e|foi)(?:\s+(?:um|uma))?|(?:sou|era|virou|trabalho\s+com|trabalha\s+com|comprei\s+com|comprou\s+com)(?:\s+(?:um|uma|o|a))?)\s+$/;
// corretor como sujeito no começo da frase ("o corretor liga quando?", "quando o corretor vai chegar?"): menção,
// a não ser que a frase peça que ele atenda ("o corretor pode falar comigo?")
const SUJEITO_ANTES = /^\s*(?:(?:quando|e|mas|entao|ai)\s+)?(?:(?:o|a|os|as|meu|minha|seu|sua)\s+)?$/;
const SUJEITO_DEPOIS = /^\s+(?!(?:por\s+favor|pfv|pf|ai|disponive(?:l|is))\b)\w/;
const PEDE_ATENDER = /\b(?:me\s+(?:atende|chama|responde)|fala(?:r)?\s+comigo|(?:pode|poderia|consegue)\s+(?:me\s+)?(?:atender|falar|chamar|responder))/;

function pediuPessoa(texto) {
  if (typeof texto !== 'string') return false;
  const limpo = texto.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
  return limpo.split(/[.!?;,\n]+/).some((frase) => {
    for (const re of GATILHOS) {
      for (const m of frase.matchAll(re)) {
        const antes = frase.slice(0, m.index);
        const depois = frase.slice(m.index + m[0].length);
        if (NEGACAO_PEDIDO.test(antes) || NEGACAO_SEM.test(antes)) continue;
        if (/^corretor/.test(m[0])) {
          if (JA_TEM.test(antes) || E_PROFISSAO.test(antes) || /^\s+de\s+seguro/.test(depois)) continue;
          if (SUJEITO_ANTES.test(antes) && SUJEITO_DEPOIS.test(depois) && !PEDE_ATENDER.test(depois)) continue;
        }
        return true;
      }
    }
    return false;
  });
}

module.exports = { pediuPessoa };
