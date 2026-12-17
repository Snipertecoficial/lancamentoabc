// Normaliza o webhook da 360dialog (envelope da Cloud API: entry[].changes[].value) e monta corpos de envio.
const REGEX_CODIGO = /codigo\s+do\s+site\s*:\s*([0-9a-f]{6})(?![0-9a-z])/i;

function semAcento(s) {
  return String(s).normalize('NFD').replace(/[\u0300-\u036f]/g, '');
}

function extrairCodigoSite(texto) {
  const m = REGEX_CODIGO.exec(semAcento(texto || ''));
  return m ? m[1].toLowerCase() : undefined;
}

function normalizarMensagem(m) {
  const msg = {
    wa_message_id: m.id,
    // sem "from" (usuário só com BSUID/username) não há telefone: a rota trata
    telefone_e164: m.from ? '+' + m.from : null,
    tipo: 'outro',
  };
  if (m.referral && m.referral.ctwa_clid) msg.ctwa_clid = m.referral.ctwa_clid;
  if (m.type === 'text' && m.text) {
    msg.tipo = 'texto';
    msg.texto = m.text.body;
    const codigo = extrairCodigoSite(msg.texto);
    if (codigo) msg.codigo_site = codigo;
  } else if (m.type === 'audio' && m.audio) {
    msg.tipo = 'audio';
    msg.midia_id = m.audio.id;
    msg.mime = m.audio.mime_type;
  } else if (m.type === 'image' && m.image) {
    msg.tipo = 'imagem';
    msg.midia_id = m.image.id;
    msg.mime = m.image.mime_type;
    if (m.image.caption) msg.texto = m.image.caption;
  } else if (m.type === 'button' && m.button) {
    msg.tipo = 'botao';
    msg.botao_payload = m.button.payload;
    msg.texto = m.button.text;
  } else if (m.type === 'interactive' && m.interactive && m.interactive.type === 'button_reply' && m.interactive.button_reply) {
    msg.tipo = 'botao';
    msg.botao_payload = m.interactive.button_reply.id;
    msg.texto = m.interactive.button_reply.title;
  }
  return msg;
}

function normalizar(corpo) {
  const saida = [];
  const entradas = corpo && Array.isArray(corpo.entry) ? corpo.entry : [];
  for (const entrada of entradas) {
    const mudancas = entrada && Array.isArray(entrada.changes) ? entrada.changes : [];
    for (const mudanca of mudancas) {
      const valor = mudanca && mudanca.value;
      if (!valor || typeof valor !== 'object') continue;
      // nome do perfil (contacts[].profile.name) por wa_id: só uma linha, até 80 caracteres
      const nomes = {};
      for (const c of Array.isArray(valor.contacts) ? valor.contacts : []) {
        const nome = c && c.profile && typeof c.profile.name === 'string' ? c.profile.name.replace(/\s+/g, ' ').trim().slice(0, 80) : '';
        if (c && c.wa_id && nome) nomes[c.wa_id] = nome;
      }
      for (const m of Array.isArray(valor.messages) ? valor.messages : []) {
        if (!m || typeof m !== 'object') continue;
        const msg = normalizarMensagem(m);
        if (m.from && nomes[m.from]) msg.nome_perfil = nomes[m.from];
        saida.push(msg);
      }
      for (const s of Array.isArray(valor.statuses) ? valor.statuses : []) {
        if (!s || typeof s !== 'object') continue;
        const st = { wa_message_id: s.id, telefone_e164: s.recipient_id ? '+' + s.recipient_id : null, tipo: 'status', status: s.status };
        const e = Array.isArray(s.errors) && s.errors[0] && typeof s.errors[0] === 'object' ? s.errors[0] : null;
        if (e) st.erro = [e.code, e.title || e.message].filter((x) => x !== undefined && x !== null && x !== '').join(' ').slice(0, 200);
        saida.push(st);
      }
    }
  }
  return saida;
}

function semMais(para) {
  return String(para).replace(/^\+/, '');
}

function corpoTexto(para, texto) {
  return { messaging_product: 'whatsapp', recipient_type: 'individual', to: semMais(para), type: 'text', text: { body: texto } };
}

// botoes: lista de payloads (quick reply do template, na ordem dos botões aprovados)
function corpoTemplate(para, nome, idioma, parametros, botoes) {
  const components = [];
  if (parametros && parametros.length) {
    components.push({ type: 'body', parameters: parametros.map((t) => ({ type: 'text', text: String(t) })) });
  }
  (botoes || []).forEach((payload, i) => {
    components.push({ type: 'button', sub_type: 'quick_reply', index: String(i), parameters: [{ type: 'payload', payload }] });
  });
  const template = { name: nome, language: { code: idioma } };
  if (components.length) template.components = components;
  return { messaging_product: 'whatsapp', recipient_type: 'individual', to: semMais(para), type: 'template', template };
}

function corpoBotoes(para, texto, botoes) {
  return {
    messaging_product: 'whatsapp',
    recipient_type: 'individual',
    to: semMais(para),
    type: 'interactive',
    interactive: {
      type: 'button',
      body: { text: texto },
      action: { buttons: botoes.map((b) => ({ type: 'reply', reply: { id: b.id, title: b.titulo } })) },
    },
  };
}

function corpoDigitando(waMessageId) {
  return { messaging_product: 'whatsapp', status: 'read', message_id: waMessageId, typing_indicator: { type: 'text' } };
}

module.exports = { normalizar, corpoTexto, corpoTemplate, corpoBotoes, corpoDigitando };
