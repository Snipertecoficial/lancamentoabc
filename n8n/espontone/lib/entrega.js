// Fluxo 01: textos ao corretor depois da resposta ao convite (resultado de atend_responder_convite).
// No aceite vão duas mensagens: os dados do lead e, depois, o pedido de print com o texto do escopo.
// ORIGENS é cópia da lib saida (um nó Code só recebe uma lib).
const ORIGENS = { whatsapp: 'WhatsApp', form: 'formulário do site', meta: 'anúncio da Meta', google: 'anúncio do Google' };

const linha = (v) => (typeof v === 'string' || typeof v === 'number' ? String(v).replace(/\s+/g, ' ').trim() : '');
const plural = (n, um, varios) => `${n} ${Number(n) === 1 ? um : varios}`;

// Chaves do extrator (lib/interesse.js): objetivo, dormitorios, vagas, regiao, prazo_compra, forma_pagamento_mencionada.
function informacoesColetadas(i) {
  const o = i && typeof i === 'object' && !Array.isArray(i) ? i : {};
  const partes = [];
  if (linha(o.objetivo)) partes.push(linha(o.objetivo).charAt(0).toUpperCase() + linha(o.objetivo).slice(1));
  if (linha(o.dormitorios)) partes.push(plural(linha(o.dormitorios), 'dormitório', 'dormitórios'));
  if (linha(o.vagas)) partes.push(plural(linha(o.vagas), 'vaga', 'vagas'));
  if (linha(o.regiao)) partes.push(`região: ${linha(o.regiao)}`);
  if (linha(o.prazo_compra)) partes.push(`prazo de compra: ${linha(o.prazo_compra)}`);
  if (o.forma_pagamento_mencionada === true) partes.push('mencionou forma de pagamento');
  return partes.length ? partes.join(', ') : 'ainda não informadas';
}

// Escopo: "Prazo: 1 minuto (60 segundos)."
function prazoComprovacao(s) {
  const n = Number(s);
  const seg = s !== null && s !== undefined && Number.isFinite(n) && n > 0 ? Math.round(n) : 60;
  if (seg % 60 !== 0) return `${seg} segundos`;
  return `${plural(seg / 60, 'minuto', 'minutos')} (${seg} segundos)`;
}

function mensagensResposta(r) {
  const x = r && typeof r === 'object' ? r : {};
  const e = x.entrega && typeof x.entrega === 'object' ? x.entrega : null;
  if ((x.resultado === 'aceito' || x.resultado === 'ja_respondido') && e) {
    const dados = ['Lead aceito. Ele é só seu a partir de agora.',
      `Nome: ${linha(e.nome) || 'não informado'}`,
      `Telefone: ${linha(e.telefone_e164)}`,
      `Link: ${linha(e.link_wa)}`];
    if (linha(e.empreendimento)) dados.push(`Empreendimento: ${linha(e.empreendimento)}`);
    dados.push(`Origem: ${Object.prototype.hasOwnProperty.call(ORIGENS, e.origem) ? ORIGENS[e.origem] : linha(e.origem) || 'não informada'}`);
    if (linha(e.campanha)) dados.push(`Campanha: ${linha(e.campanha)}`);
    dados.push(`Informações coletadas: ${informacoesColetadas(e.interesse)}`);
    dados.push(`Resumo da conversa: ${linha(e.resumo) || 'o cliente ainda não conversou com a assistente'}`);
    if (e.contato_anterior === true) dados.push('', 'Atenção: este cliente pode já ter sido contatado por outro corretor. Confira antes de abordar.');
    const print = 'Ótimo! Agora entre em contato com o cliente.\nAssim que iniciar a conversa, envie aqui um print do WhatsApp'
      + ` que comprove o primeiro contato.\n\nPrazo: ${prazoComprovacao(e.prazo_comprovacao_s)}.`;
    return [dados.join('\n'), print];
  }
  if (x.resultado === 'recusado') return ['Tudo certo, o lead seguiu para o próximo corretor.'];
  if (x.resultado === 'expirou') return ['O prazo para aceitar passou e o lead seguiu para o próximo corretor.'];
  return []; // nao_e_seu (ou resultado desconhecido): não responde nada
}

module.exports = { mensagensResposta, prazoComprovacao, informacoesColetadas };
