// lib/saida.js + templates.json: montarSaida (texto, template, desconhecido, nulo) e resultadoEnvio.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const raiz = join(dirname(fileURLToPath(import.meta.url)), '..');
const { montarSaida, resultadoEnvio, fraseInteresse, resultadoDaLinha, drenarDeNovo } = require('../lib/saida.js');
const wa = require('../lib/whatsapp.js');
const templates = JSON.parse(readFileSync(join(raiz, 'templates.json'), 'utf8'));

const DESTINO = '+5500000000001'; // número fictício
const ID = '11111111-2222-3333-4444-555555555555';
const linha = (extra) => ({ id: 7, atendimento_id: null, destino: DESTINO, template: null, texto: null, parametros: null, estado: 'enviando', tentativas: 1, ...extra });
const convite = (p = {}) => linha({
  template: 'convite_corretor',
  parametros: {
    convite_id: ID,
    interesse: { objetivo: 'moradia', dormitorios: 2, regiao: 'ABC' },
    origem: 'form',
    prazo_s: 30,
    botoes: [{ texto: 'ACEITAR LEAD', payload: `aceitar:${ID}` }, { texto: 'RECUSAR', payload: `recusar:${ID}` }],
    ...p,
  },
});
const corpoDoCorpo = (c) => c.template.components.find((x) => x.type === 'body').parameters.map((x) => x.text);

test('texto preenchido vira corpo de texto (sem o + no to)', () => {
  const r = montarSaida(linha({ texto: 'Olá!' }), templates);
  assert.deepEqual(r, { corpo: wa.corpoTexto(DESTINO, 'Olá!') });
  assert.equal(r.corpo.type, 'text');
  assert.equal(r.corpo.to, '5500000000001');
});

test('texto tem prioridade sobre template', () => {
  assert.equal(montarSaida(linha({ texto: 'oi', template: 'convite_corretor', parametros: {} }), templates).corpo.type, 'text');
});

test('convite_corretor: template, três variáveis e dois botões aceitar:/recusar:', () => {
  const { corpo } = montarSaida(convite(), templates);
  assert.equal(corpo.type, 'template');
  assert.equal(corpo.template.name, templates.convite_corretor.nome_meta);
  assert.equal(corpo.template.language.code, 'pt_BR');
  assert.deepEqual(corpoDoCorpo(corpo), ['Moradia, 2 dormitórios, região: ABC', 'formulário do site', '30 segundos', 'primeiro contato']);
  const botoes = corpo.template.components.filter((c) => c.type === 'button');
  assert.equal(botoes.length, 2);
  assert.deepEqual(botoes.map((b) => [b.sub_type, b.index, b.parameters[0].payload]),
    [['quick_reply', '0', `aceitar:${ID}`], ['quick_reply', '1', `recusar:${ID}`]]);
});

test('convite_corretor: o corpo não leva nome nem telefone do lead nem o destino do corretor', () => {
  const { corpo } = montarSaida(convite({ nome: 'Fulano', telefone: '+5500000000002' }), templates);
  const s = JSON.stringify(corpo);
  assert.ok(!s.includes('Fulano'));
  assert.ok(!s.includes('5500000000002'));
});

test('convite_corretor sem convite_id: erro, sem envio', () => {
  assert.deepEqual(montarSaida(convite({ convite_id: null }), templates), { erro: 'parametros_invalidos' });
});

test('interesse vira frase curta; vazio, nulo e lixo viram "Interesse ainda não informado"', () => {
  assert.equal(fraseInteresse({ objetivo: 'moradia', dormitorios: 2, regiao: 'ABC' }), 'Moradia, 2 dormitórios, região: ABC');
  assert.equal(fraseInteresse({ dormitorios: 3, regiao: 'Santo André' }), '3 dormitórios, região: Santo André');
  assert.equal(fraseInteresse({ dormitorios: '1' }), '1 dormitório');
  assert.equal(fraseInteresse({ objetivo: 'investimento' }), 'Investimento');
  assert.equal(fraseInteresse({ objetivo: 'investimento', empreendimento: 'Residencial X', imovel: 'Casa', vagas: 2 }), 'Investimento');
  for (const v of [{}, null, undefined, 'texto', [], { cor: 'azul' }, { objetivo: '  ' }, { empreendimento: 'Residencial X' }]) {
    assert.equal(fraseInteresse(v), 'Interesse ainda não informado');
  }
});

test('convite: contato_anterior (nome do corretor anterior) vira a observação, sem expor o nome', () => {
  const obs = (v) => corpoDoCorpo(montarSaida(convite({ contato_anterior: v }), templates).corpo)[3];
  const aviso = 'este cliente pode já ter sido contatado por outro corretor; confira antes de abordar';
  for (const v of ['Corretor Teste', true, { nome: 'Corretor Teste' }]) assert.equal(obs(v), aviso);
  for (const v of [undefined, null, '', '  ', false, {}]) assert.equal(obs(v), 'primeiro contato');
  assert.ok(!JSON.stringify(montarSaida(convite({ contato_anterior: 'Corretor Teste' }), templates)).includes('Corretor Teste'));
});

test('prazo do convite sempre em segundos', () => {
  assert.equal(corpoDoCorpo(montarSaida(convite({ prazo_s: 90 }), templates).corpo)[2], '90 segundos');
  assert.equal(corpoDoCorpo(montarSaida(convite({ prazo_s: 1 }), templates).corpo)[2], '1 segundo');
});

test('parâmetro nulo, vazio ou ausente vira "—" (inclusive origem e prazo)', () => {
  const { corpo } = montarSaida(convite({ origem: null, prazo_s: undefined, interesse: null }), templates);
  assert.deepEqual(corpoDoCorpo(corpo), ['Interesse ainda não informado', '—', '—', 'primeiro contato']);
});

test('variável sem quebra de linha, tabulação nem excesso de espaços (regra da Meta)', () => {
  const { corpo } = montarSaida(convite({ interesse: { regiao: 'Casa\n\tgrande     assim' } }), templates);
  assert.equal(corpoDoCorpo(corpo)[0], 'Região: Casa grande assim');
});

test('aviso_corretor e abertura_lead_form: uma variável, sem botões; nulo vira "—"', () => {
  const a = montarSaida(linha({ template: 'aviso_corretor', parametros: { primeiro_nome: 'Cliente Teste' } }), templates).corpo;
  assert.deepEqual(corpoDoCorpo(a), ['Cliente Teste']);
  assert.equal(a.template.components.length, 1);
  const b = montarSaida(linha({ template: 'abertura_lead_form', parametros: { nome: null } }), templates).corpo;
  assert.deepEqual(corpoDoCorpo(b), ['—']);
  assert.equal(b.template.name, templates.abertura_lead_form.nome_meta);
});

test('alerta_gestor: tipo vira frase e o detalhe vem de ciclo/limite/quantidade; sem expor ids', () => {
  const g = (p) => corpoDoCorpo(montarSaida(linha({ template: 'alerta_gestor', parametros: p }), templates).corpo);
  assert.deepEqual(g({ tipo: 'sem_aceite_repetido', ciclo: 2 }), ['nenhum corretor aceitou o lead mesmo depois de novos ciclos', 'ciclo 2']);
  assert.deepEqual(g({ tipo: 'ciclo_sem_aceite', ciclo: 1 })[1], 'ciclo 1');
  assert.deepEqual(g({ tipo: 'limite_ia_total', limite: 200 }), ['a IA atingiu o limite diário de respostas', 'limite de 200 por dia']);
  assert.deepEqual(g({ tipo: 'vigia_erros_15min', quantidade: 4 }), ['vigia: erros recentes nos fluxos', '4 ocorrências']);
  assert.deepEqual(g({ tipo: 'nao_confirmou', corretor_id: ID }), ['o corretor não confirmou o contato com o lead', '—']);
  assert.deepEqual(g({ tipo: 'saida_falhou', saida_id: 9 })[1], '—');
  assert.deepEqual(g({ tipo: 'qualquer_coisa_nova' }), ['alerta do atendimento de leads', '—']);
  assert.deepEqual(g(null), ['alerta do atendimento de leads', '—']);
});

test('template desconhecido: erro template_desconhecido, sem corpo', () => {
  assert.deepEqual(montarSaida(linha({ template: 'inventado', parametros: {} }), templates), { erro: 'template_desconhecido' });
  assert.deepEqual(montarSaida(linha({ template: 'limite_ia_lead', parametros: {} }), templates), { erro: 'template_desconhecido' });
});

test('sem texto e sem template, sem destino ou sem linha: erros curtos', () => {
  assert.deepEqual(montarSaida(linha({}), templates), { erro: 'sem_conteudo' });
  assert.deepEqual(montarSaida(linha({ texto: 'oi', destino: '' }), templates), { erro: 'sem_destino' });
  assert.deepEqual(montarSaida(null, templates), { erro: 'sem_conteudo' });
});

test('"constructor"/"__proto__" como nome de template não existem', () => {
  assert.deepEqual(montarSaida(linha({ template: 'constructor' }), templates), { erro: 'template_desconhecido' });
  assert.deepEqual(montarSaida(linha({ template: '__proto__' }), templates), { erro: 'template_desconhecido' });
});

test('o template montado é idêntico ao de whatsapp.corpoTemplate (as cópias não divergem)', () => {
  const { corpo } = montarSaida(convite(), templates);
  assert.deepEqual(corpo, wa.corpoTemplate(DESTINO, templates.convite_corretor.nome_meta, 'pt_BR',
    ['Moradia, 2 dormitórios, região: ABC', 'formulário do site', '30 segundos', 'primeiro contato'], [`aceitar:${ID}`, `recusar:${ID}`]));
});

// ---- templates.json
test('templates.json: os 4 templates que o banco enfileira, com chaves reais', () => {
  assert.deepEqual(Object.keys(templates).sort(), ['abertura_lead_form', 'alerta_gestor', 'aviso_corretor', 'convite_corretor']);
  for (const t of Object.values(templates)) {
    assert.match(t.nome_meta, /^[a-z0-9_]+$/);
    assert.equal(t.idioma, 'pt_BR');
    assert.ok(Array.isArray(t.parametros) && t.parametros.length >= 1);
  }
  assert.deepEqual(templates.convite_corretor.parametros, ['interesse', 'origem', 'prazo_s', 'observacao']);
  assert.deepEqual(templates.aviso_corretor.parametros, ['primeiro_nome']);
  assert.deepEqual(templates.abertura_lead_form.parametros, ['nome']);
  assert.deepEqual(templates.convite_corretor.botoes, [
    { tipo: 'quick_reply', payload_de: 'aceitar:{convite_id}' },
    { tipo: 'quick_reply', payload_de: 'recusar:{convite_id}' },
  ]);
  assert.equal(templates.alerta_gestor.botoes, undefined);
  assert.ok(!/landscape/i.test(JSON.stringify(templates)));
});

// ---- resultadoEnvio
const montado = { id: 7, tentativas: 2, corpo: { x: 1 } };
test('resultadoEnvio: resposta da 360dialog com id vira ok com wa_message_id', () => {
  assert.deepEqual(resultadoEnvio(montado, { messages: [{ id: 'wamid.ABC' }] }),
    { id: 7, tentativas: 2, ok: true, erro: null, wa_message_id: 'wamid.ABC' });
});

test('resultadoEnvio: sem id (erro do HTTP) vira falha com erro curto e sem telefone', () => {
  const r = resultadoEnvio(montado, { error: { message: `falhou para ${DESTINO}`, statusCode: '429' } });
  assert.deepEqual(r, { id: 7, tentativas: 2, ok: false, erro: 'envio_falhou_http_429', wa_message_id: null });
  assert.ok(!JSON.stringify(r).includes('5500000000001'));
  assert.equal(resultadoEnvio(montado, {}).erro, 'envio_falhou');
  assert.equal(resultadoEnvio(montado, null).erro, 'envio_falhou');
  assert.equal(resultadoEnvio(montado, { messages: [{}] }).ok, false);
  assert.equal(resultadoEnvio(montado, { error: { httpCode: 'abc <script>' } }).erro, 'envio_falhou');
});

test('resultadoEnvio: template pausado pela Meta (message_status paused) não saiu: vira falha mesmo com id', () => {
  const r = resultadoEnvio(montado, { messages: [{ id: 'wamid.P', message_status: 'paused' }] });
  assert.deepEqual(r, { id: 7, tentativas: 2, ok: false, erro: 'template_pausado', wa_message_id: null });
});

test('resultadoEnvio: accepted e held_for_quality_assessment contam como enviado (repetir duplicaria a mensagem)', () => {
  assert.equal(resultadoEnvio(montado, { messages: [{ id: 'wamid.A', message_status: 'accepted' }] }).ok, true);
  assert.deepEqual(resultadoEnvio(montado, { messages: [{ id: 'wamid.H', message_status: 'held_for_quality_assessment' }] }),
    { id: 7, tentativas: 2, ok: true, erro: null, wa_message_id: 'wamid.H' });
});

test('resultadoEnvio: linha sem corpo (erro de montagem) falha com o erro da montagem, mesmo que a entrada traga messages', () => {
  const r = resultadoEnvio({ id: 8, tentativas: 1, erro: 'template_desconhecido' }, { messages: [{ id: 'wamid.X' }] });
  assert.deepEqual(r, { id: 8, tentativas: 1, ok: false, erro: 'template_desconhecido', wa_message_id: null });
});

// ---- docs/templates-meta-espontone.md
const doc = readFileSync(join(raiz, '..', '..', 'docs', 'templates-meta-espontone.md'), 'utf8');
const corpoNoDoc = (nome) => {
  const bloco = doc.split(/^## /m).find((b) => b.startsWith(`\`${templates[nome].nome_meta}\``));
  assert.ok(bloco, `${nome} sem seção no documento`);
  return bloco.split('\n').filter((l) => l.startsWith('> ')).map((l) => l.slice(2)).join('\n');
};

test('documento: cada template tem corpo com as variáveis {{1}}..{{n}} que templates.json manda', () => {
  for (const [nome, t] of Object.entries(templates)) {
    const corpo = corpoNoDoc(nome);
    assert.ok(corpo.length > 0 && corpo.length <= 1024, `${nome}: corpo vazio ou acima de 1024 caracteres`);
    const vars = [...corpo.matchAll(/\{\{(\d+)\}\}/g)].map((m) => Number(m[1]));
    assert.deepEqual(vars, t.parametros.map((_, i) => i + 1), `${nome}: variáveis fora de ordem ou faltando`);
    assert.ok(!/^\{\{\d+\}\}/.test(corpo) && !/\{\{\d+\}\}$/.test(corpo), `${nome}: Meta não aceita variável no começo ou no fim`);
  }
});

test('documento e templates: sem preço, sem "Landscape", sem tom promocional, sem nome do lead no convite', () => {
  assert.ok(!/landscape/i.test(doc));
  for (const nome of Object.keys(templates)) {
    const corpo = corpoNoDoc(nome);
    assert.ok(!/R\$|pre[çc]o|valor|desconto|promo|oferta|imperd|garanta|aproveite/i.test(corpo), `${nome}: palavra proibida no corpo`);
  }
  assert.ok(!/nome|telefone/i.test(corpoNoDoc('convite_corretor')));
  assert.ok(corpoNoDoc('convite_corretor').startsWith('Você tem um novo lead! Um cliente demonstrou interesse em um empreendimento da Espontone.'));
  assert.match(corpoNoDoc('convite_corretor'), /Observação: \{\{4\}\}\./);
  for (const nome of Object.keys(templates)) assert.ok(doc.includes(`\`${templates[nome].nome_meta}\``));
  for (const aviso of [/recategori/i, /24 h/, /250/]) assert.match(doc, aviso);
});

test('resultadoDaLinha e drenarDeNovo (decisão de pegar a fila de novo)', () => {
  assert.deepEqual(resultadoDaLinha({ ok: true }, {}), { ok: true });
  assert.deepEqual(resultadoDaLinha({ ok: true }, { error: {} }), { ok: false });
  assert.deepEqual(resultadoDaLinha(null, {}), { ok: false });
  assert.equal(drenarDeNovo([{ ok: true }, { ok: true }]), true);
  assert.equal(drenarDeNovo([{ ok: true }, { ok: false }]), false);
  assert.equal(drenarDeNovo([]), false);
  assert.equal(drenarDeNovo(null), false);
});
