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

test('não casa dentro de palavras (corretora de seguros não é pedido)', () => {
  assert.equal(pediuPessoa('qual a pessoalidade do bairro'), false);
});
