// Decide a rota de uma mensagem normalizada. remetente = saída de atend_remetente.
const REGEX_CONVITE = /^(aceitar|recusar):([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$/i;

function rotear(msg, remetente) {
  if (msg.tipo === 'status') return { rota: 'descartar' };
  if (remetente && remetente.corretor === true) {
    if (msg.tipo === 'botao') {
      const m = REGEX_CONVITE.exec(msg.botao_payload || '');
      if (m) return { rota: 'convite', convite_id: m[2].toLowerCase(), resposta: m[1].toLowerCase() };
    }
    if (msg.tipo === 'imagem') return { rota: 'print' };
    return { rota: 'corretor_texto' };
  }
  // sem telefone (só BSUID) não dá para identificar nem atender o lead
  if (!msg.telefone_e164) return { rota: 'lead_nao_suportado' };
  if (msg.tipo === 'outro') return { rota: 'lead_nao_suportado' };
  return { rota: 'lead' };
}

module.exports = { rotear };
