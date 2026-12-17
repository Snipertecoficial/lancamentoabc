// Fluxo 01 Entrada (lê dist/01-entrada.json). Docs 360dialog consultadas: ver README.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const raiz = join(dirname(fileURLToPath(import.meta.url)), '..');
const fluxo = JSON.parse(readFileSync(join(raiz, 'dist', '01-entrada.json'), 'utf8'));
const nos = fluxo.nodes;
const por = (nome) => nos.find((n) => n.name === nome);
const chama = (fn) => nos.filter((n) => n.type === 'n8n-nodes-base.postgres' && new RegExp(`public\\.${fn}\\(`).test(n.parameters.query));
const codigo = (n) => n.parameters.jsCode;
const todosCodigos = () => nos.filter((n) => n.type === 'n8n-nodes-base.code').map(codigo).join('\n');

// alcance seguindo as conexões; `semSaida` = pares [nó, índice de saída] ignorados
function alcance(inicio, semSaida = []) {
  const visto = new Set();
  const fila = [inicio];
  while (fila.length) {
    const atual = fila.shift();
    const saidas = fluxo.connections[atual]?.main ?? [];
    saidas.forEach((destinos, idx) => {
      if (semSaida.some(([n, i]) => n === atual && i === idx)) return;
      for (const d of destinos ?? []) if (!visto.has(d.node)) { visto.add(d.node); fila.push(d.node); }
    });
  }
  return visto;
}

test('webhook POST /espontone-whatsapp com Header Auth, responde na hora', () => {
  const w = nos.find((n) => n.type === 'n8n-nodes-base.webhook');
  assert.equal(w.parameters.path, 'espontone-whatsapp');
  assert.equal(w.parameters.httpMethod, 'POST');
  assert.equal(w.parameters.authentication, 'headerAuth');
  assert.equal(w.parameters.responseMode, 'onReceived');
  assert.equal(w.credentials.httpHeaderAuth.name, 'Espontone | Webhook 360dialog');
});

test('Execute Workflow aponta para Espontone | 03 Print com os 4 campos', () => {
  const e = nos.filter((n) => n.type === 'n8n-nodes-base.executeWorkflow');
  assert.equal(e.length, 1);
  assert.equal(e[0].parameters.workflowId.cachedResultName, 'Espontone | 03 Print');
  assert.deepEqual(Object.keys(e[0].parameters.workflowInputs.value).sort(), ['midia_id', 'mime', 'telefone_e164', 'wa_message_id']);
});

test('ramo lead: registrar entrada -> registrar mensagem -> IF inserida -> pedir distribuição', () => {
  const [ent] = chama('atend_registrar_entrada');
  const [msg] = chama('atend_registrar_mensagem');
  const [ped] = chama('atend_pedir_distribuicao');
  assert.ok(ent && msg && ped);
  assert.equal(chama('atend_registrar_mensagem').length, 1);
  assert.ok(alcance(ent.name).has(msg.name), 'mensagem alcançável a partir da entrada');
  assert.ok(!alcance(msg.name).has(ent.name), 'entrada não vem depois da mensagem');
  const inserida = por('Mensagem nova?');
  assert.match(inserida.parameters.conditions.conditions[0].leftValue, /atend_registrar_mensagem.*inserida/);
  assert.ok(fluxo.connections[msg.name].main[0].some((d) => d.node === inserida.name), 'mensagem -> IF inserida');
  assert.ok(alcance(inserida.name).has(ped.name));
});

test('nada com efeito para o lead antes de inserida = true (webhook repetido)', () => {
  const [ent] = chama('atend_registrar_entrada');
  const semVerdadeiro = alcance(ent.name, [['Mensagem nova?', 0]]);
  for (const n of nos) {
    const envia = n.type === 'n8n-nodes-base.httpRequest' && /\/messages$/.test(n.parameters.url);
    const pede = n.type === 'n8n-nodes-base.postgres' && /atend_pedir_distribuicao/.test(n.parameters.query);
    if (envia || pede) assert.ok(!semVerdadeiro.has(n.name), `${n.name} alcançável sem passar por inserida = true`);
  }
  assert.equal(por('Mensagem nova?').type, 'n8n-nodes-base.if');
  assert.deepEqual(fluxo.connections['Mensagem nova?'].main[1] ?? [], [], 'inserida = false para');
});

test('convite: atend_responder_convite com 4 parâmetros e dedupe só do banco', () => {
  const [c] = chama('atend_responder_convite');
  assert.match(c.parameters.query, /\$1::uuid, \$2, \$3, \$4/);
  assert.match(c.parameters.options.queryReplacement, /convite_id.*telefone_e164.*resposta.*wa_message_id/);
  assert.ok(!alcance(c.name).has(chama('atend_registrar_mensagem')[0].name));
});

test('sem_telefone só registra o erro, sem dado pessoal', () => {
  const [e] = chama('atend_erro_n8n');
  assert.match(e.parameters.options.queryReplacement, /Espontone \| 01 Entrada.*sem_telefone.*mensagem sem telefone \(username\)/);
  assert.deepEqual(alcance(e.name).size, 0);
});

test('Postgres de leitura com alwaysOutputData', () => {
  assert.equal(chama('atend_remetente')[0].alwaysOutputData, true);
});

test('HTTP da 360dialog com retry e credencial por nome', () => {
  const https = nos.filter((n) => n.type === 'n8n-nodes-base.httpRequest' && n.credentials?.httpHeaderAuth?.name === 'Espontone | 360dialog');
  assert.ok(https.length >= 3);
  for (const h of https) {
    assert.equal(h.retryOnFail, true, h.name);
    assert.equal(h.maxTries, 3, h.name);
    assert.equal(h.waitBetweenTries, 2000, h.name);
    assert.equal(h.credentials.httpHeaderAuth.name, 'Espontone | 360dialog', h.name);
  }
  const envio = nos.find((n) => n.parameters.url === 'https://waba-v2.360dialog.io/messages');
  assert.equal(envio.parameters.method, 'POST');
});

test('transcrição: whisper-1, pt, multipart, credencial OpenAI', () => {
  const t = nos.find((n) => n.parameters.url === 'https://api.openai.com/v1/audio/transcriptions');
  assert.equal(t.parameters.authentication, 'predefinedCredentialType');
  assert.equal(t.parameters.nodeCredentialType, 'openAiApi');
  assert.equal(t.credentials.openAiApi.name, 'Espontone | OpenAI');
  assert.equal(t.parameters.contentType, 'multipart-form-data');
  const v = Object.fromEntries(t.parameters.bodyParameters.parameters.map((p) => [p.name, p.value]));
  assert.equal(v.model, 'whisper-1');
  assert.equal(v.language, 'pt');
});

test('download do áudio troca o host da Meta pelo da 360dialog', () => {
  assert.match(todosCodigos(), /lookaside\.fbsbx\.com/);
  assert.match(todosCodigos(), /waba-v2\.360dialog\.io/);
  assert.match(todosCodigos(), /25 \* 1024 \* 1024/);
  assert.match(todosCodigos(), /\[áudio longo\]/);
});

test('textos fixos exatos', () => {
  const t = todosCodigos();
  for (const frase of [
    'Este número é da assistente da Espontone. Para os seus leads, use os botões dos convites ou o painel.',
    'Por enquanto eu entendo texto, áudio e imagem. Pode me escrever?',
    'Tudo certo, o lead seguiu para o próximo corretor.',
    'O prazo para aceitar passou e o lead seguiu para o próximo corretor.',
    'Ótimo! Agora entre em contato com o cliente.',
    'envie aqui um print do WhatsApp',
  ]) assert.ok(t.includes(frase), frase);
});

test('Code de convite: aceito traz entrega e prazo; nao_e_seu não responde', () => {
  const n = por('Texto do convite para o corretor');
  const rodar = (r) => {
    const it = { json: { atend_responder_convite: r } };
    const $ = () => ({ itemMatching: () => ({ json: { telefone_e164: '+5500000000' } }) });
    return new Function('$input', '$', codigo(n))({ all: () => [it] }, $);
  };
  const ok = rodar({ resultado: 'aceito', entrega: { nome: 'Ana', telefone_e164: '+5511900000', link_wa: 'https://wa.me/x', resumo: 'quer 3 dorms', prazo_comprovacao_s: 90 } });
  assert.equal(ok.length, 2, 'dados e, depois, o pedido de print');
  assert.match(ok[0].json.texto, /Ana/);
  assert.match(ok[0].json.texto, /Resumo da conversa: quer 3 dorms/);
  assert.match(ok[1].json.texto, /^Ótimo! Agora entre em contato com o cliente\./);
  assert.match(ok[1].json.texto, /Prazo: 90 segundos\.$/);
  assert.deepEqual(ok.map((x) => x.json.para), ['+5500000000', '+5500000000']);
  assert.deepEqual(ok.map((x) => x.pairedItem.item), [0, 0]);
  assert.equal(rodar({ resultado: 'nao_e_seu' }).length, 0);
  assert.equal(rodar({ resultado: 'recusado' })[0].json.texto, 'Tudo certo, o lead seguiu para o próximo corretor.');
});

test('Decidir rota usa o módulo rotear injetado', () => {
  const n = por('Decidir rota');
  const msg = { tipo: 'texto', telefone_e164: '+5500000000', texto: 'oi' };
  const $ = () => ({ all: () => [{ json: msg }] });
  const r = new Function('$input', '$', codigo(n))({ all: () => [{ json: { atend_remetente: { corretor: false } } }] }, $);
  assert.equal(r[0].json.rota, 'lead');
});

// ---- rodada 1
const rodarCodigo = (nome, itens, msg = {}) => {
  const $ = () => ({ itemMatching: () => ({ json: { telefone_e164: '+5500000000', ...msg } }) });
  return new Function('$input', '$', codigo(por(nome)))({ all: () => itens }, $);
};

test('convite: nome e resumo nulos não viram "null"', () => {
  const r = rodarCodigo('Texto do convite para o corretor', [{ json: { atend_responder_convite: { resultado: 'aceito',
    entrega: { nome: null, telefone_e164: '+5511900000', link_wa: 'https://wa.me/x', resumo: null, prazo_comprovacao_s: 90 } } } }]);
  const t = r[0].json.texto;
  assert.doesNotMatch(t, /null|undefined/);
  assert.match(t, /Nome: não informado/);
  assert.match(t, /Resumo da conversa: o cliente ainda não conversou com a assistente/);
});

test('Transcrever áudio: retry e continua em erro; texto padrão sem text', () => {
  const t = por('Transcrever áudio');
  assert.equal(t.retryOnFail, true);
  assert.equal(t.maxTries, 3);
  assert.equal(t.waitBetweenTries, 2000);
  assert.equal(t.onError, 'continueRegularOutput');
  assert.equal(rodarCodigo('Texto da transcrição', [{ json: { error: 'x' } }])[0].json.texto, '[áudio não transcrito]');
  assert.equal(rodarCodigo('Texto da transcrição', [{ json: { text: ' oi ' } }])[0].json.texto, 'oi');
});

test('Switch tem saída de rota desconhecida ligada ao registro de erro', () => {
  const s = por('Qual rota?');
  assert.equal(s.parameters.options.fallbackOutput, 'extra');
  const idx = s.parameters.rules.values.length;
  const dest = fluxo.connections['Qual rota?'].main[idx][0].node;
  assert.match(por(dest).parameters.query, /atend_erro_n8n/);
  assert.match(por(dest).parameters.options.queryReplacement, /rota_desconhecida/);
});

test('status: só a falha de entrega vai ao banco, antes de consultar remetente', () => {
  const ant = por('É aviso de status?');
  assert.equal(fluxo.connections['Separar mensagens'].main[0][0].node, ant.name);
  assert.equal(fluxo.connections[ant.name].main[0][0].node, 'Só falhas de entrega');
  assert.equal(fluxo.connections['Só falhas de entrega'].main[0][0].node, 'Registrar falha de entrega');
  const reg = por('Registrar falha de entrega');
  assert.match(reg.parameters.query, /atend_status_entrega\(\$1, \$2, \$3\)/);
  assert.equal(reg.credentials.postgres.name, 'Espontone | Banco (n8n_atend)');
  assert.equal(reg.onError, 'continueRegularOutput');
  const r = rodarCodigo('Só falhas de entrega', [
    { json: { tipo: 'status', status: 'delivered', wa_message_id: 'a' } },
    { json: { tipo: 'status', status: 'failed', wa_message_id: 'b', erro: '131026 x' } },
    { json: { tipo: 'status', status: 'failed' } },
  ]);
  assert.deepEqual(r.map((x) => [x.json.wa_message_id, x.json.erro]), [['b', '131026 x']]);
  assert.deepEqual(r.map((x) => x.pairedItem.item), [1]);
  assert.equal(fluxo.connections[ant.name].main[1][0].node, 'Buscar remetente no banco');
});

test('Decidir rota: webhook com status + 2 mensagens não mistura remetente e mensagem', () => {
  const st = { tipo: 'status', telefone_e164: '+5500000001', wa_message_id: 's' };
  const a = { tipo: 'texto', telefone_e164: '+5500000002', wa_message_id: 'a', texto: 'oi' };
  const b = { tipo: 'texto', telefone_e164: '+5500000003', wa_message_id: 'b', texto: 'oi' };
  const $ = () => ({ all: () => [st, a, b].map((json) => ({ json })), itemMatching: () => ({ json: st }) });
  const r = new Function('$input', '$', codigo(por('Decidir rota')))(
    { all: () => [{ json: { atend_remetente: { corretor: true } } }, { json: { atend_remetente: { corretor: false } } }] }, $);
  assert.equal(r[0].json.rota, 'corretor_texto');
  assert.equal(r[0].json.telefone_e164, '+5500000002');
  assert.equal(r[1].json.rota, 'lead');
  assert.equal(r[1].json.telefone_e164, '+5500000003');
});

test('M2: falha ao buscar ou baixar o áudio não derruba o webhook; cai no texto padrão', () => {
  assert.equal(por('Buscar dados do áudio').onError, 'continueRegularOutput');
  assert.equal(por('Baixar áudio').onError, 'continueRegularOutput');
  // item de erro (sem binário) atravessa "Nomear arquivo do áudio" sem exceção e sem binário
  const r = rodarCodigo('Nomear arquivo do áudio', [{ json: { error: { message: 'x' } } }], { mime: 'audio/ogg' });
  assert.equal(r.length, 1);
  assert.equal(r[0].binary, undefined);
  // a transcrição que falha em seguida vira o texto padrão
  assert.equal(rodarCodigo('Texto da transcrição', [{ json: { error: 'x' } }])[0].json.texto, '[áudio não transcrito]');
});

test('Registrar entrada do lead manda o nome do perfil do WhatsApp', () => {
  assert.match(por('Registrar entrada do lead').parameters.options.queryReplacement, /nome: \$json\.nome_perfil/);
});

test('Enviar texto pela 360dialog manda um item por vez (dados do aceite chegam antes do pedido de print)', () => {
  assert.deepEqual(por('Enviar texto pela 360dialog').parameters.options.batching, { batch: { batchSize: 1, batchInterval: 800 } });
});
