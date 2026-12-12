// Extrator de interesse: monta as mensagens do extrator (JSON mode) e valida o que ele devolve.
// Só passam as chaves e os valores conhecidos; distribuir exige pronto_para_corretor e objetivo ou dormitórios.
// pedir_corretor (pediu pessoa, reclamou, irritação, duas tentativas frustradas) pede corretor sem exigir interesse.
const MAX_RESUMO = 300;
const MAX_TEXTO = 100;

// texto livre que vai ao corretor: se citar preço, o campo é descartado
const texto = (v) => (typeof v === 'string' && v.trim() && !temPreco(v) ? v.trim().slice(0, MAX_TEXTO) : undefined);
const numeroEm = (permitidos) => (v) => {
  const n = typeof v === 'string' && /^\d+$/.test(v.trim()) ? Number(v.trim()) : v;
  return permitidos.includes(n) ? n : undefined;
};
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
const VALIDAR = {
  objetivo: (v) => (v === 'moradia' || v === 'investimento' ? v : undefined),
  dormitorios: numeroEm([2, 3]),
  vagas: numeroEm([1, 2]),
  regiao: texto,
  prazo_compra: texto,
  forma_pagamento_mencionada: (v) => (typeof v === 'boolean' ? v : undefined),
};

function semContato(t) {
  return t
    .replace(/[\w.+-]+@[\w-]+(\.[\w-]+)+/g, '[e-mail]')
    .replace(/\+?\d[\d\s().-]{6,}\d/g, (m) => (m.replace(/\D/g, '').length >= 8 ? '[número]' : m));
}

function validarInteresse(json) {
  const vazio = { interesse: {}, resumo: null, distribuir: false, pedir_corretor: false };
  if (!json || typeof json !== 'object' || Array.isArray(json)) return vazio;
  const bruto = json.interesse && typeof json.interesse === 'object' && !Array.isArray(json.interesse) ? json.interesse : null;
  if (!bruto) return { ...vazio, pedir_corretor: json.pedir_corretor === true };
  const interesse = {};
  for (const [chave, validar] of Object.entries(VALIDAR)) {
    const v = validar(bruto[chave]);
    if (v !== undefined) interesse[chave] = v;
  }
  const r = typeof json.resumo === 'string' && !temPreco(json.resumo) ? semContato(json.resumo.trim()).slice(0, MAX_RESUMO).trim() : '';
  const distribuir = json.pronto_para_corretor === true && (interesse.objetivo !== undefined || interesse.dormitorios !== undefined);
  return { interesse, resumo: r || null, distribuir, pedir_corretor: json.pedir_corretor === true };
}

// system = prompt do extrator; user = interesse e resumo atuais + conversa (lead e assistente) + a resposta que acabou de sair.
function mensagensInteresse(prompt, contexto, resposta) {
  const c = contexto || {};
  const linhas = (Array.isArray(c.mensagens) ? c.mensagens : [])
    .filter((m) => m && (m.autor === 'lead' || m.autor === 'ia') && typeof m.texto === 'string' && m.texto.trim())
    .map((m) => (m.autor === 'lead' ? 'Lead: ' : 'Assistente: ') + m.texto.trim());
  if (typeof resposta === 'string' && resposta.trim()) linhas.push('Assistente: ' + resposta.trim());
  const user = 'Interesse atual: ' + JSON.stringify(c.interesse || {}) + '\n'
    + 'Resumo atual: ' + (c.resumo_ia || 'nenhum') + '\n\n'
    + 'Conversa (da mais antiga para a mais nova):\n' + linhas.join('\n');
  return [{ role: 'system', content: String(prompt || '') }, { role: 'user', content: user }];
}

module.exports = { validarInteresse, mensagensInteresse };
