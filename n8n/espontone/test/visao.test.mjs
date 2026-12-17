// Fluxo 03 Print: lib/visao.js + estrutura de dist/03-print.json + código dos nós Code rodado com 2 prints.
import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const raiz = join(dirname(fileURLToPath(import.meta.url)), '..');
const { validarVisao, sha256Hex, textoResposta, chaveResposta } = require('../lib/visao.js');
const { corpoTexto } = require('../lib/whatsapp.js');
const fluxo = JSON.parse(readFileSync(join(raiz, 'dist', '03-print.json'), 'utf8'));
const nos = fluxo.nodes;
const por = (nome) => {
  const n = nos.find((x) => x.name === nome);
  if (!n) throw new Error(`nó ausente: ${nome}`);
  return n;
};
const destinos = (nome, idx) => (fluxo.connections[nome]?.main?.[idx] ?? []).map((d) => d.node);

const LOOP = 'Um print por vez';
const TEXTOS = {
  formato: 'Mande o print como imagem (JPG ou PNG), até 5 MB.',
  falha: 'Não consegui processar o print agora. Mande de novo em instantes.',
  valido: 'Print recebido e validado. Bom atendimento!',
  duvidoso: 'Print recebido. Ele vai para a revisão do gestor e o lead continua com você.',
  invalido: 'Não consegui ver a conversa com o cliente nesse print. Mande outro, mostrando o nome ou o número dele.',
  fora_do_prazo: 'O prazo do print já tinha passado e este print não foi registrado. Se você já falou com o cliente, avise o gestor.',
  sem_pendente: 'Não encontrei nenhum print pendente para você agora.',
};

// ---------------- lib ----------------
test('validarVisao: booleanos estritos (string "true" e ausente viram null)', () => {
  const r = validarVisao({ e_print_whatsapp: 'true', legivel: true, ultima_msg_enviada_pelo_dono: false, nome_visivel: 'Ana' });
  assert.equal(r.e_print_whatsapp, null);
  assert.equal(r.legivel, true);
  assert.equal(r.ultima_msg_enviada_pelo_dono, false);
  assert.equal(r.nome_visivel, 'Ana');
  assert.deepEqual(Object.keys(validarVisao({})).sort(),
    ['e_print_whatsapp', 'hora_ultima_msg', 'legivel', 'nome_visivel', 'numero_visivel', 'ultima_msg_enviada_pelo_dono']);
  const vazio = validarVisao({});
  assert.ok(Object.values(vazio).every((v) => v === null), 'campo ausente -> null');
  assert.equal(validarVisao({ legivel: 1 }).legivel, null);
  assert.equal(validarVisao({ legivel: 'false' }).legivel, null);
});

test('validarVisao: strings cortadas em 80 e entrada ruim não quebra', () => {
  const r = validarVisao({ nome_visivel: 'x'.repeat(200), numero_visivel: 12345, hora_ultima_msg: 'y'.repeat(81) });
  assert.equal(r.nome_visivel.length, 80);
  assert.equal(r.numero_visivel, null, 'número fora de string vira null');
  assert.equal(r.hora_ultima_msg.length, 80);
  for (const ruim of [null, undefined, 'texto', 7, [], [1]]) {
    assert.ok(Object.values(validarVisao(ruim)).every((v) => v === null));
  }
});

test('sha256Hex confere com o crypto do Node (vazio, bordas de bloco, 5 MB)', () => {
  for (const n of [0, 1, 3, 55, 56, 63, 64, 65, 119, 120, 1000, 5 * 1024 * 1024]) {
    const b = Buffer.alloc(n);
    for (let i = 0; i < n; i += 7) b[i] = (i * 31 + 7) & 255;
    assert.equal(sha256Hex(b), createHash('sha256').update(b).digest('hex'), `n=${n}`);
  }
  const abc = sha256Hex(Buffer.from('abc'));
  assert.match(abc, /^[0-9a-f]{64}$/);
});

test('textoResposta e chaveResposta', () => {
  for (const [k, t] of Object.entries(TEXTOS)) assert.equal(textoResposta(k), t);
  assert.equal(textoResposta('qualquer'), TEXTOS.falha);
  const reg = (x) => ({ atend_registrar_comprovacao: x });
  assert.equal(chaveResposta(reg({ resultado_auto: 'valido', atendimento_id: 'a' })), 'valido');
  assert.equal(chaveResposta(reg({ resultado_auto: 'duvidoso' })), 'duvidoso');
  assert.equal(chaveResposta(reg({ resultado_auto: 'invalido' })), 'invalido');
  assert.equal(chaveResposta(reg({ sem_comprovacao_aberta: true, motivo: 'fora_do_prazo' })), 'fora_do_prazo');
  assert.equal(chaveResposta(reg({ sem_comprovacao_aberta: true })), 'sem_pendente');
  assert.equal(chaveResposta(reg({ resultado_auto: 'outra' })), 'falha');
  assert.equal(chaveResposta({ error: { message: 'x' } }), 'falha');
  assert.equal(chaveResposta({ ok: false, motivo: 'formato' }), 'formato');
  assert.equal(chaveResposta({ ok: false, motivo: 'falha' }), 'falha');
});

test('prompt da visão descreve e não conclui', () => {
  const p = readFileSync(join(raiz, 'prompts', 'visao.md'), 'utf8');
  assert.match(p, /se não tiver certeza, use null/i);
  for (const c of ['e_print_whatsapp', 'nome_visivel', 'numero_visivel', 'ultima_msg_enviada_pelo_dono', 'legivel', 'hora_ultima_msg']) {
    assert.ok(p.includes(c), c);
  }
});

// ---------------- estrutura ----------------
test('nome, settings sem log, inativo e gatilho com os 4 campos', () => {
  assert.equal(fluxo.name, 'Espontone | 03 Print');
  assert.equal(fluxo.settings.saveDataErrorExecution, 'none');
  assert.equal(fluxo.settings.saveDataSuccessExecution, 'none');
  const t = nos.filter((n) => n.type === 'n8n-nodes-base.executeWorkflowTrigger');
  assert.equal(t.length, 1);
  assert.ok(t[0].typeVersion <= 1.3);
  assert.deepEqual(t[0].parameters.workflowInputs.values.map((v) => v.name),
    ['telefone_e164', 'midia_id', 'mime', 'wa_message_id']);
});

test('os sete textos aparecem exatamente no fluxo', () => {
  const j = JSON.stringify(fluxo);
  for (const t of Object.values(TEXTOS)) assert.ok(j.includes(JSON.stringify(t).slice(1, -1)), t);
});

test('laço de 1 em 1: saída "done" vazia e todo caminho termina no envio e volta ao laço', () => {
  const l = por(LOOP);
  assert.equal(l.type, 'n8n-nodes-base.splitInBatches');
  assert.equal(l.parameters.batchSize, 1);
  assert.deepEqual(destinos(LOOP, 0), []);
  assert.deepEqual(destinos(LOOP, 1), ['Buscar dados da mídia']);
  assert.deepEqual(destinos('Enviar resposta ao corretor', 0), [LOOP]);
  // toda saída falsa dos IFs cai no texto da resposta
  for (const n of nos.filter((x) => x.type === 'n8n-nodes-base.if')) {
    assert.deepEqual(destinos(n.name, 1), ['Escolher texto da resposta'], `${n.name} (falso)`);
  }
});

test('download da mídia como no 01: dados -> url 360dialog -> arquivo, com credencial e retry', () => {
  const d = por('Buscar dados da mídia');
  assert.match(d.parameters.url, /^=https:\/\/waba-v2\.360dialog\.io\/\{\{ \$json\.midia_id \}\}$/);
  const b = por('Baixar imagem');
  assert.equal(b.parameters.options.response.response.responseFormat, 'file');
  for (const n of [d, b]) {
    assert.equal(n.credentials.httpHeaderAuth.name, 'Espontone | 360dialog');
    assert.equal(n.retryOnFail, true);
    assert.equal(n.maxTries, 3);
    assert.equal(n.waitBetweenTries, 2000);
    assert.equal(n.onError, 'continueRegularOutput');
  }
});

test('assinar e registrar: chamadas ao banco com os parâmetros certos', () => {
  const a = por('Assinar upload');
  assert.equal(a.parameters.query, 'select public.atend_assinar($1)');
  assert.match(a.parameters.options.queryReplacement, /\$json\.hash/);
  const r = por('Registrar comprovação');
  assert.equal(r.parameters.query, 'select public.atend_registrar_comprovacao($1, $2, $3::jsonb)');
  const q = r.parameters.options.queryReplacement;
  assert.match(q, /telefone_e164/);
  assert.match(q, /\$json\.path/);
  assert.match(q, /JSON\.stringify\(\$json\.descricao\)/);
  for (const n of [a, r]) assert.equal(n.onError, 'continueRegularOutput');
});

test('upload: POST na Edge Function, cabeçalhos da assinatura, corpo binário, sem Authorization', () => {
  const u = por('Enviar imagem ao Supabase');
  assert.equal(u.parameters.method, 'POST');
  assert.equal(u.parameters.url, 'https://cnsmmwbqfbaimwexmtkx.supabase.co/functions/v1/atend-prints/upload');
  const h = Object.fromEntries(u.parameters.headerParameters.parameters.map((p) => [p.name, p.value]));
  assert.deepEqual(Object.keys(h).sort(), ['content-type', 'x-atend-sig', 'x-atend-ts']);
  assert.match(h['x-atend-ts'], /\$json\.ts/);
  assert.match(h['x-atend-sig'], /\$json\.sig/);
  assert.match(h['content-type'], /\$json\.mime/);
  assert.equal(u.parameters.contentType, 'binaryData');
  assert.equal(u.parameters.inputDataFieldName, 'data');
  assert.equal(u.credentials, undefined);
  assert.equal(u.retryOnFail, true);
  assert.equal(u.maxTries, 3);
  assert.equal(u.onError, 'continueRegularOutput');
});

test('visão: gpt-4o, JSON mode, imagem em base64, prompt, timeout 20 s, retry 3x/2 s, credencial OpenAI', () => {
  const v = por('Descrever print (OpenAI)');
  assert.equal(v.parameters.url, 'https://api.openai.com/v1/chat/completions');
  assert.equal(v.parameters.nodeCredentialType, 'openAiApi');
  assert.equal(v.credentials.openAiApi.name, 'Espontone | OpenAI');
  assert.equal(v.parameters.options.timeout, 20000);
  assert.equal(v.retryOnFail, true);
  assert.equal(v.maxTries, 3);
  assert.equal(v.waitBetweenTries, 2000);
  assert.equal(v.onError, 'continueRegularOutput');
  const runs = {};
  runs['Conferir upload'] = [{ json: { ok: true, path: '2026/12/a.jpg', base64: 'QUJD', mime: 'image/jpeg' } }];
  const [{ json }] = rodar('Preparar visão', runs['Conferir upload'], runs);
  assert.equal(json.path, '2026/12/a.jpg');
  assert.equal(json.corpo.model, 'gpt-4o');
  assert.deepEqual(json.corpo.response_format, { type: 'json_object' });
  const msgs = JSON.stringify(json.corpo.messages);
  assert.ok(msgs.includes('data:image/jpeg;base64,QUJD'));
  assert.match(msgs, /[Ss]e não tiver certeza, use null/);
  assert.equal(v.parameters.jsonBody, '={{ JSON.stringify($json.corpo) }}');
});

test('envio ao corretor: corpo igual ao corpoTexto, com retry', () => {
  const e = por('Enviar resposta ao corretor');
  assert.equal(e.credentials.httpHeaderAuth.name, 'Espontone | 360dialog');
  assert.equal(e.parameters.url, 'https://waba-v2.360dialog.io/messages');
  assert.equal(e.retryOnFail, true);
  assert.equal(e.onError, 'continueRegularOutput');
  const expr = e.parameters.jsonBody.replace(/^=\{\{/, '').replace(/\}\}$/, '');
  const corpo = new Function('$json', `return (${expr});`)({ telefone_e164: '+5500000000A', texto: 'Oi' });
  assert.deepEqual(JSON.parse(corpo), corpoTexto('+5500000000A', 'Oi'));
});

// ---------------- código dos nós com 2 prints ----------------
const AsyncFunction = Object.getPrototypeOf(async () => {}).constructor;
async function rodarAsync(nome, entrada, runs) {
  const $ = (n) => {
    const r = runs[n];
    if (!r) throw new Error(`${nome}: leu "${n}", que não rodou`);
    return { first: () => r[0], all: () => r, item: r[0] };
  };
  const ctx = { helpers: { getBinaryDataBuffer: async (i, campo) => entrada[i].binary[campo].buf } };
  const saida = await new AsyncFunction('$input', '$', por(nome).parameters.jsCode).call(ctx, { all: () => entrada, first: () => entrada[0] }, $);
  runs[nome] = saida;
  return saida;
}
// atalho síncrono para nós sem await
function rodar(nome, entrada, runs) {
  const $ = (n) => {
    const r = runs[n];
    if (!r) throw new Error(`${nome}: leu "${n}", que não rodou`);
    return { first: () => r[0], all: () => r, item: r[0] };
  };
  const saida = new Function('$input', '$', por(nome).parameters.jsCode)({ all: () => entrada, first: () => entrada[0] }, $);
  runs[nome] = saida;
  return saida;
}

const TOCOU_BINARIO = (it) => it.binary !== undefined;
const jpeg = (n) => Buffer.from(Array.from({ length: n }, (_, i) => (i * 13 + 5) & 255));
const bin = (buf, mimeTipo = 'application/octet-stream') => ({ data: { mimeType: mimeTipo, fileName: 'f', buf } });

// uma volta do laço de um print; `s` = respostas simuladas dos nós HTTP/Postgres
async function volta(print, s, runs) {
  const out = { print, passos: [] };
  runs[LOOP] = [{ json: print }];
  const passo = (n) => out.passos.push(n);
  passo('Buscar dados da mídia');
  let c = rodar('Conferir mídia', [{ json: s.dados }], runs)[0].json;
  passo('Conferir mídia');
  if (!c.ok) return fim(out, c, runs);
  passo('Baixar imagem');
  const h = (await rodarAsync('Calcular hash da imagem', [s.download], runs))[0];
  passo('Calcular hash da imagem');
  out.hash = h;
  if (!h.json.ok) return fim(out, h.json, runs);
  passo('Assinar upload');
  const p = rodar('Preparar upload', [{ json: s.assinatura }], runs)[0];
  passo('Preparar upload');
  out.upload = p;
  if (!p.json.ok) return fim(out, p.json, runs);
  passo('Enviar imagem ao Supabase');
  const cu = rodar('Conferir upload', [{ json: s.upload }], runs)[0];
  passo('Conferir upload');
  out.conferido = cu;
  if (!cu.json.ok) return fim(out, cu.json, runs);
  const pv = rodar('Preparar visão', [cu], runs)[0];
  out.visaoPedido = pv;
  passo('Descrever print (OpenAI)');
  const v = rodar('Validar descrição', [{ json: s.visao }], runs)[0];
  passo('Validar descrição');
  out.validado = v;
  if (!v.json.ok) return fim(out, v.json, runs);
  passo('Registrar comprovação');
  out.pgArgs = [print.telefone_e164, v.json.path, JSON.stringify(v.json.descricao)];
  return fim(out, s.registro, runs);
}
function fim(out, entradaTexto, runs) {
  const t = rodar('Escolher texto da resposta', [{ json: entradaTexto }], runs)[0];
  out.resposta = t;
  return out;
}

const print = (tel, wa, mime = 'image/jpeg') => ({ telefone_e164: tel, midia_id: `m-${wa}`, mime, wa_message_id: wa });
const dadosOk = { url: 'https://lookaside.fbsbx.com/x\\/y', file_size: 1000, mime_type: 'image/jpeg' };
const visaoOk = (o) => ({ choices: [{ message: { content: JSON.stringify(o) } }] });
const descA = { e_print_whatsapp: true, nome_visivel: 'Ana Lead', numero_visivel: '+55 11 90000-1111', ultima_msg_enviada_pelo_dono: true, legivel: true, hora_ultima_msg: '14:31' };

test('Conferir mídia: troca o host, aceita jpeg/png/webp e barra mime ruim ou arquivo > 5 MB', () => {
  const runs = { [LOOP]: [{ json: print('+5500000000A', 'wA') }] };
  const r = rodar('Conferir mídia', [{ json: dadosOk }], runs)[0].json;
  assert.equal(r.ok, true);
  assert.equal(r.url_download, 'https://waba-v2.360dialog.io/x/y');
  for (const mime of ['image/png', 'image/webp', 'image/jpeg; charset=x']) {
    runs[LOOP] = [{ json: print('+5500000000A', 'wA', mime) }];
    assert.equal(rodar('Conferir mídia', [{ json: dadosOk }], runs)[0].json.ok, true, mime);
  }
  for (const mime of ['image/gif', 'application/pdf', 'audio/ogg', '']) {
    runs[LOOP] = [{ json: print('+5500000000A', 'wA', mime) }];
    const x = rodar('Conferir mídia', [{ json: dadosOk }], runs)[0].json;
    assert.deepEqual([x.ok, x.motivo], [false, 'formato'], String(mime));
  }
  runs[LOOP] = [{ json: print('+5500000000A', 'wA') }];
  const grande = rodar('Conferir mídia', [{ json: { ...dadosOk, file_size: 5 * 1024 * 1024 + 1 } }], runs)[0].json;
  assert.deepEqual([grande.ok, grande.motivo], [false, 'formato']);
  const semUrl = rodar('Conferir mídia', [{ json: { error: { message: '404' } } }], runs)[0].json;
  assert.deepEqual([semUrl.ok, semUrl.motivo], [false, 'falha']);
});

test('Calcular hash: sha256 dos bytes, base64, mime do corretor e binário só aqui; > 5 MB ou sem arquivo barra', async () => {
  const runs = { [LOOP]: [{ json: print('+5500000000A', 'wA', 'image/png') }] };
  const buf = jpeg(2000);
  const [r] = await rodarAsync('Calcular hash da imagem', [{ json: {}, binary: bin(buf, 'application/octet-stream') }], runs);
  assert.equal(r.json.ok, true);
  assert.equal(r.json.hash, createHash('sha256').update(buf).digest('hex'));
  assert.equal(r.json.base64, buf.toString('base64'));
  assert.equal(r.json.mime, 'image/png');
  assert.equal(r.binary.data.mimeType, 'image/png', 'o binário segue com o mime declarado para o upload');
  const grande = (await rodarAsync('Calcular hash da imagem', [{ json: {}, binary: bin(Buffer.alloc(5 * 1024 * 1024 + 1)) }], runs))[0];
  assert.deepEqual([grande.json.ok, grande.json.motivo, grande.binary], [false, 'formato', undefined]);
  const sem = (await rodarAsync('Calcular hash da imagem', [{ json: { error: { message: 'x' } } }], runs))[0];
  assert.deepEqual([sem.json.ok, sem.json.motivo], [false, 'falha']);
});

test('caminho feliz de 2 prints no mesmo laço: nada vaza, binário só até o upload, base64 some depois da visão', async () => {
  const runs = {};
  const [a, b] = ['A', 'B'].map((x) => print(`+550000000${x}`, `w${x}`, x === 'A' ? 'image/jpeg' : 'image/png'));
  const bufA = jpeg(1500), bufB = jpeg(2500);
  const mk = (buf, ts, path, reg) => ({
    dados: dadosOk, download: { json: {}, binary: bin(buf) },
    assinatura: { atend_assinar: { ts, sig: 'f'.repeat(64) } },
    upload: { path }, visao: visaoOk(descA), registro: { atend_registrar_comprovacao: reg },
  });
  const ra = await volta(a, mk(bufA, '111', '2026/12/a.jpg', { resultado_auto: 'valido', atendimento_id: 'x' }), runs);
  const rb = await volta(b, mk(bufB, '222', '2026/12/b.png', { resultado_auto: 'duvidoso', atendimento_id: 'y' }), runs);

  assert.equal(ra.hash.json.hash, createHash('sha256').update(bufA).digest('hex'));
  assert.equal(rb.hash.json.hash, createHash('sha256').update(bufB).digest('hex'));
  assert.deepEqual([ra.upload.json.ts, ra.upload.json.mime], ['111', 'image/jpeg']);
  assert.deepEqual([rb.upload.json.ts, rb.upload.json.mime], ['222', 'image/png']);
  assert.equal(ra.upload.binary.data.buf, bufA);
  assert.equal(rb.upload.binary.data.buf, bufB);
  assert.deepEqual(ra.pgArgs.slice(0, 2), ['+550000000A', '2026/12/a.jpg']);
  assert.deepEqual(rb.pgArgs.slice(0, 2), ['+550000000B', '2026/12/b.png']);
  assert.deepEqual(ra.resposta.json, { telefone_e164: '+550000000A', texto: TEXTOS.valido });
  assert.deepEqual(rb.resposta.json, { telefone_e164: '+550000000B', texto: TEXTOS.duvidoso });
  // descrição enviada ao banco: JSON string com as chaves da lib
  assert.deepEqual(JSON.parse(ra.pgArgs[2]), validarVisao(descA));

  // LGPD: depois do upload nenhum nó devolve binário e o base64 não passa da visão
  for (const r of [ra, rb]) {
    assert.ok(!TOCOU_BINARIO(r.conferido), 'Conferir upload devolve só json');
    assert.ok(!TOCOU_BINARIO(r.visaoPedido));
    assert.ok(!TOCOU_BINARIO(r.validado));
    assert.ok(!TOCOU_BINARIO(r.resposta));
    assert.ok(!JSON.stringify(r.validado).includes(r.conferido.json.base64), 'base64 fora do item depois da visão');
    assert.ok(!JSON.stringify(r.resposta).includes(r.conferido.json.base64));
    assert.deepEqual(Object.keys(r.validado.json).sort(), ['descricao', 'ok', 'path']);
  }
});

test('falhas: um print que falha não afeta o seguinte; cada falha responde o texto certo', async () => {
  const runs = {};
  const quebra = [
    ['download sem arquivo', { download: { json: { error: { message: '500' } } } }, 'falha'],
    ['assinatura falhou', { assinatura: { error: { message: 'pg' } } }, 'falha'],
    ['upload falhou (retry esgotado)', { upload: { error: { message: '500' } } }, 'falha'],
    ['upload 415/413 sem path', { upload: { error: 'tipo' } }, 'falha'],
    // falha técnica da visão com a imagem já guardada: registra sem descrição (vira duvidoso, revisão do gestor)
    ['visão falhou', { visao: { error: { message: '429' } }, ...{ registro: { atend_registrar_comprovacao: { resultado_auto: 'duvidoso', atendimento_id: 'd' } } } }, 'duvidoso'],
    ['visão sem JSON', { visao: { choices: [{ message: { content: 'não é json' } }] }, ...{ registro: { atend_registrar_comprovacao: { resultado_auto: 'duvidoso', atendimento_id: 'd' } } } }, 'duvidoso'],
    ['banco falhou', { registro: { error: { message: 'pg' } } }, 'falha'],
    ['mime fora', { __mime: 'image/gif' }, 'formato'],
    ['sem comprovação aberta', { registro: { atend_registrar_comprovacao: { sem_comprovacao_aberta: true } } }, 'sem_pendente'],
    ['fora do prazo', { registro: { atend_registrar_comprovacao: { sem_comprovacao_aberta: true, motivo: 'fora_do_prazo' } } }, 'fora_do_prazo'],
    ['inválido', { registro: { atend_registrar_comprovacao: { resultado_auto: 'invalido', atendimento_id: 'z' } } }, 'invalido'],
  ];
  const base = () => ({
    dados: dadosOk, download: { json: {}, binary: bin(jpeg(800)) },
    assinatura: { atend_assinar: { ts: '9', sig: 'f'.repeat(64) } },
    upload: { path: '2026/12/ok.jpg' }, visao: visaoOk(descA),
    registro: { atend_registrar_comprovacao: { resultado_auto: 'valido', atendimento_id: 'k' } },
  });
  for (const [rotulo, sobre, chave] of quebra) {
    const { __mime, ...resto } = sobre;
    const ruim = await volta(print('+5500000000X', 'wX', __mime ?? 'image/jpeg'), { ...base(), ...resto }, runs);
    assert.equal(ruim.resposta.json.texto, TEXTOS[chave], rotulo);
    assert.equal(ruim.resposta.json.telefone_e164, '+5500000000X', rotulo);
    if (rotulo.startsWith('visão')) {
      assert.equal(ruim.pgArgs[1], '2026/12/ok.jpg', rotulo);
      assert.ok(Object.values(JSON.parse(ruim.pgArgs[2])).every((v) => v === null), rotulo + ': descrição toda nula');
    }
    // o print seguinte, normal, sai limpo
    const bom = await volta(print('+5500000000Y', 'wY'), base(), runs);
    assert.equal(bom.resposta.json.texto, TEXTOS.valido, `depois de: ${rotulo}`);
    assert.equal(bom.resposta.json.telefone_e164, '+5500000000Y');
    assert.equal(bom.pgArgs[1], '2026/12/ok.jpg');
  }
});

test('falha antes de a imagem ser guardada nunca chama o registro (o fluxo corta no IF)', async () => {
  const runs = {};
  const r = await volta(print('+5500000000X', 'wX'), {
    dados: dadosOk, download: { json: {}, binary: bin(jpeg(100)) },
    assinatura: { atend_assinar: { ts: '9', sig: 'a' } }, upload: { error: { message: '500' } }, visao: { error: {} },
    registro: { atend_registrar_comprovacao: { resultado_auto: 'valido' } },
  }, runs);
  assert.ok(!r.passos.includes('Registrar comprovação'));
  assert.equal(r.resposta.json.texto, TEXTOS.falha);
});

test('Preparar upload: sem assinatura válida corta; com assinatura leva o binário do download', async () => {
  const runs = { [LOOP]: [{ json: print('+5500000000A', 'wA') }] };
  const buf = jpeg(300);
  await rodarAsync('Calcular hash da imagem', [{ json: {}, binary: bin(buf) }], runs);
  const ruim = rodar('Preparar upload', [{ json: { atend_assinar: null } }], runs)[0];
  assert.deepEqual([ruim.json.ok, ruim.json.motivo, ruim.binary], [false, 'falha', undefined]);
  const bom = rodar('Preparar upload', [{ json: { atend_assinar: { ts: '5', sig: 'b'.repeat(64) } } }], runs)[0];
  assert.equal(bom.json.ok, true);
  assert.equal(bom.binary.data.buf, buf);
});

test('M1: 03 Print não guarda o progresso da execução (binário e base64 do print)', () => {
  assert.equal(fluxo.settings.saveExecutionProgress, false);
});
