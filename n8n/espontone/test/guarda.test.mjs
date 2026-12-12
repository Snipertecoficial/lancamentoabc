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

// I3: preço escrito só com números ou por extenso, sem "R$"
const PRECO_SO_NUMERO = [
  'O apartamento custa 450.000.', 'Unidades a partir de 380 000', 'sai por 1.200.000', 'O valor do m² é 9.800',
  'Fica em torno de 1,2 milhão.', 'uns 2 milhões', 'custa 450 mil', 'um milhão e meio', '1,2 mi',
  'A entrada é de 20% e o resto em 120 parcelas.', 'dá 30% de entrada', 'entrada de 50', 'parcelas de 2900', 'parcela de 2.900',
  'sinal de 10', 'sinal: 5',
];
const SEM_PRECO = [
  '2 dormitórios', '3 suítes', '120 m²', 'são 40 espaços de lazer', 'inauguração em 12/12/2026', 'entrega em 2027',
  'fica no andar 15', 'terreno de 1.200 m²', 'área de 3 200 m2', 'entrada de pedestres pela rua lateral', 'entrada social e de serviço',
  'mínimo de 20% de área verde', 'tem 15 andares e 2 vagas',
];

test('I3: barra preço escrito só com números (milhar, milhão, entrada, parcela, sinal)', () => {
  for (const t of PRECO_SO_NUMERO) {
    const r = guardar(t);
    assert.equal(r.barrado, true, t);
    assert.equal(r.motivo, 'preco', t);
    assert.equal(r.texto, FRASE, t);
  }
});

test('I3: não barra dormitórios, suítes, metragem, lazer, datas, anos e andar', () => {
  for (const t of SEM_PRECO) assert.deepEqual(guardar(t), { texto: t, barrado: false }, t);
});
