import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { pediuPessoa } = require('../lib/humano.js');

test('pedidos de pessoa (8 positivos, sem acento/caixa)', () => {
  for (const t of [
    'quero falar com um atendente',
    'Pode chamar um CORRETOR?',
    'prefiro falar com um humano',
    'tem alguma pessoa aí?',
    'quero falar com alguém',
    'pode me ligar?',
    'preciso de uma ligação',
    'me liga por favor',
  ]) assert.equal(pediuPessoa(t), true, t);
});

test('não pedem pessoa (4 negativos)', () => {
  for (const t of ['ok obrigado', 'não quero falar com corretor agora', 'qual o tamanho?', '']) assert.equal(pediuPessoa(t), false, t);
});

test('entradas não-string são falsas', () => {
  for (const t of [null, undefined, 5, {}]) assert.equal(pediuPessoa(t), false);
});

test('negação não vaza para outra frase', () => {
  assert.equal(pediuPessoa('nao quero falar com corretor. me liga amanha'), true);
  assert.equal(pediuPessoa('sem atendente, obrigado'), false);
});

test('não casa dentro de palavras (pessoalidade não é pedido)', () => {
  assert.equal(pediuPessoa('qual a pessoalidade do bairro'), false);
});

test('negação só vale perto do termo (falsos negativos)', () => {
  for (const t of ['quero falar com atendente sem compromisso', 'por que não posso falar com um corretor?', 'não tem como falar com um atendente?']) {
    assert.equal(pediuPessoa(t), true, t);
  }
  assert.equal(pediuPessoa('sem corretor, obrigado'), false);
});

test('falsos positivos óbvios', () => {
  for (const t of ['sou pessoa física', 'preço por pessoa?', 'já tenho corretor', 'tenho um corretor', 'minha corretora de seguros']) {
    assert.equal(pediuPessoa(t), false, t);
  }
  for (const t of ['posso ligar aí?', 'tem corretores disponíveis?', 'quero falar com uma pessoa', 'tem alguma pessoa aí?', 'quero pessoa de verdade']) {
    assert.equal(pediuPessoa(t), true, t);
  }
});
