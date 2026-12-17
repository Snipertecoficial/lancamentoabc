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
  // "corretor" só com contexto de pedido ("quero um corretor", "me passa pro corretor") ou sozinho na frase
  /\b(?:falar|conversar|chamar|chama|passar|passa|transferir|quero|queria|gostaria|preciso|precisava|pode|poderia|tem|teria|ter|algum|alguma|um|uma|outro|outra|ver|atender|atendido|atendida|contato)\s+(?:(?:com|pro|pra|para|ao|a|o|um|uma|algum|alguma|outro|outra)\s+){0,2}corretor(?:a|as|es)?\b/g,
  /^\s*(?:(?:o|um|uma)\s+)?corretor(?:a|es)?\s*(?:por\s+favor|pfv|pf)?\s*$/g,
];
// negação só vale perto do termo: "nao/nunca [x] quero|preciso... [até 3 palavras] TERMO" ou "sem [um] TERMO"
const NEGACAO_PEDIDO = /\b(?:nao|nunca)\s+(?:\w+\s+)?(?:quero|preciso|precisa|gostaria|vou\s+querer)\s+(?:\w+\s+){0,3}$/;
const NEGACAO_SEM = /\bsem\s+(?:(?:um|uma)\s+)?$/;
const JA_TEM = /\btenho\s+(?:(?:um|uma)\s+)?$/;
// "meu marido é um corretor", "sou corretor": fala de profissão, não pede atendimento
const E_PROFISSAO = /\b(?:e|sou|era|foi|virou)\s+$/;

function pediuPessoa(texto) {
  if (typeof texto !== 'string') return false;
  const limpo = texto.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
  return limpo.split(/[.!?;,\n]+/).some((frase) => {
    for (const re of GATILHOS) {
      for (const m of frase.matchAll(re)) {
        const antes = frase.slice(0, m.index);
        const depois = frase.slice(m.index + m[0].length);
        if (NEGACAO_PEDIDO.test(antes) || NEGACAO_SEM.test(antes)) continue;
        if (/corretor/.test(m[0]) && (JA_TEM.test(antes) || E_PROFISSAO.test(antes) || /^\s+de\s+seguro/.test(depois))) continue;
        return true;
      }
    }
    return false;
  });
}

module.exports = { pediuPessoa };
