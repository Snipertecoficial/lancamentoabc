// lib/guarda.js: filtro final da resposta antes de partir e enviar (Review Focus 5).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { guardar, FRASE_BARRADA } = require('../lib/guarda.js');

const FRASE = 'Essa informação o corretor passa para você. Quer que eu chame um corretor agora?';

test('frase fixa exata', () => assert.equal(FRASE_BARRADA, FRASE));

test('barra preço, telefone, link e o nome proibido, trocando pela frase fixa', () => {
  for (const [t, motivo] of [
    ['custa R$ 450 mil', 'preco'],
    ['são 450 mil reais', 'preco'],
    ['uns 50 mil de entrada', 'preco'],
    ['me chama no 11 98888-7777', 'telefone'],
    ['ligue 1198888777', 'telefone'],
    ['veja em https://x.com', 'link'],
    ['acesse www.exemplo.com.br', 'link'],
    ['o Landscape tem piscina', 'nome_proibido'],
    ['o LANDSCAPE é lindo', 'nome_proibido'],
    ['a partir de 450 mil', 'preco'],
    ['uns 300k', 'preco'],
    ['(11) 98888-7777', 'telefone'],
    ['+55 (11) 98888-7777', 'telefone'],
    ['98888-7777', 'telefone'],
    ['fale em wa.me/espontone', 'link'],
    ['veja espontone.com.br', 'link'],
  ]) {
    const r = guardar(t);
    assert.equal(r.barrado, true, t);
    assert.equal(r.texto, FRASE, t);
    assert.equal(r.motivo, motivo, t);
  }
});

test('texto limpo passa igual', () => {
  for (const t of ['tem 3 dormitórios e piscina', 'O plantão abre às 09:00 de 13/12/2026.', 'São mil motivos para conhecer.',
    '3 dormitórios', 'milhares de opções', 'tem 2 vagas', 'Olá. Como posso ajudar?']) {
    assert.deepEqual(guardar(t), { texto: t, barrado: false }, t);
  }
});

test('valor que não é texto vira texto vazio, sem barrar', () => {
  assert.deepEqual(guardar(undefined), { texto: '', barrado: false });
});
