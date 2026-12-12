// Fluxos 05 Base de conhecimento e 06 Manutenção: lib/trechos.js + estrutura e código dos nós de dist/05-base.json e dist/06-manutencao.json.
import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const raiz = join(dirname(fileURLToPath(import.meta.url)), '..');
const { cortar, conferir, montarSalvamento, LIMITE_TEXTO } = require('../lib/trechos.js');
const base = JSON.parse(readFileSync(join(raiz, 'dist', '05-base.json'), 'utf8'));
const manut = JSON.parse(readFileSync(join(raiz, 'dist', '06-manutencao.json'), 'utf8'));

const SHA256_VAZIO = 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';
const MSG_PRECO = 'A base não aceita preço nem telefone.';
const MSG_FALHA = 'Não consegui processar o documento agora. Tente de novo em instantes.';

// ---------------- cortar ----------------
const paragrafo = (i, n = 500) => `P${i} ` + 'abcdefghij '.repeat(Math.ceil(n / 11)).slice(0, n - 3 - String(i).length).trimEnd() + '.';

test('cortar: 10 parágrafos de 500 caracteres -> trechos ≤ 2400, ordem começa em 0, tokens = ceil(chars/4)', () => {
  const paragrafos = Array.from({ length: 10 }, (_, i) => paragrafo(i));
  assert.ok(paragrafos.every((p) => p.length === 500));
  const t = cortar(paragrafos.join('\n\n'));
  assert.ok(t.length >= 3);
  assert.deepEqual(t.map((x) => x.ordem), t.map((_, i) => i));
  for (const x of t) {
    assert.ok(x.conteudo.length <= 2400, `trecho de ${x.conteudo.length}`);
    assert.ok(x.conteudo.length >= 1200 || x === t[t.length - 1], 'só o último pode ser curto');
    assert.equal(x.tokens, Math.ceil(x.conteudo.length / 4));
  }
  // nada se perde: todo parágrafo aparece em algum trecho
  for (const p of paragrafos) assert.ok(t.some((x) => x.conteudo.includes(p)), p.slice(0, 4));
});

test('cortar: sobreposição de 1 parágrafo entre trechos vizinhos', () => {
  const paragrafos = Array.from({ length: 10 }, (_, i) => paragrafo(i));
  const t = cortar(paragrafos.join('\n\n'));
  for (let i = 1; i < t.length; i++) {
    const anterior = t[i - 1].conteudo.split('\n\n');
    const atual = t[i].conteudo.split('\n\n');
    assert.equal(atual[0], anterior[anterior.length - 1], `trecho ${i} começa pelo último parágrafo do anterior`);
    assert.ok(atual.length > 1, 'e traz ao menos um parágrafo novo');
  }
});

test('cortar: texto vazio, só espaço ou ruim -> []', () => {
  for (const v of ['', '   \n\n  ', null, undefined, 7]) assert.deepEqual(cortar(v), []);
});

test('cortar: texto curto vira um trecho só (CRLF normalizado)', () => {
  assert.deepEqual(cortar('Um parágrafo.\r\n\r\nOutro parágrafo.'), [{ ordem: 0, conteudo: 'Um parágrafo.\n\nOutro parágrafo.', tokens: Math.ceil(32 / 4) }]);
});

test('cortar: parágrafo gigante (sem quebra) e frases longas respeitam o teto de 2400', () => {
  for (const texto of ['x'.repeat(9000), ('Frase um com palavras. '.repeat(400)).trim(), ('palavra '.repeat(1500)).trim(), 'a'.repeat(5000) + '\n\n' + 'b'.repeat(5000)]) {
    const t = cortar(texto);
    assert.ok(t.length >= 2);
    for (const x of t) assert.ok(x.conteudo.length > 0 && x.conteudo.length <= 2400, `trecho de ${x.conteudo.length}`);
    const junto = t.map((x) => x.conteudo).join('').replace(/\s+/g, '');
    assert.ok(junto.length >= texto.replace(/\s+/g, '').length, 'nenhum caractere some');
  }
});

test('cortar: o teto de 60 000 caracteres gera trechos todos válidos', () => {
  const t = cortar(Array.from({ length: 120 }, (_, i) => paragrafo(i)).join('\n\n'));
  assert.ok(t.length > 20 && t.every((x) => x.conteudo.length <= 2400));
});

// ---------------- conferir ----------------
const ok = { titulo: 'Entrega do Ibiza', fonte: 'Contrato 2026', responsavel: 'Marina', valido_ate: '2027-01-31', usar_quando: 'o cliente perguntar de prazo', nao_usar_para: 'valores', texto: 'A entrega prevista é no segundo semestre.' };
const HOJE = '2026-12-12';

test('conferir: documento bom devolve doc limpo e texto', () => {
  const r = conferir({ ...ok, titulo: '  Entrega do Ibiza ', usar_quando: '', nao_usar_para: undefined }, HOJE);
  assert.equal(r.ok, true);
  assert.deepEqual(r.doc, { titulo: 'Entrega do Ibiza', fonte: 'Contrato 2026', responsavel: 'Marina', valido_ate: '2027-01-31', usar_quando: null, nao_usar_para: null });
  assert.equal(r.texto, ok.texto);
});

test('conferir: hoje conta como válido, ontem não', () => {
  assert.equal(conferir({ ...ok, valido_ate: HOJE }, HOJE).ok, true);
  const r = conferir({ ...ok, valido_ate: '2026-12-11' }, HOJE);
  assert.equal(r.ok, false);
  assert.match(r.mensagem, /validade/i);
});

test('conferir: recusa preço, telefone e e-mail em QUALQUER campo de texto', () => {
  const ruins = ['Casa por R$ 500 mil', 'ligue 11987654321', 'ligue (11) 98765-4321', 'ligue 11 9 8765 4321', 'fone 12345678', '+55 11 98765 4321'];
  for (const campo of ['titulo', 'fonte', 'responsavel', 'usar_quando', 'nao_usar_para', 'texto']) {
    for (const ruim of ruins) {
      const r = conferir({ ...ok, [campo]: ruim }, HOJE);
      assert.equal(r.ok, false, `${campo}: ${ruim}`);
      assert.equal(r.mensagem, MSG_PRECO, `${campo}: ${ruim}`);
    }
  }
  const e = conferir({ ...ok, texto: 'escreva para ana@exemplo.com.br' }, HOJE);
  assert.equal(e.ok, false);
  assert.equal(e.mensagem, 'A base não aceita e-mail.');
});

test('conferir: números curtos e datas com barra passam (7 dígitos e dd/mm/aaaa)', () => {
  for (const bom of ['Lote 1234567', 'entrega em 12/12/2026', 'área de 250 m2 e 3 suítes', 'R 5 não é preço']) {
    assert.equal(conferir({ ...ok, texto: bom }, HOJE).ok, true, bom);
  }
});

test('conferir: recusa o nome proibido em qualquer campo, sem diferenciar maiúsculas', () => {
  for (const campo of ['titulo', 'fonte', 'responsavel', 'usar_quando', 'nao_usar_para', 'texto']) {
    for (const nome of ['Landscape', 'LANDSCAPE', 'o landscape tem piscina']) {
      const r = conferir({ ...ok, [campo]: nome }, HOJE);
      assert.equal(r.ok, false, `${campo}: ${nome}`);
      assert.equal(r.mensagem, 'A base não aceita o nome do empreendimento que a IA não pode citar.', `${campo}: ${nome}`);
      assert.doesNotMatch(r.mensagem, /landscape/i);
    }
  }
});

test('conferir: obrigatórios, data inválida e tamanho', () => {
  for (const campo of ['titulo', 'fonte', 'responsavel', 'valido_ate', 'texto']) {
    for (const vazio of ['', '   ', undefined, null]) {
      const r = conferir({ ...ok, [campo]: vazio }, HOJE);
      assert.equal(r.ok, false, `${campo}`);
      assert.match(r.mensagem, /Preencha/);
    }
  }
  for (const data of ['31/01/2027', '2027-02-30', 'amanhã', '2027-1-5']) assert.equal(conferir({ ...ok, valido_ate: data }, HOJE).ok, false, data);
  assert.equal(LIMITE_TEXTO, 60000);
  assert.equal(conferir({ ...ok, texto: 'a'.repeat(60000) }, HOJE).ok, true);
  const g = conferir({ ...ok, texto: 'a'.repeat(60001) }, HOJE);
  assert.equal(g.ok, false);
  assert.match(g.mensagem, /60\.000/);
  assert.match(g.mensagem, /dividir|Divida/);
});

test('conferir: campos que não são texto não quebram', () => {
  assert.equal(conferir(null, HOJE).ok, false);
  assert.equal(conferir({ ...ok, titulo: 123 }, HOJE).ok, false);
});

// ---------------- montarSalvamento ----------------
const trechos3 = [0, 1, 2].map((i) => ({ ordem: i, conteudo: `trecho ${i}`, tokens: 3 }));
const vetor = (v) => Array.from({ length: 1536 }, (_, i) => (i === 0 ? v : 0.001));
const resposta = (...vs) => ({ data: vs.map((v, i) => ({ object: 'embedding', index: i, embedding: vetor(v) })) });
const doc = { titulo: 'T', fonte: 'F', responsavel: 'R', valido_ate: '2027-01-31', usar_quando: null, nao_usar_para: null };

test('montarSalvamento: um embedding de 1536 números por trecho, na ordem', () => {
  const r = montarSalvamento(doc, trechos3, resposta(1, 2, 3));
  assert.equal(r.ok, true);
  assert.deepEqual(r.p_doc, doc);
  assert.deepEqual(r.p_trechos.map((t) => [t.ordem, t.conteudo, t.tokens, t.embedding[0]]), [[0, 'trecho 0', 3, 1], [1, 'trecho 1', 3, 2], [2, 'trecho 2', 3, 3]]);
});

test('montarSalvamento: respeita o campo index quando a resposta vem fora de ordem', () => {
  const r = resposta(1, 2, 3);
  r.data.reverse();
  assert.deepEqual(montarSalvamento(doc, trechos3, r).p_trechos.map((t) => t.embedding[0]), [1, 2, 3]);
});

test('montarSalvamento: qualquer desvio -> ok false com a mensagem fixa e nada para salvar', () => {
  const curto = resposta(1, 2, 3);
  curto.data[1].embedding = curto.data[1].embedding.slice(0, 1535);
  const nan = resposta(1, 2, 3);
  nan.data[2].embedding[5] = null;
  const texto = resposta(1, 2, 3);
  texto.data[0].embedding[3] = '0.5';
  const naoEmbedding = resposta(1, 2, 3);
  naoEmbedding.data[0].embedding = 'abc';
  const indiceRepetido = resposta(1, 2, 3);
  indiceRepetido.data[2].index = 1;
  const ruins = [resposta(1, 2), resposta(1, 2, 3, 4), resposta(), { data: [] }, { data: 'x' }, { error: { message: 'boom' } },
    { error: 'timeout' }, null, undefined, 'texto', [], curto, nan, texto, naoEmbedding, indiceRepetido];
  for (const r of ruins) {
    const m = montarSalvamento(doc, trechos3, r);
    assert.equal(m.ok, false, JSON.stringify(r)?.slice(0, 60));
    assert.equal(m.mensagem, MSG_FALHA);
    assert.equal(m.p_trechos, undefined);
  }
  assert.equal(montarSalvamento(doc, [], resposta()).ok, false, 'sem trechos não há o que salvar');
});

// ---------------- 05 Base de conhecimento ----------------
const nos = (f) => f.nodes;
const por = (f, nome) => {
  const n = nos(f).find((x) => x.name === nome);
  if (!n) throw new Error(`nó ausente: ${nome}`);
  return n;
};
const dests = (f, nome, idx) => (f.connections[nome]?.main?.[idx] ?? []).map((d) => d.node);
const todos = (f, nome) => (f.connections[nome]?.main ?? []).flat().map((d) => d.node);

test('05: Form Trigger com autenticação básica e a credencial do formulário', () => {
  const ft = nos(base).filter((n) => n.type === 'n8n-nodes-base.formTrigger');
  assert.equal(ft.length, 1);
  const f = ft[0];
  assert.equal(f.parameters.authentication, 'basicAuth');
  assert.deepEqual(f.credentials, { httpBasicAuth: { name: 'Espontone | Formulário base' } });
  assert.ok(f.typeVersion <= 2.1, 'responseNode só existe até a 2.1');
  assert.equal(f.parameters.responseMode, 'responseNode');
  assert.match(f.parameters.formDescription, /8 ou mais dígitos/);
  assert.match(f.parameters.formDescription, /12\/12\/2026/);
  assert.match(f.parameters.formDescription, /2026-12-12/);
  assert.ok(f.webhookId);
  const campos = f.parameters.formFields.values;
  assert.deepEqual(campos.map((c) => c.fieldLabel), ['Título', 'Fonte', 'Responsável', 'Válido até', 'Usar quando', 'Não usar para', 'Texto']);
  assert.deepEqual(campos.map((c) => c.fieldType), ['text', 'text', 'text', 'date', 'textarea', 'textarea', 'textarea']);
  assert.deepEqual(campos.map((c) => !!c.requiredField), [true, true, true, true, false, false, true]);
});

test('05: todo caminho até os embeddings passa pelo nó de recusa (IF) e o nó de recusa vem antes', () => {
  const emb = nos(base).filter((n) => n.type === 'n8n-nodes-base.httpRequest' && /embeddings/.test(n.parameters.url));
  assert.equal(emb.length, 1, 'uma chamada de embeddings só (lote)');
  const alvo = emb[0].name;
  const trig = nos(base).find((n) => n.type === 'n8n-nodes-base.formTrigger').name;
  const conferirNo = por(base, 'Conferir e cortar');
  const aceito = por(base, 'Documento aceito?');
  assert.equal(aceito.type, 'n8n-nodes-base.if');
  assert.deepEqual(dests(base, trig, 0), ['Conferir e cortar']);
  assert.deepEqual(dests(base, 'Conferir e cortar', 0), ['Documento aceito?']);
  assert.deepEqual(dests(base, 'Documento aceito?', 0), [alvo], 'só o ramo true chega aos embeddings');
  assert.deepEqual(dests(base, 'Documento aceito?', 1), ['Mostrar mensagem']);
  // busca em largura: sem passar pelo IF não existe caminho do gatilho aos embeddings
  const vistos = new Set([trig]);
  const fila = [trig];
  while (fila.length) {
    const a = fila.shift();
    if (a === aceito.name) continue;
    for (const d of todos(base, a)) if (!vistos.has(d)) { vistos.add(d); fila.push(d); }
  }
  assert.ok(!vistos.has(alvo), 'embeddings inalcançáveis sem o IF');
  assert.equal(conferirNo.type, 'n8n-nodes-base.code');
});

test('05: embeddings em lote, modelo certo, credencial OpenAI e erro tratado', () => {
  const n = nos(base).find((x) => x.type === 'n8n-nodes-base.httpRequest' && /embeddings/.test(x.parameters.url));
  assert.equal(n.parameters.url, 'https://api.openai.com/v1/embeddings');
  assert.equal(n.parameters.authentication, 'predefinedCredentialType');
  assert.equal(n.parameters.nodeCredentialType, 'openAiApi');
  assert.deepEqual(n.credentials, { openAiApi: { name: 'Espontone | OpenAI' } });
  assert.equal(n.onError, 'continueRegularOutput');
  assert.ok(n.parameters.options.timeout >= 20000);
  const corpo = new Function('$json', `return (${n.parameters.jsonBody.replace(/^=\{\{|\}\}$/g, '')});`)({ trechos: [{ conteudo: 'a' }, { conteudo: 'b' }, { conteudo: 'c' }] });
  assert.deepEqual(JSON.parse(corpo), { model: 'text-embedding-3-small', input: ['a', 'b', 'c'] });
  assert.deepEqual(dests(base, n.name, 0), ['Juntar embeddings']);
});

test('05: salvar só pelo atend_conhecimento_salvar, com doc e trechos como jsonb', () => {
  const pg = nos(base).filter((n) => n.type === 'n8n-nodes-base.postgres');
  assert.equal(pg.length, 1);
  assert.equal(pg[0].parameters.query, 'select public.atend_conhecimento_salvar($1::jsonb, $2::jsonb)');
  assert.deepEqual(pg[0].credentials, { postgres: { name: 'Espontone | Banco (n8n_atend)' } });
  assert.equal(pg[0].onError, 'continueRegularOutput');
  assert.equal(pg[0].alwaysOutputData, true);
  const v = new Function('$json', `return ${pg[0].parameters.options.queryReplacement.replace(/^=\{\{|\}\}$/g, '')};`)({ p_doc: { a: 1 }, p_trechos: [{ b: 2 }] });
  assert.deepEqual(v.map((x) => JSON.parse(x)), [{ a: 1 }, [{ b: 2 }]]);
  assert.deepEqual(dests(base, 'Juntar embeddings', 0), ['Embeddings ok?']);
  assert.deepEqual(dests(base, 'Embeddings ok?', 0), [pg[0].name]);
  assert.deepEqual(dests(base, 'Embeddings ok?', 1), ['Mostrar mensagem']);
});

test('05: todo ramo termina no único Respond to Webhook, que monta formSubmittedText', () => {
  const r = nos(base).filter((n) => n.type === 'n8n-nodes-base.respondToWebhook');
  assert.equal(r.length, 1);
  assert.ok(r[0].typeVersion <= 1.5);
  assert.equal(r[0].parameters.respondWith, 'json');
  assert.equal(r[0].parameters.responseBody, '={{ JSON.stringify({ formSubmittedText: $json.formSubmittedText }) }}');
  const sem = nos(base).filter((n) => todos(base, n.name).length === 0).map((n) => n.name);
  assert.deepEqual(sem, [r[0].name], 'o Respond é o único nó sem saída');
  assert.deepEqual(dests(base, 'Conferir salvamento', 0), [r[0].name]);
  assert.deepEqual(dests(base, 'Mostrar mensagem', 0), [r[0].name]);
  // nenhum caminho do gatilho termina sem passar pelo Respond
  const trig = nos(base).find((n) => n.type === 'n8n-nodes-base.formTrigger').name;
  const termina = (a, visto = new Set()) => {
    const d = todos(base, a);
    return d.length === 0 ? [a] : d.flatMap((x) => (visto.has(x) ? [] : termina(x, new Set([...visto, a]))));
  };
  assert.deepEqual([...new Set(termina(trig))], [r[0].name]);
});

// execução do código dos nós
const AsyncFunction = Object.getPrototypeOf(async () => {}).constructor;
function rodar(f, nome, entrada, runs) {
  const $ = (n) => {
    const r = runs[n];
    if (!r) throw new Error(`${nome}: leu "${n}", que não rodou`);
    return { first: () => r[0], all: () => r };
  };
  const saida = new Function('$input', '$', por(f, nome).parameters.jsCode)({ all: () => entrada, first: () => entrada[0] }, $);
  runs[nome] = saida;
  return saida;
}
const form = (c) => ({ 'Título': c.titulo, Fonte: c.fonte, 'Responsável': c.responsavel, 'Válido até': c.valido_ate, 'Usar quando': c.usar_quando, 'Não usar para': c.nao_usar_para, Texto: c.texto });

test('05: fluxo ponta a ponta com respostas simuladas (sucesso)', () => {
  const texto = Array.from({ length: 10 }, (_, i) => paragrafo(i)).join('\n\n');
  const runs = {};
  const [{ json: a }] = rodar(base, 'Conferir e cortar', [{ json: form({ ...ok, valido_ate: '2999-01-01', texto }) }], runs);
  assert.equal(a.ok, true);
  assert.ok(a.trechos.length >= 3);
  runs['Conferir e cortar'] = [{ json: a }];
  const r = { data: a.trechos.map((_, i) => ({ index: i, embedding: vetor(i) })) };
  const [{ json: b }] = rodar(base, 'Juntar embeddings', [{ json: r }], runs);
  assert.equal(b.ok, true);
  assert.equal(b.p_trechos.length, a.trechos.length);
  const [{ json: c }] = rodar(base, 'Conferir salvamento', [{ json: { atend_conhecimento_salvar: '8f14e45f-ceea-467f-a0e6-0c1c6e3a9a11' } }], runs);
  assert.equal(c.formSubmittedText, `Documento salvo com ${a.trechos.length} trechos.`);
});

test('05: um trecho só -> "1 trecho"; erro do banco -> mensagem fixa', () => {
  const runs = { 'Juntar embeddings': [{ json: { ok: true, p_doc: doc, p_trechos: [{}] } }] };
  assert.equal(rodar(base, 'Conferir salvamento', [{ json: { atend_conhecimento_salvar: '8f14e45f-ceea-467f-a0e6-0c1c6e3a9a11' } }], runs)[0].json.formSubmittedText, 'Documento salvo com 1 trecho.');
  for (const j of [{ error: { message: 'valido_ate no passado, ana@x.com' } }, {}, { atend_conhecimento_salvar: null }]) {
    const [{ json: c }] = rodar(base, 'Conferir salvamento', [{ json: j }], runs);
    assert.equal(c.formSubmittedText, MSG_FALHA);
  }
});

test('05: recusa vira a resposta do formulário e nada vai para os embeddings', () => {
  const runs = {};
  const [{ json: a }] = rodar(base, 'Conferir e cortar', [{ json: form({ ...ok, texto: 'Casa de R$ 900 mil' }) }], runs);
  assert.deepEqual(a, { ok: false, mensagem: MSG_PRECO });
  const [{ json: m }] = rodar(base, 'Mostrar mensagem', [{ json: a }], runs);
  assert.deepEqual(m, { formSubmittedText: MSG_PRECO });
  // IF: ok === true
  assert.match(JSON.stringify(por(base, 'Documento aceito?').parameters), /\$json\.ok === true/);
  assert.match(JSON.stringify(por(base, 'Embeddings ok?').parameters), /\$json\.ok === true/);
});

test('05: falha dos embeddings (erro da OpenAI com continueRegularOutput) -> mensagem fixa, sem salvar', () => {
  const runs = { 'Conferir e cortar': [{ json: { ok: true, doc, trechos: trechos3 } }] };
  const [{ json: b }] = rodar(base, 'Juntar embeddings', [{ json: { error: { message: 'Request failed', status: 429 } } }], runs);
  assert.deepEqual(b, { ok: false, mensagem: MSG_FALHA });
});

test('05: a data de hoje é a de São Paulo (nó chama conferir com "en-CA")', () => {
  assert.match(por(base, 'Conferir e cortar').parameters.jsCode, /toLocaleDateString\('en-CA', \{ timeZone: 'America\/Sao_Paulo' \}\)/);
});

// ---------------- 06 Manutenção ----------------
test('06: Schedule diário às 03:30', () => {
  const s = nos(manut).filter((n) => n.type === 'n8n-nodes-base.scheduleTrigger');
  assert.equal(s.length, 1);
  assert.ok(s[0].typeVersion <= 1.4);
  assert.deepEqual(s[0].parameters.rule.interval, [{ field: 'days', daysInterval: 1, triggerAtHour: 3, triggerAtMinute: 30 }]);
  assert.equal(nos(manut).filter((n) => /Trigger$/.test(n.type)).length, 1, 'único gatilho');
});

test('06: assina o sha256 de "" e chama /limpar sem Authorization', () => {
  assert.equal(SHA256_VAZIO, createHash('sha256').update('').digest('hex'));
  const ass = por(manut, 'Assinar limpeza');
  assert.equal(ass.parameters.query, 'select public.atend_assinar($1)');
  assert.equal(ass.parameters.options.queryReplacement, `={{ ['${SHA256_VAZIO}'] }}`);
  assert.equal(ass.onError, 'continueRegularOutput');
  const http = nos(manut).filter((n) => n.type === 'n8n-nodes-base.httpRequest');
  assert.equal(http.length, 1);
  const h = http[0];
  assert.equal(h.parameters.method, 'POST');
  assert.equal(h.parameters.url, 'https://cnsmmwbqfbaimwexmtkx.supabase.co/functions/v1/atend-prints/limpar');
  assert.deepEqual(h.parameters.headerParameters.parameters.map((p) => p.name).sort(), ['x-atend-sig', 'x-atend-ts']);
  assert.ok(!h.parameters.sendBody, 'corpo vazio: a assinatura é sobre o sha256 de ""');
  assert.ok(!h.parameters.authentication || h.parameters.authentication === 'none');
  assert.ok(!h.credentials);
  assert.doesNotMatch(JSON.stringify(manut), /authorization/i);
  assert.equal(h.onError, 'continueRegularOutput');
  assert.equal(manut.settings.saveDataSuccessExecution, 'none');
});

test('06: sequência agenda -> assinar -> conferir -> limpar -> conferir, e falha registra erro fixo', () => {
  const s = nos(manut).find((n) => n.type === 'n8n-nodes-base.scheduleTrigger').name;
  assert.deepEqual(dests(manut, s, 0), ['Assinar limpeza']);
  assert.deepEqual(dests(manut, 'Assinar limpeza', 0), ['Conferir assinatura']);
  assert.deepEqual(dests(manut, 'Conferir assinatura', 0), ['Assinatura ok?']);
  assert.deepEqual(dests(manut, 'Assinatura ok?', 0), ['Limpar prints vencidos']);
  assert.deepEqual(dests(manut, 'Limpar prints vencidos', 0), ['Conferir limpeza']);
  assert.deepEqual(dests(manut, 'Conferir limpeza', 0), ['Limpeza ok?']);
  const erros = nos(manut).filter((n) => /atend_erro_n8n/.test(n.parameters?.query ?? ''));
  assert.equal(erros.length, 2);
  for (const e of erros) {
    assert.equal(e.parameters.query, 'select public.atend_erro_n8n($1, $2, $3)');
    assert.equal(e.onError, 'continueRegularOutput');
    const v = new Function(`return ${e.parameters.options.queryReplacement.replace(/^=\{\{|\}\}$/g, '')};`)();
    assert.equal(v[0], 'Espontone | 06 Manutenção');
    assert.match(v[1], /^[a-z_]+$/);
    assert.ok(typeof v[2] === 'string' && v[2].length > 10 && !/\$|\{/.test(v[2]), 'mensagem fixa');
  }
  assert.deepEqual(erros.map((e) => new Function(`return ${e.parameters.options.queryReplacement.replace(/^=\{\{|\}\}$/g, '')};`)()[1]).sort(), ['assinatura', 'limpeza']);
  assert.deepEqual(dests(manut, 'Assinatura ok?', 1), [erros.find((e) => e.parameters.options.queryReplacement.includes("', 'assinatura',")).name]);
  assert.deepEqual(dests(manut, 'Limpeza ok?', 1), [erros.find((e) => e.parameters.options.queryReplacement.includes("', 'limpeza',")).name]);
});

test('06: código dos nós de conferência', () => {
  const runs = {};
  const [{ json: a }] = rodar(manut, 'Conferir assinatura', [{ json: { atend_assinar: { ts: 1765508400, sig: 'abc' } } }], runs);
  assert.deepEqual(a, { ok: true, ts: '1765508400', sig: 'abc' });
  for (const j of [{}, { atend_assinar: null }, { atend_assinar: { ts: 1 } }, { error: { message: 'x' } }]) {
    assert.equal(rodar(manut, 'Conferir assinatura', [{ json: j }], runs)[0].json.ok, false);
  }
  assert.equal(rodar(manut, 'Conferir limpeza', [{ json: { apagados: 0 } }], runs)[0].json.ok, true);
  assert.equal(rodar(manut, 'Conferir limpeza', [{ json: { apagados: 12 } }], runs)[0].json.ok, true);
  for (const j of [{}, { apagados: '12' }, { error: { message: '401' } }, { error: 'assinatura' }]) {
    assert.equal(rodar(manut, 'Conferir limpeza', [{ json: j }], runs)[0].json.ok, false);
  }
});

// I3: a base também recusa preço sem "R$" (mesmos casos da guarda)
test('conferir: recusa preço só com números, milhão, entrada, parcela e sinal', () => {
  const ruins = [
    'Valor a partir de 450.000, entrada de 20% e 120 parcelas de 2.900.', 'unidades a partir de 380 000', 'sai por 1.200.000',
    'O m² é 9.800', 'em torno de 1,2 milhão', 'custa 450 mil', 'dá 30% de entrada', 'parcelas de 2900', 'sinal de 10', 'sai em 120 parcelas', 'o valor é de mil reais',
  ];
  for (const campo of ['titulo', 'fonte', 'responsavel', 'usar_quando', 'nao_usar_para', 'texto']) {
    for (const ruim of ruins) {
      const r = conferir({ ...ok, [campo]: ruim }, HOJE);
      assert.equal(r.ok, false, `${campo}: ${ruim}`);
      assert.equal(r.mensagem, MSG_PRECO, `${campo}: ${ruim}`);
    }
  }
});

test('conferir: dormitórios, suítes, metragem, lazer, datas, anos e andar continuam passando', () => {
  for (const bom of ['2 dormitórios', '3 suítes', '120 m²', '40 espaços de lazer', 'entrega em 12/12/2026', 'entrega em 2027', 'fica no andar 15',
    'terreno de 1.200 m²', 'entrada de pedestres pela rua lateral', 'mínimo de 20% de área verde']) {
    assert.equal(conferir({ ...ok, texto: bom }, HOJE).ok, true, bom);
  }
});
