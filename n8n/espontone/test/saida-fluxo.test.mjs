// Fluxo 04 Saída (lê dist/04-saida.json): estrutura, ordem dos nós e o código dos nós Code rodado com linhas da fila.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const raiz = join(dirname(fileURLToPath(import.meta.url)), '..');
const fluxo = JSON.parse(readFileSync(join(raiz, 'dist', '04-saida.json'), 'utf8'));
const templates = JSON.parse(readFileSync(join(raiz, 'templates.json'), 'utf8'));
const nos = fluxo.nodes;
const por = (nome) => {
  const n = nos.find((x) => x.name === nome);
  if (!n) throw new Error(`nó ausente: ${nome}`);
  return n;
};
const destinos = (nome, idx) => (fluxo.connections[nome]?.main?.[idx] ?? []).map((d) => d.node);
const chama = (fn) => nos.filter((n) => n.type === 'n8n-nodes-base.postgres' && new RegExp(`public\\.${fn}\\(`).test(n.parameters.query));
const LOOP = 'Uma linha por vez';

function alcance(inicio, semSaida = []) {
  const visto = new Set();
  const fila = [inicio];
  while (fila.length) {
    const atual = fila.shift();
    (fluxo.connections[atual]?.main ?? []).forEach((ds, idx) => {
      if (semSaida.some(([n, i]) => n === atual && i === idx)) return;
      for (const d of ds ?? []) if (!visto.has(d.node)) { visto.add(d.node); fila.push(d.node); }
    });
  }
  return visto;
}

test('nome, inativo e settings do molde', () => {
  assert.equal(fluxo.name, 'Espontone | 04 Saída');
  assert.equal(fluxo.active, false);
});

// ---------------- entrada ----------------
test('webhook POST /espontone-saida responde por nó (responseNode), sem headerAuth', () => {
  const w = nos.filter((n) => n.type === 'n8n-nodes-base.webhook');
  assert.equal(w.length, 1);
  assert.equal(w[0].parameters.httpMethod, 'POST');
  assert.equal(w[0].parameters.path, 'espontone-saida');
  assert.equal(w[0].parameters.authentication, 'none');
  assert.equal(w[0].parameters.responseMode, 'responseNode');
  assert.equal(w[0].credentials, undefined);
});

test('o primeiro nó depois do webhook é atend_aviso_ok com x-atend-ts, o corpo e x-atend-sig; sem outro caminho', () => {
  const [w] = nos.filter((n) => n.type === 'n8n-nodes-base.webhook');
  const prox = destinos(w.name, 0);
  assert.equal(prox.length, 1);
  const conf = por(prox[0]);
  assert.equal(conf.parameters.query, 'select public.atend_aviso_ok($1,$2,$3)');
  const q = conf.parameters.options.queryReplacement;
  assert.match(q, /headers\['x-atend-ts'\]/);
  assert.match(q, /headers\['x-atend-sig'\]/);
  assert.ok(q.includes('{"evento": "saida"}'), 'corpo que o banco assina (jsonb::text)');
  assert.equal(conf.onError, 'continueRegularOutput', 'banco fora do ar vira 401, não execução pendurada');
});

test('assinatura falsa responde 401 e para; verdadeira responde 200 e pega a fila', () => {
  const [w] = nos.filter((n) => n.type === 'n8n-nodes-base.webhook');
  const conf = destinos(w.name, 0)[0];
  const ifOk = por(destinos(conf, 0)[0]);
  assert.equal(ifOk.type, 'n8n-nodes-base.if');
  assert.match(JSON.stringify(ifOk.parameters), /atend_aviso_ok === true/);
  const [r200] = destinos(ifOk.name, 0);
  const [r401] = destinos(ifOk.name, 1);
  assert.equal(por(r200).type, 'n8n-nodes-base.respondToWebhook');
  assert.equal(por(r200).parameters.options.responseCode, 200);
  assert.equal(por(r401).type, 'n8n-nodes-base.respondToWebhook');
  assert.equal(por(r401).parameters.options.responseCode, 401);
  assert.deepEqual(fluxo.connections[r401]?.main?.flat() ?? [], [], '401 não continua para o envio');
  const [pegar] = chama('atend_saida_pegar');
  assert.deepEqual(destinos(r200, 0), [pegar.name]);
  assert.ok(!alcance(r401).has(pegar.name));
});

test('schedule de 1 minuto (rede de segurança) também pega a fila; pegar(4) por uma query só', () => {
  const s = nos.filter((n) => n.type === 'n8n-nodes-base.scheduleTrigger');
  assert.equal(s.length, 1);
  assert.deepEqual(s[0].parameters.rule.interval, [{ field: 'minutes', minutesInterval: 1 }]);
  const pegar = chama('atend_saida_pegar');
  assert.equal(pegar.length, 1);
  assert.equal(pegar[0].parameters.query, 'select * from public.atend_saida_pegar($1)');
  assert.match(pegar[0].parameters.options.queryReplacement, /\[\s*4\s*\]/);
  assert.deepEqual(destinos(s[0].name, 0), [pegar[0].name]);
  assert.deepEqual(destinos(pegar[0].name, 0), [LOOP]);
});

// ---------------- laço por linha ----------------
test('laço de 1 em 1; cada linha: montar -> (tem corpo? enviar) -> preparar marcação -> marcar -> esperar 1 s -> laço', () => {
  const loop = por(LOOP);
  assert.equal(loop.type, 'n8n-nodes-base.splitInBatches');
  assert.equal(loop.parameters.batchSize, 1);
  assert.deepEqual(destinos(LOOP, 0), ['Drenar de novo?'], 'fim do lote passa pela decisão de drenar');
  assert.deepEqual(destinos('Drenar de novo?', 0), ['Pegar fila no banco']);
  assert.deepEqual(destinos(LOOP, 1), ['Montar saída']);
  assert.deepEqual(destinos('Montar saída', 0), ['Tem corpo para enviar?']);
  assert.deepEqual(destinos('Tem corpo para enviar?', 0), ['Enviar pela 360dialog']);
  assert.deepEqual(destinos('Tem corpo para enviar?', 1), ['Preparar marcação']);
  assert.deepEqual(destinos('Enviar pela 360dialog', 0), ['Preparar marcação']);
  assert.deepEqual(destinos('Preparar marcação', 0), ['Marcar saída no banco']);
  assert.deepEqual(destinos('Marcar saída no banco', 0), ['Guardar resultado da linha']);
  assert.deepEqual(destinos('Guardar resultado da linha', 0), ['Esperar 1 s entre envios']);
  assert.deepEqual(destinos('Esperar 1 s entre envios', 0), [LOOP]);
  const w = por('Esperar 1 s entre envios');
  assert.equal(w.type, 'n8n-nodes-base.wait');
  assert.deepEqual([w.parameters.resume, w.parameters.amount, w.parameters.unit], ['timeInterval', 1, 'seconds']);
});

test('todo caminho de uma linha volta ao laço (a falha de uma não para as outras)', () => {
  for (const n of ['Montar saída', 'Tem corpo para enviar?', 'Enviar pela 360dialog', 'Preparar marcação', 'Marcar saída no banco']) {
    assert.ok(alcance(n).has(LOOP), `${n} não volta ao laço`);
  }
});

test('envio: credencial 360dialog, sem retry no n8n (o banco reenfileira), continua em erro e corpo só do "Montar saída"', () => {
  const h = por('Enviar pela 360dialog');
  assert.equal(h.type, 'n8n-nodes-base.httpRequest');
  assert.equal(h.parameters.method, 'POST');
  assert.equal(h.parameters.url, 'https://waba-v2.360dialog.io/messages');
  assert.equal(h.credentials.httpHeaderAuth.name, 'Espontone | 360dialog');
  assert.ok(!h.retryOnFail);
  assert.equal(h.onError, 'continueRegularOutput');
  assert.match(h.parameters.jsonBody, /\$\('Montar saída'\)\.first\(\)\.json\.corpo/);
});

test('marcar: id, tentativa (token de posse), ok, erro e wa_message_id; o banco decide o resto', () => {
  const [m] = chama('atend_saida_marcar');
  assert.equal(m.name, 'Marcar saída no banco');
  assert.equal(m.parameters.query, 'select public.atend_saida_marcar($1::bigint, $2::int, $3::boolean, $4, $5)');
  assert.match(m.parameters.options.queryReplacement, /\$json\.id.*\$json\.tentativas.*\$json\.ok.*\$json\.erro.*\$json\.wa_message_id/s);
  assert.equal(m.onError, 'continueRegularOutput', 'banco fora do ar não derruba as outras linhas');
});

test('nenhum .item atravessa IF/Wait: nós depois deles só leem $input.first() ou $(...).first()', () => {
  assert.ok(!/\.item\b/.test(JSON.stringify(fluxo)), 'sobrou .item (use .first())');
  assert.ok(!/\$json\./.test(por('Preparar marcação').parameters.jsCode + por('Montar saída').parameters.jsCode));
});

// ---------------- Code rodado ----------------
const rodar = (nome, entrada, anteriores = {}) => {
  const $ = (n) => ({ first: () => ({ json: anteriores[n] }) });
  const f = new Function('$input', '$', por(nome).parameters.jsCode);
  return f({ first: () => ({ json: entrada }) }, $);
};
const DEST = '+5500000000001';
const ID = '11111111-2222-3333-4444-555555555555';
const fila = [
  { id: 1, destino: DEST, texto: 'Olá', template: null, parametros: null, tentativas: 1 },
  { id: 2, destino: DEST, texto: null, template: 'inventado', parametros: {}, tentativas: 1 },
  { id: 3, destino: DEST, texto: null, template: 'convite_corretor', tentativas: 2,
    parametros: { convite_id: ID, interesse: null, origem: 'meta', prazo_s: 30, botoes: [] } },
  { id: 4, destino: DEST, texto: null, template: 'aviso_corretor', parametros: null, tentativas: 1 },
];

test('Montar saída embute templates.json e produz, por linha, só o que ela precisa', () => {
  assert.ok(por('Montar saída').parameters.jsCode.includes(JSON.stringify(templates)));
  const [a, b, c, d] = fila.map((l) => rodar('Montar saída', l)[0].json);
  assert.equal(a.corpo.type, 'text');
  assert.deepEqual([a.id, a.tentativas], [1, 1]);
  assert.deepEqual(b, { id: 2, tentativas: 1, erro: 'template_desconhecido' });
  assert.equal(c.corpo.template.name, 'convite_corretor_v1');
  assert.equal(c.tentativas, 2);
  assert.equal(d.corpo.template.components[0].parameters[0].text, '—');
  assert.ok(!('destino' in a) && !('texto' in a) && !('parametros' in a));
});

test('Preparar marcação: sucesso, erro do HTTP e template desconhecido, linha a linha sem vazar', () => {
  const montados = fila.map((l) => rodar('Montar saída', l)[0].json);
  const prep = (i, resposta) => rodar('Preparar marcação', resposta, { 'Montar saída': montados[i] })[0].json;
  assert.deepEqual(prep(0, { messages: [{ id: 'wamid.A' }] }), { id: 1, tentativas: 1, ok: true, erro: null, wa_message_id: 'wamid.A' });
  assert.deepEqual(prep(1, montados[1]), { id: 2, tentativas: 1, ok: false, erro: 'template_desconhecido', wa_message_id: null });
  assert.deepEqual(prep(2, { error: { httpCode: '500', message: `x ${DEST}` } }), { id: 3, tentativas: 2, ok: false, erro: 'envio_falhou_http_500', wa_message_id: null });
  assert.deepEqual(prep(3, { messages: [{ id: 'wamid.D' }] }), { id: 4, tentativas: 1, ok: true, erro: null, wa_message_id: 'wamid.D' });
  assert.ok(!JSON.stringify(prep(2, { error: { message: DEST } })).includes('5500000000001'));
});

test('o envio tem timeout de 10 s e o pior caso do lote cabe na janela de 60 s da varredura', () => {
  const h = por('Enviar pela 360dialog');
  const [pegar] = chama('atend_saida_pegar');
  const lote = Number(pegar.parameters.options.queryReplacement.match(/\[\s*(\d+)\s*\]/)[1]);
  const tentativas = h.retryOnFail ? h.maxTries : 1;
  const espera = h.retryOnFail ? h.waitBetweenTries * (tentativas - 1) : 0;
  const pausa = por('Esperar 1 s entre envios').parameters.amount * 1000;
  const folgaMs = 500; // Postgres do marcar e o resto do n8n
  const marcarMs = 500;
  const piorLinhaMs = h.parameters.options.timeout * tentativas + espera + pausa + folgaMs + marcarMs;
  assert.equal(h.parameters.options.timeout, 10000);
  assert.ok(lote * piorLinhaMs < 60000, `lote ${lote} x ${piorLinhaMs} ms = ${lote * piorLinhaMs} ms (limite 60000)`);
});

test('drenar a fila não vira laço infinito: pegar vazio não tem saída, e só o fim do laço volta a pegar', () => {
  const [pegar] = chama('atend_saida_pegar');
  const voltam = Object.entries(fluxo.connections).filter(([, c]) => c.main.flat().some((d) => d.node === pegar.name)).map(([n]) => n).sort();
  assert.deepEqual(voltam, ['Drenar de novo?', 'A cada 1 minuto', 'Responder 200'].sort());
  assert.equal(pegar.executeOnce, true, 'pegar roda uma vez por execução, não uma por item');
  const dren = por('Drenar de novo?');
  assert.equal(dren.type, 'n8n-nodes-base.code');
  assert.ok(!pegar.alwaysOutputData, 'pegar vazio não pode emitir item (senão o laço não termina)');
});

test('Guardar resultado da linha: guarda ok da linha e conta como falha se o marcar deu erro', () => {
  const g = (prep, marcar) => rodar('Guardar resultado da linha', marcar, { 'Preparar marcação': prep })[0].json;
  assert.deepEqual(g({ ok: true }, { atend_saida_marcar: null }), { ok: true });
  assert.deepEqual(g({ ok: false }, { atend_saida_marcar: null }), { ok: false });
  assert.deepEqual(g({ ok: true }, { error: { message: 'x' } }), { ok: false });
});

test('Drenar de novo?: lote todo ok -> 1 item; algum falhou ou vazio -> nenhum', () => {
  const rodarN = (itens) => new Function('$input', por('Drenar de novo?').parameters.jsCode)({ all: () => itens.map((json) => ({ json })) });
  assert.equal(rodarN([{ ok: true }, { ok: true }, { ok: true }, { ok: true }]).length, 1);
  assert.equal(rodarN([{ ok: true }]).length, 1);
  assert.deepEqual(rodarN([{ ok: true }, { ok: false }, { ok: true }]), []);
  assert.deepEqual(rodarN([{ ok: false }]), []);
  assert.deepEqual(rodarN([]), []);
  assert.deepEqual(rodarN([{}]), []);
});

test('C1: "Uma linha por vez" reinicia o laço só quando a entrada vem do "Pegar fila no banco" (segundo lote da drenagem)', () => {
  const reset = por(LOOP).parameters.options.reset;
  assert.ok(reset, 'sem options.reset o Loop Over Items v3 não processa o lote realimentado');
  assert.match(reset, /\$prevNode\.name\s*===\s*'Pegar fila no banco'/);
  assert.equal(por('Pegar fila no banco').name, 'Pegar fila no banco');
});
