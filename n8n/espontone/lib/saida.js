// Fila de saída (atend_saida_pegar) -> corpo da 360dialog. Puro, sem dependência: as duas funções de corpo abaixo são
// cópia de lib/whatsapp.js (um nó Code só recebe uma lib); saida.test.mjs confere que as cópias não divergem.
const TRACO = '—';
const ORIGENS = { whatsapp: 'WhatsApp', form: 'formulário do site', meta: 'anúncio da Meta', google: 'anúncio do Google' };
const ALERTAS = {
  ciclo_sem_aceite: 'nenhum corretor aceitou o lead neste ciclo',
  sem_aceite_repetido: 'nenhum corretor aceitou o lead mesmo depois de novos ciclos',
  nao_confirmou: 'o corretor não confirmou o contato com o lead',
  saida_falhou: 'uma mensagem da fila não pôde ser enviada',
  limite_ia_total: 'a IA atingiu o limite diário de respostas',
  vigia_sem_dono: 'vigia: atendimento sem corretor responsável',
  vigia_saida_parada: 'vigia: fila de envio parada',
  vigia_erros_15min: 'vigia: erros recentes nos fluxos',
  vigia_aviso_falhou_15min: 'vigia: falha no aviso do banco ao n8n',
};
const ALERTA_PADRAO = 'alerta do atendimento de leads';

function semMais(para) {
  return String(para).replace(/^\+/, '');
}

function corpoTexto(para, texto) {
  return { messaging_product: 'whatsapp', recipient_type: 'individual', to: semMais(para), type: 'text', text: { body: texto } };
}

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

// Variável de template da Meta: uma linha só (sem \n, \t nem 4+ espaços), até 200 caracteres; vazio vira "—".
function limpar(v) {
  if (v === null || v === undefined || typeof v === 'object') return TRACO;
  const t = String(v).replace(/\s+/g, ' ').trim().slice(0, 200);
  return t === '' ? TRACO : t;
}

const tem = (v) => limpar(v) !== TRACO;
const plural = (n, um, varios) => `${n} ${Number(n) === 1 ? um : varios}`;

// Chaves reais do extrator (lib/interesse.js): objetivo, dormitorios, regiao. Empreendimento não entra (nada de nome antes do aceite).
function fraseInteresse(i) {
  const o = i && typeof i === 'object' && !Array.isArray(i) ? i : {};
  const partes = [];
  if (tem(o.objetivo)) {
    const v = limpar(o.objetivo);
    partes.push(v.charAt(0).toUpperCase() + v.slice(1));
  }
  if (tem(o.dormitorios)) partes.push(plural(limpar(o.dormitorios), 'dormitório', 'dormitórios'));
  if (tem(o.regiao)) partes.push(`região: ${limpar(o.regiao)}`);
  if (!partes.length) return 'Interesse ainda não informado';
  const [primeira, ...resto] = partes;
  return [primeira.charAt(0).toUpperCase() + primeira.slice(1), ...resto].join(', ');
}

// O convite sempre fala em segundos (o prazo de aceite é curto).
function prazoLegivel(s) {
  const n = Number(s);
  if (s === null || s === undefined || s === '' || !Number.isFinite(n) || n <= 0) return TRACO;
  return plural(Math.round(n), 'segundo', 'segundos');
}

// contato_anterior vem do banco como o nome do corretor anterior (texto); o nome nunca vai no texto, só o aviso.
function observacaoConvite(anterior) {
  const preenchido = typeof anterior === 'string' ? anterior.trim() !== ''
    : typeof anterior === 'object' && anterior !== null ? Object.keys(anterior).length > 0 : anterior === true;
  return preenchido ? 'este cliente pode já ter sido contatado por outro corretor; confira antes de abordar' : 'primeiro contato';
}

function detalheAlerta(p) {
  if (tem(p.ciclo)) return `ciclo ${limpar(p.ciclo)}`;
  if (tem(p.limite)) return `limite de ${limpar(p.limite)} por dia`;
  if (tem(p.quantidade)) return plural(limpar(p.quantidade), 'ocorrência', 'ocorrências');
  return TRACO;
}

function valorDe(chave, p) {
  switch (chave) {
    case 'interesse': return fraseInteresse(p.interesse);
    case 'origem': return Object.prototype.hasOwnProperty.call(ORIGENS, p.origem) ? ORIGENS[p.origem] : limpar(p.origem);
    case 'prazo_s': return prazoLegivel(p.prazo_s);
    case 'observacao': return observacaoConvite(p.contato_anterior);
    case 'tipo': return Object.prototype.hasOwnProperty.call(ALERTAS, p.tipo) ? ALERTAS[p.tipo] : ALERTA_PADRAO;
    case 'detalhe': return detalheAlerta(p);
    default: return limpar(p[chave]);
  }
}

// linha = uma linha de atend_saida. Devolve {corpo} para enviar ou {erro} (a linha é marcada como falha, sem envio).
function montarSaida(linha, templates) {
  if (!linha || typeof linha !== 'object') return { erro: 'sem_conteudo' };
  const texto = typeof linha.texto === 'string' && linha.texto.trim() !== '' ? linha.texto : null;
  const nome = typeof linha.template === 'string' ? linha.template : null;
  if (!texto && !nome) return { erro: 'sem_conteudo' };
  if (!linha.destino || typeof linha.destino !== 'string') return { erro: 'sem_destino' };
  if (texto) return { corpo: corpoTexto(linha.destino, texto) };
  if (!templates || !Object.prototype.hasOwnProperty.call(templates, nome)) return { erro: 'template_desconhecido' };
  const t = templates[nome];
  const p = linha.parametros && typeof linha.parametros === 'object' && !Array.isArray(linha.parametros) ? linha.parametros : {};
  let botoes;
  if (t.botoes && t.botoes.length) {
    if (!tem(p.convite_id)) return { erro: 'parametros_invalidos' };
    botoes = t.botoes.map((b) => b.payload_de.replace('{convite_id}', limpar(p.convite_id)));
  }
  const valores = t.parametros.map((chave) => valorDe(chave, p));
  return { corpo: corpoTemplate(linha.destino, t.nome_meta, t.idioma, valores, botoes) };
}

// montado = saída de montarSaida + id/tentativas da linha; resposta = corpo devolvido pela 360dialog (ou o item de erro).
// Devolve os valores de atend_saida_marcar. O erro é curto e nunca leva texto da resposta (poderia ter telefone).
function resultadoEnvio(montado, resposta) {
  const m = montado || {};
  const base = { id: m.id, tentativas: m.tentativas };
  if (m.erro) return { ...base, ok: false, erro: m.erro, wa_message_id: null };
  const msg = resposta && Array.isArray(resposta.messages) ? resposta.messages[0] : null;
  const id = msg && typeof msg.id === 'string' && msg.id !== '' ? msg.id : null;
  // Template pausado pela Meta: a 360dialog devolve id, mas a mensagem não sai. held_for_quality_assessment pode sair
  // depois, então conta como enviado (repetir duplicaria).
  if (id && msg.message_status === 'paused') return { ...base, ok: false, erro: 'template_pausado', wa_message_id: null };
  if (id) return { ...base, ok: true, erro: null, wa_message_id: id };
  const http = resposta && resposta.error ? String(resposta.error.httpCode ?? resposta.error.statusCode ?? resposta.error.status ?? '') : '';
  return { ...base, ok: false, erro: /^\d{3}$/.test(http) ? `envio_falhou_http_${http}` : 'envio_falhou', wa_message_id: null };
}

// Resultado de uma linha para o fim do lote: ok só se o envio deu certo e o marcar não deu erro.
function resultadoDaLinha(prep, marcar) {
  return { ok: !!(prep && prep.ok === true) && !(marcar && marcar.error) };
}

// Fim do lote: pegar a fila de novo só se há itens e nenhum envio falhou (falha espera o Schedule de 1 min).
function drenarDeNovo(itens) {
  return Array.isArray(itens) && itens.length > 0 && itens.every((i) => i && i.ok === true);
}

module.exports = { montarSaida, resultadoEnvio, fraseInteresse, resultadoDaLinha, drenarDeNovo };
