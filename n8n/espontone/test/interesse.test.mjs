// lib/interesse.js: valida o JSON do extrator de interesse e decide se pede distribuição.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { validarInteresse, mensagensInteresse } = require('../lib/interesse.js');

test('chaves fora da lista somem (renda); valores fora do domínio somem (objetivo "compra")', () => {
  const r = validarInteresse({ interesse: { renda: 10000, objetivo: 'compra', dormitorios: 3 }, resumo: 'quer 3 dorms', pronto_para_corretor: false });
  assert.deepEqual(r.interesse, { dormitorios: 3 });
  assert.equal(r.distribuir, false);
});

test('valores válidos de todas as chaves', () => {
  const r = validarInteresse({ interesse: {
    objetivo: 'moradia', dormitorios: '2', vagas: 2, regiao: ' Zona Sul ', prazo_compra: 'em 6 meses', forma_pagamento_mencionada: true,
  }, resumo: 'ok', pronto_para_corretor: true });
  assert.deepEqual(r.interesse, { objetivo: 'moradia', dormitorios: 2, vagas: 2, regiao: 'Zona Sul', prazo_compra: 'em 6 meses', forma_pagamento_mencionada: true });
  assert.equal(r.distribuir, true);
});

test('domínios: dormitórios 4, vagas 3, forma_pagamento "sim" e região vazia somem', () => {
  const r = validarInteresse({ interesse: { dormitorios: 4, vagas: 3, forma_pagamento_mencionada: 'sim', regiao: '  ' } });
  assert.deepEqual(r.interesse, {});
});

test('pronto_para_corretor sem objetivo nem dormitórios -> distribuir false', () => {
  assert.equal(validarInteresse({ interesse: { vagas: 1 }, resumo: 'x', pronto_para_corretor: true }).distribuir, false);
  assert.equal(validarInteresse({ interesse: { objetivo: 'investimento' }, pronto_para_corretor: true }).distribuir, true);
  assert.equal(validarInteresse({ interesse: { objetivo: 'investimento' }, pronto_para_corretor: 'true' }).distribuir, false);
});

test('pedir_corretor: só o booleano true conta, independe de objetivo/dormitórios', () => {
  assert.equal(validarInteresse({ interesse: {}, pedir_corretor: true }).pedir_corretor, true);
  assert.equal(validarInteresse({ interesse: {}, pedir_corretor: true }).distribuir, false);
  for (const v of ['true', 1, null, undefined, false]) assert.equal(validarInteresse({ interesse: {}, pedir_corretor: v }).pedir_corretor, false, String(v));
});

test('resumo: até 300 caracteres, sem telefone nem e-mail; vazio vira null', () => {
  const r = validarInteresse({ interesse: {}, resumo: 'Ana (ana@x.com, 11 98888-7777) quer 3 dorms. ' + 'x'.repeat(400) });
  assert.ok(r.resumo.length <= 300);
  assert.doesNotMatch(r.resumo, /ana@x\.com|98888/);
  assert.equal(validarInteresse({ interesse: {}, resumo: '  ' }).resumo, null);
});

test('entrada inválida: interesse vazio, resumo null, distribuir false', () => {
  for (const v of [null, undefined, 'texto', 42, [], { interesse: 'x' }]) {
    assert.deepEqual(validarInteresse(v), { interesse: {}, resumo: null, distribuir: false, pedir_corretor: false }, JSON.stringify(v));
  }
});

test('mensagensInteresse: system = prompt; user traz interesse atual, conversa e a resposta enviada', () => {
  const m = mensagensInteresse('PROMPT', {
    interesse: { objetivo: 'moradia' }, resumo_ia: 'resumo antigo',
    mensagens: [{ autor: 'lead', texto: 'quero 3 dorms' }, { autor: 'corretor', texto: 'nao entra' }, { autor: 'ia', texto: 'certo' }],
  }, 'resposta nova');
  assert.deepEqual(m[0], { role: 'system', content: 'PROMPT' });
  assert.equal(m[1].role, 'user');
  assert.match(m[1].content, /"objetivo":"moradia"/);
  assert.match(m[1].content, /resumo antigo/);
  assert.match(m[1].content, /Lead: quero 3 dorms\nAssistente: certo\nAssistente: resposta nova/);
  assert.doesNotMatch(m[1].content, /nao entra/);
});
