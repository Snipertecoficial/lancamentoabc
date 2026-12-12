import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { rotear } = require('../lib/rotear.js');

const lead = { corretor: false };
const corretor = { corretor: true, corretor_id: '11111111-2222-3333-4444-555555555555' };
const CONV = '3f2b8c1e-5a4d-4e7f-9b1a-0c2d3e4f5a6b';
const msg = (o) => ({ wa_message_id: 'wamid.X', telefone_e164: '+5511999990001', ...o });

test('status é descartado, seja quem for', () => {
  assert.deepEqual(rotear(msg({ tipo: 'status' }), lead), { rota: 'descartar' });
  assert.deepEqual(rotear(msg({ tipo: 'status' }), corretor), { rota: 'descartar' });
});

test('botão aceitar/recusar de corretor vira convite', () => {
  assert.deepEqual(rotear(msg({ tipo: 'botao', botao_payload: `aceitar:${CONV}` }), corretor), { rota: 'convite', convite_id: CONV, resposta: 'aceitar' });
  assert.deepEqual(rotear(msg({ tipo: 'botao', botao_payload: `recusar:${CONV}` }), corretor), { rota: 'convite', convite_id: CONV, resposta: 'recusar' });
});

test('botão de corretor com payload estranho vira corretor_texto', () => {
  for (const p of ['aceitar:nao-e-uuid', 'qualquer', 'aceitar:', undefined]) {
    assert.deepEqual(rotear(msg({ tipo: 'botao', botao_payload: p }), corretor), { rota: 'corretor_texto' });
  }
});

test('imagem de corretor vira print', () => {
  assert.deepEqual(rotear(msg({ tipo: 'imagem', midia_id: '1' }), corretor), { rota: 'print' });
});

test('corretor mandando texto ou áudio (ou outro) não vira lead', () => {
  for (const tipo of ['texto', 'audio', 'outro']) {
    assert.deepEqual(rotear(msg({ tipo }), corretor), { rota: 'corretor_texto' }, tipo);
  }
});

test('lead com tipo fora de texto/áudio/imagem/botão vira lead_nao_suportado (figurinha etc.)', () => {
  assert.deepEqual(rotear(msg({ tipo: 'outro' }), lead), { rota: 'lead_nao_suportado' });
});

test('lead texto, áudio e imagem vão para lead', () => {
  for (const tipo of ['texto', 'audio', 'imagem']) assert.deepEqual(rotear(msg({ tipo }), lead), { rota: 'lead' }, tipo);
});

test('botão de lead (qualquer) é tratado como lead', () => {
  assert.deepEqual(rotear(msg({ tipo: 'botao', botao_payload: `aceitar:${CONV}`, texto: 'Aceitar' }), lead), { rota: 'lead' });
  assert.deepEqual(rotear(msg({ tipo: 'botao', botao_payload: 'x', texto: 'Sim' }), lead), { rota: 'lead' });
});

test('remetente ausente ou malformado é tratado como lead', () => {
  assert.deepEqual(rotear(msg({ tipo: 'texto' }), null), { rota: 'lead' });
  assert.deepEqual(rotear(msg({ tipo: 'texto' }), {}), { rota: 'lead' });
});

test('mensagem sem telefone (BSUID) nunca vira lead: rota sem_telefone, inclusive figurinha', () => {
  assert.deepEqual(rotear({ wa_message_id: 'w', telefone_e164: null, tipo: 'texto' }, lead), { rota: 'sem_telefone' });
  assert.deepEqual(rotear({ wa_message_id: 'w', telefone_e164: null, tipo: 'outro' }, lead), { rota: 'sem_telefone' });
  assert.deepEqual(rotear({ wa_message_id: 'w', telefone_e164: null, tipo: 'status' }, lead), { rota: 'descartar' });
});
