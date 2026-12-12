// Conversa da IA: pergunta do lead, mensagens do modelo (prompt + contexto + base + histórico), partes da resposta,
// conferência do envio pela 360dialog e registros da saída. Sem dependência externa.
const MAX_PERGUNTA = 1000;
const MAX_PARTE = 600;
const MAX_PARTES = 3;
const INTERROGATIVA = /(^|[.!?\n]\s*)(o que|que|qual|quais|quando|onde|aonde|como|quanto|quantos|quanta|quantas|quem|por que|porque|pq|tem|existe|voces tem|vcs tem|vc tem|da para|e possivel|pode)\b/;

function textoDe(m) {
  return m && typeof m.texto === 'string' ? m.texto.trim() : '';
}

function mensagensDe(contexto) {
  return contexto && Array.isArray(contexto.mensagens) ? contexto.mensagens : [];
}

// Mensagens do lead depois da última resposta da IA (é o texto que vira embedding).
function pergunta(contexto) {
  const msgs = mensagensDe(contexto);
  let inicio = 0;
  msgs.forEach((m, i) => { if (m && m.autor === 'ia') inicio = i + 1; });
  const t = msgs.slice(inicio).filter((m) => m && m.autor === 'lead').map(textoDe).filter(Boolean).join('\n');
  return t.length > MAX_PERGUNTA ? t.slice(-MAX_PERGUNTA) : t;
}

function ehPergunta(texto) {
  if (typeof texto !== 'string' || !texto.trim()) return false;
  if (texto.includes('?')) return true;
  const limpo = texto.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().trim();
  return INTERROGATIVA.test(limpo);
}

function dataBr(iso) {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(iso || ''));
  return m ? `${m[3]}/${m[2]}/${m[1]}` : null;
}

function blocoBase(trechos) {
  const lista = Array.isArray(trechos) ? trechos : [];
  if (!lista.length) return 'Base: nenhum trecho encontrado.';
  const linhas = lista.map((t, i) => {
    const validade = dataBr(t.valido_ate);
    return `[${i + 1}] ${t.titulo} — ${t.conteudo}${validade ? ` (válido até ${validade})` : ''}`;
  });
  return 'Base (use só isto para falar do empreendimento):\n' + linhas.join('\n');
}

function blocoContexto(c) {
  const sn = (v) => (v === true ? 'sim' : v === false ? 'não' : 'desconhecido');
  const linhas = [
    `agora_local: ${c.agora_local || 'desconhecido'}`,
    `em_horario: ${sn(c.em_horario)}`,
    `proxima_abertura: ${c.proxima_abertura || 'desconhecida'}`,
    `status: ${c.status || 'desconhecido'}`,
    `pediu_humano: ${sn(c.pediu_humano)}`,
    `lead_primeiro_nome: ${c.lead_primeiro_nome || 'não informado'}`,
    `corretor_primeiro_nome: ${c.corretor_primeiro_nome || 'nenhum'}`,
    `interesse: ${JSON.stringify(c.interesse || {})}`,
    `resumo: ${c.resumo_ia || 'nenhum'}`,
    `lacuna_registrada: ${c.lacuna_registrada === true ? 'sim' : 'não'}`,
  ];
  return linhas.join('\n');
}

// system = prompt + marca de primeiro contato + contexto + base; depois o histórico (lead -> user, ia -> assistant).
function montarMensagens(prompt, contexto, trechos) {
  const c = contexto || {};
  const msgs = mensagensDe(c);
  const primeiro = !msgs.some((m) => m && m.autor === 'ia');
  const system = [
    String(prompt || '').trim(),
    primeiro ? '<primeiro_contato>sim</primeiro_contato>' : '',
    '<contexto>\n' + blocoContexto(c) + '\n</contexto>',
    '<base>\n' + blocoBase(trechos) + '\n</base>',
  ].filter(Boolean).join('\n\n');
  const historico = msgs
    .filter((m) => m && (m.autor === 'lead' || m.autor === 'ia') && textoDe(m))
    .map((m) => ({ role: m.autor === 'lead' ? 'user' : 'assistant', content: textoDe(m) }));
  return [{ role: 'system', content: system }, ...historico];
}

// Corta um parágrafo longo por frase (e por palavra, se uma frase passar do limite).
function cortar(paragrafo, max) {
  if (paragrafo.length <= max) return [paragrafo];
  const pedacos = [];
  let atual = '';
  const frases = paragrafo.split(/(?<=[.!?…])\s+/);
  for (let frase of frases) {
    while (frase.length > max) {
      const corte = frase.lastIndexOf(' ', max) > 0 ? frase.lastIndexOf(' ', max) : max;
      if (atual) { pedacos.push(atual); atual = ''; }
      pedacos.push(frase.slice(0, corte).trim());
      frase = frase.slice(corte).trim();
    }
    if (!frase) continue;
    if (atual && atual.length + 1 + frase.length > max) { pedacos.push(atual); atual = frase; } else { atual = atual ? atual + ' ' + frase : frase; }
  }
  if (atual) pedacos.push(atual);
  return pedacos;
}

// Parágrafos viram partes (no máximo 3, cada uma até 600): junta o par vizinho mais curto até caber em 3.
// Se mesmo assim sobrar (texto acima de ~1800 caracteres), ficam as 3 primeiras.
function partir(texto) {
  const partes = String(texto == null ? '' : texto).split(/\n\s*\n/).map((p) => p.trim()).filter(Boolean)
    .flatMap((p) => cortar(p, MAX_PARTE));
  while (partes.length > MAX_PARTES) {
    let melhor = -1;
    let menor = Infinity;
    for (let i = 0; i < partes.length - 1; i++) {
      const n = partes[i].length + 2 + partes[i + 1].length;
      if (n <= MAX_PARTE && n < menor) { menor = n; melhor = i; }
    }
    if (melhor < 0) break;
    partes.splice(melhor, 2, partes[melhor] + '\n\n' + partes[melhor + 1]);
  }
  return partes.slice(0, MAX_PARTES);
}

// true só se todas as partes voltaram da 360dialog com messages[0].id (Review Focus 4).
function respostaEnviada(resultados) {
  return Array.isArray(resultados) && resultados.length > 0
    && resultados.every((r) => r && Array.isArray(r.messages) && r.messages[0] && typeof r.messages[0].id === 'string' && r.messages[0].id !== '');
}

// Uma linha de atend_registrar_mensagem por parte enviada. O token vai em todas: sem token o banco fecha a posse
// sem conferir (ver relatório da Tarefa 5). As fontes (ids dos trechos usados) vão só na última parte.
function registrosDaResposta(c) {
  const partes = Array.isArray(c.partes) ? c.partes : [];
  const ids = Array.isArray(c.wa_ids) ? c.wa_ids : [];
  if (!partes.length || ids.length !== partes.length || ids.some((id) => typeof id !== 'string' || !id)) return [];
  const fontes = (Array.isArray(c.trechos) ? c.trechos : []).map((t) => t.trecho_id);
  return partes.map((texto, i) => {
    const r = { atendimento_id: c.atendimento_id, direcao: 'saida', autor: 'ia', tipo: 'texto', texto, wa_message_id: ids[i], token: c.token };
    if (i === partes.length - 1) r.fontes = fontes;
    return r;
  });
}

module.exports = { pergunta, ehPergunta, montarMensagens, partir, respostaEnviada, registrosDaResposta };
